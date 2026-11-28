import MINKCore
import SwiftUI
import UniformTypeIdentifiers

struct TaskDrag: Codable, Transferable {
    let id: String
    var selection: [String]? = nil

    static func taskIDs(_ payloads: [Self]) -> Set<String> {
        Set(payloads.flatMap { $0.selection ?? [$0.id] })
    }

    static let type = UTType(exportedAs: "com.ayush8311.mink.task", conformingTo: .data)
    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: type)
    }
}

private struct CalendarComposerTarget: EnvironmentKey {
    static let defaultValue: ComposerRequest.Target = .window
}

extension EnvironmentValues {
    var calendarComposerTarget: ComposerRequest.Target {
        get { self[CalendarComposerTarget.self] }
        set { self[CalendarComposerTarget.self] = newValue }
    }
}

struct WindowCalendarPage: View {
    @Environment(AppModel.self) private var model
    @Environment(Shell.self) private var shell
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("calendarMode") private var modeRaw = CalMode.month.rawValue
    var target: ComposerRequest.Target = .window
    var active = true
    static let calendarWidth: CGFloat = 490
    static let minimumWidth: CGFloat = calendarWidth + 240 + 16 + 32

    enum CalMode: String, CaseIterable {
        case month, week, day
        var label: String { rawValue.capitalized }
    }

    private var mode: CalMode { CalMode(rawValue: modeRaw) ?? .month }
    private var selected: String { model.calendarDay ?? model.today }
    private var selection: Binding<String> { Binding(get: { selected }, set: { day in go(day) }) }
    private var eventScope: AppleCalendar.Scope { target == .panel ? .taskPanel : .taskWindow }
    private var calendarRange: DateInterval? {
        let days = mode == .month ? TaskCalendar.monthGrid(selected, startsSunday: model.prefs.calendarStartsSunday) : visibleRange
        guard let first = days.first, let last = days.last else { return nil }
        return CalendarOccurrence.range(first, through: last)
    }
    private var motion: Animation? { reduceMotion ? nil : .smooth(duration: 0.24) }

    var body: some View {
        GeometryReader { geometry in
            let showCalendar = model.calendarVisible(in: target) && geometry.size.width >= Self.minimumWidth
            let events = model.appleCalendar.events(eventScope)
            let summary = TaskCalendar.summary(model.tasks, range: visibleRange, today: model.today, nowClock: model.nowClock)
            VStack(alignment: .leading, spacing: 12) {
                if target == .window {
                    HStack {
                        Button {
                            shell.setCalendarVisible(!showCalendar, target: target)
                        } label: {
                            Label(showCalendar ? "Hide Calendar" : "Show Calendar", systemImage: "calendar")
                        }
                        Spacer()
                        Button { model.composeNew(target, page: .tasks) } label: {
                            Label("New Task", systemImage: "plus")
                        }
                    }
                }
                if model.prefs.taskSummary {
                    if geometry.size.width >= 600 {
                        InsightStrip(summary: summary, rangeLabel: rangeLabel)
                    } else {
                        Text("\(summary.pending) pending · \(summary.completed) completed · \(summary.overdue) overdue")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                GeometryReader { columns in
                    HStack(alignment: .top, spacing: 16) {
                        if showCalendar {
                            ScrollView {
                                VStack(alignment: .leading, spacing: 12) {
                                    header
                                    switch mode {
                                    case .month:
                                        MonthTaskGrid(month: Dates.monthStart(selected), selected: selection, events: events) { _ in modeRaw = CalMode.day.rawValue }
                                    case .week:
                                        TimelineView(days: TaskCalendar.weekDays(selected, startsSunday: model.prefs.calendarStartsSunday), selected: selection, events: events, onOpenDay: { _ in modeRaw = CalMode.day.rawValue })
                                    case .day:
                                        TimelineView(days: [selected], selected: selection, events: events)
                                    }
                                    DayPanel(day: selected, upcoming: summary.upcoming, events: events, onSelect: { day in go(day) })
                                }
                            }
                            .frame(width: max(Self.calendarWidth, columns.size.width * 0.62))
                            .transition(.opacity)
                        }
                        TaskListCards()
                    }
                }
            }
            .padding(16)
            .animation(motion, value: showCalendar)
            .animation(motion, value: model.prefs.taskSummary)
            .task(id: showCalendar && active ? calendarRange : nil) {
                model.appleCalendar.request(showCalendar && active ? calendarRange : nil, scope: eventScope)
            }
            .onDisappear { model.appleCalendar.request(nil, scope: eventScope) }
            .onChange(of: geometry.size.width, initial: true) { old, new in
                if target == .window && active && (new == old || old >= Self.minimumWidth) && new < Self.minimumWidth {
                    model.prefs.calendarVisible = false
                }
            }
        }
        .environment(\.calendarComposerTarget, target)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(title).font(.title3.weight(.semibold)).lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            IconButton(symbol: "chevron.left", label: "Previous \(mode.rawValue)") { step(-1) }
            IconButton(symbol: "chevron.right", label: "Next \(mode.rawValue)") { step(1) }
            Button("Today") { go(model.today) }

            Picker("Calendar view", selection: $modeRaw) {
                ForEach(CalMode.allCases, id: \.rawValue) { Text($0.label).tag($0.rawValue) }
            }
            .labelsHidden().fixedSize()
        }
    }

    private var title: String {
        switch mode {
        case .month: Dates.formatMonthName(selected)
        case .week: Dates.formatWeekRange(visibleRange.first ?? selected)
        case .day: Dates.formatFullDate(selected).components(separatedBy: ", ").last ?? selected
        }
    }

    private var visibleRange: [String] {
        switch mode {
        case .month: Dates.monthDays(selected)
        case .week: TaskCalendar.weekDays(selected, startsSunday: model.prefs.calendarStartsSunday)
        case .day: [selected]
        }
    }
    private var rangeLabel: String {
        switch mode { case .month: "in \(Dates.formatMonthName(selected))"; case .week: "this week"; case .day: "this day" }
    }

    private func step(_ d: Int) {
        let next: String
        switch mode {
        case .month:
            let m = Dates.shiftMonth(selected, d)
            next = Dates.sameMonth(m, model.today) ? model.today : m
        case .week: next = Dates.addDays(selected, 7 * d)
        case .day: next = Dates.addDays(selected, d)
        }
        go(next)
    }

    private func go(_ day: String) {
        model.calendarDay = day
    }
}

// MARK: Insights strip

struct InsightStrip: View {
    let summary: TaskCalendar.Summary
    let rangeLabel: String
    @Environment(\.accentTokens) private var accent
    var body: some View {
        HStack(spacing: 0) {
            item("Completed", "\(summary.completed)", rangeLabel, symbol: "checkmark.circle", color: accent.base)
            item("Pending", "\(summary.pending)", rangeLabel, symbol: "circle", color: W.text2)
            item("Overdue", "\(summary.overdue)", "past due", symbol: "exclamationmark.circle", color: summary.overdue > 0 ? W.danger : W.text3)
            item("Completion", Stats.toPercent(summary.rate).map { "\($0)%" } ?? "—", rangeLabel, symbol: "chart.pie", color: accent.base)
            item("Upcoming", "\(summary.upcoming.count)", "next 7 days", symbol: "calendar.badge.clock", color: W.warm)
        }
        .padding(.vertical, 12)
        .webCard()
    }

