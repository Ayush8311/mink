import MINKCore
import SwiftUI

/// The website's desktop Habits experience (`DesktopApp.jsx`): the monthly overview card
/// and the habit × day calendar card, sharing one focused date (`cursor`).
struct WindowHabitsPage: View {
    @Environment(AppModel.self) private var model
    private var cursor: String { model.habitWindowCursor }
    @State private var forward = true
    @State private var form: HabitFormTarget?
    @State private var reset = 0
    @State private var insightsExpanded = true

    var body: some View {
        @Bindable var local = model
        WebPage {
            if model.habits.isEmpty && model.loaded {
                VStack(spacing: 24) {
                    if model.prefs.habitSummary {
                        MonthlyOverviewCard(cursor: cursor, forward: forward, onShift: shiftMonth, onToday: { go(model.today); reset += 1 })
                    }
                    WebEmptyState(symbol: "calendar.badge.plus", title: "Start with one habit",
                                  message: "Pick something small you want to do most days. You can add more whenever you like.") {
                        Button { form = .new } label: { Label("Add a habit", systemImage: "plus") }.buttonStyle(PillStyle())
                    }
                    .webCard()
                }
            } else {
                VStack(spacing: 24) {
                    if model.prefs.habitSummary {
                        MonthlyOverviewCard(cursor: cursor, forward: forward, onShift: shiftMonth, onToday: { go(model.today); reset += 1 })
                    }
                    HabitCalendarCard(cursor: cursor, forward: forward, mode: $local.habitWindowMode, reset: reset,
                                      onShiftMonth: shiftMonth, onToday: { go(model.today); reset += 1 },
                                      onShiftWeek: { go(Dates.addDays(cursor, $0 * 7)) },
                                      onEdit: { form = .edit($0) }, onDuplicate: { form = .duplicate($0) }, onAdd: { form = .new })
                }
            }
            if model.prefs.showHabitInsights && !model.habits.isEmpty {
                DisclosureGroup("Habit Insights", isExpanded: $insightsExpanded) {
                    VStack(alignment: .leading, spacing: 12) {
                        if model.prefs.showHabitHeatmap { HabitHeatmapView(jump: go) }
                        WindowInsightsPage(embedded: true)
                    }
                    .padding(.top, 8)
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { form = .new } label: { Label("New habit", systemImage: "plus") }
                    .help(model.prefs.binding(for: .newHabit).map { "New habit  " + $0.display } ?? "New habit")
            }
        }
        .sheet(item: $form) { target in
            HabitFormSheet(target: target, monthKey: cursor) { form = nil }
                .environment(model)
        }
        .onChange(of: model.today) { old, new in if cursor == old { model.habitWindowCursor = new } }
        .onChange(of: model.habitDetailRequest, initial: true) { _, request in
            if let request, request.target == .window {
                model.habitDetailRequest = nil
                form = request.duplicate ? .duplicate(request.id) : .edit(request.id)
            }
        }
        .onChange(of: model.newHabitTarget, initial: true) { _, target in
            if target == .window {
                model.newHabitTarget = nil
                form = .new
            }
        }
    }

    private func go(_ key: String) {
        forward = key >= cursor
        withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.3)) { model.habitWindowCursor = key }
    }

    /// Like the website: moving into the current month focuses today, else the 1st.
    private func shiftMonth(_ delta: Int) {
        let target = Dates.shiftMonth(cursor, delta)
        go(Dates.sameMonth(target, model.today) ? model.today : target)
    }
}

enum CalendarMode: Hashable { case week, month }

enum HabitFormTarget: Identifiable, Hashable {
    case new
    case edit(String)
    case duplicate(String)
    var id: String {
        switch self {
        case .new: "new"
        case .edit(let id): "edit." + id
        case .duplicate(let id): "duplicate." + id
        }
    }
}

/// Website page frame: background, centred content up to 1240 pt, 24 pt padding.
struct WebPage<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
            content
                .frame(maxWidth: W.contentWidth)
                .padding(24)
                .frame(maxWidth: .infinity)
        }
        .background(W.bg)
        .environment(\.cardColors, .solid)
        .environment(\.priorityTint, true)
    }
}

