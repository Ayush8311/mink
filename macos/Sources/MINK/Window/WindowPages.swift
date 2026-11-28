import MINKCore
import SwiftUI

// MARK: Today

struct WindowTodayPage: View {
    @Environment(AppModel.self) private var model
    @State private var lingering = Lingering()
    @State private var editing: String?
    @State private var form: HabitFormTarget?

    var body: some View {
        let today = model.today
        let todays = TaskRules.todays(model.tasks, today: today)
        let pending = lingering.pending(todays)
        let scope = pending.map(\.id)
        let open = todays.filter { !$0.isDone }.count
        let due = Stats.applicable(model.habits, model.completions, today)
        let done = due.filter { model.isDone($0.id, today) }.count
        let names = Dictionary(uniqueKeysWithValues: model.lists.map { ($0.id, $0.displayName) })
        let week = Stats.weekComparison(model.habits, model.completions, today: today)
        let showsTasks = model.settings.sections.showsTasks
        let showsHabits = model.settings.sections.showsHabits

        WebPage {
            VStack(alignment: .leading, spacing: 24) {
                if model.prefs.todaySummary {
                    HStack(alignment: .center, spacing: 24) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(Dates.formatFullDate(today).uppercased()).font(.system(size: 12, weight: .semibold)).kerning(0.5).foregroundStyle(.tint)
                            Text("Make today count.").font(.system(size: 28, weight: .semibold)).kerning(-0.8).foregroundStyle(W.text)
                            if showsHabits {
                                Text(Insights.today(model.habits, model.completions, today: today, week: week)).font(.system(size: 14)).foregroundStyle(W.text2)
                            }
                        }
                        Spacer()
                        HStack(spacing: 24) {
                            if showsTasks { metric("Tasks to do", "\(open)", nil) }
                            if showsHabits { metric("Habits done", "\(done)", "/\(due.count)") }
                        }
                        if showsHabits { WebProgressRing(value: due.isEmpty ? nil : Double(done) / Double(due.count)) }
                    }
                    .padding(32).webCard()
                }

                HStack(alignment: .top, spacing: 24) {
                    if showsTasks {
                        VStack(alignment: .leading, spacing: 12) {
                            WebSectionTitle(title: "Tasks", subtitle: todays.isEmpty ? "Nothing due today" : "\(open) to do · \(todays.count - open) done")
                            QuickAdd(placeholder: "Add a task for today", page: .today) { model.quickAddToday($0, target: .window) }
                            TaskSelectionBar(scope: scope)
                            if pending.isEmpty {
                                EmptyLine(symbol: "sun.max", text: todays.isEmpty ? "Tasks from any list dated today show up here." : "All caught up for today.")
                            } else {
                                LazyVStack(spacing: 6) {
                                    ForEach(pending) { t in
                                        TaskRowView(task: t, listName: t.listId.flatMap { names[$0] } ?? "General", lingering: lingering, editing: $editing, todayImplied: true, selectionScope: scope)
                                    }
                                }
                                .taskSelectionKeyboard(scope: scope)
                            }
                        }
                        .padding(24).webCard()
                        .frame(maxWidth: .infinity, alignment: .top)
                    }
                    if showsHabits {
                        VStack(alignment: .leading, spacing: 12) {
                            WebSectionTitle(title: "Habits", subtitle: due.isEmpty ? "Nothing scheduled today" : "\(done) of \(due.count) done")
                            if model.habits.isEmpty {
                                WebEmptyState(symbol: "calendar.badge.plus", title: "Start with one habit", message: "Pick something small you want to do most days.") {
                                    Button { form = .new } label: { Label("Add a habit", systemImage: "plus") }.buttonStyle(PillStyle())
                                }
                            } else if due.isEmpty {
                                EmptyLine(symbol: "moon.zzz", text: "Nothing scheduled today. Enjoy the rest day.")
                            } else {
                                VStack(spacing: 2) {
                                    ForEach(due) { habit in WindowHabitTodayRow(habit: habit, onEdit: { form = .edit(habit.id) }) }
                                }
                            }
                        }
                        .padding(24).webCard()
                        .frame(maxWidth: .infinity, alignment: .top)
                    }
                }
                .animation(.smooth(duration: 0.3), value: pending.map(\.id))
                FocusModule()
                TodayCalendarEvents(scope: .todayWindow)
            }
        }
        .sheet(item: $form) { HabitFormSheet(target: $0, monthKey: model.today) { form = nil }.environment(model) }
    }

    private func metric(_ label: String, _ value: String, _ total: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 12)).foregroundStyle(W.text2)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value).font(.system(size: 22, weight: .semibold, design: .rounded)).contentTransition(.numericText())
                if let total { Text(total).font(.system(size: 15, weight: .medium)).foregroundStyle(W.text3) }
            }
            .animation(.smooth, value: value)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A habit on Today: icon, name, streak, and the website's check in the habit's colour.
