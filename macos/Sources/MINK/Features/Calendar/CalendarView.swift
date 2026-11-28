import MINKCore
import SwiftUI

/// A Monday-first month: each day shaded by the share of habits completed (the same
/// `calendarDay` rule as the other apps), dots for tasks due, and the chosen day's
/// record below, which can be corrected.
struct CalendarView: View {
    @Environment(AppModel.self) private var model
    @State private var month = Dates.monthStart(Dates.todayKey())
    @State private var selected = Dates.todayKey()
    @State private var forward = true
    @State private var lingering = Lingering()
    @State private var editing: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                PageHeader(title: Dates.formatMonthName(month), caption: String(month.prefix(4))) {
                    HStack(spacing: 2) {
                        IconButton(symbol: "chevron.left", label: "Previous month") { shift(-1) }
                        Button("Today") { go(to: model.today) }.buttonStyle(.borderless).controlSize(.small)
                            .disabled(selected == model.today && Dates.sameMonth(month, model.today))
                        IconButton(symbol: "chevron.right", label: "Next month") { shift(1) }
                    }
                }
                Card(padding: 10) {
                    MonthGrid(month: month, selected: $selected)
                        .id(month)
                        .transition(.asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                                                removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)))
                }
                .clipped()
                DayDetail(day: selected, lingering: lingering, editing: $editing)
            }
            .padding(.top, 16).padding(.horizontal, 12).padding(.bottom, 24)
        }
        .onChange(of: model.today) { old, new in
            // Midnight: follow today if the user was looking at it.
            if selected == old { go(to: new) }
        }
    }

    private func shift(_ delta: Int) {
        forward = delta > 0
        withAnimation(.smooth(duration: 0.32)) {
            month = Dates.shiftMonth(month, delta)
            selected = Dates.sameMonth(month, model.today) ? model.today : month
        }
    }

    private func go(to day: String) {
        forward = day >= month
        withAnimation(.smooth(duration: 0.32)) {
            month = Dates.monthStart(day)
            selected = day
        }
    }
}

struct MonthGrid: View {
    @Environment(AppModel.self) private var model
    let month: String
    @Binding var selected: String

    var body: some View {
        let days = Dates.monthDays(month)
        let lead = (Dates.weekday(month) + 6) % 7 // Monday-first
        let today = model.today
        let due = Set(model.tasks.filter { !$0.isDone }.compactMap(\.dueDate))
        let showsHabits = model.settings.sections.showsHabits
        let columns = Array(repeating: GridItem(.flexible(), spacing: 3), count: 7)

        LazyVGrid(columns: columns, spacing: 3) {
            ForEach(["M", "T", "W", "T", "F", "S", "S"].indices, id: \.self) { i in
                Text(["M", "T", "W", "T", "F", "S", "S"][i]).font(.system(size: 10, weight: .medium)).foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            ForEach(0..<lead, id: \.self) { _ in Color.clear.frame(height: 32) }
            ForEach(days, id: \.self) { day in
                let p = Stats.calendarDay(model.habits, model.completions, day)
                let rate = showsHabits && day <= today ? (p.rate ?? 0) : 0
                let isSel = day == selected
                Button { withAnimation(.smooth(duration: 0.2)) { selected = day } } label: {
                    VStack(spacing: 2) {
                        Text("\(Dates.dayOfMonth(day))")
                            .font(.system(size: 12, weight: day == today ? .bold : .regular))
                            .foregroundStyle(day > today ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.primary))
                        Circle().fill(due.contains(day) ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color.clear)).frame(width: 3, height: 3)
                    }
                    .frame(maxWidth: .infinity, minHeight: 32)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.tint.opacity(rate * 0.55)))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(isSel ? AnyShapeStyle(.tint) : (day == today ? AnyShapeStyle(.secondary.opacity(0.5)) : AnyShapeStyle(Color.clear)), lineWidth: isSel ? 1.5 : 1))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Dates.formatFullDate(day))
                .accessibilityValue(day > today ? "Upcoming" : (p.total > 0 ? "\(p.done) of \(p.total) habits done" : "No habits scheduled") + (due.contains(day) ? ", tasks due" : ""))
                .accessibilityAddTraits(isSel ? [.isSelected] : [])
            }
        }
    }
}

struct DayDetail: View {
    @Environment(AppModel.self) private var model
    let day: String
    var lingering: Lingering
    @Binding var editing: String?

    var body: some View {
        let today = model.today
        let future = day > today
        let p = Stats.calendarDay(model.habits, model.completions, day)
        let tasks = model.tasks.filter { $0.dueDate == day }
        let names = Dictionary(uniqueKeysWithValues: model.lists.map { ($0.id, $0.name) })

        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(day == today ? "Today" : Dates.formatFullDate(day)).font(.system(size: 15, weight: .semibold))
                Spacer()
                if model.settings.sections.showsHabits {
                    Text(future ? "Upcoming" : "\(p.done) of \(p.total) done").font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 4)

            if model.settings.sections.showsHabits && !model.habits.isEmpty {
                VStack(spacing: 2) {
                    ForEach(model.habits) { habit in
                        let done = model.isDone(habit.id, day)
                        let expected = Stats.isApplicable(habit, model.completions, day)
                        let start = Stats.trackingStart(habit, model.completions)
                        let status = future ? "Upcoming" : expected ? (done ? "Completed" : "Not completed")
                            : (done ? "Done · not scheduled" : (start != nil && day < start! ? "Before this habit started" : "Not scheduled"))
                        Button { model.setCheckIn(habit.id, day: day, done: !done) } label: {
                            HStack(spacing: 10) {
                                HabitBadge(habit: habit, size: 22)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(habit.name).lineLimit(1)
                                    Text(status).font(.system(size: 10)).foregroundStyle(.secondary)
                                }
                                Spacer()
                                CheckCircle(done: done, tint: Mink.habit(habit.color), size: 18).opacity(future ? 0.3 : 1)
                            }
                            .padding(.horizontal, 8).padding(.vertical, 5)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(future)
                        .opacity(expected || done || future ? 1 : 0.6)
                        .hoverRow()
                        .accessibilityLabel(habit.name).accessibilityValue(status)
                    }
                }
                .padding(4)
                .background(Mink.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                if !future { Text("Click a habit to correct this day’s record.").font(.caption).foregroundStyle(.tertiary).padding(.horizontal, 4) }
            }

            if model.settings.sections.showsTasks && !tasks.isEmpty {
                SectionHeader("Tasks due")
                VStack(spacing: 4) {
                    ForEach(tasks) { t in TaskRowView(task: t, listName: t.listId.flatMap { names[$0] }, lingering: lingering, editing: $editing) }
                }
            }
        }
    }
}
