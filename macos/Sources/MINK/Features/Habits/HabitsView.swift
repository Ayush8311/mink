import MINKCore
import SwiftUI

/// Every habit with today's check, this week at a glance, streaks, and editing.
struct HabitsView: View {
    @Environment(AppModel.self) private var model
    @State private var editing: String?
    @State private var adding = false
    @State private var showHistory = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PageHeader(title: "Habits", caption: model.prefs.habitSummary ? Insights.today(model.habits, model.completions, today: model.today,
                                                                  week: Stats.weekComparison(model.habits, model.completions, today: model.today)) : nil) {
                HStack(spacing: 4) {
                    IconButton(symbol: showHistory ? "list.bullet" : "calendar",
                               label: showHistory ? "Show habits" : "Show habit history") {
                        showHistory.toggle()
                    }
                    IconButton(symbol: "plus", label: "New habit", size: 14) {
                        showHistory = false
                        withAnimation(.smooth(duration: 0.25)) { editing = nil; adding = true }
                    }
                }
            }
            if showHistory {
                CalendarView()
            } else {
                List {
                    if adding {
                        HabitEditor(habit: nil) { withAnimation(.smooth(duration: 0.25)) { adding = false } }
                            .padding(10)
                            .background(Mink.cardHover, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                            .plainRow()
                    }
                    if model.habits.isEmpty && !adding {
                        VStack(spacing: 10) {
                            EmptyLine(symbol: "leaf", text: "Nothing to track yet. Small daily habits add up.")
                            Button("Add a habit") { adding = true }.buttonStyle(.borderedProminent).controlSize(.small)
                        }
                        .padding(.vertical, 8).plainRow()
                    }
                    ForEach(model.habits) { habit in
                        HabitRowView(habit: habit, editing: $editing).plainRow()
                    }
                    .onMove { from, to in
                        var ids = model.habits.map(\.id)
                        ids.move(fromOffsets: from, toOffset: to)
                        model.reorderHabits(ids)
                    }
                    if !model.habits.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionHeader("Habit Insights")
                            WindowInsightsPage(embedded: true)
                        }
                        .plainRow()
                    }
                    Color.clear.frame(height: 24).plainRow()
                }
                .padding(.horizontal, -8) // the plain List's own row inset
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .environment(\.defaultMinListRowHeight, 1)
                .animation(.smooth(duration: 0.3), value: model.habits)
            }
        }
        .padding(.top, 16).padding(.horizontal, 12)
        .onChange(of: model.newHabitTarget, initial: true) { _, target in
            if target == .panel {
                model.newHabitTarget = nil
                showHistory = false
                editing = nil; adding = true
            }
        }
    }
}

struct HabitRowView: View {
    @Environment(AppModel.self) private var model
    let habit: Habit
    @Binding var editing: String?
    @State private var hover = false

