import AppKit
import MINKCore
import Observation
import Security

enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    var nsAppearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

enum PanelMode: String {
    case compact, expanded

    static let compactWidth: CGFloat = 492
    static let expandedWidth: CGFloat = 1040
    @MainActor static let minimumExpandedWidth: CGFloat = WindowCalendarPage.minimumWidth + 55
}

enum Page: String, CaseIterable, Identifiable {
    case today, tasks, habits, settings, account
    var id: String { rawValue }

    var title: String {
        switch self {
        case .today: "Today"
        case .tasks: "Tasks & Calendar"
        case .habits: "Habits"
        case .settings: "Settings"
        case .account: "Account"
        }
    }

    var symbol: String {
        switch self {
        case .today: "sun.max"
        case .tasks: "checklist"
        case .habits: "leaf"
        case .settings: "gearshape"
        case .account: "person.crop.circle"
        }
    }

    var selectedSymbol: String {
        switch self {
        case .today: "sun.max.fill"
        case .tasks: "checklist"
        case .habits: "leaf.fill"
        case .settings: "gearshape.fill"
        case .account: "person.crop.circle.fill"
        }
    }

    /// The pages on the rail, in swipe order.
    static let main: [Page] = [.today, .tasks, .habits, .settings, .account]

    static func destination(_ name: String) -> Page? {
        switch name.lowercased() {
        case "calendar", "tasks-calendar": .tasks
        case "insights": .habits
        default: Page(rawValue: name.lowercased())
        }
    }
}

/// This Mac's own preferences (UserDefaults). They are device settings, so they are never
/// synced: in particular the appearance is per device and defaults to System, while
/// phone and web keep their own synced `theme`.
@MainActor @Observable
final class Preferences {
    let d = Config.isPreview ? UserDefaults(suiteName: Config.isDevelopment ? "com.ayush8311.mink.dev.preview" : "com.ayush8311.mink.preview")! : .standard

    var appearance: Appearance { didSet { d.set(appearance.rawValue, forKey: "appearance") } }
    var shortcutEnabled: Bool { didSet { d.set(shortcutEnabled, forKey: "shortcutEnabled") } }
    var shortcut: Shortcut { didSet { d.set(try? JSONEncoder().encode(shortcut), forKey: "shortcut") } }
    var menuBarMode: MenuBarMode { didSet { d.set(menuBarMode.rawValue, forKey: "menuBarMode") } }
    var menuBarTimerTakeover: Bool { didSet { d.set(menuBarTimerTakeover, forKey: "menuBarTimerTakeover") } }
    var menuBarMaxCharacters: Int { didSet { d.set(menuBarMaxCharacters, forKey: "menuBarMaxCharacters") } }
    var showInMenuBar: Bool { didSet { d.set(showInMenuBar, forKey: "showInMenuBar") } }
    var swipeNavigation: Bool { didSet { d.set(swipeNavigation, forKey: "swipeNavigation") } }
    var edgeGesture: Bool { didSet { d.set(edgeGesture, forKey: "edgeGesture") } }
    /// ⌘T opens the Add Task popup (inside MINK only).
    var parseTaskInput: Bool { didSet { d.set(parseTaskInput, forKey: "parseTaskInput") } }
    var addTaskShortcut: Bool { didSet { d.set(addTaskShortcut, forKey: "addTaskShortcut") } }
    var startupPresentation: StartupPresentation { didSet { d.set(startupPresentation.rawValue, forKey: "startupPresentation") } }
    var keepDockIcon: Bool { didSet { d.set(keepDockIcon, forKey: "keepDockIcon") } }
    var contextualComposer: Bool { didSet { d.set(contextualComposer, forKey: "contextualComposer") } }
    var compactHabitPeriod: HabitPanelPeriod { didSet { d.set(compactHabitPeriod.rawValue, forKey: "compactHabitPeriod") } }
    var expandedHabitPeriod: HabitPanelPeriod { didSet { d.set(expandedHabitPeriod.rawValue, forKey: "expandedHabitPeriod") } }

    var lastPage: Page { didSet { d.set(lastPage.rawValue, forKey: "lastPage") } }

