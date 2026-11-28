import Foundation

/// Which main sections are enabled (synced `sections`). Hiding one never deletes data.
public enum Sections: String, CaseIterable, Sendable {
    case both, habits, tasks
    public var label: String { self == .both ? "Habits and tasks" : self == .habits ? "Habits only" : "Tasks only" }
    public var showsHabits: Bool { self != .tasks }
    public var showsTasks: Bool { self != .habits }
}

/// Completed tasks are deleted this long after completion (synced `taskRetention`).
public enum TaskRetention: String, CaseIterable, Sendable {
    case never, oneDay = "1d", twoDays = "2d", sevenDays = "7d", thirtyDays = "30d"

    public var label: String {
        switch self {
        case .never: "Never"
        case .oneDay: "After 1 day"
        case .twoDays: "After 2 days"
        case .sevenDays: "After 7 days"
        case .thirtyDays: "After 30 days"
        }
    }

    public var millis: Int64? {
        switch self {
        case .never: nil
        case .oneDay: 24 * 3_600_000
        case .twoDays: 48 * 3_600_000
        case .sevenDays: 7 * 24 * 3_600_000
        case .thirtyDays: 30 * 24 * 3_600_000
        }
    }
}

/// The synced preferences the Mac app uses. Every key is its own `user_settings` row
/// holding a JSON value, exactly as the web app and Android store them. Keys the Mac
/// app doesn't use (theme, pageLayout, …) are kept as they are and never rewritten.
public struct AppSettings: Equatable, Sendable {
    public var sections: Sections = .both
    public var taskRetention: TaskRetention = .twoDays
    /// When retention started on this account (epoch ms).
    public var retentionSince: Int64?
    public var notifyNewTasks = false
    public var notifyNewHabits = false

    public init() {}

    public static let sectionsKey = "sections"
    public static let taskRetentionKey = "taskRetention"
    public static let retentionSinceKey = "retentionSince"

    /// Builds settings from stored key → raw JSON values; unknown values fall back to defaults.
    public static func from(_ values: [String: String]) -> AppSettings {
        func str(_ key: String) -> String? {
            guard var v = values[key]?.trimmingCharacters(in: .whitespaces) else { return nil }
            if v.hasPrefix("\""), v.hasSuffix("\""), v.count >= 2 { v = String(v.dropFirst().dropLast()) }
            return v
        }
        var s = AppSettings()
        if let v = str(sectionsKey), let x = Sections(rawValue: v) { s.sections = x }
        if let v = str(taskRetentionKey), let x = TaskRetention(rawValue: v) { s.taskRetention = x }
        if let v = str(retentionSinceKey), let d = Double(v), d > 0 { s.retentionSince = Int64(d) }
        s.notifyNewTasks = values[ReminderConfiguration.taskDefault] == "true"
        s.notifyNewHabits = values[ReminderConfiguration.habitDefault] == "true"
        return s
    }

    /// A JSON string literal.
    public static func json(_ value: String) -> String {
        let data = try! JSONSerialization.data(withJSONObject: [value], options: [.fragmentsAllowed])
        return String(String(decoding: data, as: UTF8.self).dropFirst().dropLast())
    }
}

/// Any JSON value, for `user_settings.value` (jsonb) which can be anything.
public enum JSONValue: Codable, Equatable, Sendable {
    case null, bool(Bool), number(Double), string(String), array([JSONValue]), object([String: JSONValue])

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let n = try? c.decode(Double.self) { self = .number(n) }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else if let a = try? c.decode([JSONValue].self) { self = .array(a) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let b): try c.encode(b)
        case .number(let n):
            if n.rounded() == n, abs(n) < 9e15 { try c.encode(Int64(n)) } else { try c.encode(n) }
        case .string(let s): try c.encode(s)
        case .array(let a): try c.encode(a)
        case .object(let o): try c.encode(o)
        }
    }

    /// Compact JSON text (sorted keys, so equal values give equal text).
    public var text: String {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? String(decoding: e.encode(self), as: UTF8.self)) ?? "null"
    }

    public static func parse(_ text: String) -> JSONValue? {
        try? JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))
    }
}