    private func item(_ label: String, _ value: String, _ caption: String, symbol: String, color: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 14, weight: .medium)).foregroundStyle(color)
            VStack(alignment: .leading, spacing: 0) {
                Text(value).font(.system(size: 18, weight: .semibold, design: .rounded)).monospacedDigit().contentTransition(.numericText())
                Text(label).font(.system(size: 11)).foregroundStyle(W.text2).lineLimit(1)
            }
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(label + " " + caption)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label + " " + caption)
        .accessibilityValue(value)
    }
}

// MARK: Task chips (shared by all views)

/// A task on the calendar: priority bar, name, time; struck through when done, red when
/// overdue. Click opens the edit popup; drag to another day (or hour) to reschedule.
struct TaskChip: View {
    @Environment(\.calendarComposerTarget) private var composerTarget
    @Environment(AppModel.self) private var model
    let task: TaskItem
    var showTime = true
    var showDate = false
    var compact = true
    var showListBorder = true
    var selectionScope: [String] = []
    var blockHeight: CGFloat? = nil
    @State private var hover = false

    private var list: TaskList? { model.lists.first { $0.id == task.listId } }
    private var listBorder: Color { list?.color.map(Mink.habit) ?? W.borderStrong }

    var body: some View {
        let overdue = TaskRules.isOverdue(task, today: model.today, nowClock: model.nowClock)
        let bar = task.priority.map(W.priorityInk) ?? (overdue ? W.danger : Color.secondary.opacity(0.5))
        let status = task.isDone ? "Completed" : (overdue ? "Overdue" : "Not completed")
        let priority = task.priority.map { "\($0.label) priority" }
        let spokenValue = [status, task.dueTime.map(TaskRules.formatTime), priority].compactMap { $0 }.joined(separator: ", ")
        let selected = model.selectedTaskIDs.contains(task.id)
        let group = selected && !selectionScope.isEmpty ? model.selectedTaskIDs.intersection(selectionScope) : []
        return Button {
            let modifiers = NSApp.currentEvent?.modifierFlags ?? []
            if !selectionScope.isEmpty && (modifiers.contains(.command) || modifiers.contains(.shift)) {
                model.selectTask(task.id, in: selectionScope, extending: modifiers.contains(.shift))
            } else {
                if !selectionScope.isEmpty { model.selectTasks([task.id], scope: selectionScope) }
                else { model.clearTaskSelection() }
                model.compose(composerTarget, task: task)
            }
        } label: {
            HStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 1.5).fill(bar).frame(width: 3, height: compact ? 13 : 16)
                if task.isDone { Image(systemName: "checkmark").font(.system(size: 8, weight: .bold)).foregroundStyle(W.text3) }
                if showTime, let t = task.dueTime {
                    Text(model.prefs.formatCalendarTime(t)).font(.system(size: compact ? 10 : 11, weight: .medium)).monospacedDigit()
                        .foregroundStyle(overdue ? W.danger : W.text2)
                        .lineLimit(1).fixedSize()
                }
                if showDate, let date = task.dueDate {
                    Text(Dates.formatDueDate(date, today: model.today)).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
                if !compact, model.reminders(for: task.id, habit: false).enabled {
                    Image(systemName: "bell").font(.caption2).foregroundStyle(.secondary).accessibilityLabel("Reminders enabled")
                }
                Text(task.name).font(.system(size: compact ? 11 : 12, weight: .medium)).lineLimit(1)
                    .strikethrough(task.isDone).foregroundStyle(task.isDone ? W.text3 : (overdue ? W.danger : W.text))
                Spacer(minLength: 0)
                if !compact { SubtaskProgressLabel(subtasks: task.subtasks) }
            }
            .padding(.vertical, compact ? 2 : 5).padding(.trailing, 4)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: blockHeight, alignment: .topLeading)
            .background {
                let fill = showListBorder ? task.priority.map(W.prioritySoft) ?? W.fill : W.fill
                RoundedRectangle(cornerRadius: 5)
                    .fill(fill.opacity(task.isDone ? 0.4 : hover ? 1 : showListBorder ? 0.85 : 0.48))
            }
            .overlay {
                if selected { RoundedRectangle(cornerRadius: 5).strokeBorder(Color.accentColor, lineWidth: 2) }
                else if showListBorder { RoundedRectangle(cornerRadius: 5).strokeBorder(listBorder) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .draggable(TaskDrag(id: task.id, selection: group.count > 1 ? group.sorted() : nil)) {
            Text(group.count > 1 ? "\(task.name) and \(group.count - 1) more" : task.name).font(.system(size: 12, weight: .medium)).padding(.horizontal, 8).padding(.vertical, 4)
                .background(W.surface, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(listBorder))
                .shadow(color: .black.opacity(0.14), radius: 4, y: 2)
        }
        .background {
            if !selectionScope.isEmpty { TaskSelectionRegion(id: task.id, scope: selectionScope) }
        }
        .contextMenu {
            if group.count > 1 { BulkTaskActions(ids: group) }
            else { TaskCalendarMenu(task: task) }
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(tooltip(overdue))
        .accessibilityLabel(task.name + ", " + (list?.displayName ?? "General"))
        .accessibilityValue(spokenValue)
        .accessibilityHint("Opens the task. Drag to another day to reschedule.")
    }
}

extension TaskChip {
    func tooltip(_ overdue: Bool) -> String {
        var text = task.name
        if let t = task.dueTime { text += " · " + model.prefs.formatCalendarTime(t) }
        text += " · " + (list?.displayName ?? "General")
        if overdue { text += " (overdue)" }
        return text
    }
}

/// Rescheduling without dragging, plus the usual task actions.
struct TaskCalendarMenu: View {
    @Environment(\.calendarComposerTarget) private var composerTarget
    @Environment(AppModel.self) private var model
    let task: TaskItem
    var body: some View {
        Button("Edit…") { model.compose(composerTarget, task: task) }
        Button("Duplicate…") { model.duplicateTask(task, target: composerTarget) }
        TaskChecklistActions(task: task)
        AppleCalendarTaskAction(task: task)
        FocusTaskActions(task: task)
        Button(task.isDone ? "Mark as Not Done" : "Mark as Done") { model.setTaskDone(task.id, !task.isDone) }
        Menu("Reschedule") {
            let base = task.dueDate ?? model.today
            Button("Today") { model.postpone(task.id, to: model.today) }
            Button("Tomorrow") { model.postpone(task.id, to: Dates.addDays(model.today, 1)) }
            Button("One day later") { model.postpone(task.id, to: Dates.addDays(base, 1)) }
            Button("One week later") { model.postpone(task.id, to: Dates.addDays(base, 7)) }
            Button("Next Monday") { model.postpone(task.id, to: Dates.addDays(Dates.weekStart(model.today), 7)) }
            Divider()
            Button("Choose a date…") { model.compose(composerTarget, task: task) }
        }
        Menu("Move to List") {
            Button("General") { model.moveTask(task.id, toList: nil) }.disabled(task.listId == nil)
            ForEach(model.lists) { list in
                Button(list.displayName) { model.moveTask(task.id, toList: list.id) }.disabled(task.listId == list.id)
            }
        }
        Menu("Priority") {
            Button("None") {
                model.changeTasks([task.id], action: .priority(nil), title: "Changed task priority", symbol: "flag")
            }
            .disabled(task.priority == nil)
            ForEach(Priority.allCases) { priority in
                Button(priority.label) {
                    model.changeTasks([task.id], action: .priority(priority), title: "Changed task priority", symbol: "flag")
                }
                .disabled(task.priority == priority)
            }
        }
        Divider()
        Button("Delete", role: .destructive) { model.deleteTask(task.id) }
    }
}

// MARK: Month

struct MonthTaskGrid: View {
    @Environment(\.calendarComposerTarget) private var composerTarget
    @Environment(AppModel.self) private var model
    @Environment(\.accentTokens) private var accent
    let month: String
    @Binding var selected: String
    let events: [CalendarOccurrence]
    let onOpenDay: (String) -> Void
    @State private var target: String?

    var body: some View {
        let days = TaskCalendar.monthGrid(month, startsSunday: model.prefs.calendarStartsSunday)
        let external = CalendarOccurrence.index(events, by: days)
        let byDay = TaskCalendar.byDay(model.tasks, days: days)
        let scope = days.flatMap { (byDay[$0] ?? []).prefix(external[$0]?.isEmpty == false ? 2 : 3).map(\.id) }
        return VStack(alignment: .leading, spacing: 0) {
            TaskSelectionBar(scope: scope)
            HStack(spacing: 0) {
                ForEach(days.prefix(7).map(Dates.formatWeekdayShort), id: \.self) { d in
                    Text(d).font(.system(size: 11, weight: .semibold)).foregroundStyle(W.text3).frame(maxWidth: .infinity)
                }
            }
            .padding(.bottom, 6)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 0) {
                ForEach(days, id: \.self) { day in cell(day, tasks: byDay[day] ?? [], events: external[day] ?? [], scope: scope) }
            }
            .overlay(Rectangle().strokeBorder(W.border))
        }
        .taskSelectionKeyboard(scope: scope)
    }

    private func cell(_ day: String, tasks: [TaskItem], events: [CalendarOccurrence], scope: [String]) -> some View {
        let inMonth = Dates.sameMonth(day, month)
        let isToday = day == model.today
        let isSel = day == selected
        let shown = tasks.prefix(events.isEmpty ? 3 : 2)
        let hidden = tasks.count - shown.count + max(0, events.count - 1)
        return VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("\(Dates.dayOfMonth(day))")
                    .font(.system(size: 12, weight: isToday ? .bold : .medium)).monospacedDigit()
                    .foregroundStyle(isToday ? Color.white : (inMonth ? W.text : W.text3))
                    .frame(width: 22, height: 22)
                    .background(isToday ? accent.base : .clear, in: Circle())
                Spacer()
            }
            // Names only in month cells (times are in the tooltip, day panel and Week/Day).
            ForEach(Array(shown)) { t in TaskChip(task: t, showTime: false, selectionScope: scope) }
            if let event = events.first { CalendarEventChip(event: event, compact: true) }
            if hidden > 0 {
                Text("+\(hidden) more").font(.system(size: 10, weight: .medium)).foregroundStyle(W.text2).padding(.leading, 4)
            }
            Spacer(minLength: 0)
        }
        .padding(4)
        .frame(maxWidth: .infinity, minHeight: 104, maxHeight: 104, alignment: .top)
        .background(target == day ? accent.soft : (isSel ? accent.tint : (inMonth ? Color.clear : W.weekend)))
        .overlay(Rectangle().strokeBorder(W.border, lineWidth: 0.5))
        .overlay { if isSel { Rectangle().strokeBorder(accent.base, lineWidth: 1.5) } }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { selected = day; model.compose(composerTarget, date: day, listId: nil) }
        .onTapGesture { selected = day }
        .contextMenu {
            Button("New Task Here…") { selected = day; model.compose(composerTarget, date: day) }
            Button("Open Day View") { selected = day; onOpenDay(day) }
        }
        .dropDestination(for: TaskDrag.self) { ids, _ in
            let valid = TaskDrag.taskIDs(ids)
            guard !valid.isEmpty else { return false }
            model.changeTasks(valid, action: .schedule(.day(day)),
                              title: valid.count == 1 ? "Rescheduled task" : "Scheduled \(valid.count) tasks for \(Dates.formatFullDate(day))",
                              symbol: "calendar")
            selected = day
            target = nil
            return true
        } isTargeted: { on in target = on ? day : (target == day ? nil : target) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(Dates.formatFullDate(day)), \(tasks.count) task\(tasks.count == 1 ? "" : "s")")
        .accessibilityAddTraits(isSel ? [.isSelected] : [])
    }
}