    var globalShortcuts: [String: Shortcut] { didSet { d.set(try? JSONEncoder().encode(globalShortcuts), forKey: "globalCommands") } }
    var disabledGlobalShortcuts: Set<String> { didSet { d.set(Array(disabledGlobalShortcuts), forKey: "disabledGlobalCommands") } }

    func binding(for command: GlobalCommand) -> Shortcut? {
        if disabledGlobalShortcuts.contains(command.rawValue) { return nil }
        return globalShortcuts[command.rawValue] ?? command.defaultShortcut
    }

    var customShortcuts: [String: Shortcut] { didSet { d.set(try? JSONEncoder().encode(customShortcuts), forKey: "localShortcuts") } }
    var disabledShortcuts: Set<String> { didSet { d.set(Array(disabledShortcuts), forKey: "disabledLocalShortcuts") } }

    func binding(for action: ShortcutAction) -> Shortcut? {
        if disabledShortcuts.contains(action.rawValue) || (action == .newTask && !addTaskShortcut) { return nil }
        if let custom = customShortcuts[action.rawValue] { return custom }
        if action == .panelMode {
            let proposed = action.defaultShortcut
            // Existing installations may already have assigned the new default.
            if shortcut == proposed || ShortcutAction.allCases.contains(where: { $0 != action && binding(for: $0) == proposed }) {
                return nil
            }
        }
        return action.defaultShortcut
    }

    var featureGuidesEnabled: Bool { didSet { d.set(featureGuidesEnabled, forKey: "featureGuidesEnabled") } }
    var seenFeatureGuides: Set<String> { didSet { d.set(Array(seenFeatureGuides), forKey: "seenFeatureGuides") } }

    var contentDensity: ContentDensity { didSet { d.set(contentDensity.rawValue, forKey: "contentDensity") } }
    var interfaceTextSize: InterfaceTextSize { didSet { d.set(interfaceTextSize.rawValue, forKey: "interfaceTextSize") } }
    var hoverEffects: Bool { didSet { d.set(hoverEffects, forKey: "hoverEffects") } }
    var defaultTaskLists: [String: String] { didSet { d.set(defaultTaskLists, forKey: "defaultTaskLists") } }
    var defaultTaskPriority: Priority? { didSet { d.set(defaultTaskPriority?.rawValue, forKey: "defaultTaskPriority") } }
    var defaultTaskEffort: Int { didSet { d.set(defaultTaskEffort, forKey: "defaultTaskEffort") } }
    var showTaskNotesBadge: Bool { didSet { d.set(showTaskNotesBadge, forKey: "showTaskNotesBadge") } }
    var expandNewLists: Bool { didSet { d.set(expandNewLists, forKey: "expandNewLists") } }
    var highlightHabitToday: Bool { didSet { d.set(highlightHabitToday, forKey: "highlightHabitToday") } }
    var showHabitDailyProgress: Bool { didSet { d.set(showHabitDailyProgress, forKey: "showHabitDailyProgress") } }
    var showHabitInsights: Bool { didSet { d.set(showHabitInsights, forKey: "showHabitInsights") } }

    var glassIntensity: Double { didSet { d.set(glassIntensity, forKey: "glassIntensity") } }
    var followsSystemAccent: Bool { didSet { d.set(followsSystemAccent, forKey: "systemAccent") } }
    var accentHex: String { didSet { d.set(accentHex, forKey: "accentHex") } }

    var appleCalendarEnabled: Bool { didSet { d.set(appleCalendarEnabled, forKey: "appleCalendarEnabled") } }
    var hiddenCalendarIDs: Set<String> { didSet { d.set(Array(hiddenCalendarIDs), forKey: "hiddenCalendarIDs") } }
    var defaultExportCalendarID: String { didSet { d.set(defaultExportCalendarID, forKey: "defaultExportCalendarID") } }
    var linkExportsByDefault: Bool { didSet { d.set(linkExportsByDefault, forKey: "linkExportsByDefault") } }
    var calendarStartsSunday: Bool { didSet { d.set(calendarStartsSunday, forKey: "calendarStartsSunday") } }
    var calendarClock: CalendarClock { didSet { d.set(calendarClock.rawValue, forKey: "calendarClock") } }
    var calendarSnapMinutes: Int { didSet { d.set(calendarSnapMinutes, forKey: "calendarSnapMinutes") } }