// MARK: Monthly overview (MonthlyOverview.jsx)

struct MonthlyOverviewCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accentTokens) private var accent
    let cursor: String
    let forward: Bool
    let onShift: (Int) -> Void
    let onToday: () -> Void
    @State private var width: CGFloat = 1000
    private var wide: Bool { width >= 900 }

    var body: some View {
        let today = model.today
        let monthDays = Dates.monthDays(cursor)
        let monthKeys = Stats.eligibleKeys(monthDays, today: today)
        let progress = Stats.overallProgress(model.habits, model.completions, monthKeys)
        let todayDone = Stats.countCompletedOn(model.habits, model.completions, today)
        let todayDue = Stats.applicable(model.habits, model.completions, today).count
        let range = describeRange(cursor, today: today, eligible: monthKeys.count, length: monthDays.count)

        Group {
            if wide {
            HStack(alignment: .center, spacing: 32) {
                VStack(alignment: .leading, spacing: 16) {
                    heading(range.eyebrow)
                    navigation
                }
                Spacer(minLength: 0)
                metrics(progress: progress, todayDone: todayDone, todayDue: todayDue, caption: range.caption)
                    .fixedSize()
            }
            } else {
            VStack(alignment: .leading, spacing: 24) {
                HStack(alignment: .bottom) {
                    heading(range.eyebrow)
                    Spacer()
                    navigation
                }
                Divider().overlay(W.border)
                metrics(progress: progress, todayDone: todayDone, todayDue: todayDue, caption: range.caption)
            }
            }
        }
        .padding(32)
        .webCard()
        // The website switches to the stacked layout below 960 px.
        .background { GeometryReader { g in Color.clear.onAppear { width = g.size.width }.onChange(of: g.size.width) { _, w in width = w } } }
    }

    private func heading(_ eyebrow: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(eyebrow.uppercased()).font(.system(size: 12, weight: .semibold)).kerning(0.5).foregroundStyle(accent.text)
            Text(formatMonthYear(cursor))
                .font(.system(size: 28, weight: .semibold)).kerning(-0.8).foregroundStyle(W.text)
                .fixedSize()
                .id(String(cursor.prefix(7)))
                .transition(.asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity), removal: .opacity))
                .accessibilityAddTraits(.isHeader)
        }
        .clipped()
    }

    private var navigation: some View {
        HStack(spacing: 8) {
            HStack(spacing: 2) {
                CircleIcon(symbol: "chevron.left", label: "Previous month") { onShift(-1) }
                CircleIcon(symbol: "chevron.right", label: "Next month") { onShift(1) }
            }
            Button("Today", action: onToday).buttonStyle(PillStyle(kind: .secondary, small: true))
                .disabled(cursor == model.today)
        }
    }

    private func metrics(progress: HabitProgress, todayDone: Int, todayDue: Int, caption: String) -> some View {
        HStack(spacing: 14) {
            HStack(spacing: 0) {
                stat("Habits", model.habits.count, nil, first: true)
                stat("Done today", todayDone, todayDue)
                stat("Check-ins in \(Dates.formatMonthName(cursor))", progress.done, nil)
            }
            HStack(spacing: 16) {
                WebProgressRing(value: progress.rate, size: 84, stroke: 8)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Completion").font(.system(size: 14, weight: .semibold)).foregroundStyle(W.text)
                    Text(caption).font(.system(size: 12)).foregroundStyle(W.text2).frame(maxWidth: 120, alignment: .leading)
                }
            }
            .padding(.leading, 32)
            .overlay(alignment: .leading) { Rectangle().fill(W.border).frame(width: 1) }
        }
    }

    private func stat(_ label: String, _ value: Int, _ total: Int?, first: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 12)).foregroundStyle(W.text2).lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text("\(value)").font(.system(size: 22, weight: .semibold, design: .rounded)).kerning(-0.4).foregroundStyle(W.text)
                    .contentTransition(.numericText(value: Double(value)))
                if let total { Text("/\(total)").font(.system(size: 15, weight: .medium)).foregroundStyle(W.text3) }
            }
            .animation(.smooth, value: value)
        }
        .padding(.leading, first ? 0 : 10).padding(.trailing, 10)
        .overlay(alignment: .leading) { if !first { Rectangle().fill(W.border).frame(width: 1) } }
        .accessibilityElement(children: .combine)
    }

    private func formatMonthYear(_ key: String) -> String { Dates.formatMonthYear(key) }

    private func describeRange(_ cursor: String, today: String, eligible: Int, length: Int) -> (eyebrow: String, caption: String) {
        let c = cursor.prefix(7), t = today.prefix(7)
        if c > t { return ("Upcoming", "This month hasn’t started yet") }
        if c < t { return ("Past month", "All \(length) days") }
        return ("This month", "\(eligible) of \(length) days so far")
    }
}

