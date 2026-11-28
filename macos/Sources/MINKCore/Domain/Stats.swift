import Foundation

/// Habit schedules and statistics: a direct port of `src/lib/schedule.js`,
/// `src/lib/stats.js` and Android's `Stats.kt`, so all three apps show the same
/// figures for the same data.
public enum Schedule {
    /// Any input → sorted 1–6 weekdays, or nil for every day / nothing usable.
    public static func normalize(_ days: [Int]?) -> [Int]? {
        guard let days else { return nil }
        let clean = Array(Set(days.filter { (0...6).contains($0) })).sorted()
        return clean.isEmpty || clean.count == 7 ? nil : clean
    }

    public static func days(_ s: [Int]?) -> [Int] { s ?? [0, 1, 2, 3, 4, 5, 6] }

    public static func isScheduled(_ s: [Int]?, _ key: String) -> Bool {
        guard let s else { return true }
        return s.contains(Dates.weekday(key))
    }

    /// Monday-first order for display.
    public static let weekdays: [(Int, String)] = [(1, "Monday"), (2, "Tuesday"), (3, "Wednesday"), (4, "Thursday"), (5, "Friday"), (6, "Saturday"), (0, "Sunday")]

    public static func describe(_ s: [Int]?) -> String {
        guard let s else { return "Every day" }
        if s == [1, 2, 3, 4, 5] { return "Weekdays" }
        if s == [0, 6] { return "Weekends" }
        return weekdays.filter { s.contains($0.0) }.map { String($0.1.prefix(3)) }.joined(separator: ", ")
    }
}

public struct HabitProgress: Equatable, Sendable {
    public var done: Int
    public var total: Int
    public var rate: Double? { total > 0 ? Double(done) / Double(total) : nil }
    public init(_ done: Int, _ total: Int) { self.done = done; self.total = total }
}

public struct Streaks: Equatable, Sendable {
    public var current: Int
    public var best: Int
}

public enum Stats {
    public static func isCompleted(_ c: Completions, _ habitId: String, _ key: String) -> Bool { c[habitId]?.contains(key) == true }

    public static func eligibleKeys(_ keys: [String], today: String) -> [String] { keys.filter { $0 <= today } }

    /// Creation date, else (legacy data) the first check-in; nil means "always".
    public static func trackingStart(_ h: Habit, _ c: Completions) -> String? { h.createdOn ?? c[h.id]?.min() }

    public static func occurrence(_ h: Habit, _ c: Completions, _ key: String, today: String) -> HabitOccurrence {
        if key > today { return .future }
        if isCompleted(c, h.id, key) { return .completed }
        if let start = trackingStart(h, c), key < start { return .unavailable }
        if !Schedule.isScheduled(h.schedule, key) { return .notScheduled }
        if let skipped = h.exceptions.skips[key] { return .skipped(skipped.note) }
        if h.exceptions.pause(on: key) != nil { return .paused }
        return .incomplete
    }

    public static func isApplicable(_ h: Habit, _ c: Completions, _ key: String) -> Bool {
        guard Schedule.isScheduled(h.schedule, key),
              isCompleted(c, h.id, key) || !h.exceptions.isNeutral(key) else { return false }
        guard let start = trackingStart(h, c) else { return true }
        return key >= start
    }

    public static func applicable(_ habits: [Habit], _ c: Completions, _ key: String) -> [Habit] {
        habits.filter { isApplicable($0, c, key) }
    }

    public static func countCompletedOn(_ habits: [Habit], _ c: Completions, _ key: String) -> Int {
        applicable(habits, c, key).filter { isCompleted(c, $0.id, key) }.count
    }

    public static func habitProgress(_ h: Habit, _ c: Completions, _ keys: [String]) -> HabitProgress {
        let start = trackingStart(h, c)
        let keys = keys.filter {
            (start == nil || $0 >= start!) && Schedule.isScheduled(h.schedule, $0) &&
            (isCompleted(c, h.id, $0) || !h.exceptions.isNeutral($0))
        }
        return HabitProgress(keys.filter { isCompleted(c, h.id, $0) }.count, keys.count)
    }

    public static func overallProgress(_ habits: [Habit], _ c: Completions, _ keys: [String]) -> HabitProgress {
        var done = 0, total = 0
        for h in habits {
            let p = habitProgress(h, c, keys)
            done += p.done
            total += p.total
        }
        return HabitProgress(done, total)
    }

    /// The calendar's shade for a day: every habit scheduled that weekday, plus off-schedule check-ins.
    public static func calendarDay(_ habits: [Habit], _ c: Completions, _ key: String) -> HabitProgress {
        var done = 0, total = 0
        for h in habits {
            let checked = isCompleted(c, h.id, key)
            if !checked && !isApplicable(h, c, key) { continue }
            total += 1
            if checked { done += 1 }
        }
        return HabitProgress(done, total)
    }

    public static func currentStreak(_ record: Set<String>?, today: String, schedule: [Int]?, exceptions: HabitExceptions = .init()) -> Int {
        guard let record, let first = record.min() else { return 0 }
        var streak = 0
        var n = Dates.number(today)
        let firstN = Dates.number(first)
        let todayN = n
        while n >= firstN {
            let key = Dates.key(n)
            if Schedule.isScheduled(schedule, key) {
                if record.contains(key) { streak += 1 }
                else if n != todayN && !exceptions.isNeutral(key) { break }
            }
            n -= 1
        }
        return streak
    }

