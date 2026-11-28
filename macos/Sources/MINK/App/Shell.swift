import AppKit
import Carbon.HIToolbox
import Observation
import ServiceManagement
import UserNotifications

/// The macOS integration the Settings page controls: global shortcut, menu bar item,
/// appearance, URL scheme, open at login.
@MainActor @Observable
final class Shell {
    let model: AppModel
    let accent = AccentWatcher()
    @ObservationIgnored private(set) var panel: PanelController!
    @ObservationIgnored private var hotKey: HotKey!
    @ObservationIgnored private var commandWindows: CommandWindows!
    @ObservationIgnored private var globalHotKeys: [GlobalCommand: HotKey] = [:]
    private(set) var globalShortcutErrors: [GlobalCommand: String] = [:]
    @ObservationIgnored private var miniTimer: FocusMiniTimer!
    @ObservationIgnored private var statusItem: StatusItemController!
    @ObservationIgnored private(set) var window: MainWindowController!
    private(set) var shortcutError: String?
    private(set) var openAtLogin = SMAppService.mainApp.status == .enabled
    var recordingShortcut = false
    var commandWindowVisible: Bool { commandWindows.isVisible }
    @ObservationIgnored private var keyboardMonitor: Any?

    init(model: AppModel) {
        self.model = model
        panel = PanelController(model: model)
        panel.shell = self
        window = MainWindowController(model: model)
        window.shell = self
        commandWindows = CommandWindows(shell: self)
        globalHotKeys = [
            .palette: HotKey(identifier: 2) { [weak self] in self?.commandWindows.openPalette() },
            .capture: HotKey(identifier: 3) { [weak self] in self?.openCapture() },
        ]
        hotKey = HotKey { [weak self] in self?.panel.toggle() }
        miniTimer = FocusMiniTimer(model: model) { [weak self] in self?.showWindow(page: .today) }
        statusItem = StatusItemController(model: model, toggle: { [weak self] in self?.panel.toggle() },
                                          open: { [weak self] page in self?.panel.show(page: page) },
                                          openWindow: { [weak self] in self?.showWindow() },
                                          capture: { [weak self] in self?.openCapture() },
                                          palette: { [weak self] in self?.commandWindows.openPalette() },
                                          pin: { [weak self] in self?.panel.togglePin() })
    }

