import Foundation

/*
 Local copies of the cloud tables (supabase/migrations), column for column like
 Android's Room entities. Every synced row carries:
   updatedAt  client time (epoch ms) of the last change: last-writer-wins
   deleted    tombstone; once deleted a row stays deleted
   dirty      changed here and not yet confirmed by the server (the durable outbox)
 The app shows rows with deleted = 0 only.
*/

public struct HabitEntity: Equatable, Sendable {
    public var id: String, name: String, icon: String, emoji: String?, color: String
    public var createdOn: String?
    /// Weekdays as "1,3,5"; nil = every day (Android's storage format).
    public var schedule: String?
    public var position: Double, deleted: Bool, updatedAt: Int64, dirty: Bool
}

public struct CompletionEntity: Equatable, Sendable {
    public var habitId: String, day: String, done: Bool, updatedAt: Int64, dirty: Bool
}

public struct TaskListEntity: Equatable, Sendable {
    public var id: String, name: String, createdAt: Int64, position: Double, deleted: Bool, updatedAt: Int64, dirty: Bool
    public var color: String? = nil
}

public struct TaskEntity: Equatable, Sendable {
    public var id: String, listId: String?, name: String, notes: String
    public var dueDate: String?, dueTime: String?, priority: String?
    public var completedAt: Int64?, createdAt: Int64, position: Double
    public var deleted: Bool, updatedAt: Int64, dirty: Bool
}

public struct SettingEntity: Equatable, Sendable {
    /// `value` is JSON text.
    public var key: String, value: String, updatedAt: Int64, dirty: Bool
}

// MARK: Domain mapping

extension HabitEntity {
    var domain: Habit {
        Habit(id: id, name: name, icon: icon, emoji: emoji, color: color, createdOn: createdOn,
              schedule: Schedule.normalize(schedule?.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }),
              position: position)
    }
}

extension TaskEntity {
    var domain: TaskItem {
        TaskItem(id: id, listId: listId, name: name, notes: notes, dueDate: dueDate, dueTime: dueTime,
                 priority: priority.flatMap(Priority.init(rawValue:)), completedAt: completedAt, createdAt: createdAt, position: position)
    }
}

extension TaskListEntity {
    var domain: TaskList { TaskList(id: id, name: name, createdAt: createdAt, position: position, color: color) }
}

// MARK: Wire rows (PostgREST JSON)

/// Lenient decoding: missing or null fields take the same defaults Android uses.
private extension KeyedDecodingContainer {
    func str(_ k: K) -> String? { (try? decodeIfPresent(String.self, forKey: k)) ?? nil }
    func i64(_ k: K) -> Int64? {
        if let v = (try? decodeIfPresent(Int64.self, forKey: k)) ?? nil { return v }
        if let d = (try? decodeIfPresent(Double.self, forKey: k)) ?? nil { return Int64(d) }
        return nil
    }
    func dbl(_ k: K) -> Double? { (try? decodeIfPresent(Double.self, forKey: k)) ?? nil }
    func bool(_ k: K) -> Bool? { (try? decodeIfPresent(Bool.self, forKey: k)) ?? nil }
}

public struct HabitRow: Codable, Sendable, Equatable {
    public var user_id: String?, id: String, name: String, icon: String, emoji: String?, color: String
    public var created_on: String?, schedule: [Int]?, position: Double, deleted: Bool, updated_at: Int64
    public var server_updated_at: String?

