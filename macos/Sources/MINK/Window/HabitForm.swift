import AppKit
import MINKCore
import SwiftUI

/// `HabitFormModal.jsx` as a native sheet: preview row, stats (when editing), name with
/// counter and validation, icon grid with emoji tile, "Repeat on" days, colours.
struct HabitFormSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accentTokens) private var accent
    let target: HabitFormTarget
    let monthKey: String
    let close: () -> Void

    @State private var name = ""
    @State private var icon = HabitOptions.defaultIcon
    @State private var emoji: String?
    @State private var reminders = ReminderConfiguration()
    @State private var color = HabitOptions.defaultColor
    @State private var days: [Int] = [0, 1, 2, 3, 4, 5, 6]
    @State private var error: String?
    @State private var scheduleError = false
    @State private var loaded = false
    @State private var confirmDelete = false
    @State private var emojiInput = ""
    @FocusState private var nameFocused: Bool
    @FocusState private var emojiFocused: Bool

    private var habit: Habit? {
        if case .edit(let id) = target { return model.habits.first { $0.id == id } }
        return nil
    }
    private var schedule: [Int]? { Schedule.normalize(days) }
    private var palette: HabitPalette.Colors { HabitPalette.of(color) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text(habit == nil ? "New habit" : "Edit habit").font(.system(size: 20, weight: .semibold)).foregroundStyle(W.text)
                if habit == nil { Text("Something small you want to do most days.").font(.system(size: 14)).foregroundStyle(W.text2) }
            }
            .padding([.horizontal, .top], 24).padding(.bottom, 16)

            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    preview
                    if let habit {
                        stats(habit)
                        Menu("Tracking Actions") {
                            HabitOccurrenceActions(habit: habit, day: model.today, includePause: true, showEditors: false)
                        }
                        if let pause = habit.exceptions.pause(on: model.today) {
                            Text(pause.resume.map { "Resumes " + Dates.formatFullDate($0) } ?? "Paused until resumed")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    nameField
                    iconField
                    scheduleField
                    colorField
                    ReminderEditor(configuration: $reminders, habit: true)
                }
                .padding(.horizontal, 24).padding(.bottom, 8)
            }

            HStack(spacing: 8) {
                if habit != nil {
                    Button { confirmDelete = true } label: { Label("Delete", systemImage: "trash") }.buttonStyle(PillStyle(kind: .dangerGhost))
                    Spacer()
                } else { Spacer() }
                Button("Cancel", action: close).buttonStyle(PillStyle(kind: .ghost)).keyboardShortcut(.cancelAction)
                Button(habit == nil ? "Add habit" : "Save", action: save).buttonStyle(PillStyle()).keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 24).padding(.vertical, 16)
            .overlay(alignment: .top) { Rectangle().fill(W.border).frame(height: 1) }
        }
        .frame(width: 500, height: 680)
        .background(W.surface)
        .onAppear(perform: load)
        .confirmationDialog("Delete “\(habit?.name ?? "")”?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) { if let habit { model.deleteHabit(habit.id); close() } }
        } message: {
            let count = habit.map { model.completions[$0.id]?.count ?? 0 } ?? 0
            Text("This removes the habit and \(count) check-in\(count == 1 ? "" : "s"). This can’t be undone.")
        }
    }

    // MARK: Sections

    /// Mirrors a Today row so changes can be judged before saving.
    private var preview: some View {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        return HStack(spacing: 12) {
            WebHabitIconFace(icon: icon, emoji: emoji, palette: palette, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(trimmed.isEmpty ? "Habit name" : trimmed).font(.system(size: 15, weight: .medium))
                    .foregroundStyle(trimmed.isEmpty ? W.text3 : W.text).lineLimit(1)
                Text(Schedule.describe(schedule)).font(.system(size: 13)).foregroundStyle(W.text2)
            }
            Spacer()
            CompletionSquare(done: true, future: false, today: false, size: 30, palette: palette, label: "Preview") {}
                .allowsHitTesting(false)
        }
        .padding(14)
        .background(W.surfaceMuted, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(W.border))
        .accessibilityHidden(true)
        .animation(.easeOut(duration: 0.2), value: color)
    }

    private func stats(_ habit: Habit) -> some View {
        let streak = Stats.streaks(habit, model.completions, today: model.today)
        let progress = Stats.habitProgress(habit, model.completions, Stats.eligibleKeys(Dates.monthDays(monthKey), today: model.today))
        let percent = Stats.toPercent(progress.rate)
        let items: [(String, String, String)] = [
            ("Current streak", "\(streak.current)", streak.current == 1 ? "day" : "days"),
            ("Best streak", "\(streak.best)", streak.best == 1 ? "day" : "days"),
            (Dates.formatMonthName(monthKey), percent.map(String.init) ?? "—", percent == nil ? "" : "%"),
        ]
        return HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.0).font(.system(size: 12)).foregroundStyle(W.text2)
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(item.1).font(.system(size: 22, weight: .semibold, design: .rounded)).monospacedDigit()
                        Text(item.2).font(.system(size: 13, weight: .medium)).foregroundStyle(W.text2)
                    }
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .leading) { if i > 0 { Rectangle().fill(W.border).frame(width: 1) } }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.vertical, 12)
        .background(W.surfaceMuted, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(W.border))
    }

    private var nameField: some View {
        VStack(alignment: .leading, spacing: 8) {
            fieldLabel("Name")
            HStack(spacing: 12) {
                TextField("e.g. Drink water", text: $name)
                    .textFieldStyle(.plain).font(.system(size: 15))
                    .focused($nameFocused)
                    .onSubmit(save)
                    .onChange(of: name) { _, v in
                        if v.count > HabitOptions.maxName { name = String(v.prefix(HabitOptions.maxName)) }
                        error = nil
                    }
                Text("\(name.trimmingCharacters(in: .whitespaces).count)/\(HabitOptions.maxName)")
                    .font(.system(size: 12)).monospacedDigit().foregroundStyle(W.text3).accessibilityHidden(true)
            }
            .padding(.leading, 16).padding(.trailing, 12)
            .frame(height: 48)
            .background(nameFocused ? W.surface : W.surfaceMuted, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(error != nil ? W.danger : (nameFocused ? accent.base : W.borderStrong), lineWidth: 1))
            .shadow(color: error != nil ? W.danger.opacity(0.18) : (nameFocused ? accent.ring : .clear), radius: 0, x: 0, y: 0)
            .animation(.easeOut(duration: 0.15), value: nameFocused)
            if let error { Text(error).font(.system(size: 13)).foregroundStyle(W.danger) }
        }
    }

    private var iconField: some View {
        VStack(alignment: .leading, spacing: 8) {
            fieldLabel("Icon")
            let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 8)
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(HabitOptions.icons) { option in
                    let selected = emoji == nil && icon == option.id
                    Button { icon = option.id; emoji = nil } label: {
                        Image(systemName: option.symbol).font(.system(size: 16))
                            .frame(maxWidth: .infinity).aspectRatio(1, contentMode: .fit)
                            .foregroundStyle(selected ? palette.ink : W.text2)
                            .background(selected ? palette.soft : W.fill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(selected ? palette.base : .clear, lineWidth: 1.5))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressScale())
                    .help(option.label)
                    .accessibilityLabel(option.label)
                    .accessibilityAddTraits(selected ? [.isSelected] : [])
                }
            }
            HStack(spacing: 8) {
                Button(action: chooseEmoji) {
                    HStack(spacing: 8) {
                        if let emoji { Text(emoji).font(.system(size: 18)) } else { Image(systemName: "face.smiling").font(.system(size: 16)) }
                        Text(emoji == nil ? "Choose emoji" : "Change emoji").font(.system(size: 13, weight: .medium))
                    }
                    .padding(.horizontal, 12).frame(height: 40)
                    .foregroundStyle(emoji != nil ? palette.ink : W.text2)
                    .background(emoji != nil ? palette.soft : W.fill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(emoji != nil ? palette.base : .clear, lineWidth: 1.5))
                }
                .buttonStyle(PressScale())
                .accessibilityLabel(emoji.map { "Emoji \($0) selected. Choose a different emoji" } ?? "Choose emoji")
                // Receives the emoji from the macOS Character Viewer (the system emoji picker).
                TextField("", text: $emojiInput)
                    .focused($emojiFocused)
                    .frame(width: 1, height: 1).opacity(0.01)
                    .accessibilityHidden(true)
                    .onChange(of: emojiInput) { _, v in
                        if let e = HabitOptions.firstEmoji(v) { emoji = e }
                        if !v.isEmpty { emojiInput = "" }
                    }
            }
        }
    }

    private var scheduleField: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                fieldLabel("Repeat on")
                Spacer()
                Text(scheduleError ? "Choose at least one day" : days.isEmpty ? "No days chosen"
                     : "\(Schedule.days(schedule).count) \(Schedule.days(schedule).count == 1 ? "day" : "days") per week · \(Schedule.describe(schedule))")
                    .font(.system(size: 13)).foregroundStyle(scheduleError ? W.danger : W.text3)
            }
            HStack(spacing: 8) {
                ForEach(Schedule.weekdays, id: \.0) { day, label in
                    let selected = days.contains(day)
                    Button {
                        if selected { days.removeAll { $0 == day } } else { days.append(day) }
                        scheduleError = false
                    } label: {
                        Text(String(label.prefix(1))).font(.system(size: 14, weight: .semibold))
                            .frame(maxWidth: .infinity).frame(height: 40)
                            .foregroundStyle(selected ? Color.white : W.text2)
                            .background(selected ? accent.base : W.fill, in: Circle())
                            .contentShape(Circle())
                    }
                    .buttonStyle(PressScale())
                    .accessibilityLabel(label)
                    .accessibilityValue(selected ? "On" : "Off")
                }
            }
            .animation(.easeOut(duration: 0.15), value: days)
        }
    }

    private var colorField: some View {
        VStack(alignment: .leading, spacing: 8) {
            fieldLabel("Color")
            PalettePicker(selection: $color, includeHabitColors: true)
        }
    }

    private func fieldLabel(_ text: String) -> some View {
        Text(text).font(.system(size: 13, weight: .medium)).foregroundStyle(W.text2)
    }

    // MARK: Actions

    private func chooseEmoji() {
        emojiFocused = true
        DispatchQueue.main.async { NSApp.orderFrontCharacterPalette(nil) }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        reminders = model.reminders(for: habit?.id, habit: true)
        let source: Habit?
        if case .duplicate(let id) = target {
            source = model.habits.first { $0.id == id }
            if let source { reminders = model.reminders(for: source.id, habit: true) }
        } else { source = habit }
        if let h = source {
            name = h.name; icon = h.icon; emoji = h.emoji; color = h.color
            days = Schedule.days(h.schedule)
        }
        if habit == nil { nameFocused = true }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let others = Set(model.habits.filter { $0.id != habit?.id }.map { $0.name.lowercased() })
        if trimmed.isEmpty { error = "Give your habit a name."; nameFocused = true; return }
        if trimmed.count > HabitOptions.maxName { error = "Keep it under \(HabitOptions.maxName) characters."; return }
        if others.contains(trimmed.lowercased()) { error = "You already have a habit with this name."; nameFocused = true; return }
        if days.isEmpty { scheduleError = true; return }
        let fields = HabitFields(name: trimmed, icon: icon, emoji: emoji, color: color, schedule: schedule)
        if reminders.enabled { model.requestNotificationPermission() }
        if let habit { model.updateHabit(habit.id, fields, reminders: reminders) } else { model.addHabit(fields, reminders: reminders) }
        close()
    }
}