struct WindowHabitTodayRow: View {
    @Environment(AppModel.self) private var model
    let habit: Habit
    let onEdit: () -> Void
    @State private var hover = false
    var body: some View {
        let today = model.today
        let done = model.isDone(habit.id, today)
        let streak = Stats.currentStreak(model.completions[habit.id], today: today, schedule: habit.schedule)
        HStack(spacing: 12) {
            WebHabitIcon(habit: habit, size: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(habit.name).font(.system(size: 14, weight: .medium)).foregroundStyle(W.text)
                Text(Schedule.describe(habit.schedule)).font(.system(size: 12)).foregroundStyle(W.text3)
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: onEdit)
            Spacer()
            if streak > 0 {
                Label("\(streak)", systemImage: "flame").labelStyle(CompactLabel()).font(.system(size: 12, weight: .medium)).foregroundStyle(W.warm)
                    .accessibilityLabel("\(streak)-day streak")
            }
            CompletionSquare(done: done, future: false, today: !done, size: 30, palette: HabitPalette.of(habit.color), label: habit.name) {
                model.setCheckIn(habit.id, day: today, done: !done)
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(hover ? W.fill : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onHover { hover = $0 }
    }
}

// MARK: Insights (InsightsSection.jsx)

struct WindowInsightsPage: View {
    @Environment(AppModel.self) private var model
    /// Inside the Calendar page: no page frame, title or task tiles (the calendar has its own).
    var embedded = false
    @State private var data: WebInsights?

    private struct Inputs: Equatable { var habits: [Habit]; var completions: Completions; var tasks: [TaskItem]; var today: String }

    var body: some View {
        Group {
            if embedded {
                VStack(alignment: .leading, spacing: 16) {
                    if let d = data { content(d) } else { ProgressView().frame(maxWidth: .infinity).padding(40) }
                }
            } else {
                WebPage {
                    VStack(alignment: .leading, spacing: 16) {
                        WebSectionTitle(title: "Insights", subtitle: "Calculated from your check-ins").padding(.horizontal, 4).padding(.top, 8)
                        if let d = data { content(d) } else { ProgressView().frame(maxWidth: .infinity).padding(40) }
                    }
                }
            }
        }
        .task(id: Inputs(habits: model.habits, completions: model.completions, tasks: model.tasks, today: model.today)) {
            let h = model.habits, c = model.completions, t = model.tasks, today = model.today
            let result = await Task.detached(priority: .userInitiated) { WebInsights.compute(h, c, t, today: today) }.value
            if !Task.isCancelled { withAnimation(.smooth(duration: 0.25)) { data = result } }
        }
    }

    @ViewBuilder private func content(_ d: WebInsights) -> some View {
        let hasHabits = !model.habits.isEmpty
        let dayWord = { (n: Int) in n == 1 ? "day" : "days" }
        let columns = [GridItem(.adaptive(minimum: 220), spacing: 16)]
        LazyVGrid(columns: columns, spacing: 16) {
            WebStatTile(symbol: "chart.bar", label: "This week", value: Stats.toPercent(d.week.thisWeek.rate).map(String.init), unit: "%",
                        trend: d.trend, caption: !hasHabits ? "No habits yet" : d.week.hasPrevious ? "vs last week" : "\(d.week.thisWeek.done) of \(d.week.thisWeek.total) check-ins")
            WebStatTile(symbol: "flame", label: "Current streak", value: hasHabits ? "\(d.current.value)" : nil, unit: dayWord(d.current.value),
                        caption: d.current.habit?.name ?? "Check in today to start one")
            WebStatTile(symbol: "trophy", label: "Best streak", value: hasHabits ? "\(d.best.value)" : nil, unit: dayWord(d.best.value),
                        caption: d.best.habit?.name ?? "Nothing recorded yet")
            WebStatTile(symbol: "calendar.badge.checkmark", label: "Completed in \(d.monthName)", value: hasHabits ? "\(d.month.done)" : nil,
                        unit: d.month.done == 1 ? "check-in" : "check-ins",
                        caption: d.month.rate == nil ? "No habits yet" : "\(Stats.toPercent(d.month.rate)!)% of \(d.month.total) possible")
        }
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Last 7 days").font(.system(size: 14, weight: .semibold))
                    Text(d.chartDone == 0 ? "No check-ins in the last seven days" : "\(d.chartDone) check-ins · \(Stats.toPercent(Double(d.chartDone) / Double(max(d.chartTotal, 1)))!)% complete")
                        .font(.system(size: 13)).foregroundStyle(W.text2)
                }
                if hasHabits {
                    WebWeekChart(points: d.chart, today: model.today, habitCount: model.habits.count)
                } else {
                    WebEmptyState(title: "No activity yet", message: "Your daily progress will appear here.") { EmptyView() }
                }
            }
            .padding(24).webCard()
            .frame(maxWidth: .infinity)
            .layoutPriority(7)

            WebSummaryCard(summary: d.summary).layoutPriority(5)
        }
        // Useful task figures (tasks have no history beyond retention, so only "now").
        if model.settings.sections.showsTasks && !embedded {
            HStack(spacing: 16) {
                WebStatTile(symbol: "checklist", label: "Open tasks", value: "\(d.openTasks)", unit: d.openTasks == 1 ? "task" : "tasks",
                            caption: d.dueToday > 0 ? "\(d.dueToday) due today" : "None due today")
                WebStatTile(symbol: "exclamationmark.circle", label: "Overdue", value: "\(d.overdue)", unit: d.overdue == 1 ? "task" : "tasks",
                            caption: d.overdue == 0 ? "Nothing overdue" : "Past their due date")
                WebStatTile(symbol: "checkmark.circle", label: "Completed this week", value: "\(d.completedThisWeek)", unit: d.completedThisWeek == 1 ? "task" : "tasks",
                            caption: "Since Monday")
            }
        }
    }
}

