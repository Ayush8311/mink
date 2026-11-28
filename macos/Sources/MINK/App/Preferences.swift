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
    var showInMenuBar: Bool { didSet { d.set(showInMenuBar, forKey: "showInMenuBar") } }
    var swipeNavigation: Bool { didSet { d.set(swipeNavigation, forKey: "swipeNavigation") } }
    var edgeGesture: Bool { didSet { d.set(edgeGesture, forKey: "edgeGesture") } }
    /// ⌘T opens the Add Task popup (inside MINK only).
    var parseTaskInput: Bool { didSet { d.set(parseTaskInput, forKey: "parseTaskInput") } }
    var addTaskShortcut: Bool { didSet { d.set(addTaskShortcut, forKey: "addTaskShortcut") } }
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

    var glassIntensity: Double { didSet { d.set(glassIntensity, forKey: "glassIntensity") } }
    var followsSystemAccent: Bool { didSet { d.set(followsSystemAccent, forKey: "systemAccent") } }
    var accentHex: String { didSet { d.set(accentHex, forKey: "accentHex") } }

    var calendarVisible: Bool { didSet { d.set(calendarVisible, forKey: "calendarVisible") } }
    var todaySummary: Bool { didSet { d.set(todaySummary, forKey: "todaySummary") } }
    var habitSummary: Bool { didSet { d.set(habitSummary, forKey: "habitSummary") } }
    var taskSummary: Bool { didSet { d.set(taskSummary, forKey: "taskSummary") } }

    init() {
        globalShortcuts = d.data(forKey: "globalCommands").flatMap { try? JSONDecoder().decode([String: Shortcut].self, from: $0) } ?? [:]
        disabledGlobalShortcuts = Set(d.stringArray(forKey: "disabledGlobalCommands") ?? [])
        customShortcuts = d.data(forKey: "localShortcuts").flatMap { try? JSONDecoder().decode([String: Shortcut].self, from: $0) } ?? [:]
        disabledShortcuts = Set(d.stringArray(forKey: "disabledLocalShortcuts") ?? [])
        glassIntensity = min(1, max(0, d.object(forKey: "glassIntensity") as? Double ?? 0.4))
        followsSystemAccent = d.object(forKey: "systemAccent") as? Bool ?? true
        accentHex = d.string(forKey: "accentHex") ?? "#4a9466"
        calendarVisible = d.object(forKey: "calendarVisible") as? Bool ?? false
        todaySummary = d.object(forKey: "todaySummary") as? Bool ?? true
        habitSummary = d.object(forKey: "habitSummary") as? Bool ?? true
        taskSummary = d.object(forKey: "taskSummary") as? Bool ?? true
        appearance = Appearance(rawValue: d.string(forKey: "appearance") ?? "") ?? .system
        shortcutEnabled = !Config.isDevelopment && (d.object(forKey: "shortcutEnabled") as? Bool ?? true)
        shortcut = (d.data(forKey: "shortcut")).flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) } ?? .defaultToggle
        showInMenuBar = d.object(forKey: "showInMenuBar") as? Bool ?? false
        swipeNavigation = d.object(forKey: "swipeNavigation") as? Bool ?? true
        edgeGesture = d.object(forKey: "edgeGesture") as? Bool ?? false
        parseTaskInput = d.object(forKey: "parseTaskInput") as? Bool ?? true
        addTaskShortcut = d.object(forKey: "addTaskShortcut") as? Bool ?? true
        lastPage = Page.destination(d.string(forKey: "lastPage") ?? "") ?? .today
        if !Config.isPreview, d.object(forKey: "panelMode.tasks") == nil, d.object(forKey: "calendarVisible") != nil {
            d.set((calendarVisible ? PanelMode.expanded : .compact).rawValue, forKey: "panelMode.tasks")
        }
    }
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
