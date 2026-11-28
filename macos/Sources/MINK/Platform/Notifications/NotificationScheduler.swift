import Foundation
import MINKCore
import Observation
import UserNotifications

@MainActor @Observable
final class NotificationScheduler {
    private static let prefix = "mink.reminder."
    @ObservationIgnored private let center = UNUserNotificationCenter.current()
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private var desired: [ReminderSchedule.Event] = []
    @ObservationIgnored private var revision = 0
    private(set) var authorization: UNAuthorizationStatus = .notDetermined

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

    func reconcile(_ events: [ReminderSchedule.Event]) {
        desired = events
        revision += 1
        guard worker == nil else { return }
        worker = Task {
            var handled = -1
            while handled != revision {
                handled = revision
                await apply(desired)
            }
            worker = nil
        }
    }

    private func apply(_ events: [ReminderSchedule.Event]) async {
        await refreshAuthorization()
        let pending = await center.pendingNotificationRequests()
        let managed = pending.filter { $0.identifier.hasPrefix(Self.prefix) }
        let allowed = authorization == .authorized || authorization == .provisional
        let cap = max(0, 60 - (pending.count - managed.count))
        let upcoming = events.sorted { ($0.date, $0.id) < ($1.date, $1.id) }.prefix(allowed ? cap : 0)
        let wanted = Set(upcoming.map { Self.prefix + $0.id })
        center.removePendingNotificationRequests(withIdentifiers: managed.map(\.identifier).filter { !wanted.contains($0) })

        let existing = Dictionary(uniqueKeysWithValues: managed.map { ($0.identifier, $0) })
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        for event in upcoming {
            let id = Self.prefix + event.id
            let components = utc.dateComponents([.calendar, .timeZone, .year, .month, .day, .hour, .minute, .second], from: event.date)
            if let old = existing[id], old.content.title == event.title,
               (old.trigger as? UNCalendarNotificationTrigger)?.dateComponents == components { continue }
            let content = UNMutableNotificationContent()
            content.title = event.title
            content.sound = .default
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        }
    }
}