    func formatCalendarTime(_ time: String) -> String {
        switch calendarClock {
        case .system: return TaskRules.formatTime(time)
        case .twentyFour: return time
        case .twelve:
            let minutes = TaskCalendar.minutes(time)
            let hour = (minutes / 60 + 11) % 12 + 1
            return String(format: "%d:%02d %@", hour, minutes % 60, minutes < 720 ? "AM" : "PM")
        }
    }

    var showCurrentTime: Bool { didSet { d.set(showCurrentTime, forKey: "showCalendarCurrentTime") } }

    var notificationQuickActions: Bool { didSet { d.set(notificationQuickActions, forKey: "notificationQuickActions") } }
    var snoozeMinutes: Int { didSet { d.set(snoozeMinutes, forKey: "snoozeMinutes") } }

    var panelOptions: PanelPreferences { didSet { d.set(try? JSONEncoder().encode(panelOptions.normalized()), forKey: "panelOptions") } }

    var focusOptions: FocusOptions { didSet { d.set(try? JSONEncoder().encode(focusOptions.normalized()), forKey: "focusOptions") } }
    var showFocusMiniTimer: Bool { didSet { d.set(showFocusMiniTimer, forKey: "showFocusMiniTimer") } }
    var focusMiniTimerOnTop: Bool { didSet { d.set(focusMiniTimerOnTop, forKey: "focusMiniTimerOnTop") } }
    var focusMiniTimerPosition: MiniTimerPosition { didSet { d.set(focusMiniTimerPosition.rawValue, forKey: "focusMiniTimerPosition") } }

    var calendarVisible: Bool { didSet { d.set(calendarVisible, forKey: "calendarVisible") } }
    var dashboardLayouts: [String: DashboardLayout] {
        didSet { d.set(try? JSONEncoder().encode(dashboardLayouts), forKey: "dashboardLayouts") }
    }

    func dashboardLayout(_ mode: DashboardMode) -> DashboardLayout {
        if let saved = dashboardLayouts[mode.rawValue] { return saved.normalized() }
        return DashboardLayout(hidden: todaySummary ? [.timeline] : [.timeline, .progress])
    }

    var todaySummary: Bool { didSet { d.set(todaySummary, forKey: "todaySummary") } }
    var showHabitHeatmap: Bool { didSet { d.set(showHabitHeatmap, forKey: "showHabitHeatmap") } }
    var habitHeatmapPeriod: HabitHeatmap.Period { didSet { d.set(habitHeatmapPeriod.rawValue, forKey: "habitHeatmapPeriod") } }
    var habitSummary: Bool { didSet { d.set(habitSummary, forKey: "habitSummary") } }
    var taskSummary: Bool { didSet { d.set(taskSummary, forKey: "taskSummary") } }

