import MINKCore
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var prefs
    @Environment(Shell.self) private var shell
    var panel = false
    private var category: SettingsCategory { model.settingsCategory }

    @State private var query = ""
    @State private var shortcutQuery = ""
    @State private var bttInstalled = BetterTouchTool.isInstalled

    var body: some View {
        GeometryReader { geometry in
            let split = geometry.size.width >= 600 && (!panel || model.panelMode(for: .settings) == .expanded)
            if split {
                HStack(spacing: 0) {
                    navigation(compact: false).frame(width: 185)
                    Divider()
                    detail(width: max(0, geometry.size.width - 186))
                }
            } else if model.settingsCategoryOpen {
                VStack(spacing: 0) {
                    HStack {
                        Button {
                            model.settingsCategoryOpen = false
                            query = ""
                        } label: { Label("All Settings", systemImage: "chevron.left") }
                        Spacer()
                    }
                    .padding(12)
                    detail(width: geometry.size.width)
                }
            } else {
                navigation(compact: true)
            }
        }
    }

    private func navigation(compact: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField("Search settings", text: $query)
                    .textFieldStyle(.plain).accessibilityLabel("Search settings")
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).accessibilityLabel("Clear search")
                }
            }
            .padding(8)
            .background(W.surfaceMuted, in: RoundedRectangle(cornerRadius: 6))
            .padding(8)
            if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                List {
                    ForEach(SettingsSearchEntry.groups.indices, id: \.self) { index in
                        Section {
                            ForEach(SettingsSearchEntry.groups[index]) { item in
                                if let entry = SettingsSearchEntry.category(item) {
                                    navigationItem(entry, compact: compact)
                                }
                            }
                        }
                    }
                }
                .listStyle(.sidebar)
            } else {
                let entries = SettingsSearchEntry.matching(query)
                List {
                    if entries.isEmpty { Text("No matching settings").foregroundStyle(.secondary) }
                    ForEach(entries) { entry in navigationItem(entry, compact: compact) }
                }
                .listStyle(.sidebar)
            }
        }
    }

    private func navigationItem(_ entry: SettingsSearchEntry, compact: Bool) -> some View {
        Button { model.openSetting(entry) } label: {
            HStack(spacing: 6) {
                Image(systemName: entry.symbol).frame(width: 19)
                    .foregroundStyle(category == entry.category && !compact ? Color.accentColor : .secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.title).lineLimit(2)
                    if !query.isEmpty && entry.title != entry.category.rawValue {
                        Text(entry.category.rawValue).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                if compact { Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary) }
            }
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(category == entry.category && !compact ? .isSelected : [])
    }

    private func detail(width: CGFloat) -> some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                switch category {
                case .appearance:
                    group("Appearance") {
                        Picker("Appearance", selection: Binding(get: { prefs.appearance }, set: { shell.setAppearance($0) })) {
                            ForEach(Appearance.allCases) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.segmented).labelsHidden()
                        @Bindable var local = prefs
                        SettingToggle("Use system accent color", isOn: $local.followsSystemAccent)
                        if !prefs.followsSystemAccent { PalettePicker(selection: $local.accentHex) }
                        Slider(value: Binding(get: { prefs.glassIntensity }, set: {
                            prefs.glassIntensity = $0
                            shell.panel.refreshMaterial()
                        }), in: 0...1) {
                            Text("Panel glass")
                        }.settingsAnchor("glass")
                        Text(prefs.glassIntensity, format: .percent.precision(.fractionLength(0)))
                            .monospacedDigit().foregroundStyle(.secondary)
                    }

                    group("Presentation") {
                        @Bindable var local = prefs
                        Picker("Content density", selection: $local.contentDensity) {
                            ForEach(ContentDensity.allCases) { Text($0.rawValue).tag($0) }
                        }
                        Picker("Interface text size", selection: $local.interfaceTextSize) {
                            ForEach(InterfaceTextSize.allCases) { Text($0.rawValue).tag($0) }
                        }
                        SettingToggle("Highlight rows on hover", isOn: $local.hoverEffects)
                        Button("Reset Appearance") {
                            shell.setAppearance(.system)
                            prefs.followsSystemAccent = true
                            prefs.accentHex = "#4a9466"
                            prefs.glassIntensity = 0.4
                            prefs.contentDensity = .comfortable
                            prefs.interfaceTextSize = .standard
                            prefs.hoverEffects = true
                            shell.panel.refreshMaterial()
                        }
                    }.settingsAnchor("presentation")

                case .shortcuts:
                    group("Keyboard shortcut") {
                        SettingToggle("Open MINK from anywhere", isOn: Binding(get: { prefs.shortcutEnabled }, set: { shell.setShortcutEnabled($0) }))
                        if prefs.shortcutEnabled {
                            HStack {
                                ShortcutRecorder()
                                Spacer()
                                if prefs.shortcut != .defaultToggle {
                                    Button("Use ⌥Space") { shell.resetShortcut() }.buttonStyle(.borderless).controlSize(.small)
                                }
                            }
                        }
                        if let error = shell.shortcutError { Text(error).font(.caption).foregroundStyle(Mink.danger) }
                        note("The global shortcut works from other apps. Escape closes the panel.")
                        Button("Restore All Defaults") { shell.restoreAllShortcuts() }
                    }
                    group("Global Commands") {
                        ForEach(GlobalCommand.allCases) { command in
                            HStack {
                                Text(command.title)
                                Spacer()
                                ShortcutRecorder(global: command)
                            }
                            if let error = shell.globalShortcutErrors[command] {
                                Text(error).font(.caption).foregroundStyle(Mink.danger)
                            }
                        }
                        note("These bindings work while MINK is running, including when its windows are closed.")
                    }.settingsAnchor("global-commands")
                    TextField("Search application shortcuts", text: $shortcutQuery)
                        .textFieldStyle(.roundedBorder).accessibilityLabel("Search application shortcuts")
                    ForEach(["Application", "Navigation", "Tasks", "Calendar", "Habits", "Focus", "Panel", "Settings"], id: \.self) { title in
                        group(title) {
                            ForEach(ShortcutAction.allCases.filter { action in
                                action.group == title && (shortcutQuery.isEmpty ||
                                    CommandSearch(shortcutQuery).score(title: action.title, keywords: prefs.binding(for: action)?.display ?? "") != nil)
                            }) { action in
                                HStack {
                                    Text(action.title)
                                    Spacer()
                                    ShortcutRecorder(action: action)
                                }
                            }
                        }
                    }

                    group("Window and Panel") {
                        LabeledContent("Close window or panel", value: "⌘W")
                        LabeledContent("Dismiss panel", value: "Escape")
                        LabeledContent("Minimize window", value: "⌘M")
                        LabeledContent("Toggle full screen", value: "⌃⌘F")
                        LabeledContent("Toggle sidebar", value: "⌃⌘S")
                        LabeledContent("Hide MINK", value: "⌘H")
                        LabeledContent("Quit MINK", value: "⌘Q")
                    }
                    group("Editing") {
                        LabeledContent("Cut, copy, paste", value: "⌘X / ⌘C / ⌘V")
                        LabeledContent("Select all", value: "⌘A")
                        LabeledContent("Emoji & symbols", value: "⌃⌘Space")
                    }

                case .general:
                    group("Navigation") {
                        SettingToggle("Swipe up or down to change pages", isOn: Binding(get: { prefs.swipeNavigation }, set: { prefs.swipeNavigation = $0 }))
                        note("Two fingers on the trackpad. Lists scroll first; the page changes once you reach their end.")
                    }

                    group("Trackpad edge gesture") {
                        SettingToggle("Open with a swipe from the left edge", isOn: Binding(get: { prefs.edgeGesture }, set: { prefs.edgeGesture = $0; bttInstalled = BetterTouchTool.isInstalled }))
                        if prefs.edgeGesture { EdgeGestureSetup(installed: bttInstalled) }
                    }

                    group("Startup") {
                        @Bindable var local = prefs
                        Picker("When MINK starts", selection: $local.startupPresentation) {
                            ForEach(StartupPresentation.allCases) { Text($0.rawValue).tag($0) }
                        }
                        SettingToggle("Keep the Dock icon while MINK is running", isOn: $local.keepDockIcon)
                            .onChange(of: prefs.keepDockIcon) { shell.applyDockPreference() }
                        SettingToggle("Open MINK at login", isOn: Binding(get: { shell.openAtLogin }, set: { shell.setOpenAtLogin($0) }))
                        note("MINK follows Reduce Motion in System Settings → Accessibility → Display.")
                        Button("Quit MINK") { NSApp.terminate(nil) }.controlSize(.small)
                    }
                case .sync:
                    group("Tasks and habits") {
                        Picker("Delete completed tasks", selection: Binding(get: { model.settings.taskRetention }, set: { model.setRetention($0) })) {
                            ForEach(TaskRetention.allCases, id: \.self) { Text($0.label).tag($0) }
                        }
                        Picker("Show", selection: Binding(get: { model.settings.sections }, set: { model.setSections($0) })) {
                            ForEach(Sections.allCases, id: \.self) { Text($0.label).tag($0) }
                        }
                        note("These preferences sync with Android and web.")
                        Button("Account Settings") {
                            if shell.window.isVisible { shell.showWindow(page: .account) } else { model.page = .account }
                        }
                    }

                case .notifications:
                    group("Notifications") {
                        NotificationAuthorizationRow()
                        SettingToggle("Reminders for new tasks", isOn: Binding(
                            get: { model.settings.notifyNewTasks }, set: { model.setNotificationDefault($0, habit: false) }
                        ))
                        SettingToggle("Reminders for new habits", isOn: Binding(
                            get: { model.settings.notifyNewHabits }, set: { model.setNotificationDefault($0, habit: true) }
                        ))
                        note("New reminders use the scheduled time. Reminder preferences sync with your account. macOS notification permission applies to this Mac.")
                    }

                    group("Quick Actions") {
                        @Bindable var local = prefs
                        SettingToggle("Offer actions on task and habit reminders", isOn: $local.notificationQuickActions)
                        Picker("Snooze duration", selection: $local.snoozeMinutes) {
                            ForEach(ReminderSnooze.choices, id: \.self) { minutes in
                                Text("\(minutes) minutes").tag(minutes)
                            }
                        }
                        note("Snoozing changes this reminder’s delivery time. The task or habit schedule stays in place.")
                    }
                    .settingsAnchor("notification-actions")
                    .onChange(of: prefs.notificationQuickActions) { model.notificationPreferencesChanged() }
                    .onChange(of: prefs.snoozeMinutes) { model.notificationPreferencesChanged() }
                    group("Focus Notifications") {
                        Toggle("Notify when focus or a break ends", isOn: Binding(
                            get: { prefs.focusOptions.notifyOnCompletion },
                            set: { prefs.focusOptions.notifyOnCompletion = $0; if $0 { model.requestNotificationPermission() } }
                        ))
                    }

                case .taskPreferences:
                    group("Task Creation and Presentation") { TaskPreferencesView() }
                case .todayDashboard:
                    group("Today Dashboard") { DashboardSettings() }
                case .habitPreferences:
                    group("Habit Tracking") {
                        @Bindable var local = prefs
                        Picker("Compact panel period", selection: $local.compactHabitPeriod) {
                            ForEach(HabitPanelPeriod.allCases) { Text($0.rawValue).tag($0) }
                        }
                        Picker("Expanded panel period", selection: $local.expandedHabitPeriod) {
                            ForEach(HabitPanelPeriod.allCases) { Text($0.rawValue).tag($0) }
                        }
                        SettingToggle("Habit summary", isOn: $local.habitSummary)
                        SettingToggle("Highlight today", isOn: $local.highlightHabitToday)
                        SettingToggle("Show daily progress row", isOn: $local.showHabitDailyProgress)
                        SettingToggle("Show inline insights", isOn: $local.showHabitInsights)
                        SettingToggle("Yearly heatmap", isOn: $local.showHabitHeatmap).settingsAnchor("heatmap")
                        Picker("Default heatmap period", selection: $local.habitHeatmapPeriod) {
                            ForEach(HabitHeatmap.Period.allCases) { Text($0.rawValue).tag($0) }
                        }
                    }
                case .panelWindow:
                    group("Panel & Window") { PanelSettingsView() }
                case .menuBar:
                    group("Menu Bar") { MenuBarSettingsView() }
                case .focus:
                    group("Focus") { FocusSettings() }
                case .calendar:
                    group("Calendar") { CalendarSettings(panel: panel) }
                case .layout:
                    group("Layout") {
                        @Bindable var local = prefs
                        SettingToggle("Tasks & Calendar summary", isOn: $local.taskSummary)
                    }

                case .advanced:
                    group("Device Diagnostics") {
                        LabeledContent("Profile", value: Config.isDevelopment ? "MINK Dev" : "MINK")
                        LabeledContent("Local database", value: model.storeError == nil ? "Available" : "Unavailable")
                        LabeledContent("Pending sync changes", value: String(model.pending))
                        note("Window, appearance, shortcuts and the active timer are device preferences. Saved focus sessions and productivity data sync with your account.")
                    }
                    group("Feature Guides") {
                        FeatureGuideSettings()
                    }
                case .about:
                    group("MINK") {
                        Text("Version " + Config.version)
                        if let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String {
                            Text("Build " + build).foregroundStyle(.secondary)
                        }
                        if let url = URL(string: "https://github.com/Ayush8311/mink") { Link("Project Documentation", destination: url) }
                    }
                }
            }
            .padding(.top, 16).padding(.horizontal, 12).padding(.bottom, 24)
            .frame(width: width, alignment: .leading)
        }
        .task(id: model.settingsSearchRevision) {
            guard let target = model.settingsAnchor else { return }
            await Task.yield()
            guard !Task.isCancelled else { return }
            proxy.scrollTo(target, anchor: .top)
            model.settingsHighlight = target
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled, model.settingsHighlight == target { model.settingsHighlight = nil }
        }
        }
        .frame(width: width)
        .toggleStyle(.switch)
        .controlSize(.small)
    }

    private func group<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionHeader(title)
            Card { VStack(alignment: .leading, spacing: 8) { content() } }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