    enum CodingKeys: String, CodingKey { case user_id, id, name, icon, emoji, color, created_on, schedule, position, deleted, updated_at, server_updated_at }

    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        guard let id = c.str(.id), let name = c.str(.name) else { throw DecodingError.dataCorruptedError(forKey: .id, in: c, debugDescription: "habit without id/name") }
        self.id = id; self.name = name; user_id = c.str(.user_id)
        icon = c.str(.icon) ?? "leaf"; emoji = c.str(.emoji); color = c.str(.color) ?? "sage"; created_on = c.str(.created_on)
        schedule = (try? c.decodeIfPresent([Int].self, forKey: .schedule)) ?? nil
        position = c.dbl(.position) ?? 0; deleted = c.bool(.deleted) ?? false; updated_at = c.i64(.updated_at) ?? 0
        server_updated_at = c.str(.server_updated_at)
    }

    public func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: CodingKeys.self)
        try c.encode(user_id, forKey: .user_id); try c.encode(id, forKey: .id); try c.encode(name, forKey: .name)
        try c.encode(icon, forKey: .icon); try c.encode(emoji, forKey: .emoji); try c.encode(color, forKey: .color)
        try c.encode(created_on, forKey: .created_on); try c.encode(schedule, forKey: .schedule)
        try c.encode(position, forKey: .position); try c.encode(deleted, forKey: .deleted); try c.encode(updated_at, forKey: .updated_at)
    }

    init(_ h: HabitEntity, userId: String) {
        user_id = userId; id = h.id; name = h.name; icon = h.icon; emoji = h.emoji; color = h.color; created_on = h.createdOn
        schedule = h.schedule.map { $0.split(separator: ",").compactMap { Int($0) } }
        position = h.position; deleted = h.deleted; updated_at = h.updatedAt
    }

    var entity: HabitEntity {
        HabitEntity(id: id, name: name, icon: icon, emoji: emoji, color: color, createdOn: created_on,
                    schedule: schedule.map { $0.map(String.init).joined(separator: ",") },
                    position: position, deleted: deleted, updatedAt: updated_at, dirty: false)
    }
}

public struct CompletionRow: Codable, Sendable, Equatable {
    public var user_id: String?, habit_id: String, day: String, done: Bool, updated_at: Int64
    public var server_updated_at: String?

    enum CodingKeys: String, CodingKey { case user_id, habit_id, day, done, updated_at, server_updated_at }

    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        guard let h = c.str(.habit_id), let day = c.str(.day) else { throw DecodingError.dataCorruptedError(forKey: .habit_id, in: c, debugDescription: "completion without key") }
        habit_id = h; self.day = day; user_id = c.str(.user_id)
        done = c.bool(.done) ?? false; updated_at = c.i64(.updated_at) ?? 0; server_updated_at = c.str(.server_updated_at)
    }

    public func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: CodingKeys.self)
        try c.encode(user_id, forKey: .user_id); try c.encode(habit_id, forKey: .habit_id); try c.encode(day, forKey: .day)
        try c.encode(done, forKey: .done); try c.encode(updated_at, forKey: .updated_at)
    }

    init(_ x: CompletionEntity, userId: String) {
        user_id = userId; habit_id = x.habitId; day = x.day; done = x.done; updated_at = x.updatedAt
    }
}

public struct TaskListRow: Codable, Sendable, Equatable {
    public var user_id: String?, id: String, name: String, created_at: Int64, position: Double, deleted: Bool, updated_at: Int64
    public var server_updated_at: String?
    public var color: String?

    enum CodingKeys: String, CodingKey { case user_id, id, name, created_at, position, deleted, updated_at, server_updated_at, color }

    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        guard let id = c.str(.id), let name = c.str(.name) else { throw DecodingError.dataCorruptedError(forKey: .id, in: c, debugDescription: "list without id/name") }
        self.id = id; self.name = name; user_id = c.str(.user_id); color = c.str(.color)
        created_at = c.i64(.created_at) ?? 0; position = c.dbl(.position) ?? 0; deleted = c.bool(.deleted) ?? false
        updated_at = c.i64(.updated_at) ?? 0; server_updated_at = c.str(.server_updated_at)
    }

    public func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: CodingKeys.self)
        try c.encode(user_id, forKey: .user_id); try c.encode(id, forKey: .id); try c.encode(name, forKey: .name)
        try c.encodeIfPresent(color, forKey: .color)
        try c.encode(created_at, forKey: .created_at); try c.encode(position, forKey: .position)
        try c.encode(deleted, forKey: .deleted); try c.encode(updated_at, forKey: .updated_at)
    }

    init(_ l: TaskListEntity, userId: String) {
        user_id = userId; id = l.id; name = l.name; created_at = l.createdAt; position = l.position; deleted = l.deleted; updated_at = l.updatedAt; color = l.color
    }

    var entity: TaskListEntity { TaskListEntity(id: id, name: name, createdAt: created_at, position: position, deleted: deleted, updatedAt: updated_at, dirty: false, color: color) }
}