    init() {
        globalShortcuts = d.data(forKey: "globalCommands").flatMap { try? JSONDecoder().decode([String: Shortcut].self, from: $0) } ?? [:]
        disabledGlobalShortcuts = Set(d.stringArray(forKey: "disabledGlobalCommands") ?? [])
        customShortcuts = d.data(forKey: "localShortcuts").flatMap { try? JSONDecoder().decode([String: Shortcut].self, from: $0) } ?? [:]
        disabledShortcuts = Set(d.stringArray(forKey: "disabledLocalShortcuts") ?? [])
        featureGuidesEnabled = d.object(forKey: "featureGuidesEnabled") as? Bool ?? true
        seenFeatureGuides = Set(d.stringArray(forKey: "seenFeatureGuides") ?? [])
        contentDensity = ContentDensity(rawValue: d.string(forKey: "contentDensity") ?? "") ?? .comfortable
        interfaceTextSize = InterfaceTextSize(rawValue: d.string(forKey: "interfaceTextSize") ?? "") ?? .standard
        hoverEffects = d.object(forKey: "hoverEffects") as? Bool ?? true
        defaultTaskLists = d.dictionary(forKey: "defaultTaskLists") as? [String: String] ?? [:]
        defaultTaskPriority = Priority(rawValue: d.string(forKey: "defaultTaskPriority") ?? "")
        defaultTaskEffort = min(1440, max(0, d.integer(forKey: "defaultTaskEffort")))
        showTaskNotesBadge = d.object(forKey: "showTaskNotesBadge") as? Bool ?? true
        expandNewLists = d.object(forKey: "expandNewLists") as? Bool ?? true
        highlightHabitToday = d.object(forKey: "highlightHabitToday") as? Bool ?? true
        showHabitDailyProgress = d.object(forKey: "showHabitDailyProgress") as? Bool ?? true
        showHabitInsights = d.object(forKey: "showHabitInsights") as? Bool ?? true
        glassIntensity = min(1, max(0, d.object(forKey: "glassIntensity") as? Double ?? 0.4))
        followsSystemAccent = d.object(forKey: "systemAccent") as? Bool ?? true
        accentHex = d.string(forKey: "accentHex") ?? "#4a9466"
        appleCalendarEnabled = d.bool(forKey: "appleCalendarEnabled")
        hiddenCalendarIDs = Set(d.stringArray(forKey: "hiddenCalendarIDs") ?? [])
        defaultExportCalendarID = d.string(forKey: "defaultExportCalendarID") ?? ""
        linkExportsByDefault = d.bool(forKey: "linkExportsByDefault")
        calendarStartsSunday = d.bool(forKey: "calendarStartsSunday")
        calendarClock = CalendarClock(rawValue: d.string(forKey: "calendarClock") ?? "") ?? .system
        let snap = d.integer(forKey: "calendarSnapMinutes")
        calendarSnapMinutes = [5, 10, 15, 30, 60].contains(snap) ? snap : 15
        showCurrentTime = d.object(forKey: "showCalendarCurrentTime") as? Bool ?? true
        notificationQuickActions = d.object(forKey: "notificationQuickActions") as? Bool ?? true
        let snooze = d.integer(forKey: "snoozeMinutes")
        snoozeMinutes = ReminderSnooze.choices.contains(snooze) ? snooze : 15
        panelOptions = (d.data(forKey: "panelOptions").flatMap { try? JSONDecoder().decode(PanelPreferences.self, from: $0) } ?? .init()).normalized()
        focusOptions = (d.data(forKey: "focusOptions").flatMap { try? JSONDecoder().decode(FocusOptions.self, from: $0) } ?? .init()).normalized()
        showFocusMiniTimer = d.bool(forKey: "showFocusMiniTimer")
        focusMiniTimerOnTop = d.object(forKey: "focusMiniTimerOnTop") as? Bool ?? true
        focusMiniTimerPosition = MiniTimerPosition(rawValue: d.string(forKey: "focusMiniTimerPosition") ?? "") ?? .topRight
        calendarVisible = d.object(forKey: "calendarVisible") as? Bool ?? false
        dashboardLayouts = d.data(forKey: "dashboardLayouts").flatMap { try? JSONDecoder().decode([String: DashboardLayout].self, from: $0) } ?? [:]
        todaySummary = d.object(forKey: "todaySummary") as? Bool ?? true
        showHabitHeatmap = d.object(forKey: "showHabitHeatmap") as? Bool ?? true
        habitHeatmapPeriod = HabitHeatmap.Period(rawValue: d.string(forKey: "habitHeatmapPeriod") ?? "") ?? .calendarYear
        habitSummary = d.object(forKey: "habitSummary") as? Bool ?? true
        taskSummary = d.object(forKey: "taskSummary") as? Bool ?? true
        appearance = Appearance(rawValue: d.string(forKey: "appearance") ?? "") ?? .system
        shortcutEnabled = !Config.isDevelopment && (d.object(forKey: "shortcutEnabled") as? Bool ?? true)
        shortcut = (d.data(forKey: "shortcut")).flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) } ?? .defaultToggle
        menuBarMode = MenuBarMode(rawValue: d.string(forKey: "menuBarMode") ?? "") ?? .icon
        menuBarTimerTakeover = d.object(forKey: "menuBarTimerTakeover") as? Bool ?? true
        menuBarMaxCharacters = min(32, max(8, d.object(forKey: "menuBarMaxCharacters") as? Int ?? 18))
        showInMenuBar = d.object(forKey: "showInMenuBar") as? Bool ?? false
        swipeNavigation = d.object(forKey: "swipeNavigation") as? Bool ?? true
        edgeGesture = d.object(forKey: "edgeGesture") as? Bool ?? false
        parseTaskInput = d.object(forKey: "parseTaskInput") as? Bool ?? true
        addTaskShortcut = d.object(forKey: "addTaskShortcut") as? Bool ?? true
        startupPresentation = StartupPresentation(rawValue: d.string(forKey: "startupPresentation") ?? "") ?? .standard
        keepDockIcon = d.bool(forKey: "keepDockIcon")
        contextualComposer = d.bool(forKey: "contextualComposer")
        compactHabitPeriod = HabitPanelPeriod(rawValue: d.string(forKey: "compactHabitPeriod") ?? "") ?? .week
        expandedHabitPeriod = HabitPanelPeriod(rawValue: d.string(forKey: "expandedHabitPeriod") ?? "") ?? .month
        lastPage = Page.destination(d.string(forKey: "lastPage") ?? "") ?? .today
        if !Config.isPreview, d.object(forKey: "panelMode.tasks") == nil, d.object(forKey: "calendarVisible") != nil {
            d.set((calendarVisible ? PanelMode.expanded : .compact).rawValue, forKey: "panelMode.tasks")
        }
    }
}

