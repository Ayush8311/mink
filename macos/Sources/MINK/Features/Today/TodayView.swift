import MINKCore
import SwiftUI

struct PanelTodayPage: View {
    var expanded: Bool
    var active = true

    var body: some View {
        TodayDashboardView(mode: expanded ? .expanded : .compact, active: active)
    }
}

struct TodayHabitRow: View {
    @Environment(AppModel.self) private var model
    @Environment(Shell.self) private var shell
    @Environment(\.calendarComposerTarget) private var target
    let habit: Habit
    @State private var hover = false

    var body: some View {
        let today = model.today
        let occurrence = Stats.occurrence(habit, model.completions, today, today: today)
        let done = occurrence == .completed
        let streak = Stats.currentStreak(model.completions[habit.id], today: today, schedule: habit.schedule, exceptions: habit.exceptions)
        Button {
            if case .skipped = occurrence { model.changeHabitOccurrence(habit.id, action: .unskip(day: today)) }
            else { model.setCheckIn(habit.id, day: today, done: !done) }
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
                if case .skipped = occurrence {
                    Label("Skipped", systemImage: "arrow.uturn.forward").font(.caption).foregroundStyle(.secondary)
                } else {
                    CheckCircle(done: done, tint: Mink.habit(habit.color), size: 20)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(hover ? Mink.cardHover : Mink.card, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .accessibilityLabel(habit.name)
        .accessibilityValue(occurrence.label)
        .contextMenu {
            Button("Edit Habit…") { shell.openHabitFromPalette(habit.id, target: target) }
            HabitOccurrenceActions(habit: habit, day: today, includePause: true)
        }
    }
}
