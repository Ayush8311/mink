import AppKit
import MINKCore
import Observation
import SwiftUI

/// The window's own navigation. Everything else (data, settings, account, sync) is the
/// one `AppModel` the panel also uses, so a change in either shows in both at once.
@MainActor @Observable
final class WindowState {
    var page: Page { didSet { if !Config.isPreview { UserDefaults.standard.set(page.rawValue, forKey: "windowPage") } } }
    init() {
        page = Page.destination(UserDefaults.standard.string(forKey: "windowPage") ?? "") ?? .habits
    }

    /// The window's main pages. Insights is part of Calendar; Calendar (tasks) always shows.
    static func pages(_ model: AppModel) -> [Page] {
        [Page.today, .tasks, .habits].filter { p in
            switch p {
            case .tasks: model.settings.sections.showsTasks
            case .habits: model.settings.sections.showsHabits
            default: true
            }
        }
    }
}

/// The full application window. MINK is an accessory app (no Dock icon) while only the
/// panel is in use; opening this window makes it a regular app with a Dock icon and the
/// main menu, and closing it goes back.
@MainActor
final class MainWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    let state = WindowState()
    private let model: AppModel
    weak var shell: Shell?

    init(model: AppModel) { self.model = model }

    var isVisible: Bool { window?.isVisible == true }

    func show(page: Page? = nil) {
        if let page { state.page = page }
        let w = window ?? makeWindow()
        window = w
        NSApp.setActivationPolicy(.regular)
        NSApp.mainMenu = MainMenu.build(target: self)
        w.makeKeyAndOrderFront(nil)
        // Opened from the panel, a URL or another app: come to the front.
        NSApp.activate(ignoringOtherApps: true)
    }

    private func makeWindow() -> NSWindow {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 820),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable],
                         backing: .buffered, defer: true)
        w.title = "MINK"
        w.toolbarStyle = .unified
        w.isReleasedWhenClosed = false
        w.contentMinSize = NSSize(width: 860, height: 600)
        w.delegate = self
        w.tabbingMode = .disallowed
        if Config.isPreview { w.center() } else {
            w.setFrameAutosaveName("MINKMainWindow")
            if !w.setFrameUsingName("MINKMainWindow") { w.center() }
        }
        w.appearance = model.prefs.appearance.nsAppearance
        let root = MainAppView().defaultAppStorage(model.prefs.d).environment(model).environment(model.prefs).environment(shell!).environment(state)
        w.contentViewController = NSHostingController(rootView: root)
        return w
    }

    func fitCalendar() -> Bool {
        guard let window, let bounds = window.screen?.visibleFrame else { return false }
        let width = WindowCalendarPage.minimumWidth + 280
        if window.contentView?.bounds.width ?? 0 >= width { return true }
        guard width <= bounds.width, !window.styleMask.contains(.fullScreen) else { return false }
        var frame = window.frame
        frame.size.width = width
        frame.origin.x = max(bounds.minX, min(frame.minX, bounds.maxX - width))
        window.setFrame(frame, display: true, animate: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        return true
    }

    func returnToPanel() {
        window?.performClose(nil)
        shell?.panel.show(page: state.page)
    }

    func applyAppearance() { window?.appearance = model.prefs.appearance.nsAppearance }

    func windowWillClose(_ notification: Notification) {
        // Back to a panel-only accessory app: no Dock icon, no menu bar takeover.
        DispatchQueue.main.async { if self.window?.isVisible != true { self.shell?.applyDockPreference() } }
    }

    // MARK: Offscreen snapshots (testing)

    /// `MINK_SNAPSHOT=tasks,calendar:week,composer` shows each state in a window placed off
    /// screen, without activating MINK or touching other apps, and prints its window number
    /// so scripts/snapshot.sh can capture only MINK's window; then quits.
    func runSnapshots(_ specs: [String], to dir: String) {
        let w = window ?? makeWindow()
        window = w
        w.setFrameOrigin(NSPoint(x: -6000, y: 200))
        let minimumSnapshot = ProcessInfo.processInfo.environment["MINK_SNAPSHOT_MINIMUM"] == "1"
        w.setContentSize(minimumSnapshot ? w.contentMinSize : NSSize(width: 1200, height: 820))
        w.orderFrontRegardless()
        Task { @MainActor in
            for _ in 0..<100 {
                if model.loaded { break }
                try? await Task.sleep(for: .milliseconds(20))
            }
            for spec in specs {
                let parts = spec.split(separator: ":").map(String.init)
                if parts[0] == "panel" {
                    if parts.count > 1, let appearance = Appearance(rawValue: parts[1]) { shell?.setAppearance(appearance) }
                    if parts.count > 2, let glass = Double(parts[2]) { model.prefs.glassIntensity = min(1, max(0, glass)) }
                    shell?.panel.refreshMaterial()
                    shell?.panel.show(page: .today)
                } else if parts[0] == "panelpage", parts.count >= 3,
                          let page = Page.destination(parts[1]), let mode = PanelMode(rawValue: parts[2]) {
                    model.setPanelMode(mode, for: page)
                    if parts.count > 3 {
                        if page == .tasks {
                            model.prefs.d.set(parts[3], forKey: "calendarMode")
                        } else if page == .settings {
                            model.settingsCategory = .appearance
                            model.settingsCategoryOpen = true
                        }
                    }
                    if parts.count > 4, let appearance = Appearance(rawValue: parts[4]) { shell?.setAppearance(appearance) }
                    shell?.panel.show(page: page)
                } else if parts[0] == "composer" {
                    state.page = .tasks
                    model.prefs.calendarVisible = true
                    model.calendarDay = Dates.addDays(model.today, 7)
                    model.composeNew(.window, page: .tasks)
                } else if let page = Page.destination(parts[0]) {
                    model.composer = nil
                    model.prefs.calendarVisible = parts[0] == "calendar"
                    if parts[0] == "settings", parts.count > 1 {
                        model.settingsCategory = SettingsCategory.allCases.first { $0.rawValue.lowercased() == parts[1] } ?? .general
                    } else if parts.count > 1 {
                        model.prefs.d.set(parts[1], forKey: "calendarMode")
                    }
                    if parts.count > 2, parts[2] == "list" { model.openListId = model.lists.first?.id } else { model.openListId = nil }
                    state.page = page
                }
                try? await Task.sleep(nanoseconds: UInt64((Double(ProcessInfo.processInfo.environment["MINK_SNAPSHOT_WAIT"] ?? "1.5") ?? 1.5) * 1e9))
                let capturesPanel = parts[0] == "panel" || parts[0] == "panelpage"
                let target = (capturesPanel ? shell?.panel.snapshotWindow :
                    (parts[0] == "composer" ? w.attachedSheet : nil)) ?? w
                // The capture itself is done by scripts/snapshot.sh with `screencapture -l`,
                // which grabs only this window from the window server.
                FileHandle.standardError.write(Data("[snapshot] \(spec) \(target.windowNumber)\n".utf8))
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                if capturesPanel { shell?.panel.hide() }
            }
            // Snapshot runs are isolated from the signed-in application. An attached
            // sheet can keep AppKit's normal termination waiting for a response.
            exit(EXIT_SUCCESS)
        }
    }

    // MARK: Menu actions

    @objc func togglePanel() { shell?.panel.toggle() }

    @objc func runMenuShortcut(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let action = ShortcutAction(rawValue: raw) else { return }
        shell?.runShortcut(action, in: window)
    }

    func binding(for action: ShortcutAction) -> Shortcut? { model.prefs.binding(for: action) }

    /// Keep menu key equivalents current when shortcuts change.
    func refreshMenu() { if isVisible { NSApp.mainMenu = MainMenu.build(target: self) } }
}