    public static func bestStreak(_ record: Set<String>?, schedule: [Int]?, exceptions: HabitExceptions = .init()) -> Int {
        guard let record, let first = record.min(), let last = record.max() else { return 0 }
        var best = 0, run = 0
        for n in Dates.number(first)...Dates.number(last) {
            let key = Dates.key(n)
            guard Schedule.isScheduled(schedule, key) else { continue }
            if record.contains(key) { run += 1 }
            else if !exceptions.isNeutral(key) { run = 0 }
            best = max(best, run)
        }
        return best
    }

    public static func streaks(_ h: Habit, _ c: Completions, today: String) -> Streaks {
        let r = c[h.id]
        return Streaks(current: currentStreak(r, today: today, schedule: h.schedule, exceptions: h.exceptions),
                       best: bestStreak(r, schedule: h.schedule, exceptions: h.exceptions))
    }

    public struct Leader: Sendable { public var habit: Habit?; public var value: Int }

    public static func streakLeaders(_ habits: [Habit], _ c: Completions, today: String) -> (current: Leader, best: Leader) {
        var cur = Leader(habit: nil, value: 0), best = Leader(habit: nil, value: 0)
        for h in habits {
            let s = streaks(h, c, today: today)
            if s.current > cur.value { cur = Leader(habit: h, value: s.current) }
            if s.best > best.value { best = Leader(habit: h, value: s.best) }
        }
        return (cur, best)
    }

    public struct WeekComparison: Sendable {
        public var thisKeys: [String]
        public var thisWeek: HabitProgress
        public var previousWeek: HabitProgress
        public var hasPrevious: Bool
        public var delta: Double?
    }

    public static func weekComparison(_ habits: [Habit], _ c: Completions, today: String) -> WeekComparison {
        let start = Dates.weekStart(today)
        let thisKeys = Dates.range(start, today)
        let prevKeys = Dates.range(Dates.addDays(start, -7), Dates.addDays(start, -1))
        let thisWeek = overallProgress(habits, c, thisKeys)
        let prev = overallProgress(habits, c, prevKeys)
        let hasPrevious = prev.done > 0
        let delta: Double? = hasPrevious && thisWeek.rate != nil ? thisWeek.rate! - prev.rate! : nil
        return WeekComparison(thisKeys: thisKeys, thisWeek: thisWeek, previousWeek: prev, hasPrevious: hasPrevious, delta: delta)
    }

    /// Math.round semantics (half up), like the other apps.
    public static func toPercent(_ rate: Double?) -> Int? { rate.map { Int((($0 * 100) + 0.5).rounded(.down)) } }

    public static func countPerfectDays(_ habits: [Habit], _ c: Completions, _ keys: [String], today: String?) -> Int {
        Set(keys).filter { key in
            if let today, key > today { return false }
            let a = applicable(habits, c, key)
            return !a.isEmpty && a.allSatisfy { isCompleted(c, $0.id, key) }
        }.count
    }

    public struct WeekRate: Sendable { public var start: String; public var progress: HabitProgress }

    public static func weeklyRates(_ habits: [Habit], _ c: Completions, today: String, count: Int) -> [WeekRate] {
        let current = Dates.weekStart(today)
        return (0..<count).map { i in
            let start = Dates.addDays(current, (i - count + 1) * 7)
            let end = i == count - 1 ? today : Dates.addDays(start, 6)
            return WeekRate(start: start, progress: overallProgress(habits, c, Dates.range(start, end)))
        }
    }

    public static func bestWeek(_ habits: [Habit], _ c: Completions, today: String, count: Int = 8) -> WeekRate? {
        var best: WeekRate?
        for w in weeklyRates(habits, c, today: today, count: count) where w.progress.total > 0 && w.progress.done > 0 {
            if best == nil || w.progress.rate! > best!.progress.rate! { best = w }
        }
        return best
    }

    public struct BestDay: Sendable { public var key: String?; public var done: Int; public var total: Int }

    public static func bestDay(_ habits: [Habit], _ c: Completions, today: String, count: Int = 30) -> BestDay {
        var best = BestDay(key: nil, done: 0, total: 0)
        for offset in stride(from: count - 1, through: 0, by: -1) {
            let key = Dates.addDays(today, -offset)
            let a = applicable(habits, c, key)
            let done = a.filter { isCompleted(c, $0.id, key) }.count
            if done > best.done { best = BestDay(key: key, done: done, total: a.count) }
        }
        return best
    }

    public struct DayPoint: Sendable, Identifiable {
        public var key: String; public var done: Int; public var total: Int
        public var id: String { key }
    }

    public static func dailySeries(_ habits: [Habit], _ c: Completions, _ days: [String]) -> [DayPoint] {
        days.map { key in
            let a = applicable(habits, c, key)
            return DayPoint(key: key, done: a.filter { isCompleted(c, $0.id, key) }.count, total: a.count)
        }
    }
}
