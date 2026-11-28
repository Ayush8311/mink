import MINKCore
import SwiftUI

struct TodayDashboardView: View {
    @Environment(AppModel.self) private var model
    @Environment(Shell.self) private var shell
    @State private var lingering = Lingering()
    @State private var editing: String?
    let mode: DashboardMode
    var active = true

    private var compact: Bool { mode == .compact }
    private var target: ComposerRequest.Target { mode == .window ? .window : .panel }
    private var eventScope: AppleCalendar.Scope { mode == .window ? .todayWindow : .todayPanel }
    private var layout: DashboardLayout { model.prefs.dashboardLayout(mode) }
    private var today: String { model.today }
    private var tasksEnabled: Bool { model.settings.sections.showsTasks }
    private var habitsEnabled: Bool { model.settings.sections.showsHabits }
    private var todaysTasks: [TaskItem] { TaskRules.todays(model.tasks, today: today) }
    private var events: [CalendarOccurrence] { model.appleCalendar.events(eventScope) }
    private var calendarRange: DateInterval? {
        guard active, (mode == .window || model.panelVisible || Config.isPreview), !Set(layout.visible).isDisjoint(with: [.appleEvents, .upNext, .timeline]) else { return nil }
        return CalendarOccurrence.range(today, through: Dates.addDays(today, 1))
    }

    var body: some View {
        let rows = layout.rows(wide: !compact)
        ScrollView {
            VStack(alignment: .leading, spacing: 13) {
                header
                FeatureGuideBanner(guide: .dashboard)
                if rows.isEmpty {
                    EmptyLine(symbol: "square.grid.2x2", text: "Use Customize Today to show modules.")
                }
                ForEach(rows, id: \.self) { row in
                    if row.count == 2 && tasksEnabled && habitsEnabled {
                        ViewThatFits(in: .horizontal) {
                            HStack(alignment: .top, spacing: 12) {
                                ForEach(row) { module in moduleView(module).frame(minWidth: 242, maxWidth: .infinity, alignment: .topLeading) }
                            }
                            VStack(alignment: .leading, spacing: 13) { ForEach(row) { moduleView($0) } }
                        }
                    } else {
                        ForEach(row) { moduleView($0) }
                    }
                }
            }
            .frame(maxWidth: mode == .window ? W.contentWidth : .infinity, alignment: .leading)
            .padding(mode == .window ? 24 : 12)
            .frame(maxWidth: .infinity)
        }
        .task(id: calendarRange) { model.appleCalendar.request(calendarRange, scope: eventScope) }
        .onDisappear { model.appleCalendar.request(nil, scope: eventScope) }
    }

    private var header: some View {
        HStack {
            Text(Dates.formatFullDate(today)).font(.headline).accessibilityAddTraits(.isHeader)
            Spacer()
            Button {
                model.dashboardSettingsMode = mode
                model.settingsCategory = .todayDashboard
                model.settingsCategoryOpen = true
                shell.navigateFromPalette(to: .settings, target: target)
            } label: {
                if compact { Image(systemName: "slider.horizontal.3") }
                else { Label("Customize Today", systemImage: "slider.horizontal.3") }
            }
            .buttonStyle(.borderless)
            .help("Customize Today")
            .accessibilityLabel("Customize Today")
        }
    }

    @ViewBuilder private func moduleView(_ module: TodayModule) -> some View {
        switch module {
        case .progress:
            section(module) { progress }
        case .upNext:
            SwiftUI.TimelineView(.periodic(from: .now, by: 60)) { clock in
                if let next = upNext(at: clock.date) { section(module) { agendaRow(next) } }
            }
        case .priorities:
            if tasksEnabled { section(module) { priorities } }
        case .tasks:
            if tasksEnabled { section(module) { taskList(lingering.pending(todaysTasks), quickAdd: true) } }
        case .habits:
            if habitsEnabled { section(module) { habits } }
        case .focus:
            FocusModule()
        case .overdue:
            if tasksEnabled {
                let items = model.tasks.filter { TaskRules.isOverdue($0, today: today, nowClock: model.nowClock) }
                if !items.isEmpty { section(module) { taskList(items, quickAdd: false) } }
            }
        case .appleEvents:
            let current = events.filter { $0.intersects(day: today) }
            if !current.isEmpty {
                section(module) { ForEach(current) { CalendarEventChip(event: $0) } }
            }
        case .timeline:
            let current = agenda.filter { $0.day == today || $0.event?.intersects(day: today) == true }
            if !current.isEmpty {
                section(module) {
                    ForEach(current.sorted { $0.start < $1.start }) { event in
                        HStack(alignment: .top, spacing: 7) {
                            Text(event.allDay ? "All day" : model.prefs.formatCalendarTime(TaskRules.clock(event.start)))
                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                .frame(width: 62, alignment: .leading)
                                .padding(.top, 3)
                            agendaRow(event)
                        }
                    }
                }
            }
        }
    }