public struct TaskRow: Codable, Sendable, Equatable {
    public var user_id: String?, id: String, list_id: String?, name: String, notes: String
    public var due_date: String?, due_time: String?, priority: String?, completed_at: Int64?
    public var created_at: Int64, position: Double, deleted: Bool, updated_at: Int64
    public var server_updated_at: String?

    enum CodingKeys: String, CodingKey { case user_id, id, list_id, name, notes, due_date, due_time, priority, completed_at, created_at, position, deleted, updated_at, server_updated_at }

    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        guard let id = c.str(.id), let name = c.str(.name) else { throw DecodingError.dataCorruptedError(forKey: .id, in: c, debugDescription: "task without id/name") }
        self.id = id; self.name = name; user_id = c.str(.user_id)
        list_id = c.str(.list_id); notes = c.str(.notes) ?? ""; due_date = c.str(.due_date); due_time = c.str(.due_time)
        priority = c.str(.priority); completed_at = c.i64(.completed_at); created_at = c.i64(.created_at) ?? 0
        position = c.dbl(.position) ?? 0; deleted = c.bool(.deleted) ?? false; updated_at = c.i64(.updated_at) ?? 0
        server_updated_at = c.str(.server_updated_at)
    }

    public func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: CodingKeys.self)
        try c.encode(user_id, forKey: .user_id); try c.encode(id, forKey: .id); try c.encode(list_id, forKey: .list_id)
        try c.encode(name, forKey: .name); try c.encode(notes, forKey: .notes); try c.encode(due_date, forKey: .due_date)
        try c.encode(due_time, forKey: .due_time); try c.encode(priority, forKey: .priority); try c.encode(completed_at, forKey: .completed_at)
        try c.encode(created_at, forKey: .created_at); try c.encode(position, forKey: .position)
        try c.encode(deleted, forKey: .deleted); try c.encode(updated_at, forKey: .updated_at)
    }

    init(_ t: TaskEntity, userId: String) {
        user_id = userId; id = t.id; list_id = t.listId; name = t.name; notes = t.notes; due_date = t.dueDate; due_time = t.dueTime
        priority = t.priority; completed_at = t.completedAt; created_at = t.createdAt; position = t.position; deleted = t.deleted; updated_at = t.updatedAt
    }

    var entity: TaskEntity {
        TaskEntity(id: id, listId: list_id, name: name, notes: notes, dueDate: due_date, dueTime: due_time, priority: priority,
                   completedAt: completed_at, createdAt: created_at, position: position, deleted: deleted, updatedAt: updated_at, dirty: false)
    }
}

public struct SettingRow: Codable, Sendable, Equatable {
    public var user_id: String?, key: String, value: JSONValue, updated_at: Int64
    public var server_updated_at: String?

    enum CodingKeys: String, CodingKey { case user_id, key, value, updated_at, server_updated_at }

    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        guard let key = c.str(.key) else { throw DecodingError.dataCorruptedError(forKey: .key, in: c, debugDescription: "setting without key") }
        self.key = key; user_id = c.str(.user_id)
        value = (try? c.decode(JSONValue.self, forKey: .value)) ?? .null
        updated_at = c.i64(.updated_at) ?? 0; server_updated_at = c.str(.server_updated_at)
    }

    public func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: CodingKeys.self)
        try c.encode(user_id, forKey: .user_id); try c.encode(key, forKey: .key)
        try c.encode(value, forKey: .value); try c.encode(updated_at, forKey: .updated_at)
    }

    init(_ s: SettingEntity, userId: String) {
        user_id = userId; key = s.key; value = JSONValue.parse(s.value) ?? .string(s.value); updated_at = s.updatedAt
    }
}
