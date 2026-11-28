import MINKCore
import SwiftUI

/// The same figures from the same rules as the web and Android apps (Insights screens).
struct InsightsData: Sendable {
    var todayDone = 0, todayDue = 0
    var week: Stats.WeekComparison
    var current: Stats.Leader, best: Stats.Leader
    var monthName: String
    var perHabit: [(Habit, HabitProgress, Streaks)]
    var chart: [Stats.DayPoint]
    var perfect: Int
    var bestWeek: Stats.WeekRate?
    var bestDay: Stats.BestDay
    var summary: Insights.Summary

    static func compute(_ habits: [Habit], _ c: Completions, today: String) -> InsightsData {
        let monthKeys = Stats.eligibleKeys(Dates.monthDays(today), today: today)
        let week = Stats.weekComparison(habits, c, today: today)
        let leaders = Stats.streakLeaders(habits, c, today: today)
        return InsightsData(
            todayDone: Stats.countCompletedOn(habits, c, today), todayDue: Stats.applicable(habits, c, today).count,
            week: week, current: leaders.current, best: leaders.best, monthName: Dates.formatMonthName(today),
            perHabit: habits.map { ($0, Stats.habitProgress($0, c, monthKeys), Stats.streaks($0, c, today: today)) },
            chart: Stats.dailySeries(habits, c, Dates.recentDays(today, 7)),
            perfect: Stats.countPerfectDays(habits, c, monthKeys, today: today),
            bestWeek: Stats.bestWeek(habits, c, today: today, count: 8),
            bestDay: Stats.bestDay(habits, c, today: today, count: 30),
            summary: Insights.summary(habits, c, today: today, week: week, monthKeys: monthKeys))
    }
}

struct InsightsView: View {
    @Environment(AppModel.self) private var model
    /// Heavier figures are computed only while this page is open.
    let active: Bool
    @State private var data: InsightsData?