    private func section<Content: View>(_ module: TodayModule, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Label(module.rawValue, systemImage: module.symbol).font(.headline).accessibilityAddTraits(.isHeader)
            content()
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Mink.card, in: RoundedRectangle(cornerRadius: 10))
    }

    private var progress: some View {
        let habits = Stats.applicable(model.habits, model.completions, today)
        let focused = model.recordedFocus(during: CalendarOccurrence.range(today, through: today))
        let goal = model.focus.options.dailyGoal
        return VStack(alignment: .leading, spacing: 6) {
            if tasksEnabled && !todaysTasks.isEmpty {
                progressLine("Tasks", done: todaysTasks.filter(\.isDone).count, total: todaysTasks.count)
            }
            if habitsEnabled && !habits.isEmpty {
                progressLine("Habits", done: habits.filter { model.isDone($0.id, today) }.count, total: habits.count)
            }
            if goal > 0 {
                progressLine("Focus minutes", done: Int(focused / 60), total: goal)
            }
            if (!tasksEnabled || todaysTasks.isEmpty) && (!habitsEnabled || habits.isEmpty) && goal == 0 {
                Text("No scheduled tasks, habits or focus goal today.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func progressLine(_ name: String, done: Int, total: Int) -> some View {
        ProgressView(value: Double(min(done, total)), total: Double(total)) {
            HStack {
                Text(name)
                Spacer()
                Text("\(done) / \(total)").monospacedDigit()
            }.font(.caption)
        }
    }

    private func taskList(_ tasks: [TaskItem], quickAdd: Bool) -> some View {
        let scope = tasks.map(\.id)
        return VStack(alignment: .leading, spacing: 6) {
            if quickAdd {
                QuickAdd(placeholder: "Add a task for today", page: .today) { model.quickAddToday($0, target: target) }
            }
            TaskSelectionBar(scope: scope)
            if tasks.isEmpty {
                EmptyLine(symbol: "sun.max", text: todaysTasks.isEmpty ? "Nothing due today." : "All caught up for today.")
            } else {
                LazyVStack(spacing: 4) {
                    ForEach(tasks) { task in row(task, scope: scope) }
                }
                .taskSelectionKeyboard(scope: scope)
            }
        }
    }

    private func row(_ task: TaskItem, scope: [String] = []) -> some View {
        let name = model.lists.first { $0.id == task.listId }?.displayName ?? "General"
        return TaskRowView(task: task, listName: name, lingering: lingering, editing: $editing,
                           todayImplied: true, selectionScope: scope)
    }

    private var priorities: some View {
        let tasks = Dictionary(uniqueKeysWithValues: model.tasks.map { ($0.id, $0) })
        let items = model.todayPriorities.compactMap { tasks[$0] }
        let choices = model.tasks.filter { !$0.isDone && !model.todayPriorities.contains($0.id) }
        return VStack(alignment: .leading, spacing: 5) {
            ForEach(items) { task in
                HStack(spacing: 4) {
                    row(task, scope: items.map(\.id))
                    Menu {
                        Button("Move Up") { model.changeTodayPriorities(.move(task.id, offset: -1)) }.disabled(items.first?.id == task.id)
                        Button("Move Down") { model.changeTodayPriorities(.move(task.id, offset: 1)) }.disabled(items.last?.id == task.id)
                        Button("Remove Priority") { model.changeTodayPriorities(.remove(task.id)) }
                    } label: { Image(systemName: "ellipsis").accessibilityLabel("Manage priority " + task.name) }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                }
            }
            if items.count < 3 {
                if choices.isEmpty {
                    if items.isEmpty { Text("Add a task to choose a priority.").font(.caption).foregroundStyle(.secondary) }
                } else {
                    Menu("Add Priority") {
                        ForEach(choices) { task in Button(task.name) { model.changeTodayPriorities(.add(task.id)) } }
                    }
                }
            }
        }
    }

    private var habits: some View {
        let visible = model.habits.filter { habit in
            switch Stats.occurrence(habit, model.completions, today, today: today) {
            case .completed, .incomplete, .skipped: return true
            default: return false
            }
        }
        return VStack(spacing: 4) {
            if visible.isEmpty {
                EmptyLine(symbol: "leaf", text: model.habits.isEmpty ? "Add a habit to start tracking." : "No habits due today.")
            } else {
                ForEach(visible) { habit in TodayHabitRow(habit: habit) }
            }
        }
    }

    private struct AgendaItem: Identifiable {
        var task: TaskItem?
        var event: CalendarOccurrence?
        let start: Date
        let end: Date
        let allDay: Bool
        var day: String { Dates.toKey(start) }
        var id: String { task.map { "task." + $0.id } ?? "calendar." + (event?.id ?? "") }
    }

    private var agenda: [AgendaItem] {
        let end = Dates.addDays(today, 1)
        let ranges = Dictionary(uniqueKeysWithValues: [today, end].compactMap { day in
            CalendarOccurrence.range(day, through: day).map { (day, $0) }
        })
        let tasks = tasksEnabled ? model.tasks.compactMap { task -> AgendaItem? in
            guard let day = task.dueDate, let range = ranges[day] else { return nil }
            guard let clock = task.dueTime else {
                return AgendaItem(task: task, start: range.start, end: range.end, allDay: true)
            }
            let minute = TaskCalendar.minutes(clock)
            guard let start = Calendar.current.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: range.start) else { return nil }
            let stop = start.addingTimeInterval(Double(task.timing.scheduledMinutes ?? 0) * 60)
            return AgendaItem(task: task, start: start, end: stop, allDay: false)
        } : []
        return tasks + events.map { AgendaItem(event: $0, start: $0.start, end: $0.end, allDay: $0.allDay) }
    }

    private func upNext(at now: Date) -> AgendaItem? {
        return agenda.filter { item in
            item.task?.isDone != true && (item.start >= now || item.end > now)
        }.min {
            ($0.allDay ? 1 : 0, $0.start, $0.id) < ($1.allDay ? 1 : 0, $1.start, $1.id)
        }
    }

    @ViewBuilder private func agendaRow(_ value: AgendaItem) -> some View {
        if let task = value.task { row(task) }
        else if let event = value.event { CalendarEventChip(event: event) }
    }
}