struct WebInsights: Sendable {
    var week: Stats.WeekComparison
    var current: Stats.Leader, best: Stats.Leader
    var month: HabitProgress
    var monthName: String
    var chart: [Stats.DayPoint]
    var chartDone: Int, chartTotal: Int
    var summary: Insights.Summary
    var openTasks: Int, dueToday: Int, overdue: Int, completedThisWeek: Int

    var trend: (String, String)? {
        guard let delta = week.delta else { return nil }
        let points = Int((delta * 100).rounded())
        if points == 0 { return ("flat", "Same as last week") }
        return (points > 0 ? "up" : "down", "\(points > 0 ? "+" : "−")\(abs(points)) pts")
    }

    static func compute(_ habits: [Habit], _ c: Completions, _ tasks: [TaskItem], today: String) -> WebInsights {
        let week = Stats.weekComparison(habits, c, today: today)
        let leaders = Stats.streakLeaders(habits, c, today: today)
        let monthKeys = Stats.eligibleKeys(Dates.monthDays(today), today: today)
        let chart = Stats.dailySeries(habits, c, Dates.recentDays(today, 7))
        let weekStart = Dates.date(Dates.weekStart(today))
        let startOfWeek = Calendar.current.startOfDay(for: weekStart).timeIntervalSince1970 * 1000
        let nowClock = TaskRules.clock(Date())
        return WebInsights(
            week: week, current: leaders.current, best: leaders.best,
            month: Stats.overallProgress(habits, c, monthKeys), monthName: Dates.formatMonthName(today),
            chart: chart, chartDone: chart.reduce(0) { $0 + $1.done }, chartTotal: chart.reduce(0) { $0 + $1.total },
            summary: Insights.summary(habits, c, today: today, week: week, monthKeys: monthKeys),
            openTasks: tasks.filter { !$0.isDone }.count,
            dueToday: tasks.filter { !$0.isDone && $0.dueDate == today }.count,
            overdue: tasks.filter { TaskRules.isOverdue($0, today: today, nowClock: nowClock) }.count,
            completedThisWeek: tasks.filter { ($0.completedAt ?? 0) >= Int64(startOfWeek) }.count)
    }
}

/// `StatTile.jsx`.
struct WebStatTile: View {
    let symbol: String, label: String, value: String?, unit: String
    var trend: (String, String)? = nil
    let caption: String
    @Environment(\.accentTokens) private var accent
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label { Text(label) } icon: { Image(systemName: symbol).foregroundStyle(accent.base) }
                .labelStyle(CompactLabel()).font(.system(size: 13, weight: .medium)).foregroundStyle(W.text2)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value ?? "—").font(.system(size: 28, weight: .semibold, design: .rounded)).kerning(-0.8)
                    .foregroundStyle(value == nil ? W.text3 : W.text).contentTransition(.numericText())
                if value != nil { Text(unit).font(.system(size: 15, weight: .medium)).foregroundStyle(W.text2) }
            }
            .padding(.top, 8)
            HStack(spacing: 6) {
                if let trend {
                    Text(trend.1).font(.system(size: 12, weight: .semibold)).monospacedDigit()
                        .padding(.horizontal, 7).padding(.vertical, 1)
                        .foregroundStyle(trend.0 == "up" ? accent.text : trend.0 == "down" ? W.warmText : W.text2)
                        .background(trend.0 == "up" ? accent.soft : trend.0 == "down" ? W.warmSoft : W.fill, in: Capsule())
                }
                Text(caption).font(.system(size: 13)).foregroundStyle(W.text3).lineLimit(1)
            }
            .frame(minHeight: 20)
        }
        .padding(24)
        .webCard()
        .accessibilityElement(children: .combine)
    }
}

