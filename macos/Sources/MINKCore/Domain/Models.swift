import Foundation

/// A habit, as in the web app's state and Android's `Habit`. Ordered by `position`.
public struct Habit: Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var icon: String
    public var emoji: String?
    public var color: String
    /// Local "YYYY-MM-DD" the habit starts; nil for legacy habits.
    public var createdOn: String?
    /// Weekdays (0 = Sunday … 6 = Saturday), 1–6 of them; nil = every day.
    public var schedule: [Int]?
    public var position: Double
    public var exceptions: HabitExceptions = .init()

    public init(id: String, name: String, icon: String, emoji: String?, color: String, createdOn: String?, schedule: [Int]?, position: Double) {
        self.id = id; self.name = name; self.icon = icon; self.emoji = emoji; self.color = color
        self.createdOn = createdOn; self.schedule = schedule; self.position = position
    }
}

public enum Priority: String, CaseIterable, Sendable, Identifiable {
    case low, medium, high
    public var id: String { rawValue }
    public var label: String { rawValue.capitalized }
}

/// A one-off task (`src/lib/tasks.js`). Never part of habit statistics.
public struct TaskItem: Identifiable, Hashable, Sendable {
    public var id: String
    /// nil: in no list (General Tasks).
    public var listId: String?
    public var name: String
    public var notes: String
    /// Local "YYYY-MM-DD" or nil.
    public var dueDate: String?
    /// Local "HH:MM" (24-hour), only with a due date.
    public var dueTime: String?
    public var priority: Priority?
    /// Epoch ms when completed; nil while pending.
    public var completedAt: Int64?
    public var createdAt: Int64
    public var position: Double
    public var timing: TaskTiming = .init()
    public var subtasks: [Subtask] = []

    public var isDone: Bool { completedAt != nil }

    public init(id: String, listId: String?, name: String, notes: String, dueDate: String?, dueTime: String?, priority: Priority?, completedAt: Int64?, createdAt: Int64, position: Double) {
        self.id = id; self.listId = listId; self.name = name; self.notes = notes; self.dueDate = dueDate
        self.dueTime = dueTime; self.priority = priority; self.completedAt = completedAt; self.createdAt = createdAt; self.position = position
    }
}

public struct TaskList: Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var createdAt: Int64
    public var position: Double
    public var color: String?

    public init(id: String, name: String, createdAt: Int64, position: Double, color: String? = nil) {
        self.id = id; self.name = name; self.createdAt = createdAt; self.position = position; self.color = color
    }
}

/// habitId → the days it was checked off.
public typealias Completions = [String: Set<String>]

/// Editable habit fields, as the habit form submits them.
public struct HabitFields: Sendable, Equatable {
    public var name: String
    public var icon: String
    public var emoji: String?
    public var color: String
    public var schedule: [Int]?

    public init(name: String, icon: String, emoji: String?, color: String, schedule: [Int]?) {
        self.name = name; self.icon = icon; self.emoji = emoji; self.color = color; self.schedule = schedule
    }
}

/// Editable task fields, as the task form submits them.
public struct TaskFields: Sendable, Equatable {
    public var timing: TaskTiming? = nil
    public var subtasks: [SubtaskDraft]? = nil
    public var name: String
    public var notes: String
    public var dueDate: String?
    public var dueTime: String?
    public var priority: Priority?
    public var listId: String?

    public init(name: String, notes: String = "", dueDate: String? = nil, dueTime: String? = nil, priority: Priority? = nil, listId: String? = nil) {
        self.name = name; self.notes = notes; self.dueDate = dueDate; self.dueTime = dueTime; self.priority = priority; self.listId = listId
    }
}

public enum IDs {
    /// Lower-case UUIDs, like `crypto.randomUUID()` and Android's `UUID.randomUUID()`.
    public static func new() -> String { UUID().uuidString.lowercased() }
}