/// Click, then press the new combination. Esc cancels. Uses a local key monitor, so it
/// only sees keys typed into MINK (no permission needed).
struct ShortcutRecorder: View {
    @Environment(Preferences.self) private var prefs
    @Environment(Shell.self) private var shell
    var action: ShortcutAction? = nil
    var global: GlobalCommand? = nil
    @State private var monitor: Any?
    @State private var hint: String?
    @State private var conflict: String?

    private var current: Shortcut? {
        if let global { return prefs.binding(for: global) }
        if let action { return prefs.binding(for: action) }
        return prefs.shortcut
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Button {
                monitor != nil ? stop() : start()
            } label: {
                Text(monitor != nil ? "Type a shortcut…" : (current?.display ?? "Unassigned"))
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .frame(minWidth: 110)
                    .padding(.vertical, 3)
            }
            .buttonStyle(.bordered)
            .tint(monitor != nil ? .accentColor : nil)
            .accessibilityLabel(monitor != nil ? "Recording shortcut. Press the new keys, or Escape to cancel."
                                                        : "Shortcut \(current?.accessibleDescription ?? "unassigned"). Click to change.")
            if let global {
                Menu {
                    Button("Clear") { shell.clearGlobalCommand(global); conflict = nil }
                    Button("Restore Default") { conflict = shell.setGlobalCommand(global, shortcut: global.defaultShortcut) }
                } label: { Image(systemName: "ellipsis.circle") }
                .menuStyle(.borderlessButton).accessibilityLabel("Manage " + global.title + " shortcut")
            } else if let action {
                Menu {
                    Button("Clear") { shell.clearLocalShortcut(action); conflict = nil }
                    Button("Restore Default") { conflict = shell.restoreLocalShortcut(action) }
                } label: { Image(systemName: "ellipsis.circle") }
                .menuStyle(.borderlessButton).accessibilityLabel("Manage " + action.title + " shortcut")
            }
            if let conflict { Text(conflict).font(.caption).foregroundStyle(Mink.danger) }
            if let hint { Text(hint).font(.caption).foregroundStyle(.secondary) }
        }
        .onDisappear(perform: stop)
    }

    private func start() {
        guard !shell.recordingShortcut else { return }
        conflict = nil
        hint = "Use ⌘, ⌥ or ⌃ with a key. Esc cancels."
        shell.beginRecording()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { stop(); return nil } // Esc
            if let s = Shortcut(event: event) {
                stop()
                if let global { conflict = shell.setGlobalCommand(global, shortcut: s) }
                else if let action { conflict = shell.setLocalShortcut(s, action: action) }
                else { shell.setShortcut(s) }
            } else {
                NSSound.beep()
            }
            return nil
        }
    }

    private func stop() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        hint = nil
        if shell.recordingShortcut { shell.endRecording() }
    }
}