// MARK: Week and Day (timeline)

/// Days as columns: untimed tasks in a strip on top, timed tasks placed by their time on
/// an hour grid. Dropping a task on an hour moves it to that day and time.
struct TimelineView: View {
    @Environment(\.calendarComposerTarget) private var composerTarget
    @Environment(AppModel.self) private var model
    @Environment(\.accentTokens) private var accent
    let days: [String]
    @Binding var selected: String
    let events: [CalendarOccurrence]
    var onOpenDay: (String) -> Void = { _ in }
    @State private var target: String?
    @State private var timeTarget: TimelineDropTarget?
    @State private var hoverSlot: TimelineDropTarget?
    @State private var showAllDay = false
    @State private var dragScroll = DragAutoscroll()
    private var scrollKey: String { String(describing: composerTarget) + (days.count == 1 ? ".day" : ".week") }
    static let hour: CGFloat = 44
    static let gutter: CGFloat = 52

    var body: some View {
        let byDay = TaskCalendar.byDay(model.tasks, days: days)
        let single = days.count == 1
        let external = CalendarOccurrence.index(events, by: days)
        let scope = days.flatMap { day in
            let tasks = byDay[day] ?? []
            let untimed = tasks.filter { $0.dueTime == nil }
            let limit = single ? (showAllDay ? untimed.count : 8) : 3
            return untimed.prefix(limit).map(\.id) + tasks.filter { $0.dueTime != nil }.map(\.id)
        }
        return VStack(spacing: 0) {
            TaskSelectionBar(scope: scope)
            // Day headers
            HStack(spacing: 0) {
                Color.clear.frame(width: Self.gutter, height: 1)
                ForEach(days, id: \.self) { day in
                    let isToday = day == model.today
                    Button { selected = day } label: {
                        VStack(spacing: 2) {
                            Text(Dates.formatWeekdayShort(day).uppercased()).font(.system(size: 10, weight: .semibold)).foregroundStyle(isToday ? accent.text : W.text3)
                            Text("\(Dates.dayOfMonth(day))").font(.system(size: 17, weight: .semibold)).monospacedDigit()
                                .foregroundStyle(isToday ? Color.white : W.text)
                                .frame(width: 30, height: 30).background(isToday ? accent.base : .clear, in: Circle())
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 4)
                        .background(day == selected && !single ? accent.tint : .clear, in: RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Dates.formatFullDate(day))
                }
            }
            // No time
            HStack(alignment: .top, spacing: 0) {
                Text("All-day").font(.system(size: 10)).foregroundStyle(W.text3).padding(.trailing, 6).frame(width: Self.gutter, alignment: .trailing).padding(.top, 4)
                ForEach(days, id: \.self) { day in
                    let untimed = (byDay[day] ?? []).filter { $0.dueTime == nil }
                    let limit = single ? (showAllDay ? untimed.count : 8) : 3
                    VStack(spacing: 2) {
                        ForEach(untimed.prefix(limit)) { t in TaskChip(task: t, showTime: false, compact: !single, selectionScope: scope) }
                        if untimed.count > limit {
                            Button("+\(untimed.count - limit) more") {
                                if single { showAllDay = true }
                                else { selected = day; onOpenDay(day) }
                            }
                                .buttonStyle(.plain).font(.system(size: 10, weight: .medium)).foregroundStyle(W.text2)
                                .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 4)
                        }
                        if single && showAllDay && untimed.count > 8 {
                            Button("Show fewer") { showAllDay = false }.buttonStyle(.borderless)
                        }
                        let allDay = (external[day] ?? []).filter(\.allDay)
                        ForEach(allDay.prefix(single ? allDay.count : 3)) { event in
                            CalendarEventChip(event: event, compact: !single)
                        }
                        if untimed.isEmpty && allDay.isEmpty { Color.clear.frame(height: 18) }
                    }
                    .padding(3)
                    .frame(maxWidth: .infinity, alignment: .top)
                    .background(target == "\(day)|none" ? accent.soft : .clear)
                    .overlay(alignment: .leading) { Rectangle().fill(W.border).frame(width: 0.5) }
                    .contextMenu {
                        Button("Create All-Day Task Here…") { model.compose(composerTarget, date: day) }
                    }
                    .dropDestination(for: TaskDrag.self) { ids, _ in
                        let valid = TaskDrag.taskIDs(ids)
                        if valid.count > 1, let anchor = ids.first?.id {
                            return previewDrop(valid, anchor: anchor, day: day, time: nil)
                        }
                        if let id = valid.first { model.moveTaskSchedule(id, to: .allDay(day)) }
                        if !valid.isEmpty { selected = day }
                        return !valid.isEmpty
                    } isTargeted: { on in
                        let key = "\(day)|none"
                        if on || target == key { target = on ? key : nil }
                    }
                }
            }
            .padding(.vertical, 4)
            .overlay(alignment: .bottom) { Rectangle().fill(W.borderStrong).frame(height: 1) }

            // Hours
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    ZStack(alignment: .topLeading) {
                        VStack(spacing: 0) {
                            ForEach(0..<24, id: \.self) { h in
                                HStack(spacing: 0) {
                                    Text(h == 0 ? "" : model.prefs.formatCalendarTime(String(format: "%02d:00", h)).replacingOccurrences(of: ":00", with: ""))
                                        .font(.system(size: 10)).foregroundStyle(W.text3)
                                        .frame(width: Self.gutter - 6, alignment: .trailing).padding(.trailing, 6)
                                        .offset(y: -6)
                                    Rectangle().fill(W.border).frame(height: 0.5).frame(maxHeight: .infinity, alignment: .top)
                                }
                                .frame(height: Self.hour).id(h)
                            }
                        }
                        .background {
                            GeometryReader { grid in
                                Color.clear.preference(key: TimelineOffset.self, value: grid.frame(in: .named(scrollKey)).minY)
                            }
                        }
                        .background(DragScrollProbe(driver: dragScroll))
                        HStack(spacing: 0) {
                            Color.clear.frame(width: Self.gutter, height: Self.hour * 24)
                            ForEach(days, id: \.self) { day in column(day, tasks: (byDay[day] ?? []).filter { $0.dueTime != nil }, events: (external[day] ?? []).filter { !$0.allDay }, wide: single, scope: scope) }
                        }
                    }
                }
                .frame(height: 520)
                .coordinateSpace(name: scrollKey)
                .onPreferenceChange(TimelineOffset.self) { offset in
                    if offset < 0 { model.timelineHours[scrollKey] = Int((-offset / Self.hour).rounded(.down)) }
                }
                .onAppear { proxy.scrollTo(model.timelineHours[scrollKey] ?? max(0, (Int(model.nowClock.prefix(2)) ?? 8) - 2), anchor: .top) }
                .onDisappear { dragScroll.stop() }
            }
        }
        .taskSelectionKeyboard(scope: scope)
    }

    private func column(_ day: String, tasks: [TaskItem], events: [CalendarOccurrence], wide: Bool, scope: [String]) -> some View {
        let content = timelineItems(day, tasks: tasks, events: events, wide: wide)
        let slots = content.map(\.slot)
        let items = Dictionary(uniqueKeysWithValues: content.map { ($0.slot.id, $0) })
        return ZStack(alignment: .topLeading) {
            Rectangle().fill(timeTarget?.day == day ? accent.soft.opacity(0.35) : (day == model.today ? accent.tint : .clear))
            if model.prefs.showCurrentTime && day == model.today {
                CurrentTimeMarker(day: day, hourHeight: Self.hour).zIndex(2)
            }
            if let proposal = timeTarget, proposal.day == day {
                Text(model.prefs.formatCalendarTime(proposal.time))
                    .font(.caption2.weight(.semibold)).monospacedDigit().lineLimit(1)
                    .padding(.horizontal, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(accent.soft, in: RoundedRectangle(cornerRadius: 4))
                    .overlay(alignment: .top) { Rectangle().fill(accent.base).frame(height: 1) }
                    .offset(y: CGFloat(TaskCalendar.minutes(proposal.time)) / 60 * Self.hour)
                    .allowsHitTesting(false)
                    .zIndex(1)
            }
            GeometryReader { geometry in
                ForEach(CalendarLaneLayout.positions(slots), id: \.id) { placement in
                    if let item = items[placement.id] {
                        let laneWidth = geometry.size.width / CGFloat(placement.laneCount)
                        Group {
                            if let task = item.task {
                                TaskChip(task: task, showTime: wide, compact: !wide, selectionScope: scope,
                                         blockHeight: task.timing.scheduledMinutes.map { _ in CGFloat(item.slot.end - item.slot.start) / 60 * Self.hour })
                            } else if let event = item.event {
                                CalendarEventChip(event: event, compact: !wide,
                                                  height: CGFloat(item.slot.end - item.slot.start) / 60 * Self.hour)
                            }
                        }
                        .frame(width: max(1, laneWidth - 2), alignment: .top)
                        .offset(x: laneWidth * CGFloat(placement.lane) + 1, y: CGFloat(item.slot.start) / 60 * Self.hour)
                    }
                }
            }

        }
        .frame(maxWidth: .infinity).frame(height: Self.hour * 24)
        .overlay(alignment: .leading) { Rectangle().fill(W.border).frame(width: 0.5) }
        .contentShape(Rectangle())
        .onTapGesture(count: 2, coordinateSpace: .local) { p in
            selected = day
            model.compose(composerTarget, date: day, time: TaskCalendar.time(minutes: Int(p.y / Self.hour * 60), step: model.prefs.calendarSnapMinutes), listId: nil)
        }
        .onTapGesture { selected = day }
        .onContinuousHover(coordinateSpace: .local) { phase in
            if case .active(let point) = phase {
                let slot = TaskCalendar.time(minutes: Int(point.y / Self.hour * 60), step: model.prefs.calendarSnapMinutes)
                let value = TimelineDropTarget(day: day, time: slot)
                if value != hoverSlot { hoverSlot = value }
            }
        }
        .contextMenu {
            let slot = hoverSlot?.day == day ? hoverSlot?.time : nil
            Button("Create Task Here…") { selected = day; model.compose(composerTarget, date: day, time: slot) }
            if days.count > 1 { Button("Open Day View") { selected = day; onOpenDay(day) } }
        }
        .onDrop(of: [TaskDrag.type], delegate: TimelineDropDelegate(day: day, hourHeight: Self.hour, snapMinutes: model.prefs.calendarSnapMinutes,
                                                                   proposal: $timeTarget,
                                                                   dragScroll: dragScroll) { drag, time in
            let ids = TaskDrag.taskIDs([drag])
            if ids.count > 1 && model.tasks.contains(where: { ids.contains($0.id) && ($0.dueDate == nil || $0.dueTime == nil) }) {
                _ = previewDrop(ids, anchor: drag.id, day: day, time: time)
                return
            }
            if ids.count > 1 {
                model.changeTasks(ids, action: .shiftSchedule(anchor: drag.id, day: day, time: time),
                                  title: "Rescheduled \(ids.count) tasks", symbol: "calendar")
            } else {
                model.moveTaskSchedule(drag.id, to: .timed(day: day, time: time))
            }
            selected = day
        })
        .accessibilityLabel("\(Dates.formatFullDate(day)) schedule")
    }

    private func previewDrop(_ ids: Set<String>, anchor: String, day: String, time: String?) -> Bool {
        let tasks = model.tasks.filter { ids.contains($0.id) }
        guard tasks.count == ids.count else { return false }
        let proposals = TaskCalendar.preview(tasks, anchor: anchor, day: day, time: time)
        guard proposals.count == tasks.count else { return false }
        model.calendarDropPreview = .init(proposals: proposals, target: composerTarget)
        return true
    }

    private struct TimelineItem {
        var task: TaskItem? = nil
        var event: CalendarOccurrence? = nil
        let slot: CalendarLaneLayout.Slot
    }

    private func timelineItems(_ day: String, tasks: [TaskItem], events: [CalendarOccurrence], wide: Bool) -> [TimelineItem] {
        let minimumMinutes = wide ? 36 : 26
        var result = tasks.compactMap { task -> TimelineItem? in
            guard let due = task.dueTime else { return nil }
            let minute = TaskCalendar.minutes(due)
            let end = min(1440, minute + max(minimumMinutes, task.timing.scheduledMinutes ?? 0))
            return TimelineItem(task: task, slot: .init(id: "task." + task.id, start: minute, end: end))
        }
        if let range = CalendarOccurrence.range(day, through: day) {
            result += events.map { event in
                let start = event.start <= range.start ? 0 : TaskCalendar.minutes(TaskRules.clock(event.start))
                let end = event.end >= range.end ? 1440 : TaskCalendar.minutes(TaskRules.clock(event.end))
                let visibleEnd = min(1440, max(start + minimumMinutes, end))
                return TimelineItem(event: event, slot: .init(id: "event." + event.id, start: start, end: visibleEnd))
            }
        }
        return result
    }

}

