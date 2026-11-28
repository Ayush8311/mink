import AppKit
import EventKit
import MINKCore
import Observation

struct AppleCalendarSource: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let account: String
    let color: String?
    let writable: Bool
}

enum AppleCalendarAccess: Equatable, Sendable {
    case notRequested, full, writeOnly, denied, restricted

    static var current: Self {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .notDetermined: .notRequested
        case .fullAccess: .full
        case .writeOnly: .writeOnly
        case .denied: .denied
        case .restricted: .restricted
        @unknown default: .restricted
        }
    }

    var label: String {
        switch self {
        case .notRequested: "Permission not requested"
        case .full: "Full access granted"
        case .writeOnly: "Write-only access"
        case .denied: "Access denied"
        case .restricted: "Access restricted"
        }
    }
}

private actor CalendarEventStore {
    private let store = EKEventStore()

    func authorize() async throws { _ = try await store.requestFullAccessToEvents() }

    func sources() -> [AppleCalendarSource] {
        guard AppleCalendarAccess.current == .full else { return [] }
        return store.calendars(for: .event).map {
            AppleCalendarSource(id: $0.calendarIdentifier, name: $0.title, account: $0.source?.title ?? "Calendar",
                                color: Self.hex($0.cgColor), writable: $0.allowsContentModifications)
        }.sorted { ($0.account, $0.name, $0.id) < ($1.account, $1.name, $1.id) }
    }

    func events(in range: DateInterval, excluding hidden: Set<String>) -> [CalendarOccurrence] {
        guard AppleCalendarAccess.current == .full else { return [] }
        let calendars = store.calendars(for: .event).filter { !hidden.contains($0.calendarIdentifier) }
        guard !calendars.isEmpty else { return [] }
        let predicate = store.predicateForEvents(withStart: range.start, end: range.end, calendars: calendars)
        return store.events(matching: predicate).compactMap { event -> CalendarOccurrence? in
            guard let id = event.eventIdentifier, let start = event.startDate, let end = event.endDate,
                  let calendar = event.calendar else { return nil }
            return .init(eventID: id, title: event.title ?? "Untitled event", source: calendar.title,
                         color: Self.hex(calendar.cgColor), location: event.location, start: start, end: end, allDay: event.isAllDay)
        }.sorted { ($0.start, $0.title, $0.eventID) < ($1.start, $1.title, $1.eventID) }
    }

    func calendarID(for eventID: String) -> String? {
        guard AppleCalendarAccess.current == .full else { return nil }
        return store.event(withIdentifier: eventID)?.calendar?.calendarIdentifier
    }

    /// Updates only an event previously created by this integration. A missing link
    /// requires user action and never creates a replacement.
    func save(_ export: CalendarExport, linkedID: String?) throws -> String {
        guard AppleCalendarAccess.current == .full else { throw CalendarExportError.access }
        guard let calendar = store.calendar(withIdentifier: export.calendarID), calendar.allowsContentModifications else {
            throw CalendarExportError.calendarUnavailable
        }
        let event: EKEvent
        if let linkedID {
            guard let recorded = store.event(withIdentifier: linkedID), recorded.calendar.allowsContentModifications else {
                throw CalendarExportError.linkMissing
            }
            event = recorded
        } else {
            event = EKEvent(eventStore: store)
        }
        event.title = export.title
        event.calendar = calendar
        event.startDate = export.start
        event.endDate = export.end
        event.isAllDay = false
        try store.save(event, span: .thisEvent)
        guard let id = event.eventIdentifier else { throw CalendarExportError.calendarUnavailable }
        return id
    }

    private static func hex(_ color: CGColor?) -> String? {
        guard let color, let rgb = color.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                   intent: .defaultIntent, options: nil),
              let channels = rgb.components, channels.count >= 3 else { return nil }
        let ints = channels.prefix(3).map { Int((min(1, max(0, $0)) * 255).rounded()) }
        return String(format: "#%02x%02x%02x", ints[0], ints[1], ints[2])
    }
}

struct CalendarExport: Sendable {
    var title: String
    var calendarID: String
    var start: Date
    var end: Date
}

enum CalendarExportError: Error {
    case access, calendarUnavailable, linkMissing, alreadyLinked, invalid
    var message: String {
        switch self {
        case .access: "Enable Apple Calendar access in Calendar settings."
        case .calendarUnavailable: "The selected calendar is no longer writable."
        case .linkMissing: "The linked event is unavailable. Unlink it before creating a replacement."
        case .alreadyLinked: "This task already has a linked event."
        case .invalid: "Provide a title and an end time after the start time."
        }
    }
}

@MainActor @Observable
final class AppleCalendar {
    enum Scope: Hashable { case todayPanel, todayWindow, taskPanel, taskWindow, palette }