    private struct Inputs: Equatable { var habits: [Habit]; var completions: Completions; var today: String; var active: Bool }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                PageHeader(title: "Insights", caption: "Your progress")
                if model.habits.isEmpty {
                    Card(padding: 0) { EmptyLine(symbol: "chart.bar", text: "Add a habit and check in for a few days. Your progress will appear here.") }
                } else if let d = data {
                    content(d)
                } else {
                    ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(30)
                }
            }
            .padding(.top, 16).padding(.horizontal, 12).padding(.bottom, 24)
        }
        .task(id: Inputs(habits: model.habits, completions: model.completions, today: model.today, active: active)) {
            guard active else { return }
            let habits = model.habits, c = model.completions, today = model.today
            let result = await Task.detached(priority: .userInitiated) { InsightsData.compute(habits, c, today: today) }.value
            if !Task.isCancelled { withAnimation(.smooth(duration: 0.25)) { data = result } }
        }
    }

    @ViewBuilder private func content(_ d: InsightsData) -> some View {
        let days = { (n: Int) in n == 1 ? "day" : "days" }
        let delta = d.week.delta.map { Int(($0 * 100).rounded()) }
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
            Tile(symbol: "checkmark.circle", label: "Today", value: Stats.toPercent(d.todayDue > 0 ? Double(d.todayDone) / Double(d.todayDue) : nil).map(String.init), unit: "%",
                 caption: d.todayDue > 0 ? "\(d.todayDone) of \(d.todayDue) done" : "Nothing scheduled")
            Tile(symbol: "chart.bar", label: "This week", value: Stats.toPercent(d.week.thisWeek.rate).map(String.init), unit: "%",
                 caption: delta.map { $0 == 0 ? "Same as last week" : "\($0 > 0 ? "+" : "−")\(abs($0)) vs last week" } ?? "\(d.week.thisWeek.done) check-ins",
                 trendDown: (delta ?? 0) < 0)
            Tile(symbol: "flame", label: "Current streak", value: String(d.current.value), unit: days(d.current.value), caption: d.current.habit?.name ?? "Check in to start one")
            Tile(symbol: "trophy", label: "Longest streak", value: String(d.best.value), unit: days(d.best.value), caption: d.best.habit?.name ?? "Nothing recorded yet")
        }

        Card {
            VStack(alignment: .leading, spacing: 8) {
                Text("Last 7 days").font(.system(size: 13, weight: .semibold))
                WeekChart(points: d.chart, today: model.today)
            }
        }

        Card {
            VStack(alignment: .leading, spacing: 10) {
                Text("\(d.monthName) consistency").font(.system(size: 13, weight: .semibold))
                ForEach(d.perHabit, id: \.0.id) { habit, progress, streak in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            HabitBadge(habit: habit, size: 18)
                            Text(habit.name).lineLimit(1)
                            Spacer()
                            Text(Stats.toPercent(progress.rate).map { "\($0)%" } ?? "—").font(.system(size: 12, weight: .semibold)).monospacedDigit()
                        }
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Mink.track)
                                Capsule().fill(Mink.habit(habit.color)).frame(width: g.size.width * (progress.rate ?? 0))
                            }
                        }
                        .frame(height: 5)
                        Text("\(progress.done)/\(progress.total) days · streak \(streak.current) · best \(streak.best)").font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }

        SectionHeader("Personal bests")
        Card(padding: 4) {
            VStack(spacing: 0) {
                if let h = d.best.habit { BestRow(title: "Longest streak", detail: h.name, value: "\(d.best.value) \(days(d.best.value))") }
                if let w = d.bestWeek { BestRow(title: "Best week", detail: Dates.formatWeekRange(w.start), value: "\(Stats.toPercent(w.progress.rate) ?? 0)%") }
                if let key = d.bestDay.key { BestRow(title: "Best day", detail: Dates.formatFullDate(key), value: "\(d.bestDay.done)/\(d.bestDay.total)") }
                BestRow(title: "Perfect days in \(d.monthName)", detail: "Every scheduled habit done", value: "\(d.perfect)")
            }
        }

        Card {
            VStack(alignment: .leading, spacing: 6) {
                Text(d.summary.headline).font(.system(size: 14, weight: .semibold))
                Text(d.summary.detail).font(.system(size: 12)).foregroundStyle(.secondary)
                ForEach(d.summary.items) { item in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: symbol(item.kind)).font(.system(size: 10)).foregroundStyle(.tint)
                        Text(item.text).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private func symbol(_ kind: String) -> String {
        switch kind {
        case "streak": "flame"
        case "trend-up": "arrow.up.right"
        case "trend-down": "arrow.down.right"
        case "focus": "scope"
        case "strongest": "star"
        default: "circle.fill"
        }
    }
}

private struct Tile: View {
    let symbol: String, label: String, value: String?, unit: String, caption: String
    var trendDown = false
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(label, systemImage: symbol).labelStyle(CompactLabel()).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
            HStack(alignment: .lastTextBaseline, spacing: 3) {
                Text(value ?? "—").font(.system(size: 22, weight: .bold)).monospacedDigit().contentTransition(.numericText())
                if value != nil { Text(unit).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary) }
            }
            Text(caption).font(.system(size: 10)).foregroundStyle(trendDown ? AnyShapeStyle(Mink.danger) : AnyShapeStyle(.secondary)).lineLimit(1)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Mink.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

private struct BestRow: View {
    let title: String, detail: String, value: String
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 12))
                Text(detail).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Text(value).font(.system(size: 13, weight: .semibold)).monospacedDigit()
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}

/// Seven bars, today highlighted. Plain shapes: no charting framework to load.
private struct WeekChart: View {
    let points: [Stats.DayPoint]
    let today: String
    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            ForEach(points) { p in
                let rate = p.total > 0 ? Double(p.done) / Double(p.total) : 0
                VStack(spacing: 4) {
                    ZStack(alignment: .bottom) {
                        Capsule().fill(Mink.track)
                        Capsule().fill(p.key == today ? AnyShapeStyle(.tint) : AnyShapeStyle(.tint.opacity(0.5)))
                            .frame(height: max(4, 70 * rate))
                    }
                    .frame(height: 70)
                    Text(p.key == today ? "Today" : Dates.formatWeekdayShort(p.key)).font(.system(size: 9)).foregroundStyle(.secondary).fixedSize()
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Dates.formatWeekdayLong(p.key))
                .accessibilityValue("\(p.done) of \(p.total) done")
            }
        }
    }
}