/// `WeeklyActivityChart.jsx`: rounded bars on tracks, whole-number y ticks ending on the habit count.
struct WebWeekChart: View {
    let points: [Stats.DayPoint]
    let today: String
    let habitCount: Int
    @Environment(\.accentTokens) private var accent
    @State private var hovered: String?

    var body: some View {
        let maxValue = max(habitCount, 1)
        let step = (1...maxValue).first { maxValue % $0 == 0 && maxValue / $0 <= 4 } ?? maxValue
        let ticks = Array(stride(from: 0, through: maxValue, by: step))
        let height: CGFloat = 200
        HStack(alignment: .top, spacing: 8) {
            ZStack(alignment: .topTrailing) {
                ForEach(ticks, id: \.self) { t in
                    Text("\(t)").font(.system(size: 12)).foregroundStyle(W.text3)
                        .offset(y: height - height * CGFloat(t) / CGFloat(maxValue) - 7)
                }
            }
            .frame(width: 24, height: height, alignment: .topTrailing)
            VStack(spacing: 10) {
                ZStack(alignment: .bottom) {
                    ForEach(ticks, id: \.self) { t in
                        Rectangle().fill(W.border).frame(height: 1)
                            .offset(y: -height * CGFloat(t) / CGFloat(maxValue))
                    }
                    HStack(alignment: .bottom, spacing: 0) {
                        ForEach(points) { p in
                            ZStack(alignment: .bottom) {
                                RoundedRectangle(cornerRadius: 6).fill(W.fill.opacity(0.7))
                                RoundedRectangle(cornerRadius: 6).fill(p.key == today ? accent.base : accent.base.opacity(0.5))
                                    .frame(height: height * CGFloat(p.done) / CGFloat(maxValue))
                            }
                            .frame(maxWidth: 40)
                            .padding(.horizontal, 10)
                            .frame(maxWidth: .infinity)
                            .background(hovered == p.key ? W.fill.opacity(0.5) : .clear)
                            .onHover { hovered = $0 ? p.key : (hovered == p.key ? nil : hovered) }
                            .help("\(Dates.formatFullDate(p.key)): \(p.done) of \(p.total) habits")
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(Dates.formatWeekdayLong(p.key))
                            .accessibilityValue("\(p.done) of \(p.total) habits")
                        }
                    }
                }
                .frame(height: height)
                HStack(spacing: 0) {
                    ForEach(points) { p in
                        Text(p.key == today ? "Today" : Dates.formatWeekdayShort(p.key)).font(.system(size: 12)).foregroundStyle(W.text3)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .animation(.smooth(duration: 0.3), value: points.map(\.done))
    }
}

/// `InsightsPanel.jsx`.
struct WebSummaryCard: View {
    let summary: Insights.Summary
    @Environment(\.accentTokens) private var accent
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles").font(.system(size: 13)).foregroundStyle(accent.base)
                    .frame(width: 28, height: 28).background(accent.soft, in: RoundedRectangle(cornerRadius: 8))
                Text("Summary").font(.system(size: 14, weight: .semibold))
            }
            Text(summary.headline).font(.system(size: 17, weight: .semibold)).padding(.top, 4)
            Text(summary.detail).font(.system(size: 13)).foregroundStyle(W.text2)
            VStack(alignment: .leading, spacing: 10) {
                ForEach(summary.items) { item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: symbol(item.kind)).font(.system(size: 13)).foregroundStyle(accent.base)
                        Text(item.text).font(.system(size: 14)).foregroundStyle(W.text).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.top, 8)
        }
        .padding(24)
        .webCard()
        .frame(minWidth: 260, maxWidth: 420)
    }

    private func symbol(_ kind: String) -> String {
        switch kind {
        case "today": "checkmark.circle"
        case "strongest": "calendar"
        case "trend-up": "chart.line.uptrend.xyaxis"
        case "trend-down": "chart.line.downtrend.xyaxis"
        case "trend-flat": "minus"
        case "streak": "flame"
        case "focus": "target"
        default: "sparkles"
        }
    }
}