    func start() {
        applyShortcut()
        applyGlobalCommands()
        panel.applyPreferences()
        applyDockPreference()
        observeNativeDisplay()
        keyboardMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .rightMouseDown]) { [weak self] event in
            guard let self, !self.recordingShortcut else { return event }
            if event.type == .rightMouseDown {
                TaskSelectionRegion.contextualSelection(event, model: self.model)
                return event
            }
            if self.commandWindows.handle(event) { return nil }
            if event.keyCode == UInt16(kVK_Escape), let window = event.window,
               window.sheetParent == nil, window.attachedSheet == nil,
               !(window.firstResponder is NSText), !self.model.selectedTaskIDs.isEmpty {
                self.model.clearTaskSelection()
                return nil
            }
            guard let command = Shortcut(event: event) else { return event }
            guard let action = ShortcutAction.allCases.first(where: { self.model.prefs.binding(for: $0) == command }) else { return event }
            return self.runShortcut(action, in: event.window) ? nil : event
        }
    }

    private func observeNativeDisplay() {
        withObservationTracking {
            statusItem.refresh()
            miniTimer.refresh()
        } onChange: { [weak self] in
            Task { @MainActor in self?.observeNativeDisplay() }
        }
    }

    func menuBarPreview(_ mode: MenuBarMode) -> String { statusItem.displayText(mode: mode) }

    // MARK: Shortcut

    func applyShortcut() {
        guard !Config.isDevelopment, model.prefs.shortcutEnabled else {
            hotKey.unregister()
            shortcutError = nil
            return
        }
        shortcutError = hotKey.register(model.prefs.shortcut)?.message
        if ProcessInfo.processInfo.environment["MINK_LAUNCH_METRICS"] == "1" {
            FileHandle.standardError.write(Data("[shortcut] \(model.prefs.shortcut.display): \(shortcutError ?? "registered")\n".utf8))
        }
    }

    func setShortcutEnabled(_ on: Bool) {
        model.prefs.shortcutEnabled = on
        applyShortcut()
    }

    func setLocalShortcut(_ shortcut: Shortcut, action: ShortcutAction) -> String? {
        if let conflict = shortcutConflict(shortcut, except: action) { return conflict }
        model.prefs.customShortcuts[action.rawValue] = shortcut
        model.prefs.disabledShortcuts.remove(action.rawValue)
        if action == .newTask { model.prefs.addTaskShortcut = true }
        window.refreshMenu()
        return nil
    }

    func restoreLocalShortcut(_ action: ShortcutAction) -> String? {
        if let conflict = shortcutConflict(action.defaultShortcut, except: action) { return conflict }
        model.prefs.customShortcuts.removeValue(forKey: action.rawValue)
        model.prefs.disabledShortcuts.remove(action.rawValue)
        if action == .newTask { model.prefs.addTaskShortcut = true }
        window.refreshMenu()
        return nil
    }

    func clearLocalShortcut(_ action: ShortcutAction) {
        model.prefs.disabledShortcuts.insert(action.rawValue)
        window.refreshMenu()
    }

    func restoreAllShortcuts() {
        let custom = model.prefs.customShortcuts
        let disabled = model.prefs.disabledShortcuts
        model.prefs.customShortcuts = [:]
        model.prefs.disabledShortcuts = []
        resetShortcut()
        guard shortcutError == nil else {
            model.prefs.customShortcuts = custom
            model.prefs.disabledShortcuts = disabled
            return
        }
        model.prefs.addTaskShortcut = true
        model.prefs.globalShortcuts = [:]
        model.prefs.disabledGlobalShortcuts = []
        applyGlobalCommands()
        window.refreshMenu()
    }

    private func shortcutConflict(_ shortcut: Shortcut, except action: ShortcutAction?) -> String? {
        if shortcut.isReserved && shortcut != action?.defaultShortcut { return "This combination is reserved by macOS or MINK's standard menus." }
        if let command = GlobalCommand.allCases.first(where: { model.prefs.binding(for: $0) == shortcut }) {
            return "Already assigned to " + command.title + "."
        }
        if action != nil && shortcut == model.prefs.shortcut { return "Already assigned to the global panel shortcut." }
        if let other = ShortcutAction.allCases.first(where: { $0 != action && model.prefs.binding(for: $0) == shortcut }) {
            return "Already assigned to " + other.title + "."
        }
        return nil
    }

    @discardableResult
    func runShortcut(_ action: ShortcutAction, in source: NSWindow?) -> Bool {
        guard let source, source.sheetParent == nil, source.attachedSheet == nil else { return false }
        if action == .commandPalette {
            commandWindows.openPalette()
            return true
        }
        let inPanel = source is MinkPanel
        let target: ComposerRequest.Target = inPanel ? .panel : .window
        let page = inPanel ? model.page : window.state.page
        func select(_ destination: Page) {
            if inPanel { model.page = destination } else { window.state.page = destination }
        }
        if let page = action.page, model.visiblePages.contains(page) {
            select(page)
            return true
        }
        if let category = action.category {
            model.settingsCategory = category
            model.settingsAnchor = nil
            model.settingsCategoryOpen = true
            select(.settings)
            return true
        }
        switch action {
        case .undo, .redo:
            if let editor = source.firstResponder as? NSTextView {
                let native = editor.undoManager
                if action == .undo { native?.undo() } else { native?.redo() }
            } else if action == .undo, model.canUndo {
                model.undoLastChange()
            } else if action == .redo, model.canRedo {
                model.redoLastChange()
            } else { return false }
        case .selectTasks:
            guard !(source.firstResponder is NSText) else { return false }
            return model.selectAllInActiveTaskScope()
        case .newTask where model.settings.sections.showsTasks:
            if model.prefs.contextualComposer { model.composeNew(target, page: page) }
            else { openCapture(target: target) }
        case .quickAdd where model.settings.sections.showsTasks:
            if page == .today && inPanel { model.focusQuickAdd += 1 }
            else { model.composeNew(target, page: page) }
        case .newHabit where model.settings.sections.showsHabits:
            select(.habits)
            model.newHabitTarget = target
        case .focusStart where model.focus.canStart: model.startFocus()
        case .focusPause where model.focus.active != nil:
            if model.focus.isRunning { model.focus.pause() } else { model.focus.resume() }
        case .focusHistory:
            select(.today)
            model.focusHistoryTarget = target
        case .panelPin: panel.togglePin()
        case .panelMode:
            if !panel.isShown { panel.show() }
            model.togglePanelMode()
        case .calendarToday where page == .tasks && model.calendarVisible(in: target):
            model.calendarDay = model.today
        case .syncNow: model.syncNow()
        default: return false
        }
        return true
    }

    /// Tries a new combination; keeps the previous one if it can't be registered.
    func setShortcut(_ s: Shortcut) {
        guard !Config.isDevelopment else { return }
        if let conflict = shortcutConflict(s, except: nil) { shortcutError = conflict; return }
        let previous = model.prefs.shortcut
        if let error = hotKey.register(s) {
            shortcutError = error.message
            _ = hotKey.register(previous)
            return
        }
        model.prefs.shortcut = s
        model.prefs.shortcutEnabled = true
        shortcutError = nil
    }

    func resetShortcut() { setShortcut(.defaultToggle) }

    /// While recording, the global shortcut is released so pressing it can be captured.
    func beginRecording() {
        recordingShortcut = true
        hotKey.unregister()
        globalHotKeys.values.forEach { $0.unregister() }
    }
    func endRecording() {
        recordingShortcut = false
        applyShortcut()
        applyGlobalCommands()
    }

    private func applyGlobalCommands() {
        for command in GlobalCommand.allCases {
            guard let hotKey = globalHotKeys[command] else { continue }
            if let binding = model.prefs.binding(for: command) {
                globalShortcutErrors[command] = hotKey.register(binding)?.message
            } else {
                hotKey.unregister()
                globalShortcutErrors[command] = nil
            }
        }
    }

    func setGlobalCommand(_ command: GlobalCommand, shortcut: Shortcut) -> String? {
        if shortcut.isReserved { return "This shortcut is reserved by macOS or MINK." }
        if shortcut == model.prefs.shortcut { return "Already assigned to the global panel shortcut." }
        if let other = GlobalCommand.allCases.first(where: { $0 != command && model.prefs.binding(for: $0) == shortcut }) {
            return "Already assigned to " + other.title + "."
        }
        if let local = ShortcutAction.allCases.first(where: { model.prefs.binding(for: $0) == shortcut }) {
            return "Already assigned to " + local.title + "."
        }
        guard let hotKey = globalHotKeys[command] else { return "Global shortcuts are unavailable." }
        let previous = model.prefs.binding(for: command)
        if let error = hotKey.register(shortcut) {
            if let previous { _ = hotKey.register(previous) }
            return error.message
        }
        model.prefs.globalShortcuts[command.rawValue] = shortcut
        model.prefs.disabledGlobalShortcuts.remove(command.rawValue)
        globalShortcutErrors[command] = nil
        return nil
    }

    func clearGlobalCommand(_ command: GlobalCommand) {
        model.prefs.disabledGlobalShortcuts.insert(command.rawValue)
        globalHotKeys[command]?.unregister()
        globalShortcutErrors[command] = nil
    }

    func openCapture(target: ComposerRequest.Target? = nil) {
        guard model.settings.sections.showsTasks, model.searchHasCurrentAccountData else { NSSound.beep(); return }
        guard let target, (target == .panel && panel.isShown) || (target == .window && window.isVisible) else {
            commandWindows.openCapture(date: nil, listID: model.defaultTaskListID)
            return
        }
        let page = target == .panel ? model.page : window.state.page
        let context = model.taskCreationContext(target, page: page)
        commandWindows.openCapture(date: context.date, listID: context.listID)
    }

    func navigateFromPalette(to page: Page, target: ComposerRequest.Target) {
        if target == .panel { panel.show(page: page) }
        else { showWindow(page: page) }
    }

    func openCalendar(target: ComposerRequest.Target, mode: WindowCalendarPage.CalMode? = nil, date: String? = nil) {
        guard model.settings.sections.showsTasks else { return }
        if let mode { model.prefs.d.set(mode.rawValue, forKey: "calendarMode") }
        if let date { model.calendarDay = date }
        navigateFromPalette(to: .tasks, target: target)
        if target == .panel { model.setPanelMode(.expanded, for: .tasks) }
        else { setCalendarVisible(true, target: .window) }
    }

    func openHabitFromPalette(_ id: String, target: ComposerRequest.Target, duplicate: Bool = false) {
        navigateFromPalette(to: .habits, target: target)
        model.habitDetailRequest = .init(id: id, target: target, duplicate: duplicate)
    }

    func applyDockPreference() {
        NSApp.setActivationPolicy(window.isVisible || model.prefs.keepDockIcon ? .regular : .accessory)
    }

    // MARK: Menu bar, appearance, login

    func setMenuBar(_ on: Bool) {
        model.prefs.showInMenuBar = on
        statusItem.setVisible(on)
    }

    func setAppearance(_ a: Appearance) {
        model.prefs.appearance = a
        panel.applyAppearance()
        window.applyAppearance()
    }

    /// The full application window (same data and state as the panel).
    func showWindow(page: Page? = nil) {
        if panel.isShown && !model.prefs.panelOptions.pinned { panel.hide() }
        window.show(page: page)
    }

    func setCalendarVisible(_ visible: Bool, target: ComposerRequest.Target) {
        guard target == .window else { return }
        model.prefs.calendarVisible = visible && window.fitCalendar()
    }

    func setOpenAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSSound.beep()
        }
        openAtLogin = SMAppService.mainApp.status == .enabled
    }

    func handleReminderResponse(_ response: ReminderResponse) async {
        for _ in 0..<60 where !model.loaded {
            try? await Task.sleep(for: .milliseconds(50))
        }
        guard model.reminderOwner == response.owner else { return }
        if response.action == NotificationScheduler.openAction || response.action == UNNotificationDefaultActionIdentifier {
            switch response.target.kind {
            case .task:
                guard let task = model.tasks.first(where: { $0.id == response.target.id }) else { return }
                showWindow(page: .tasks)
                model.compose(.window, task: task)
            case .habit:
                guard model.habits.contains(where: { $0.id == response.target.id }) else { return }
                openHabitFromPalette(response.target.id, target: .window)
            }
        } else {
            model.respondToReminder(response)
        }
    }

    // MARK: URLs (mink://toggle, mink://open/<page>)

    func handle(_ url: URL) {
        guard url.scheme?.lowercased() == Config.urlScheme else { return }
        switch url.host?.lowercased() {
        case "toggle": panel.toggle()
        case "palette": commandWindows.openPalette()
        case "capture": openCapture()
        case "new-task":
            // Same popup as ⌘T: over the window when it's open, else over the panel.
            if window.isVisible { model.composeNew(.window, page: window.state.page) } else { panel.show(); model.composeNew(.panel, page: model.page) }
        case "window", "app":
            let name = url.pathComponents.dropFirst().first ?? ""
            showWindow(page: Page.destination(name))
            if name.lowercased() == "calendar" { setCalendarVisible(true, target: .window) }
        case "show": panel.show()
        case "hide": panel.hide()
        case "open":
            let name = url.pathComponents.dropFirst().first ?? ""
            panel.show(page: Page.destination(name))
            if name.lowercased() == "calendar", model.page == .tasks { model.setPanelMode(.expanded, for: .tasks) }
        default: break
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    private var shell: Shell!
    private var model: AppModel!
    private let launchStart = ProcessInfo.processInfo.systemUptime

    func applicationDidFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = self
        let prefs = Preferences()
        model = AppModel(prefs: prefs)
        shell = Shell(model: model)
        model.start()
        if !Config.isPreview { shell.start() }
        if !Config.isPreview {
            let launched = prefs.d.bool(forKey: "launchedBefore")
            prefs.d.set(true, forKey: "launchedBefore")
            switch prefs.startupPresentation {
            case .standard: if !launched { shell.panel.show(page: .today) }
            case .background: break
            case .panel: shell.panel.show()
            case .window: shell.showWindow()
            }
        }
        if ProcessInfo.processInfo.environment["MINK_LAUNCH_METRICS"] == "1" {
            let ms = (ProcessInfo.processInfo.systemUptime - launchStart) * 1000
            // From the kernel's process start time: includes dyld, runtime and AppKit setup.
            var info = kinfo_proc()
            var size = MemoryLayout<kinfo_proc>.stride
            var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
            sysctl(&mib, 4, &info, &size, nil, 0)
            let start = info.kp_proc.p_starttime
            let exec = Date().timeIntervalSince1970 - (Double(start.tv_sec) + Double(start.tv_usec) / 1e6)
            FileHandle.standardError.write(Data(String(format: "[launch] exec → ready %.0f ms (delegate work %.1f ms)\n", exec * 1000, ms).utf8))
        }
        if ProcessInfo.processInfo.environment["MINK_SHOW_ON_LAUNCH"] == "1" { shell.panel.show() }
        if let specs = ProcessInfo.processInfo.environment["MINK_SNAPSHOT"] {
            shell.window.runSnapshots(specs.split(separator: ",").map(String.init),
                                      to: ProcessInfo.processInfo.environment["MINK_SNAPSHOT_DIR"] ?? NSTemporaryDirectory())
            return
        }
        // Prepare the panel once the launch has settled (not part of launch time).
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.shell.panel.prewarm() }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        urls.forEach { shell?.handle($0) }
    }

    /// Opening MINK again (Finder, Spotlight, Launchpad, the Dock) opens the full window;
    /// the panel stays on ⌥Space.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        shell.showWindow()
        return false
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
        willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse) async {
        if let payload = ReminderResponse(response) { await handle(payload) }
    }

    private func handle(_ response: ReminderResponse) async {
        await shell?.handleReminderResponse(response)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