    private(set) var access = AppleCalendarAccess.current
    private(set) var sources: [AppleCalendarSource] = []
    private(set) var requesting = false
    private var occurrences: [Scope: [CalendarOccurrence]] = [:]
    private let prefs: Preferences
    @ObservationIgnored private lazy var provider = CalendarEventStore()
    @ObservationIgnored private var queries: [Scope: DateInterval] = [:]
    @ObservationIgnored private var fetching: [Scope: Task<Void, Never>] = [:]
    @ObservationIgnored private var observerTasks: [Task<Void, Never>] = []
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var writes: Set<String> = []
    private(set) var links: [String: String]

    init(prefs: Preferences) {
        self.prefs = prefs
        links = prefs.d.dictionary(forKey: "appleCalendarLinks") as? [String: String] ?? [:]
    }

    var enabled: Bool { prefs.appleCalendarEnabled }
    var available: Bool { enabled && access == .full }
    var writable: [AppleCalendarSource] { sources.filter(\.writable) }

    func start() {
        guard !Config.isPreview else { return }
        for name in [Notification.Name.EKEventStoreChanged, NSApplication.didBecomeActiveNotification, .NSSystemTimeZoneDidChange] {
            observerTasks.append(Task { [weak self] in
                for await _ in NotificationCenter.default.notifications(named: name).map(\.name) {
                    self?.refresh()
                }
            })
        }
        refresh()
    }

    func setEnabled(_ enabled: Bool) {
        prefs.appleCalendarEnabled = enabled
        access = AppleCalendarAccess.current
        if enabled && (access == .notRequested || access == .writeOnly) && !requesting {
            requesting = true
            Task {
                defer { requesting = false; refresh() }
                try? await provider.authorize()
            }
        }
        refresh()
    }

    func request(_ range: DateInterval?, scope: Scope) {
        guard queries[scope] != range else { return }
        queries[scope] = range
        occurrences[scope] = nil
        fetch(scope)
    }

    func events(_ scope: Scope) -> [CalendarOccurrence] {
        guard available else { return [] }
        return occurrences[scope] ?? []
    }

    func setVisible(_ visible: Bool, source: AppleCalendarSource) {
        if visible { prefs.hiddenCalendarIDs.remove(source.id) }
        else { prefs.hiddenCalendarIDs.insert(source.id) }
        occurrences.removeAll()
        refresh()
    }

    func refresh() {
        access = AppleCalendarAccess.current
        refreshTask?.cancel()
        guard available && !Config.isPreview else {
            fetching.values.forEach { $0.cancel() }
            fetching.removeAll()
            occurrences.removeAll()
            sources = []
            return
        }
        refreshTask = Task {
            let calendars = await provider.sources()
            guard !Task.isCancelled, available else { return }
            sources = calendars
            for scope in Array(queries.keys) { fetch(scope) }
        }
    }

    private func fetch(_ scope: Scope) {
        fetching[scope]?.cancel()
        guard available, !Config.isPreview, let range = queries[scope] else { return }
        let hidden = prefs.hiddenCalendarIDs
        fetching[scope] = Task {
            let result = await provider.events(in: range, excluding: hidden)
            guard !Task.isCancelled, available, queries[scope] == range, hidden == prefs.hiddenCalendarIDs else { return }
            occurrences[scope] = result
            fetching[scope] = nil
        }
    }

    func link(for key: String) -> String? { links[key] }

    func currentCalendarID(for linkKey: String) async -> String? {
        guard available, let eventID = links[linkKey] else { return nil }
        return await provider.calendarID(for: eventID)
    }

    func moveLink(from source: String, to destination: String) {
        guard links[destination] == nil, let id = links.removeValue(forKey: source) else { return }
        links[destination] = id
        prefs.d.set(links, forKey: "appleCalendarLinks")
    }

    func unlink(_ key: String) {
        links.removeValue(forKey: key)
        prefs.d.set(links, forKey: "appleCalendarLinks")
    }

    func export(_ draft: CalendarExport, linkKey: String?, updateLinked: Bool) async throws {
        guard available else { throw CalendarExportError.access }
        guard !draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, draft.start < draft.end else {
            throw CalendarExportError.invalid
        }
        if let linkKey, !writes.insert(linkKey).inserted { throw CalendarExportError.alreadyLinked }
        defer { if let linkKey { writes.remove(linkKey) } }
        let linked = linkKey.flatMap { links[$0] }
        if linked != nil && !updateLinked { throw CalendarExportError.alreadyLinked }
        if linked == nil && updateLinked { throw CalendarExportError.linkMissing }
        let id = try await provider.save(draft, linkedID: linked)
        if let linkKey {
            links[linkKey] = id
            prefs.d.set(links, forKey: "appleCalendarLinks")
        }
        refresh()
    }

    func open(_ event: CalendarOccurrence) {
        var parts = URLComponents()
        parts.scheme = "ical"
        parts.host = "ekevent"
        parts.path = "/" + event.eventID
        if let url = parts.url, NSWorkspace.shared.open(url) { return }
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
            NSWorkspace.shared.openApplication(at: app, configuration: .init())
        }
    }

    func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
            NSWorkspace.shared.open(url)
        }
    }
}
