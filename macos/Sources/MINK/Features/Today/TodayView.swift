import MINKCore
import SwiftUI

/// What needs doing today, and nothing else: the date, a compact progress line, today's
/// pending tasks and today's habits, with quick add.
struct PanelTodayPage: View {
    let expanded: Bool
    @Environment(AppModel.self) private var model
    @State private var lingering = Lingering()
    @State private var editing: String?

    var body: some View {
        let today = model.today
        let showsTasks = model.settings.sections.showsTasks
        let showsHabits = model.settings.sections.showsHabits
        let todays = TaskRules.todays(model.tasks, today: today)
        let pending = lingering.pending(todays)
        let scope = pending.map(\.id)
        let open = todays.filter { !$0.isDone }.count
        let due = Stats.applicable(model.habits, model.completions, today)
        let doneHabits = due.filter { model.isDone($0.id, today) }.count
        let names = Dictionary(uniqueKeysWithValues: model.lists.map { ($0.id, $0.displayName) })

        let layout = expanded ? AnyLayout(HStackLayout(alignment: .top, spacing: 16)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if model.prefs.todaySummary {
                    PageHeader(title: Dates.formatWeekdayLong(today), caption: Dates.formatMonthDay(today) + ", " + today.prefix(4)) {
                        if showsHabits && !due.isEmpty {
                            Ring(value: Double(doneHabits) / Double(due.count), size: 26, line: 3.5)
                                .accessibilityLabel("\(doneHabits) of \(due.count) habits done")
                        }
                    }
                    summary(open: open, totalTasks: todays.count, done: doneHabits, due: due.count, showsTasks: showsTasks, showsHabits: showsHabits)
                }

                layout {
                    if showsTasks {
                        VStack(alignment: .leading, spacing: 8) {
                            QuickAdd(placeholder: "Add a task for today", page: .today) { name in
                                model.quickAddToday(name, target: .panel)
                            }
                            SectionHeader("Tasks")
                            TaskSelectionBar(scope: scope)
                            if pending.isEmpty {
                                Card(padding: 0) {
                                    EmptyLine(symbol: "sun.max", text: todays.isEmpty ? "Nothing due today." : "All caught up for today.")
                                }
                            } else {
                                LazyVStack(spacing: 4) {
                                    ForEach(pending) { task in
                                        TaskRowView(task: task, listName: task.listId.flatMap { names[$0] } ?? "General",
                                                    lingering: lingering, editing: $editing, todayImplied: true, selectionScope: scope)
                                            .transition(.asymmetric(insertion: .opacity.combined(with: .move(edge: .top)), removal: .opacity))
                                    }
                                }
                                .taskSelectionKeyboard(scope: scope)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if showsHabits {
                        VStack(alignment: .leading, spacing: 8) {
                            SectionHeader("Habits")
                            if model.habits.isEmpty {
                                Card(padding: 0) { EmptyLine(symbol: "leaf", text: "Add a habit on the Habits page to start tracking your day.") }
                            } else if due.isEmpty {
                                Card(padding: 0) { EmptyLine(symbol: "moon.zzz", text: "Nothing scheduled today. Enjoy the rest day.") }
                            } else {
                                VStack(spacing: 4) {
                                    ForEach(due) { habit in TodayHabitRow(habit: habit) }
                                }
                            }
                        }
                        .frame(idealWidth: expanded && showsTasks ? 360 : nil, maxWidth: .infinity, alignment: .leading)
                    }
                }
                FocusModule()
                TodayCalendarEvents(scope: .todayPanel)
            }
            .padding(.top, 16).padding(.horizontal, 12).padding(.bottom, 24)
            .animation(.smooth(duration: 0.3), value: pending.map(\.id))
        }
        .scrollIndicators(.automatic)
    }

    private func summary(open: Int, totalTasks: Int, done: Int, due: Int, showsTasks: Bool, showsHabits: Bool) -> some View {
        var parts: [String] = []
        if showsTasks { parts.append(open == 0 ? (totalTasks == 0 ? "No tasks today" : "All tasks done") : "\(open) task\(open == 1 ? "" : "s") to do") }
        if showsHabits && due > 0 { parts.append("\(done) of \(due) habits done") }
        return Text(parts.joined(separator: "  ·  "))
            .font(.system(size: 12)).foregroundStyle(.secondary)
            .padding(.horizontal, 4)
            .contentTransition(.numericText())
            .animation(.smooth, value: parts)
    }
}

struct TodayHabitRow: View {
    @Environment(AppModel.self) private var model
    let habit: Habit
    @State private var hover = false

    var body: some View {
        let today = model.today
        let done = model.isDone(habit.id, today)
        let streak = Stats.currentStreak(model.completions[habit.id], today: today, schedule: habit.schedule)
        Button {
            model.setCheckIn(habit.id, day: today, done: !done)
        } label: {
            HStack(spacing: 10) {
                HabitBadge(habit: habit)
                Text(habit.name).foregroundStyle(done ? .secondary : .primary).lineLimit(1)
                Spacer(minLength: 6)
                if streak > 1 {
                    Label("\(streak)", systemImage: "flame").labelStyle(CompactLabel())
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                        .accessibilityLabel("\(streak)-day streak")
                }
                CheckCircle(done: done, tint: Mink.habit(habit.color), size: 20)
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(hover ? Mink.cardHover : Mink.card, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .accessibilityLabel(habit.name)
        .accessibilityValue(done ? "Done" : "Not done")
        .accessibilityHint(done ? "Mark not done" : "Mark done")
    }
}
