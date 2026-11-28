import CryptoKit
import Foundation
import MINKCore
import Observation
import UserNotifications

struct ReminderResponse: Sendable {
    let identifier: String
    let owner: String
    let target: ReminderDestination
    let action: String

    init?(_ response: UNNotificationResponse) {
        let request = response.notification.request
        guard request.identifier.hasPrefix(NotificationScheduler.prefix),
              let owner = request.content.userInfo["minkOwner"] as? String,
              let kindValue = request.content.userInfo["minkKind"] as? String,
              let kind = ReminderDestination.Kind(rawValue: kindValue),
              let id = request.content.userInfo["minkEntity"] as? String, !id.isEmpty else { return nil }
        self.identifier = request.identifier
        self.owner = owner
        target = .init(kind: kind, id: id, day: request.content.userInfo["minkDay"] as? String,
                       time: request.content.userInfo["minkTime"] as? String)
        action = response.actionIdentifier
    }
}

@MainActor @Observable
final class NotificationScheduler {
    nonisolated static let prefix = "mink.reminder."
    nonisolated static let completeAction = "mink.complete"
    nonisolated static let snoozeAction = "mink.snooze"
    nonisolated static let openAction = "mink.open"

    private struct DeviceQueue: Codable {
        var snoozes: [ReminderSnooze] = []
        var handled: [String] = []
    }

    @ObservationIgnored private let center = UNUserNotificationCenter.current()
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private var desired: [ReminderSchedule.Event] = []
    @ObservationIgnored private var revision = 0
    @ObservationIgnored private var owner: String?
    @ObservationIgnored private var prefs: Preferences?
    @ObservationIgnored private var queue = DeviceQueue()
    private(set) var authorization: UNAuthorizationStatus = .notDetermined

    func setup(_ prefs: Preferences) {
        guard !Config.isPreview else { return }
        self.prefs = prefs
        if let data = prefs.d.data(forKey: "notificationActionQueue") {
            queue = (try? JSONDecoder().decode(DeviceQueue.self, from: data)) ?? .init()
        }
        registerActions()
    }

    func registerActions() {
        guard !Config.isPreview else { return }
        let open = UNNotificationAction(identifier: Self.openAction, title: "Open in MINK", options: .foreground)
        let duration = prefs?.snoozeMinutes ?? 15
        let snooze = UNNotificationAction(identifier: Self.snoozeAction, title: "Snooze \(duration) min")
        let task = UNNotificationAction(identifier: Self.completeAction, title: "Complete Task")
        let habit = UNNotificationAction(identifier: Self.completeAction, title: "Complete Habit")
        center.setNotificationCategories([
            UNNotificationCategory(identifier: "mink.task", actions: [task, snooze, open], intentIdentifiers: []),
            UNNotificationCategory(identifier: "mink.habit", actions: [habit, snooze, open], intentIdentifiers: []),
        ])
    }

    func refreshAuthorization() async {
        authorization = await center.notificationSettings().authorizationStatus
    }

    func requestPermission() async {
        await refreshAuthorization()
        if authorization == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
        }
        await refreshAuthorization()
    }

    func snooze(_ response: ReminderResponse) {
        guard prefs?.notificationQuickActions == true, !queue.handled.contains(response.identifier),
              let duration = prefs?.snoozeMinutes else { return }
        let id = SHA256.hash(data: Data(response.identifier.utf8)).map { String(format: "%02x", $0) }.joined()
        guard let snooze = ReminderSnooze(id: "snooze." + id, owner: response.owner, target: response.target,
                                         minutes: duration, from: .now) else { return }
        let existing = response.identifier.dropFirst(Self.prefix.count)
        queue.snoozes.removeAll { $0.id == existing }
        queue.snoozes.append(snooze)
        queue.handled.append(response.identifier)
        queue.handled = Array(queue.handled.suffix(256))
        persistSnoozes()
    }

    func reconcile(_ events: [ReminderSchedule.Event], owner: String?,
                   validSnooze: (ReminderDestination) -> String?) {
        self.owner = owner
        let now = Date.now
        var nextSnoozes: [ReminderSnooze] = []
        var pending: [ReminderSchedule.Event] = []
        if let owner {
            for snooze in queue.snoozes where snooze.owner == owner && snooze.date > now {
                if let title = validSnooze(snooze.target) {
                    nextSnoozes.append(snooze)
                    pending.append(.init(id: snooze.id, title: title, date: snooze.date, destination: snooze.target))
                }
            }
            if queue.snoozes.count != nextSnoozes.count {
                queue.snoozes = nextSnoozes
                persistSnoozes()
            }
        }
        desired = owner == nil ? [] : events + pending
        revision += 1
        guard worker == nil else { return }
        worker = Task {
            var handledRevision = -1
            while handledRevision != revision {
                handledRevision = revision
                await apply(desired, owner: self.owner)
            }
            worker = nil
        }
    }

    private func persistSnoozes() {
        if let data = try? JSONEncoder().encode(queue) { prefs?.d.set(data, forKey: "notificationActionQueue") }
    }

    private func apply(_ events: [ReminderSchedule.Event], owner: String?) async {
        await refreshAuthorization()
        let pending = await center.pendingNotificationRequests()
        let managed = pending.filter { $0.identifier.hasPrefix(Self.prefix) }
        let allowed = owner != nil && (authorization == .authorized || authorization == .provisional)
        let cap = max(0, 60 - (pending.count - managed.count))
        let upcoming = events.sorted { ($0.date, $0.id) < ($1.date, $1.id) }.prefix(allowed ? cap : 0)
        let wanted = Set(upcoming.map { Self.prefix + $0.id })
        center.removePendingNotificationRequests(withIdentifiers: managed.map(\.identifier).filter { !wanted.contains($0) })

        let existing = Dictionary(uniqueKeysWithValues: managed.map { ($0.identifier, $0) })
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        for event in upcoming {
            guard self.owner == owner else { return }
            let id = Self.prefix + event.id
            let components = utc.dateComponents([.calendar, .timeZone, .year, .month, .day, .hour, .minute, .second], from: event.date)
            let content = UNMutableNotificationContent()
            content.title = event.title
            content.sound = .default
            if let owner, let destination = event.destination {
                content.userInfo = [
                    "minkOwner": owner, "minkKind": destination.kind.rawValue, "minkEntity": destination.id,
                ]
                if let day = destination.day { content.userInfo["minkDay"] = day }
                if let time = destination.time { content.userInfo["minkTime"] = time }
                if prefs?.notificationQuickActions != false { content.categoryIdentifier = "mink." + destination.kind.rawValue }
            }
            if let old = existing[id], old.content.title == event.title, old.content.categoryIdentifier == content.categoryIdentifier,
               NSDictionary(dictionary: old.content.userInfo).isEqual(to: content.userInfo),
               (old.trigger as? UNCalendarNotificationTrigger)?.dateComponents == components { continue }
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        }
    }
}