private struct TimelineOffset: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

private struct TimelineDropTarget: Equatable {
    let day: String
    let time: String
}

private struct TimelineDropDelegate: DropDelegate {
    let day: String
    let hourHeight: CGFloat
    let snapMinutes: Int
    @Binding var proposal: TimelineDropTarget?
    let dragScroll: DragAutoscroll
    let move: @MainActor @Sendable (TaskDrag, String) -> Void

    private func time(at point: CGPoint) -> String {
        TaskCalendar.time(minutes: Int(point.y / hourHeight * 60), step: snapMinutes)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        let location = info.location
        proposal = TimelineDropTarget(day: day, time: time(at: location))
        MainActor.assumeIsolated {
            var y = location.y
            let proposal = $proposal
            let day = day
            let hourHeight = hourHeight
            let snapMinutes = snapMinutes
            dragScroll.didScroll = { delta in
                y += delta
                let time = TaskCalendar.time(minutes: Int(y / hourHeight * 60), step: snapMinutes)
                proposal.wrappedValue = TimelineDropTarget(day: day, time: time)
            }
            dragScroll.enter(day)
        }
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        if proposal?.day == day { proposal = nil }
        MainActor.assumeIsolated { dragScroll.exit(day) }
    }

    func performDrop(info: DropInfo) -> Bool {
        proposal = nil
        MainActor.assumeIsolated { dragScroll.stop() }
        guard let provider = info.itemProviders(for: [TaskDrag.type]).first else { return false }
        let clock = time(at: info.location)
        let move = move
        provider.loadDataRepresentation(forTypeIdentifier: TaskDrag.type.identifier) { data, _ in
            guard let data, let drag = try? JSONDecoder().decode(TaskDrag.self, from: data) else { return }
            Task { @MainActor in move(drag, clock) }
        }
        return true
    }
}