// MARK: Habit calendar (HabitCalendar.jsx + CalendarGrid.jsx)

struct HabitCalendarCard: View {
    @Environment(AppModel.self) private var model
    let cursor: String
    let forward: Bool
    @Binding var mode: CalendarMode
    let reset: Int
    let onShiftMonth: (Int) -> Void
    let onToday: () -> Void
    let onShiftWeek: (Int) -> Void
    let onEdit: (String) -> Void
    let onDuplicate: (String) -> Void
    let onAdd: () -> Void

    var body: some View {
        let weekDays = Dates.weekDays(cursor)
        let weekLabel = Dates.formatWeekRange(weekDays[0])
        let days = mode == .week ? weekDays : Dates.monthDays(cursor)
        let caption = mode == .week ? "Week of \(weekLabel)" : Dates.formatMonthYear(cursor)

        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                WebSectionTitle(title: "Habits", subtitle: model.habits.isEmpty ? "Nothing tracked yet" : "\(model.habits.count) tracked · \(caption)")
                Spacer()
                if mode == .week {
                    HStack(spacing: 2) {
                        CircleIcon(symbol: "chevron.left", label: "Previous week", size: 28) { onShiftWeek(-1) }
                        Text(weekLabel).font(.system(size: 13, weight: .medium)).foregroundStyle(W.text2).monospacedDigit()
                            .frame(minWidth: 112)
                        CircleIcon(symbol: "chevron.right", label: "Next week", size: 28) { onShiftWeek(1) }
                    }
                }
                WebSegmented(options: [(.week, "Week"), (.month, "Month")], value: $mode)
                    .accessibilityLabel("Calendar view")
            }
            .padding(.bottom, 24)

            if !model.prefs.habitSummary || mode == .week {
                HStack(spacing: 8) {
                    if mode == .month {
                        CircleIcon(symbol: "chevron.left", label: "Previous month", size: 28) { onShiftMonth(-1) }
                        CircleIcon(symbol: "chevron.right", label: "Next month", size: 28) { onShiftMonth(1) }
                    }
                    Button("Today", action: onToday).buttonStyle(PillStyle(kind: .secondary, small: true))
                }
                .padding(.bottom, 8)
            }
            HabitGrid(days: days, wide: mode == .week, reset: reset, onEdit: onEdit, onDuplicate: onDuplicate)
                .id("\(mode)-\(days.first ?? "")")
                .transition(.asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity), removal: .opacity))

            HStack {
                LegendView()
                Spacer()
                Button(action: onAdd) { Label("Add habit", systemImage: "plus") }.buttonStyle(PillStyle(kind: .ghost, small: true))
            }
            .padding(.top, 12)
            .overlay(alignment: .top) { Rectangle().fill(W.border).frame(height: 1) }
            .padding(.top, 12)
        }
        .padding(.horizontal, 24).padding(.top, 24).padding(.bottom, 16)
        .webCard()
        .clipped()
    }
}

/// One scroll surface keeps the dates, habit labels and completion rows aligned.
struct HabitGrid: View {
    @Environment(AppModel.self) private var model
    @State private var cellDetails: CellDetails?

