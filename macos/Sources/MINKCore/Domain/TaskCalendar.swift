import Foundation

/// Task calendar views, derived only from tasks' due dates and times (no separate
/// calendar storage). Pure functions, so the calendar and its figures are testable.
public enum TaskCalendar {
    /// Six full weeks, including leading and trailing days.
    public static func monthGrid(_ key: String, startsSunday: Bool = false) -> [String] {
        let start = weekStart(Dates.monthStart(key), startsSunday: startsSunday)
        return (0..<42).map { Dates.addDays(start, $0) }
    }

    public static func weekDays(_ key: String, startsSunday: Bool = false) -> [String] {
        let start = weekStart(key, startsSunday: startsSunday)
        return (0..<7).map { Dates.addDays(start, $0) }
    }

    private static func weekStart(_ key: String, startsSunday: Bool) -> String {
        let offset = startsSunday ? Dates.weekday(key) : (Dates.weekday(key) + 6) % 7
        return Dates.addDays(key, -offset)
    }

    /// Tasks due on a day: timed ones by time, then untimed, each keeping the user's order.
    public static func tasks(on day: String, in tasks: [TaskItem]) -> [TaskItem] {
        let due = tasks.filter { $0.dueDate == day }
        let timed = due.filter { $0.dueTime != nil }.sorted { ($0.dueTime!, $0.position) < ($1.dueTime!, $1.position) }
        return timed + due.filter { $0.dueTime == nil }
    }

    /// day → tasks, for a set of days (one pass over the tasks).
    public static func byDay(_ tasks: [TaskItem], days: [String]) -> [String: [TaskItem]] {
        let wanted = Set(days)
        var out: [String: [TaskItem]] = [:]
        for t in tasks { if let d = t.dueDate, wanted.contains(d) { out[d, default: []].append(t) } }
        for (d, list) in out { out[d] = Self.tasks(on: d, in: list) }
        return out
    }

    public struct Summary: Equatable, Sendable {
        /// Tasks due in the range that are done / not done.
        public var completed: Int
        public var pending: Int
        /// Not done and past due (any date up to now, not only the range).
        public var overdue: Int
        /// completed / (completed + pending) in the range; nil when nothing is due.
        public var rate: Double?
        /// Not done, due in the next 7 days starting today (today included unless overdue).
        public var upcoming: [TaskItem]
    }

    public static func summary(_ tasks: [TaskItem], range: [String], today: String, nowClock: String) -> Summary {
        let inRange = Set(range)
        let due = tasks.filter { $0.dueDate.map(inRange.contains) ?? false }
        let completed = due.filter(\.isDone).count
        let pending = due.count - completed
        let overdue = tasks.filter { TaskRules.isOverdue($0, today: today, nowClock: nowClock) }.count
        let end = Dates.addDays(today, 6)
        let upcoming = tasks
            .filter { !$0.isDone && ($0.dueDate ?? "") >= today && ($0.dueDate ?? "") <= end && !TaskRules.isOverdue($0, today: today, nowClock: nowClock) }
            .sorted { ($0.dueDate!, $0.dueTime ?? "99:99", $0.position) < ($1.dueDate!, $1.dueTime ?? "99:99", $1.position) }
        return Summary(completed: completed, pending: pending, overdue: overdue,
                       rate: due.isEmpty ? nil : Double(completed) / Double(due.count), upcoming: upcoming)
    }

    /// Minutes since midnight for "HH:MM".
    public static func minutes(_ time: String) -> Int {
        let p = time.split(separator: ":").compactMap { Int($0) }
        return p.count == 2 ? p[0] * 60 + p[1] : 0
    }

    /// "HH:MM" for a minute of the day, snapped to `step` minutes and kept within the day.
    public static func time(minutes: Int, step: Int = 15) -> String {
        let step = min(1440, max(1, step))
        let snapped = min(max(0, minutes), 1439) / step * step
        return String(format: "%02d:%02d", snapped / 60, snapped % 60)
    }
}
