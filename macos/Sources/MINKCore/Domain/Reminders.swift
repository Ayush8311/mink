import CryptoKit
import Foundation

public struct ReminderConfiguration: Codable, Equatable, Sendable {
    public var enabled: Bool
    public var reminders: [Reminder]
    public var habitTime: String?

    public init(enabled: Bool = false, reminders: [Reminder] = [], habitTime: String? = nil) {
        self.enabled = enabled
        self.reminders = reminders
        self.habitTime = habitTime
    }

    public static let taskDefault = "notifyNewTasks"
    public static let habitDefault = "notifyNewHabits"
    public static let prefix = "reminder."
    public static func key(_ id: String, habit: Bool) -> String {
        let digest = SHA256.hash(data: Data(id.utf8)).map { String(format: "%02x", $0) }.joined()
        return prefix + (habit ? "habit." : "task.") + digest
    }
}

public struct Reminder: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, CaseIterable, Codable, Sendable {
        case scheduled, fiveMinutes, tenMinutes, fifteenMinutes, thirtyMinutes, hour, day, absolute, clock

        public var label: String {
            switch self {
            case .scheduled: "At the scheduled time"
            case .fiveMinutes: "5 minutes before"
            case .tenMinutes: "10 minutes before"
            case .fifteenMinutes: "15 minutes before"
            case .thirtyMinutes: "30 minutes before"
            case .hour: "1 hour before"
            case .day: "1 day before"
            case .absolute: "Custom date and time"
            case .clock: "Custom time"
            }
        }

        var minutes: Int {
            switch self {
            case .fiveMinutes: 5
            case .tenMinutes: 10
            case .fifteenMinutes: 15
            case .thirtyMinutes: 30
            case .hour: 60
            default: 0
            }
        }
    }

    public var id: UUID
    public var kind: Kind
    public var epochMillis: Int64?
    public var localTime: String?

    public init(id: UUID = UUID(), kind: Kind = .scheduled, epochMillis: Int64? = nil, localTime: String? = nil) {
        self.id = id
        self.kind = kind
        self.epochMillis = epochMillis
        self.localTime = localTime
    }
}

public enum ReminderSchedule {
    public struct Event: Equatable, Sendable {
        public var id: String
        public var title: String
        public var date: Date
        public var destination: ReminderDestination?

        public init(id: String, title: String, date: Date, destination: ReminderDestination? = nil) {
            self.id = id
            self.title = title
            self.date = date
            self.destination = destination
        }
    }

    /// Relative task offsets use elapsed minutes, except one day which uses the
    /// prior local calendar day. Absolute reminders use an epoch instant.
    public static func task(_ task: TaskItem, configuration: ReminderConfiguration, now: Date, calendar: Calendar) -> [Event] {
        guard configuration.enabled, !task.isDone else { return [] }
        return configuration.reminders.compactMap { reminder in
            let date: Date?
            if reminder.kind == .absolute {
                date = reminder.epochMillis.map { Date(timeIntervalSince1970: Double($0) / 1000) }
            } else if let day = task.dueDate, let time = task.dueTime, let scheduled = localDate(day, time, calendar) {
                if reminder.kind == .day { date = calendar.date(byAdding: .day, value: -1, to: scheduled) }
                else { date = scheduled.addingTimeInterval(-Double(reminder.kind.minutes * 60)) }
            } else {
                date = nil
            }
            guard let date, date > now else { return nil }
            return Event(id: "task.\(task.id).\(reminder.id)", title: task.name, date: date, destination: .init(kind: .task, id: task.id, day: task.dueDate, time: task.dueTime))
        }
    }

    public static func habit(_ habit: Habit, configuration: ReminderConfiguration, completions: Completions,
                             today: String, days: Int, now: Date, calendar: Calendar) -> [Event] {
        guard configuration.enabled else { return [] }
        return (0..<max(0, days)).flatMap { offset -> [Event] in
            let day = Dates.addDays(today, offset)
            guard Stats.isApplicable(habit, completions, day), completions[habit.id]?.contains(day) != true else { return [] }
            return configuration.reminders.compactMap { reminder in
                let time = reminder.kind == .clock ? reminder.localTime : configuration.habitTime
                guard let time, let date = localDate(day, time, calendar), date > now else { return nil }
                return Event(id: "habit.\(habit.id).\(day).\(reminder.id)", title: habit.name, date: date, destination: .init(kind: .habit, id: habit.id, day: day))
            }
        }
    }

    /// Calendar normalization handles a skipped local time on spring-forward days.
    static func localDate(_ day: String, _ time: String, _ calendar: Calendar) -> Date? {
        guard Dates.isDateKey(day), TaskRules.isTime(time) else { return nil }
        let components = day.split(separator: "-").compactMap { Int($0) }
        let clock = time.split(separator: ":").compactMap { Int($0) }
        guard components.count == 3, clock.count == 2 else { return nil }
        return calendar.date(from: DateComponents(year: components[0], month: components[1], day: components[2],
                                                  hour: clock[0], minute: clock[1]))
    }
}