    private struct CellDetails: Identifiable {
        let habit: String
        let label: String
        let state: String
        var id: String { habit + label }
    }
    @Environment(\.accentTokens) private var accent
    let days: [String]
    let wide: Bool
    var compact = false
    var maxHeight: CGFloat = 390
    var scrollKey = "window"
    var reset = 0
    let onEdit: (String) -> Void
    let onDuplicate: (String) -> Void

    @State private var offset: CGPoint = .zero
    @State private var initialFocus = true
    private let rowHeight: CGFloat = 46
    private let headHeight: CGFloat = 46

    var body: some View {
        GeometryReader { geometry in
            let labelWidth: CGFloat = compact ? 155 : 186
            let dayWidth = max(32,
                               ((geometry.size.width - labelWidth) / CGFloat(max(1, days.count))).rounded(.down))
            let width = labelWidth + dayWidth * CGFloat(days.count)
            let key = scrollKey + (days.first ?? "") + ":" + String(days.count)
            let today = model.today
            let elapsed = Stats.eligibleKeys(days, today: today)
            let dates = days.map { Day(key: $0, today: today) }

            ScrollViewReader { proxy in
                ScrollView([.horizontal, .vertical]) {
                    LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                        Section {
                            ForEach(model.habits) { habit in
                                HStack(spacing: 0) {
                                    Color.clear.frame(width: labelWidth, height: rowHeight)
                                    ForEach(dates) { day in
                                        let occurrence = Stats.occurrence(habit, model.completions, day.key, today: today)
                                        let done = occurrence == .completed
                                        CompletionSquare(done: done, future: day.future, today: day.today && model.prefs.highlightHabitToday,
                                                         size: compact ? 23 : 25, palette: HabitPalette.of(habit.color),
                                                         unavailable: occurrence.eligible || occurrence == .future ? nil : occurrence.label,
                                                         marker: done ? nil : occurrence.symbol, label: habit.name + ", " + day.label) {
                                            model.setCheckIn(habit.id, day: day.key, done: !done)
                                        }
                                        .frame(width: dayWidth, height: rowHeight)
                                        .background(tint(day))
                                        .contextMenu {
                                            HabitOccurrenceActions(habit: habit, day: day.key)
                                            Button("View Occurrence Details") {
                                                var state = occurrence.label
                                                if case .skipped(let note) = occurrence, let note { state += " · " + note }
                                                cellDetails = CellDetails(habit: habit.name, label: day.label, state: state)
                                            }
                                        }
                                    }
                                }
                                .overlay(alignment: .bottom) { Divider() }
                            }
                            if model.prefs.showHabitDailyProgress {
                            HStack(spacing: 0) {
                                Color.clear.frame(width: labelWidth, height: rowHeight)
                                ForEach(dates) { day in
                                    let due = day.future ? [] : Stats.applicable(model.habits, model.completions, day.key)
                                    let done = due.filter { model.isDone($0.id, day.key) }.count
                                    Group {
                                        if !due.isEmpty { DayMeter(rate: Double(done) / Double(due.count), today: day.today, wide: wide) }
                                    }
                                    .frame(width: dayWidth, height: rowHeight)
                                    .background(tint(day))
                                    .help("\(done) of \(due.count)")
                                    .accessibilityLabel("\(day.label), \(done) of \(due.count) completed")
                                }
                            }
                            }
                        } header: {
                            HStack(spacing: 0) {
                                Color.clear.frame(width: labelWidth, height: headHeight)
                                ForEach(dates) { day in
                                    VStack(spacing: 3) {
                                        Text(day.weekday).font(.caption2).foregroundStyle(.secondary)
                                        Text(day.number).font(.caption.weight(day.today ? .bold : .medium))
                                            .foregroundStyle(day.today ? accent.text : .primary)
                                    }
                                    .frame(width: dayWidth, height: headHeight)
                                    .background(tint(day))
                                    .id(day.key)
                                    .accessibilityLabel(day.label)
                                }
                            }
                            .background(W.surface)
                            .overlay(alignment: .bottom) { Divider() }
                        }
                    }
                    .frame(width: width, alignment: .leading)
                    .background {
                        GeometryReader { content in
                            Color.clear.preference(key: HabitGridOffset.self,
                                                   value: CGPoint(
                                                    x: max(0, geometry.frame(in: .global).minX - content.frame(in: .global).minX),
                                                    y: max(0, geometry.frame(in: .global).minY - content.frame(in: .global).minY)))
                        }
                    }
                }
                .background(W.surface)
                .modifier(HabitGridScrollObserver { value in
                    offset = value
                    if !initialFocus && width > geometry.size.width {
                        let leading = min(days.count - 1, max(0, Int((value.x / dayWidth).rounded())))
                        if days.indices.contains(leading), model.habitGridPositions[key] != days[leading] {
                            model.habitGridPositions[key] = days[leading]
                        }
                    }
                })
                .overlay(alignment: .topLeading) {
                    frozenColumn(width: labelWidth, viewportHeight: geometry.size.height, elapsed: elapsed, today: today)
                }
                .task(id: key) {
                    initialFocus = true
                    await Task.yield()
                    if !Task.isCancelled && width > geometry.size.width {
                        if let day = model.habitGridPositions[key] {
                            // Align the remembered day immediately after the frozen labels.
                            let anchor = UnitPoint(x: labelWidth / max(1, geometry.size.width - dayWidth), y: 0)
                            proxy.scrollTo(day, anchor: anchor)
                        } else if days.contains(today) {
                            proxy.scrollTo(today, anchor: .center)
                        } else if let first = days.first {
                            proxy.scrollTo(first, anchor: .leading)
                        }
                    }
                    initialFocus = false
                }
                .onChange(of: reset) { _, _ in
                    model.habitGridPositions.removeValue(forKey: key)
                    if days.contains(today) { proxy.scrollTo(today, anchor: .center) }
                }
            }
        }
        .frame(height: min(maxHeight, headHeight + rowHeight * CGFloat(model.habits.count + 1)))
        .accessibilityElement(children: .contain)
        .popover(item: $cellDetails) { detail in
            VStack(alignment: .leading, spacing: 6) {
                Text(detail.habit).font(.headline)
                Text(detail.label).foregroundStyle(.secondary)
                Text(detail.state)
            }
            .padding(14)
        }
    }

    private func frozenColumn(width: CGFloat, viewportHeight: CGFloat, elapsed: [String], today: String) -> some View {
        let habits = model.habits
        let first = min(habits.count, Int(offset.y / rowHeight))
        let visibleCount = Int(max(0, viewportHeight - headHeight) / rowHeight) + 2
        let end = min(habits.count, first + visibleCount)

        return VStack(spacing: 0) {
            Text("Habit").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                .padding(.leading, 8)
                .frame(width: width, height: headHeight, alignment: .leading)
                .background(W.surface)
                .overlay(alignment: .bottom) { Divider() }
            VStack(spacing: 0) {
                ForEach(habits[first..<end]) { habit in
                    HabitLabelView(habit: habit,
                                   progress: Stats.habitProgress(habit, model.completions, elapsed),
                                   streak: compact ? nil : Stats.streaks(habit, model.completions, today: today),
                                   compact: compact) { onEdit(habit.id) }
                        .frame(width: width, height: rowHeight, alignment: .leading)
                        .overlay(alignment: .bottom) { Divider() }
                        .contextMenu {
                            Button("Edit Habit") { onEdit(habit.id) }
                            Button("Duplicate Habit…") { onDuplicate(habit.id) }
                            HabitOccurrenceActions(habit: habit, day: today, includePause: true)
                            Button("Move Up") { moveHabit(habit.id, by: -1) }.disabled(habit.id == habits.first?.id)
                            Button("Move Down") { moveHabit(habit.id, by: 1) }.disabled(habit.id == habits.last?.id)
                        }
                }
                if end == habits.count && model.prefs.showHabitDailyProgress {
                    Text("Daily progress").font(.caption).foregroundStyle(.secondary)
                        .padding(.leading, 8)
                        .frame(width: width, height: rowHeight, alignment: .leading)
                }
            }
            .offset(y: CGFloat(first) * rowHeight - offset.y)
            .frame(width: width, height: max(0, viewportHeight - headHeight), alignment: .top)
            .clipped()
            .background(W.surface)
        }
    }

    private func moveHabit(_ id: String, by step: Int) {
        var ids = model.habits.map(\.id)
        guard let index = ids.firstIndex(of: id), ids.indices.contains(index + step) else { return }
        ids.swapAt(index, index + step)
        model.reorderHabits(ids)
    }

    private func tint(_ day: Day) -> Color {
        day.today && model.prefs.highlightHabitToday ? accent.tint : (day.weekend ? W.weekend : .clear)
    }

    private struct Day: Identifiable {
        let key: String
        let today: Bool
        let future: Bool
        let weekday: String
        let weekend: Bool
        let number: String
        let label: String
        var id: String { key }

        init(key: String, today: String) {
            self.key = key
            self.today = key == today
            future = key > today
            weekday = Dates.formatWeekdayShort(key)
            weekend = [0, 6].contains(Dates.weekday(key))
            number = String(Dates.dayOfMonth(key))
            label = Dates.formatFullDate(key)
        }
    }
}