// MARK: Selected day

struct DayPanel: View {
    @Environment(\.calendarComposerTarget) private var composerTarget
    @Environment(AppModel.self) private var model
    let day: String
    let upcoming: [TaskItem]
    let events: [CalendarOccurrence]
    let onSelect: (String) -> Void

    var body: some View {
        let tasks = TaskCalendar.tasks(on: day, in: model.tasks)
        let external = events.filter { $0.intersects(day: day) }
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(day == model.today ? "Today" : Dates.formatWeekdayLong(day)).font(.system(size: 15, weight: .semibold))
                        Text(Dates.formatFullDate(day).components(separatedBy: ", ").last ?? "").font(.system(size: 12)).foregroundStyle(W.text2)
                    }
                    Spacer()
                    Button { model.compose(composerTarget, date: day, listId: nil) } label: { Label("Add", systemImage: "plus") }
                        .buttonStyle(PillStyle(kind: .tertiary, small: true))
                        .help("New task on this day")
                }
                if tasks.isEmpty && external.isEmpty {
                    Text("No tasks. Double-click a day, or drag a task here from the calendar.").font(.system(size: 12)).foregroundStyle(W.text3)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    VStack(spacing: 4) {
                        ForEach(tasks) { t in DayTaskRow(task: t) }
                        ForEach(external) { event in CalendarEventChip(event: event) }
                    }
                }
            }
            .padding(16).webCard()

            if !upcoming.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Upcoming").font(.system(size: 13, weight: .semibold))
                    ForEach(upcoming.prefix(6)) { t in
                        Button { onSelect(t.dueDate!) } label: {
                            HStack(spacing: 8) {
                                Text(Dates.formatDueDate(t.dueDate!, today: model.today)).font(.system(size: 11, weight: .medium)).foregroundStyle(W.text2)
                                    .frame(width: 74, alignment: .leading)
                                Text(t.name).font(.system(size: 12)).lineLimit(1)
                                Spacer(minLength: 0)
                                if let time = t.dueTime { Text(TaskRules.formatTime(time)).font(.system(size: 11)).foregroundStyle(W.text3) }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(16).webCard()
            }
        }
    }
}