enum StartupPresentation: String, CaseIterable, Identifiable {
    case standard = "MINK Default", background = "Run in Background", panel = "Open Panel", window = "Open Full Window"
    var id: Self { self }
}

enum HabitPanelPeriod: String, CaseIterable, Identifiable {
    case week = "Week", month = "Month"
    var id: Self { self }
}

enum ContentDensity: String, CaseIterable, Identifiable {
    case comfortable = "Comfortable", compact = "Compact"
    var id: Self { self }
    var taskPadding: CGFloat { self == .compact ? 5 : 8 }
}

enum InterfaceTextSize: String, CaseIterable, Identifiable {
    case standard = "Standard", larger = "Larger"
    var id: Self { self }
    var points: CGFloat { self == .standard ? 13 : 15 }
}

enum MiniTimerPosition: String, CaseIterable, Identifiable {
    case topRight = "Top Right", topLeft = "Top Left", bottomRight = "Bottom Right", bottomLeft = "Bottom Left"
    var id: Self { self }
    var isRight: Bool { self == .topRight || self == .bottomRight }
    var isTop: Bool { self == .topRight || self == .topLeft }
}

enum CalendarClock: String, CaseIterable, Identifiable {
    case system = "System", twelve = "12-hour", twentyFour = "24-hour"
    var id: Self { self }
}

/// The Supabase session in the login Keychain (never in UserDefaults or logs).
final class KeychainSessionStore: SessionStore, @unchecked Sendable {
    private let service = "com.ayush8311.mink.session"
    private let account = "supabase"

    private struct Stored: Codable { var session: Session; var expired: Bool }

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }

    func load() -> (session: Session, expired: Bool)? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data,
              let s = try? JSONDecoder().decode(Stored.self, from: data) else { return nil }
        return (s.session, s.expired)
    }

    func save(_ session: Session, expired: Bool) {
        guard let data = try? JSONEncoder().encode(Stored(session: session, expired: expired)) else { return }
        let update: [String: Any] = [kSecValueData as String: data]
        if SecItemUpdate(query as CFDictionary, update as CFDictionary) == errSecItemNotFound {
            var add = query
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(add as CFDictionary, nil)
        }
    }

    func clear() { SecItemDelete(query as CFDictionary) }
}

struct PreviewSessionStore: SessionStore {
    func load() -> (session: Session, expired: Bool)? { nil }
    func save(_ session: Session, expired: Bool) {}
    func clear() {}
}

/// Supabase project values baked into Info.plist by scripts/build-app.sh from the
/// repository's `.env` (public by design: URL and publishable key only).
enum Config {
    static var isDevelopment: Bool { Bundle.main.object(forInfoDictionaryKey: "MINKDevelopment") as? Bool == true }
    static var urlScheme: String { isDevelopment ? "mink-dev" : "mink" }
    static var isPreview: Bool { ProcessInfo.processInfo.environment["MINK_SNAPSHOT"] != nil }
    static var supabaseURL: String { Bundle.main.object(forInfoDictionaryKey: "MINKSupabaseURL") as? String ?? "" }
    static var supabaseKey: String { Bundle.main.object(forInfoDictionaryKey: "MINKSupabaseKey") as? String ?? "" }
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev" }
}
