import Foundation

/// Short factual observations, ported from `src/lib/insights.js` / `Insights.kt`.
public enum Insights {
    static func plural(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }

    public struct Item: Sendable, Identifiable { public var id: String; public var kind: String; public var text: String }
    public struct Summary: Sendable { public var headline: String; public var detail: String; public var items: [Item] }

    static func trend(_ w: Stats.WeekComparison) -> (text: String, direction: String)? {
        guard let delta = w.delta else { return nil }
        let points = Int((delta * 100 + 0.5).rounded(.down))
        if points >= 3 { return ("This week is up \(points) points on last week.", "up") }
        if points <= -3 { return ("This week is \(-points) points behind last week.", "down") }
        return ("You’re holding steady with last week.", "flat")
    }

    /// One line for the habit progress card.
    public static func today(_ habits: [Habit], _ c: Completions, today: String, week: Stats.WeekComparison) -> String {
        if habits.isEmpty { return "Add a habit to start tracking your day." }
        let due = Stats.applicable(habits, c, today)
        if due.isEmpty { return "Nothing scheduled today. Enjoy the rest day." }
        let done = Stats.countCompletedOn(habits, c, today)
        if done == due.count { return due.count == 1 ? "Done for today. Nicely kept." : "All \(due.count) habits done. A complete day." }
        let atRisk = due.filter { c[$0.id]?.contains(today) != true }
            .map { ($0, Stats.streaks($0, c, today: today).current) }
            .max { $0.1 < $1.1 }
        if let atRisk, atRisk.1 >= 3 { return "\(atRisk.0.name) is on a \(atRisk.1)-day streak. Keep it going today." }
        if let t = trend(week), t.direction != "flat" { return t.text }
        return done == 0 ? "\(plural(due.count, "habit")) lined up for today." : "\(done) done, \(due.count - done) to go."
    }

    public static func summary(_ habits: [Habit], _ c: Completions, today: String, week: Stats.WeekComparison, monthKeys: [String]) -> Summary {
        if habits.isEmpty { return Summary(headline: "Add a habit to begin.", detail: "Insights appear once you start checking in.", items: []) }
        let recent = Stats.overallProgress(habits, c, Dates.recentDays(today, 14))
        var items = [Item(id: "today", kind: "today", text: describeToday(habits, c, today))]
        if let s = strongestDay(habits, c, week, today) { items.append(Item(id: "strongest", kind: "strongest", text: s)) }
        if let t = trend(week) { items.append(Item(id: "trend", kind: "trend-\(t.direction)", text: t.text)) }
        let leaders = Stats.streakLeaders(habits, c, today: today)
        if leaders.current.value >= 3, let h = leaders.current.habit {
            items.append(Item(id: "streak", kind: "streak", text: "\(h.name) is on a \(leaders.current.value)-day streak."))
        }
        if let f = focus(habits, c, monthKeys) { items.append(Item(id: "focus", kind: "focus", text: f)) }
        let rate = recent.rate
        let headline: String
        if rate == nil || rate == 0 { headline = "A fresh page." }
        else if rate! >= 0.8 { headline = "You’re remarkably consistent." }
        else if rate! >= 0.6 { headline = "You’re building consistency." }
        else if rate! >= 0.35 { headline = "Momentum is forming." }
        else { headline = "Small steps still count." }
        let detail = recent.done == 0 ? "No check-ins in the last 14 days yet." : "\(Stats.toPercent(rate)!)% of possible check-ins over the last 14 days."
        return Summary(headline: headline, detail: detail, items: items)
    }

    static func describeToday(_ habits: [Habit], _ c: Completions, _ today: String) -> String {
        let total = Stats.applicable(habits, c, today).count
        let done = Stats.countCompletedOn(habits, c, today)
        if total == 0 { return "No habits are scheduled today." }
        if done == total { return total == 1 ? "You completed your habit today." : "You completed all \(total) habits today." }
        if done == 0 { return "Nothing checked off yet today — \(plural(total, "habit")) to go." }
        return "You completed \(done) of \(total) habits today."
    }

    static func strongestDay(_ habits: [Habit], _ c: Completions, _ w: Stats.WeekComparison, _ today: String) -> String? {
        guard w.thisKeys.count >= 2 else { return nil }
        let counts = w.thisKeys.map { ($0, Stats.countCompletedOn(habits, c, $0)) }
        var top = counts[0]
        for d in counts.dropFirst() where d.1 > top.1 { top = d }
        if top.1 == 0 || counts.allSatisfy({ $0.1 == top.1 }) { return nil }
        if top.0 == today { return "Today is your strongest day this week so far." }
        return "Your strongest day this week was \(Dates.formatWeekdayLong(top.0))."
    }

    static func focus(_ habits: [Habit], _ c: Completions, _ monthKeys: [String]) -> String? {
        guard habits.count >= 2, monthKeys.count >= 3 else { return nil }
        // Stable sort, like Kotlin's sortedBy.
        let ranked = habits.enumerated().map { ($0.element, Stats.habitProgress($0.element, c, monthKeys).rate ?? 0, $0.offset) }
            .sorted { $0.1 != $1.1 ? $0.1 < $1.1 : $0.2 < $1.2 }
        let lowest = ranked.first!
        if lowest.1 >= 0.6 || lowest.1 == ranked.last!.1 { return nil }
        return "\(lowest.0.name) has the most room to grow this month, at \(Stats.toPercent(lowest.1)!)%."
    }
}
