import Foundation

/// Task views and rules, ported from `src/lib/tasks.js` / `TaskRules.kt`.
public enum TaskRules {
    public static let maxTaskName = 100
    public static let maxTaskNotes = 1000
    public static let maxListName = 40

    public static func isTime(_ value: String?) -> Bool {
        guard let value else { return false }
        let u = Array(value.utf8)
        guard u.count == 5, u[2] == 58 else { return false }
        let d = u.enumerated().filter { $0.offset != 2 }.map { Int($0.element) - 48 }
        guard d.allSatisfy({ $0 >= 0 && $0 <= 9 }) else { return false }
        let h = d[0] * 10 + d[1], m = d[2] * 10 + d[3]
        return h <= 23 && m <= 59
    }

    /// Today's tasks from every list: due today, pending or done. A view, never a copy.
    public static func todays(_ tasks: [TaskItem], today: String) -> [TaskItem] { tasks.filter { $0.dueDate == today } }

    /// General tasks: in no list, except those due today (they're under Today).
    public static func general(_ tasks: [TaskItem], today: String) -> [TaskItem] {
        tasks.filter { $0.listId == nil && $0.dueDate != today }
    }

    public static func inList(_ tasks: [TaskItem], _ listId: String?) -> [TaskItem] { tasks.filter { $0.listId == listId } }

    public static func validateTaskName(_ name: String) -> String? {
        let t = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return "Give your task a name." }
        if t.count > maxTaskName { return "Keep it under \(maxTaskName) characters." }
        return nil
    }

    public static func validateListName(_ name: String, existingLower: Set<String>) -> String? {
        let t = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return "Give your list a name." }
        if t.count > maxListName { return "Keep it under \(maxListName) characters." }
        if existingLower.contains(t.lowercased()) { return "You already have a list with this name." }
        return nil
    }

    /// The editable fields, cleaned: a time without a date is dropped.
    public static func normalise(_ f: TaskFields) -> TaskFields {
        let date = Dates.isDateKey(f.dueDate) ? f.dueDate : nil
        var out = f
        out.name = String(f.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxTaskName))
        out.notes = String(f.notes.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxTaskNotes))
        out.dueDate = date
        out.dueTime = date != nil && isTime(f.dueTime) ? f.dueTime : nil
        return out
    }

    public static func formatTime(_ time: String) -> String {
        let p = time.split(separator: ":").compactMap { Int($0) }
        guard p.count == 2 else { return time }
        let hour = p[0] % 12 == 0 ? 12 : p[0] % 12
        return "\(hour):\(String(format: "%02d", p[1])) \(p[0] < 12 ? "AM" : "PM")"
    }

    /// "Today · 3:30 PM", or nil for an undated task.
    public static func formatDue(_ task: TaskItem, today: String) -> String? {
        guard let date = task.dueDate else { return nil }
        let label = Dates.formatDueDate(date, today: today)
        if let time = task.dueTime { return "\(label) · \(formatTime(time))" }
        return label
    }

    /// "HH:MM" for a moment in local time.
    public static func clock(_ now: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: now)
        return String(format: "%02d:%02d", c.hour!, c.minute!)
    }

    /// Past its due day, or past its due time today.
    public static func isOverdue(_ task: TaskItem, today: String, nowClock: String) -> Bool {
        guard task.completedAt == nil, let due = task.dueDate else { return false }
        if due != today { return due < today }
        guard let time = task.dueTime else { return false }
        return time < nowClock
    }

    /// The next whole hour today (if before 11 PM), otherwise 9:00 AM.
    public static func suggestedTime(day: String, today: String, now: Date = Date()) -> String {
        let hour = Calendar.current.component(.hour, from: now)
        return day == today && hour < 23 ? String(format: "%02d:00", hour + 1) : "09:00"
    }

    /// Whether a completed task has passed its retention period. Completions from before
    /// retention existed on the account count from `retentionSince`.
    public static func isExpired(_ task: TaskItem, retention: TaskRetention, retentionSince: Int64, now: Int64) -> Bool {
        guard let period = retention.millis, let completedAt = task.completedAt else { return false }
        return max(completedAt, retentionSince) + period <= now
    }
}

/// Ordering, ported from `src/lib/order.js` / `Ordering` in `TaskRules.kt`.
public enum Ordering {
    /// New positions after reordering a subset: the named items take over, in the new
    /// order, the positions they already occupy. Items not named keep theirs.
    public static func reorderSubset(_ current: [(String, Double)], _ orderedIds: [String]) -> [String: Double] {
        var known: [String: Double] = [:]
        for (id, p) in current { known[id] = p }
        var seen = Set<String>()
        let named = orderedIds.filter { known[$0] != nil && seen.insert($0).inserted }
        let slots = named.map { known[$0]! }.sorted()
        // Equal positions (two devices added at once) are spread so the order sticks.
        let distinct = Set(slots).count == slots.count ? slots : slots.indices.map { slots[0] + Double($0) * 1e-3 }
        var out: [String: Double] = [:]
        for (id, p) in zip(named, distinct) where known[id] != p { out[id] = p }
        return out
    }
}