private struct HabitGridOffset: PreferenceKey {
    static let defaultValue: CGPoint = .zero
    static func reduce(value: inout CGPoint, nextValue: () -> CGPoint) { value = nextValue() }
}

private struct HabitGridScrollObserver: ViewModifier {
    let onChange: (CGPoint) -> Void

    func body(content: Content) -> some View {
        if #available(macOS 15, *) {
            content.onScrollGeometryChange(for: CGPoint.self) { geometry in
                CGPoint(x: max(0, geometry.contentOffset.x + geometry.contentInsets.leading),
                        y: max(0, geometry.contentOffset.y + geometry.contentInsets.top))
            } action: { _, value in
                onChange(value)
            }
        } else {
            content.onPreferenceChange(HabitGridOffset.self, perform: onChange)
        }
    }
}

struct PanelHabitsPage: View {
    @Environment(AppModel.self) private var model
    let expanded: Bool
    @State private var form: HabitFormTarget?
    @State private var reset = 0
    @State private var insightsExpanded = false

    private var monthly: Bool {
        (expanded ? model.prefs.expandedHabitPeriod : model.prefs.compactHabitPeriod) == .month
    }

    var body: some View {
        let cursor = model.habitPanelCursor
        let days = monthly ? Dates.monthDays(cursor) : Dates.weekDays(cursor)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(monthly ? Dates.formatMonthYear(cursor) : Dates.formatWeekRange(days[0]))
                    .font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                IconButton(symbol: "chevron.left", label: monthly ? "Previous month" : "Previous week") { step(-1) }
                IconButton(symbol: "chevron.right", label: monthly ? "Next month" : "Next week") { step(1) }
                Button("Today") {
                    model.habitPanelCursor = model.today
                    model.habitPanelWeekAnchors[Dates.monthStart(model.today)] = model.today
                    reset += 1
                }
            }
            FeatureGuideBanner(guide: .habit)
            if model.prefs.habitSummary {
                let progress = Stats.overallProgress(model.habits, model.completions, Stats.eligibleKeys(days, today: model.today))
                Text("\(progress.done) of \(progress.total) scheduled check-ins complete")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if model.habits.isEmpty {
                EmptyLine(symbol: "leaf", text: "Add a habit to start tracking.")
            } else {
                HabitGrid(days: days, wide: !monthly, compact: !expanded, maxHeight: expanded ? 420 : (insightsExpanded ? 300 : 635), scrollKey: "panel", reset: reset,
                          onEdit: { form = .edit($0) }, onDuplicate: { form = .duplicate($0) })
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            if model.prefs.showHabitInsights && !model.habits.isEmpty {
                DisclosureGroup("Habit Insights", isExpanded: $insightsExpanded) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            if model.prefs.showHabitHeatmap {
                                HabitHeatmapView { key in
                                    model.habitPanelCursor = key
                                    model.habitPanelWeekAnchors[Dates.monthStart(key)] = key
                                    reset += 1
                                }
                            }
                            if expanded { WindowInsightsPage(embedded: true) }
                        }
                    }
                    .frame(minHeight: 120, maxHeight: 265)
                }
                .padding(.vertical, 4)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .sheet(item: $form) { HabitFormSheet(target: $0, monthKey: cursor) { form = nil }.environment(model) }
        .onChange(of: model.habitDetailRequest, initial: true) { _, request in
            if let request, request.target == .panel {
                model.habitDetailRequest = nil
                form = request.duplicate ? .duplicate(request.id) : .edit(request.id)
            }
        }
        .onChange(of: model.newHabitTarget, initial: true) { _, target in
            if target == .panel { model.newHabitTarget = nil; form = .new }
        }
        .onChange(of: model.today) { old, new in if cursor == old { model.habitPanelCursor = new } }
    }

    private func step(_ delta: Int) {
        let cursor = model.habitPanelCursor
        if monthly {
            let month = Dates.shiftMonth(cursor, delta)
            model.habitPanelCursor = model.habitPanelWeekAnchors[month] ?? (Dates.sameMonth(month, model.today) ? model.today : month)
        } else {
            model.habitPanelWeekAnchors[Dates.monthStart(cursor)] = cursor
            model.habitPanelCursor = Dates.addDays(cursor, delta * 7)
            model.habitPanelWeekAnchors[Dates.monthStart(model.habitPanelCursor)] = model.habitPanelCursor
        }
    }
}