/// A task in the day panel: complete in place, click to open the popup.
struct DayTaskRow: View {
    @Environment(\.calendarComposerTarget) private var composerTarget
    @Environment(AppModel.self) private var model
    let task: TaskItem
    @State private var hover = false
    var body: some View {
        let overdue = TaskRules.isOverdue(task, today: model.today, nowClock: model.nowClock)
        HStack(spacing: 8) {
            Button { model.setTaskDone(task.id, !task.isDone) } label: { CheckCircle(done: task.isDone, size: 16) }
                .buttonStyle(.plain).accessibilityLabel(task.isDone ? "Mark not done" : "Mark done")
            VStack(alignment: .leading, spacing: 1) {
                Text(task.name).font(.system(size: 13)).strikethrough(task.isDone).foregroundStyle(task.isDone ? W.text3 : W.text).lineLimit(2)
                HStack(spacing: 6) {
                    if let t = task.dueTime { Text(model.prefs.formatCalendarTime(t)).foregroundStyle(overdue ? W.danger : W.text2) }
                    if overdue { Text("Overdue").foregroundStyle(W.danger) }
                    if let p = task.priority { Text(p.label).foregroundStyle(W.priorityInk(p)) }
                    Text(task.listId.flatMap { id in model.lists.first { $0.id == id }?.displayName } ?? "General").foregroundStyle(W.text3)
                }
                .font(.system(size: 11))
            }
            .contentShape(Rectangle())
            .onTapGesture { model.compose(composerTarget, task: task) }
            Spacer(minLength: 0)
        }
        .padding(6)
        .background(hover ? W.fill : .clear, in: RoundedRectangle(cornerRadius: 8))
        .onHover { hover = $0 }
        .draggable(TaskDrag(id: task.id))
        .contextMenu { TaskCalendarMenu(task: task) }
    }
}
