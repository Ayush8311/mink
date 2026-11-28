import Foundation

public enum HabitHeatmap {
    public enum Period: String, CaseIterable, Codable, Identifiable, Sendable {
        case calendarYear = "Calendar Year", rolling = "Last 365 Days"
        public var id: Self { self }
    }

    public struct Day: Identifiable, Equatable, Sendable {
        public var key: String
        public var progress: HabitProgress
        public var occurrence: HabitOccurrence?
        public var future: Bool
        public var id: String { key }
    }

    public static func days(period: Period, year: Int, today: String) -> [String] {
        switch period {
        case .rolling: return Dates.range(Dates.addDays(today, -364), today)
        case .calendarYear:
            guard (1...9999).contains(year) else { return [] }
            let prefix = String(format: "%04d", year)
            return Dates.range(prefix + "-01-01", prefix + "-12-31")
        }
    }

    public static func series(habits: [Habit], completions: Completions, selected: String?, today: String, days: [String]) -> [Day] {
        let habits = habits.filter { selected == nil || $0.id == selected }.map { original in
            var habit = original
            habit.createdOn = Stats.trackingStart(habit, completions)
            return habit
        }
        let individual = selected == nil ? nil : habits.first
        return days.map { key in
            let future = key > today
            let eligible = future ? [] : Stats.applicable(habits, completions, key)
            let done = eligible.filter { Stats.isCompleted(completions, $0.id, key) }.count
            return Day(key: key, progress: .init(done, eligible.count),
                       occurrence: individual.map { Stats.occurrence($0, completions, key, today: today) },
                       future: future)
        }
    }

    public static func weeks(_ days: [Day]) -> [[Day?]] {
        guard let first = days.first else { return [] }
        let pad = (Dates.weekday(first.key) + 6) % 7
        var slots = Array<Day?>(repeating: nil, count: pad) + days.map(Optional.some)
        if slots.count % 7 != 0 { slots += Array(repeating: nil, count: 7 - slots.count % 7) }
        return stride(from: 0, to: slots.count, by: 7).map { Array(slots[$0..<($0 + 7)]) }
    }
}
