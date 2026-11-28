import MINKCore
import SwiftUI

struct HabitHeatmapView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accentTokens) private var accent
    @State private var period = HabitHeatmap.Period.calendarYear
    @State private var year: Int?
    @State private var habitID: String?
    @State private var cells: [HabitHeatmap.Day] = []
    @State private var detail: HabitHeatmap.Day?
    let jump: (String) -> Void

    private struct Input: Equatable, Sendable {
        let habits: [Habit]
        let completions: Completions
        let selected: String?
        let period: HabitHeatmap.Period
        let year: Int
        let today: String
    }

    private var thisYear: Int { Int(model.today.prefix(4)) ?? Calendar.current.component(.year, from: .now) }

    var body: some View {
        let current = year ?? thisYear
        let input = Input(habits: model.habits, completions: model.completions, selected: habitID,
                          period: period, year: current, today: model.today)
        VStack(alignment: .leading, spacing: 9) {
            Text("Yearly Activity").font(.headline).accessibilityAddTraits(.isHeader)
            ViewThatFits(in: .horizontal) {
                HStack { selectors }
                VStack(alignment: .leading) { selectors }
            }
            if period == .calendarYear {
                HStack {
                    Button { year = current - 1 } label: { Image(systemName: "chevron.left") }
                        .disabled(current <= 1).accessibilityLabel("Previous year")
                    Text(current, format: .number.grouping(.never)).monospacedDigit()
                    Button { year = current + 1 } label: { Image(systemName: "chevron.right") }
                        .disabled(current >= thisYear).accessibilityLabel("Next year")
                    if current != thisYear { Button("Current Year") { year = thisYear }.buttonStyle(.borderless) }
                }.controlSize(.small)
            }
            chart
            let completed = cells.reduce(0) { $0 + $1.progress.done }
            let eligible = cells.reduce(0) { $0 + $1.progress.total }
            if eligible > 0 {
                Text("\(completed) of \(eligible) eligible occurrences · \(Stats.toPercent(Double(completed) / Double(eligible)) ?? 0)%")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text("No eligible occurrences in this period.").font(.caption).foregroundStyle(.secondary)
            }
            if let habit = model.habits.first(where: { $0.id == habitID }) {
                let streaks = Stats.streaks(habit, model.completions, today: model.today)
                Text("Current streak \(streaks.current) · Longest streak \(streaks.best)")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .task(id: input) {
            let data = await Task.detached(priority: .utility) {
                let days = HabitHeatmap.days(period: input.period, year: input.year, today: input.today)
                return HabitHeatmap.series(habits: input.habits, completions: input.completions,
                                           selected: input.selected, today: input.today, days: days)
            }.value
            if !Task.isCancelled { cells = data }
        }
        .onAppear { period = model.prefs.habitHeatmapPeriod }
        .popover(item: $detail) { day in details(day) }
    }

    @ViewBuilder private var selectors: some View {
        Picker("Period", selection: $period) {
            ForEach(HabitHeatmap.Period.allCases) { p in Text(p.rawValue).tag(p) }
        }
        Picker("Habit", selection: $habitID) {
            Text("All Habits").tag(String?.none)
            ForEach(model.habits) { habit in Text(habit.name).tag(Optional(habit.id)) }
        }
    }

    private var tint: Color {
        model.habits.first { $0.id == habitID }.map { Mink.habit($0.color) } ?? accent.base
    }

    private var chart: some View {
        let weeks = HabitHeatmap.weeks(cells)
        return VStack(alignment: .leading, spacing: 5) {
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 3) {
                    VStack(alignment: .leading, spacing: 3) {
                        Color.clear.frame(height: 18)
                        ForEach(Array(["Mon", "", "Wed", "", "Fri", "", "Sun"].enumerated()), id: \.offset) { _, label in
                            Text(label).font(.system(size: 9)).foregroundStyle(.secondary).frame(height: 14)
                        }
                    }
                    LazyHStack(spacing: 3) {
                        ForEach(weeks.indices, id: \.self) { week in
                            VStack(spacing: 3) {
                                let month = weeks[week].compactMap { $0 }.first { Dates.dayOfMonth($0.key) == 1 }
                                let label = month.map { String(Dates.formatMonthName($0.key).prefix(3)) } ?? ""
                                Text(label).font(.system(size: 9)).foregroundStyle(.secondary)
                                    .fixedSize().frame(width: 14, height: 18, alignment: .leading)
                                ForEach(0..<7, id: \.self) { weekday in
                                    if let day = weeks[week][weekday] { cell(day) }
                                    else { Color.clear.frame(width: 14, height: 14) }
                                }
                            }
                        }
                    }
                }
                .padding(.vertical, 4)
            }
            HStack(spacing: 6) {
                Text("Less")
                ForEach(0..<5, id: \.self) { n in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(n == 0 ? W.fill : tint.opacity(Double(n) / 4))
                        .frame(width: 12, height: 12)
                }
                Text("More")
                if habitID != nil {
                    Label("Skipped", systemImage: "arrow.uturn.forward")
                    Label("Paused", systemImage: "pause")
                }
            }
            .font(.caption2).foregroundStyle(.secondary)
            .accessibilityElement(children: .combine)
        }
    }

    private func cell(_ day: HabitHeatmap.Day) -> some View {
        let rate = day.progress.rate
        let fill = day.future ? Color.clear : rate.map { $0 == 0 ? W.fill : tint.opacity(0.25 + 0.75 * $0) } ?? W.surfaceMuted
        return Button { detail = day } label: {
            RoundedRectangle(cornerRadius: 3)
                .fill(fill)
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(W.border, lineWidth: day.future || rate == nil ? 0.75 : 0))
                .overlay {
                    if let symbol = day.occurrence?.symbol, day.occurrence != .completed {
                        Image(systemName: symbol).font(.system(size: 7, weight: .semibold)).foregroundStyle(.secondary)
                    }
                }
                .frame(width: 14, height: 14)
        }
        .buttonStyle(.plain)
        .help(description(day))
        .accessibilityLabel(description(day))
    }

    private func description(_ day: HabitHeatmap.Day) -> String {
        let state = day.future ? "Future" : day.occurrence?.label ?? (day.progress.total == 0
            ? "No eligible occurrences" : "\(day.progress.done) of \(day.progress.total) complete")
        return Dates.formatFullDate(day.key) + ", " + state
    }

    private func details(_ day: HabitHeatmap.Day) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(Dates.formatFullDate(day.key)).font(.headline)
            ForEach(model.habits.filter { habitID == nil || $0.id == habitID }) { habit in
                let occurrence = Stats.occurrence(habit, model.completions, day.key, today: model.today)
                if habitID != nil || occurrence.eligible || occurrence == .paused || habit.exceptions.skips[day.key] != nil {
                    VStack(alignment: .leading, spacing: 2) {
                        LabeledContent(habit.name, value: occurrence.label)
                        if case .skipped(let note) = occurrence, let note {
                            Text(note).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            if day.progress.total == 0 && habitID == nil { Text(day.future ? "Future" : "No eligible habits").foregroundStyle(.secondary) }
            Button("Go to Tracking Date") { detail = nil; jump(day.key) }
        }
        .frame(idealWidth: 270)
        .padding(15)
    }
}