/// The main menu while the window is open: standard App, File, Edit (so text fields get
/// ⌘C/⌘V/⌘Z), View, Window and Help menus.
enum MainMenu {
    @MainActor static func build(target: MainWindowController) -> NSMenu {
        let main = NSMenu()
        func item(_ title: String, _ action: Selector?, _ key: String = "", _ mods: NSEvent.ModifierFlags = .command, target t: AnyObject? = nil) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
            i.keyEquivalentModifierMask = mods
            i.target = t
            return i
        }
        func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
            let m = NSMenu(title: title)
            items.forEach { m.addItem($0) }
            let top = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            top.submenu = m
            return top
        }

        func shortcut(_ action: ShortcutAction) -> NSMenuItem {
            let binding = target.binding(for: action)
            let menu = item(action.title, #selector(MainWindowController.runMenuShortcut(_:)),
                            binding?.menuKey ?? "", binding?.menuModifiers ?? [], target: target)
            menu.representedObject = action.rawValue
            return menu
        }

        main.addItem(submenu("MINK", [
            item("About MINK", #selector(NSApplication.orderFrontStandardAboutPanel(_:))),
            .separator(),
            shortcut(.settings),
            item("Show Panel", #selector(MainWindowController.togglePanel), "", target: target),
            .separator(),
            item("Hide MINK", #selector(NSApplication.hide(_:)), "h"),
            item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
            item("Show All", #selector(NSApplication.unhideAllApplications(_:))),
            .separator(),
            item("Quit MINK", #selector(NSApplication.terminate(_:)), "q"),
        ]))
        main.addItem(submenu("File", [
            shortcut(.newTask),
            shortcut(.newHabit),
            shortcut(.quickAdd),
            .separator(),
            shortcut(.syncNow),
            .separator(),
            item("Close Window", #selector(NSWindow.performClose(_:)), "w"),
        ]))
        main.addItem(submenu("Edit", [
            shortcut(.undo),
            shortcut(.redo),
            .separator(),
            item("Cut", #selector(NSText.cut(_:)), "x"),
            item("Copy", #selector(NSText.copy(_:)), "c"),
            item("Paste", #selector(NSText.paste(_:)), "v"),
            item("Select All", #selector(NSText.selectAll(_:)), "a"),
            .separator(),
            item("Emoji & Symbols", #selector(NSApplication.orderFrontCharacterPalette(_:)), " ", [.command, .control]),
        ]))
        var view = [ShortcutAction.commandPalette, .today, .tasks, .habits, .account, .calendarToday, .panelMode].map(shortcut)
        view.append(submenu("Settings Categories", ShortcutAction.allCases.filter { $0.category != nil }.map(shortcut)))
        view.append(.separator())
        view.append(item("Toggle Sidebar", #selector(NSSplitViewController.toggleSidebar(_:)), "s", [.command, .control]))
        view.append(item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]))
        main.addItem(submenu("View", view))
        let window = submenu("Window", [
            item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Zoom", #selector(NSWindow.performZoom(_:))),
            .separator(),
            item("Bring All to Front", #selector(NSApplication.arrangeInFront(_:))),
        ])
        main.addItem(window)
        NSApp.windowsMenu = window.submenu
        main.addItem(submenu("Help", []))
        return main
    }
}

/// Sidebar + content. Main pages on top; Settings and Account pinned to the bottom.
struct MainAppView: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowState.self) private var state
    @Environment(Shell.self) private var shell

    var body: some View {
        NavigationSplitView {
            List(selection: Binding(get: { Optional(state.page) }, set: { if let p = $0 { state.page = p } })) {
                Section {
                    ForEach(WindowState.pages(model)) { page in
                        Label(page.title, systemImage: page.symbol).tag(page)
                    }
                } header: {
                    BrandHeader()
                }
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 280)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    SidebarStatus().padding(.horizontal, 12).padding(.bottom, 8)
                    Divider().padding(.horizontal, 12).padding(.bottom, 6)
                    SidebarItem(page: .settings, title: "Settings")
                    SidebarItem(page: .account, title: accountTitle)
                }
                .padding(.horizontal, 10).padding(.bottom, 12)
            }
        } detail: {
            ZStack(alignment: .bottom) {
                page(state.page)
                    .id(state.page)
                    .transition(.opacity)
                UndoToast()
            }
            .animation(.easeInOut(duration: 0.18), value: state.page)
            .navigationTitle(state.page.title)
            .toolbar {
                ToolbarItem(placement: .automatic) {
                    Button {
                        shell.window.returnToPanel()
                    } label: {
                        Label("Open Panel", systemImage: "chevron.left")
                    }
                    .help("Close this window and open the panel")
                }
            }
        }
        .font(.system(size: model.prefs.interfaceTextSize.points))
        .tint(shell.accent.resolved(model.prefs).base)
        .environment(\.accentTokens, shell.accent.resolved(model.prefs))
        .modifier(HabitDecisionPresentation(target: .window))
        .modifier(FocusHistoryPresentation(target: .window))
        .calendarExportPresentation(.window)
        .modifier(BulkCalendarDropPresentation(target: .window))
        .bulkTaskPresentation(target: .window)
        .sheet(item: Binding(get: { model.composer?.target == .window ? model.composer : nil }, set: { if $0 == nil { model.composer = nil } })) { request in
            TaskComposer(request: request) { model.composer = nil }
                .environment(model).environment(\.accentTokens, shell.accent.resolved(model.prefs))
        }
        .onChange(of: state.page) { model.clearTaskSelection() }
        .onChange(of: WindowState.pages(model)) { _, pages in
            if !pages.contains(state.page) && state.page != .settings && state.page != .account { state.page = pages.first ?? .today }
        }
    }

    private var accountTitle: String {
        if case .signedIn(_, let email) = model.auth, !email.isEmpty { return email }
        return "Account"
    }

    @ViewBuilder private func page(_ p: Page) -> some View {
        switch p {
        case .today: WindowTodayPage()
        case .tasks: WindowCalendarPage()
        case .habits: WindowHabitsPage()
        case .settings: SettingsView().background(W.bg).environment(\.cardColors, .solid)
        case .account: WindowWrapped { AccountView() }
        }
    }
}

/// A bottom sidebar row with the same selected highlight as the list rows.
struct SidebarItem: View {
    @Environment(WindowState.self) private var state
    let page: Page
    let title: String
    @State private var hover = false
    var body: some View {
        let selected = state.page == page
        Button { state.page = page } label: {
            Label(title, systemImage: page.symbol)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8).frame(height: 28)
                .background(selected ? Color.primary.opacity(0.1) : (hover ? Color.primary.opacity(0.05) : .clear), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

/// `Header.jsx`'s brand block: the app icon, "mink", "Make today count."
struct BrandHeader: View {
    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 0) {
                Text("mink").font(.system(size: 17, weight: .semibold)).kerning(-0.4).foregroundStyle(.primary)
                Text("Make today count.").font(.system(size: 12)).foregroundStyle(.secondary)
            }
        }
        .textCase(nil)
        .padding(.bottom, 8)
        .accessibilityElement(children: .combine)
    }
}

/// Sync state and a way to the panel, at the bottom of the sidebar.
struct SidebarStatus: View {
    @Environment(AppModel.self) private var model
    @Environment(Shell.self) private var shell
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { shell.panel.toggle() } label: {
                Label("Show panel  \(model.prefs.shortcutEnabled ? model.prefs.shortcut.display : "")", systemImage: "sidebar.left")
                    .font(.system(size: 12))
            }
            .buttonStyle(.plain).foregroundStyle(.secondary)
            if let text = statusText {
                Label(text, systemImage: statusSymbol).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var statusText: String? {
        switch model.sync.phase {
        case .signedOut: nil
        case .syncing: "Syncing…"
        case .offline: "Offline · changes saved on this Mac"
        case .error: model.sync.message ?? "Sync problem"
        case .idle: model.pending > 0 ? "\(model.pending) change\(model.pending == 1 ? "" : "s") waiting" : "Synced"
        }
    }
    private var statusSymbol: String {
        switch model.sync.phase {
        case .offline: "wifi.slash"
        case .error: "exclamationmark.triangle"
        case .syncing: "arrow.triangle.2.circlepath"
        default: "checkmark.icloud"
        }
    }
}

/// Settings and Account reuse the panel's pages on the website's background.
struct WindowWrapped<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(W.bg)
            .environment(\.cardColors, .solid)
    }
}