struct EdgeGestureSetup: View {
    let installed: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: installed ? "checkmark.circle.fill" : "exclamationmark.circle").foregroundStyle(installed ? .green : .orange)
                Text(installed ? "BetterTouchTool is installed." : "Needs BetterTouchTool (not installed).").font(.system(size: 12, weight: .medium))
            }
            Text("macOS doesn't let apps watch trackpad edge swipes, so this works through BetterTouchTool, a separate app that does. MINK never installs it or changes its settings.")
                .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if installed {
                ForEach(Array(BetterTouchTool.steps.enumerated()), id: \.offset) { i, step in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(i + 1).").font(.system(size: 11, weight: .semibold)).monospacedDigit()
                        Text(step).font(.system(size: 11)).fixedSize(horizontal: false, vertical: true)
                    }
                }
                HStack {
                    Button("Open BetterTouchTool") { BetterTouchTool.open() }
                    Button("Copy mink://toggle") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(BetterTouchTool.toggleURL, forType: .string)
                    }
                }
                .controlSize(.small)
                Text("BetterTouchTool asks for its own Accessibility permission. MINK needs none.")
                    .font(.system(size: 10)).foregroundStyle(.tertiary)
            } else {
                Button("Get BetterTouchTool…") { NSWorkspace.shared.open(BetterTouchTool.website) }.controlSize(.small)
            }
        }
    }
}

/// A settings row: label on the left, switch on the right (System Settings layout).
struct SettingToggle: View {
    let title: String
    let isOn: Binding<Bool>
    init(_ title: String, isOn: Binding<Bool>) { self.title = title; self.isOn = isOn }
    var body: some View {
        HStack {
            Text(title)
            Spacer(minLength: 8)
            Toggle(title, isOn: isOn).labelsHidden().toggleStyle(.switch).controlSize(.mini)
        }
    }
}