    var body: some View {
        let today = model.today
        let done = model.isDone(habit.id, today)
        let scheduled = Stats.isApplicable(habit, model.completions, today)
        let streaks = Stats.streaks(habit, model.completions, today: today)
        let isEditing = editing == habit.id

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                HabitBadge(habit: habit, size: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(habit.name).lineLimit(1)
                    Text(caption(scheduled: scheduled, done: done, streaks: streaks)).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture { withAnimation(.smooth(duration: 0.25)) { editing = isEditing ? nil : habit.id } }
                .accessibilityAddTraits(.isButton).accessibilityHint("Edit")
                Button { model.setCheckIn(habit.id, day: today, done: !done) } label: {
                    CheckCircle(done: done, tint: Mink.habit(habit.color), size: 22)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(done ? "Mark \(habit.name) not done today" : "Mark \(habit.name) done today")
            }
            WeekStrip(habit: habit)
            if isEditing {
                HabitEditor(habit: habit) { withAnimation(.smooth(duration: 0.25)) { editing = nil } }
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 9)
        .background(isEditing || hover ? Mink.cardHover : Mink.card, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .onHover { hover = $0 }
        .contextMenu {
            Button("Edit") { editing = habit.id }
            Button(done ? "Mark Not Done Today" : "Mark Done Today") { model.setCheckIn(habit.id, day: today, done: !done) }
            Divider()
            Button("Delete", role: .destructive) { model.deleteHabit(habit.id) }
        }
    }

    private func caption(scheduled: Bool, done: Bool, streaks: Streaks) -> String {
        var parts = [Schedule.describe(habit.schedule)]
        if !scheduled { parts.append(done ? "done · not scheduled today" : "not scheduled today") }
        if streaks.current > 0 { parts.append("\(streaks.current)-day streak") }
        if streaks.best > streaks.current { parts.append("best \(streaks.best)") }
        return parts.joined(separator: " · ")
    }
}

/// This week, Monday first. Past days can be corrected; future days can't be checked.
struct WeekStrip: View {
    @Environment(AppModel.self) private var model
    let habit: Habit

    var body: some View {
        let today = model.today
        HStack(spacing: 0) {
            ForEach(Dates.weekDays(today), id: \.self) { day in
                let done = model.isDone(habit.id, day)
                let future = day > today
                let expected = Stats.isApplicable(habit, model.completions, day)
                Button { model.setCheckIn(habit.id, day: day, done: !done) } label: {
                    VStack(spacing: 3) {
                        Text(Dates.formatWeekdayShort(day).prefix(1)).font(.system(size: 9, weight: day == today ? .bold : .regular)).foregroundStyle(day == today ? .primary : .secondary)
                        ZStack {
                            Circle().fill(done ? AnyShapeStyle(Mink.habit(habit.color)) : AnyShapeStyle(Mink.track))
                                .opacity(future ? 0.4 : (expected || done ? 1 : 0.45))
                            if done { Image(systemName: "checkmark").font(.system(size: 7, weight: .black)).foregroundStyle(.white) }
                        }
                        .frame(width: 14, height: 14)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(future)
                .accessibilityLabel("\(Dates.formatWeekdayLong(day)): \(future ? "upcoming" : done ? "done" : expected ? "not done" : "not scheduled")")
            }
        }
        .animation(.smooth(duration: 0.2), value: model.completions[habit.id])
    }
}

/// Inline habit editor: name, icon or emoji, colour, schedule; delete for existing habits.
struct HabitEditor: View {
    @Environment(AppModel.self) private var model
    let habit: Habit?
    let close: () -> Void
    @State private var name = ""
    @State private var icon = HabitOptions.defaultIcon
    @State private var emoji = ""
    @State private var reminders = ReminderConfiguration()
    @State private var color = HabitOptions.defaultColor
    @State private var days: Set<Int> = Set(0...6)
    @State private var error: String?
    @State private var loaded = false
    @State private var confirmDelete = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Habit name", text: $name).textFieldStyle(.roundedBorder).focused($focused).onSubmit(save)
            if let error { Text(error).font(.caption).foregroundStyle(Mink.danger) }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 8), spacing: 4) {
                ForEach(HabitOptions.icons) { option in
                    Button { icon = option.id; emoji = "" } label: {
                        Image(systemName: option.symbol).font(.system(size: 12))
                            .frame(maxWidth: .infinity, minHeight: 24)
                            .background(icon == option.id && emoji.isEmpty ? AnyShapeStyle(Mink.habitSoft(color)) : AnyShapeStyle(Color.clear), in: RoundedRectangle(cornerRadius: 6))
                            .foregroundStyle(icon == option.id && emoji.isEmpty ? Mink.habit(color) : Color.secondary)
                    }
                    .buttonStyle(.plain).help(option.label).accessibilityLabel(option.label)
                    .accessibilityAddTraits(icon == option.id && emoji.isEmpty ? [.isSelected] : [])
                }
            }
            HStack {
                Text("Emoji").foregroundStyle(.secondary)
                TextField("Optional", text: $emoji).textFieldStyle(.roundedBorder).frame(width: 70)
                    .onChange(of: emoji) { _, v in if !v.isEmpty, let e = HabitOptions.firstEmoji(v), e != v { emoji = e } }
                Spacer()
            }
            PalettePicker(selection: $color, includeHabitColors: true)
            HStack(spacing: 4) {
                ForEach(Schedule.weekdays, id: \.0) { day, label in
                    let on = days.contains(day)
                    Button { if on { days.remove(day) } else { days.insert(day) } } label: {
                        Text(label.prefix(2)).font(.system(size: 11, weight: on ? .semibold : .regular))
                            .frame(maxWidth: .infinity, minHeight: 22)
                            .background(on ? AnyShapeStyle(.tint.opacity(0.18)) : AnyShapeStyle(Mink.track), in: Capsule())
                            .foregroundStyle(on ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(label).accessibilityValue(on ? "scheduled" : "off")
                }
            }
            ReminderEditor(configuration: $reminders, habit: true)
            Text(days.isEmpty ? "Pick at least one day." : Schedule.describe(Schedule.normalize(Array(days))))
                .font(.caption).foregroundStyle(days.isEmpty ? AnyShapeStyle(Mink.danger) : AnyShapeStyle(.secondary))
            HStack {
                if habit != nil {
                    Button("Delete", role: .destructive) { confirmDelete = true }.buttonStyle(.borderless).foregroundStyle(Mink.danger)
                }
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button(habit == nil ? "Add Habit" : "Done", action: save).keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
                    .disabled(days.isEmpty)
            }
            .controlSize(.small)
        }
        .font(.system(size: 12))
        .onAppear(perform: load)
        .onExitCommand(perform: close)
        .confirmationDialog("Delete “\(habit?.name ?? "")”?", isPresented: $confirmDelete) {
            Button("Delete Habit", role: .destructive) { if let habit { model.deleteHabit(habit.id); close() } }
        } message: {
            Text("Its history is kept with it but no longer shown.")
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        reminders = model.reminders(for: habit?.id, habit: true)
        if let h = habit {
            name = h.name; icon = h.icon; emoji = h.emoji ?? ""; color = h.color
            days = Set(Schedule.days(h.schedule))
        } else {
            focused = true
        }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { error = "Give your habit a name."; return }
        guard trimmed.count <= HabitOptions.maxName else { error = "Keep it under \(HabitOptions.maxName) characters."; return }
        let others = Set(model.habits.filter { $0.id != habit?.id }.map { $0.name.lowercased() })
        guard !others.contains(trimmed.lowercased()) else { error = "You already have a habit with this name."; return }
        guard !days.isEmpty else { return }
        let e = HabitOptions.isEmoji(emoji) ? emoji : nil
        let fields = HabitFields(name: trimmed, icon: icon, emoji: e, color: color, schedule: Schedule.normalize(Array(days)))
        if reminders.enabled { model.requestNotificationPermission() }
        if let habit { model.updateHabit(habit.id, fields, reminders: reminders) } else { model.addHabit(fields, reminders: reminders) }
        close()
    }
}
