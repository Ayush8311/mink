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

public struct TaskScheduleProposal: Sendable, Identifiable, Equatable {
    public var id: String
    public var title: String
    public var fromDay: String?
    public var fromTime: String?
    public var day: String
    public var time: String?
}

extension TaskCalendar {
    /// For a mixed selection, an untimed task other than the drag anchor becomes
    /// all-day. A timed anchor still displaces the other timed tasks as a group.
    public static func preview(_ tasks: [TaskItem], anchor: String, day: String, time: String?) -> [TaskScheduleProposal] {
        guard Dates.isDateKey(day), let item = tasks.first(where: { $0.id == anchor }),
              time.map(TaskRules.isTime) ?? true else { return [] }
        let displacement: Int?
        if let time, let fromDay = item.dueDate, let fromTime = item.dueTime {
            displacement = (Dates.number(day) - Dates.number(fromDay)) * 1440 + minutes(time) - minutes(fromTime)
        } else { displacement = nil }

        return tasks.map { task in
            let destination: (String, String?)
            if let time {
                if task.id == anchor { destination = (day, time) }
                else if let shift = displacement, let fromDay = task.dueDate, let fromTime = task.dueTime,
                        let moved = shifted(day: fromDay, time: fromTime, by: shift) {
                    destination = (moved.day, moved.time)
                } else { destination = (day, task.dueTime) }
            } else { destination = (day, nil) }
            return TaskScheduleProposal(id: task.id, title: task.name, fromDay: task.dueDate, fromTime: task.dueTime,
                                        day: destination.0, time: destination.1)
        }
    }

    static func shifted(day: String, time: String, by shift: Int) -> (day: String, time: String)? {
        let absolute = minutes(time) + shift
        let withinDay = (absolute % 1440 + 1440) % 1440
        let shiftedDay = Dates.addDays(day, (absolute - withinDay) / 1440)
        guard Dates.isDateKey(shiftedDay) else { return nil }
        return (shiftedDay, String(format: "%02d:%02d", withinDay / 60, withinDay % 60))
    }
}
