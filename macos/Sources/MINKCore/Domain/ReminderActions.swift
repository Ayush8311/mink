import Foundation

public struct ReminderDestination: Codable, Equatable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable { case task, habit }

    public var kind: Kind
    public var id: String
    public var day: String?
    public var time: String?

    public init(kind: Kind, id: String, day: String? = nil, time: String? = nil) {
        self.kind = kind
        self.id = id
        self.day = day
        self.time = time
    }

    public func snoozeTitle(tasks: [TaskItem], habits: [Habit], completions: Completions, today: String) -> String? {
        switch kind {
        case .task:
            guard let task = tasks.first(where: { $0.id == id }), !task.isDone,
                  task.dueDate == day, task.dueTime == time else { return nil }
            return task.name
        case .habit:
            guard let day, let habit = habits.first(where: { $0.id == id }), day <= today,
                  Stats.occurrence(habit, completions, day, today: today) == .incomplete else { return nil }
            return habit.name
        }
    }
}

public struct ReminderSnooze: Codable, Equatable, Sendable {
    public static let choices = [5, 15, 30, 60]
    public let id: String
    public let owner: String
    public let target: ReminderDestination
    public let date: Date

    public init?(id: String, owner: String, target: ReminderDestination, minutes: Int, from now: Date) {
        guard Self.choices.contains(minutes) else { return nil }
        self.id = id
        self.owner = owner
        self.target = target
        self.date = now.addingTimeInterval(Double(minutes * 60))
    }
}