/// `HabitLabel.jsx`: icon, name, "78% · 7/9 🔥3", pencil on hover; opens the editor.
struct HabitLabelView: View {
    let habit: Habit
    let progress: HabitProgress
    let streak: Streaks?
    var compact = false
    let onEdit: () -> Void
    @State private var hover = false

    var body: some View {
        let percent = Stats.toPercent(progress.rate)
        Button(action: onEdit) {
            HStack(spacing: compact ? 7 : 10) {
                WebHabitIcon(habit: habit, size: compact ? 25 : 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(habit.name).font(.system(size: compact ? 12 : 13, weight: .medium)).foregroundStyle(W.text).lineLimit(1)
                    HStack(spacing: 6) {
                        Text(percent.map { "\($0)%" } ?? "—")
                        Circle().frame(width: 2, height: 2)
                        Text("\(progress.done)/\(progress.total)")
                        if let streak, streak.current > 0 {
                            HStack(spacing: 2) {
                                Image(systemName: "flame").font(.system(size: 10, weight: .semibold))
                                Text("\(streak.current)")
                            }
                            .fontWeight(.medium)
                            .foregroundStyle(W.warm)
                            .help("Best streak: \(streak.best) days")
                        }
                    }
                    .font(.system(size: compact ? 10 : 11)).monospacedDigit().foregroundStyle(.secondary)
                    .fixedSize()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 8).padding(.vertical, 6)
            .frame(minHeight: 44)
            .background(hover ? W.fill : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help("Edit " + habit.name)
        .accessibilityLabel("\(habit.name), \(progress.done) of \(progress.total) scheduled days complete")
        .accessibilityHint("Edit habit")
    }
}

/// `CompletionButton.jsx`: rounded square, drawn tick, today ring, upcoming outline.
struct CompletionSquare: View {
    let done: Bool
    let future: Bool
    let today: Bool
    var size: CGFloat = 26
    var palette: HabitPalette.Colors?
    var unavailable: String?
    var marker: String? = nil
    let label: String
    let action: () -> Void
    @Environment(\.accentTokens) private var accent
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            let shape = RoundedRectangle(cornerRadius: size >= 32 ? 9 : 8, style: .continuous)
            ZStack {
                shape.fill(fill)
                if today { shape.strokeBorder(accent.ring, lineWidth: 1.5) }
                if let marker {
                    Image(systemName: marker).font(.system(size: size * 0.46, weight: .medium)).foregroundStyle(.secondary)
                } else if unavailable != nil && !done {
                    Circle().fill(W.text3.opacity(0.5)).frame(width: 3, height: 3)
                }
                if future { shape.strokeBorder(W.border, lineWidth: 1) }
                TickShape().trim(from: 0, to: done ? 1 : 0)
                    .stroke(palette?.on ?? .white, style: StrokeStyle(lineWidth: 2.2 * size / 16 * 0.64, lineCap: .round, lineJoin: .round))
                    .frame(width: size * 0.64, height: size * 0.64)
                    .opacity(done ? 1 : 0)
                    .scaleEffect(done ? 1 : 0.82)
            }
            .frame(width: size, height: size)
            .contentShape(shape)
        }
        .buttonStyle(PressScale())
        .disabled(future || unavailable != nil)
        .onHover { hover = $0 && !future && unavailable == nil }
        .animation(reduceMotion ? nil : .timingCurve(0.22, 1, 0.36, 1, duration: 0.2), value: done)
        .animation(.easeOut(duration: 0.15), value: hover)
        .accessibilityLabel(future ? "\(label) (upcoming)" : label)
        .accessibilityValue(unavailable ?? (future ? "Upcoming" : (done ? "Done" : "Not done")))
    }

    private var fill: Color {
        if unavailable != nil && !done { return .clear }
        if future { return .clear }
        if done { return hover ? (palette?.base ?? accent.hover) : (palette?.base ?? accent.base) }
        if today { return hover ? accent.tint : W.surface }
        return hover ? W.fillStrong : W.fill
    }
}

struct PressScale: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.9 : 1).animation(.easeOut(duration: 0.16), value: configuration.isPressed)
    }
}

/// The website's tick: `M4 8.4 6.8 11.2 12 5` in a 16-unit box.
struct TickShape: Shape {
    func path(in r: CGRect) -> Path {
        let s = r.width / 16
        var p = Path()
        p.move(to: CGPoint(x: r.minX + 4 * s, y: r.minY + 8.4 * s))
        p.addLine(to: CGPoint(x: r.minX + 6.8 * s, y: r.minY + 11.2 * s))
        p.addLine(to: CGPoint(x: r.minX + 12 * s, y: r.minY + 5 * s))
        return p
    }
}

struct DayMeter: View {
    let rate: Double
    let today: Bool
    let wide: Bool
    @Environment(\.accentTokens) private var accent
    var body: some View {
        let w: CGFloat = wide ? 8 : 6, h: CGFloat = wide ? 24 : 20
        ZStack(alignment: .bottom) {
            Capsule().fill(W.fill)
            Capsule().fill(accent.base.opacity(today ? 1 : 0.45)).frame(height: h * rate)
        }
        .frame(width: w, height: h)
        .clipShape(Capsule())
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.25), value: rate)
    }
}

struct LegendView: View {
    @Environment(\.accentTokens) private var accent
    var body: some View {
        HStack(spacing: 16) {
            item("Completed") { RoundedRectangle(cornerRadius: 4).fill(accent.base) }
            item("Not completed") { RoundedRectangle(cornerRadius: 4).fill(W.fill) }
            item("Today") { RoundedRectangle(cornerRadius: 4).fill(W.surface).overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(accent.ring, lineWidth: 1.5)) }
            item("Upcoming") { RoundedRectangle(cornerRadius: 4).strokeBorder(W.borderStrong, lineWidth: 1) }
        }
        .font(.system(size: 12)).foregroundStyle(W.text2)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Legend: Completed, Not completed, Today, Upcoming")
    }

    private func item<S: View>(_ label: String, @ViewBuilder swatch: () -> S) -> some View {
        HStack(spacing: 6) { swatch().frame(width: 12, height: 12); Text(label) }
    }
}
