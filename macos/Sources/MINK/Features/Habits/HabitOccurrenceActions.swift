import MINKCore
import SwiftUI

struct HabitDecision: Identifiable {
    enum Action { case skip(String), pause }
    let id = UUID()
    let habitID: String
    let habitName: String
    let target: ComposerRequest.Target
    let action: Action
}

struct HabitOccurrenceActions: View {
    @Environment(AppModel.self) private var model
    @Environment(\.calendarComposerTarget) private var target
    let habit: Habit
    let day: String
    var includePause = false
    var showEditors = true

    var body: some View {
        switch Stats.occurrence(habit, model.completions, day, today: model.today) {
        case .completed:
            Button("Mark Incomplete") { model.setCheckIn(habit.id, day: day, done: false) }
        case .incomplete:
            Button("Mark Completed") { model.setCheckIn(habit.id, day: day, done: true) }
            Button("Skip Occurrence") { model.changeHabitOccurrence(habit.id, action: .skip(day: day, note: nil)) }
            if showEditors {
                Button("Skip with Note…") {
                    model.habitDecision = .init(habitID: habit.id, habitName: habit.name, target: target, action: .skip(day))
                }
            }
        case .skipped:
            Button("Remove Skip") { model.changeHabitOccurrence(habit.id, action: .unskip(day: day)) }
        default: EmptyView()
        }

        if includePause {
            if habit.exceptions.pause(on: model.today) != nil {
                Button("Resume Habit") { model.changeHabitOccurrence(habit.id, action: .resume) }
            } else {
                Button("Pause Habit") { model.changeHabitOccurrence(habit.id, action: .pause(until: nil)) }
                if showEditors {
                    Button("Pause Until…") {
                        model.habitDecision = .init(habitID: habit.id, habitName: habit.name, target: target, action: .pause)
                    }
                }
            }
        }
    }
}

struct HabitDecisionPresentation: ViewModifier {
    @Environment(AppModel.self) private var model
    let target: ComposerRequest.Target

    func body(content: Content) -> some View {
        content.sheet(item: Binding(
            get: { model.habitDecision?.target == target ? model.habitDecision : nil },
            set: { if $0 == nil && model.habitDecision?.target == target { model.habitDecision = nil } }
        )) { request in
            HabitDecisionForm(request: request).environment(model)
        }
    }
}

private struct HabitDecisionForm: View {
    @Environment(AppModel.self) private var model
    let request: HabitDecision
    @State private var date = Date()
    @State private var note = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(request.habitName).font(.headline)
            switch request.action {
            case .skip(let day):
                Text("Skip " + Dates.formatFullDate(day))
                TextField("Optional note", text: $note).textFieldStyle(.roundedBorder)
            case .pause:
                DatePicker("Resume on", selection: $date, in: Dates.date(Dates.addDays(model.today, 1))..., displayedComponents: .date)
                Text("The habit is paused through the day before this date.").font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("Cancel") { model.habitDecision = nil }.keyboardShortcut(.cancelAction)
                Button("Confirm", action: apply).keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
            }
        }
        .onAppear { date = Dates.date(Dates.addDays(model.today, 1)) }
        .padding(18)
        .frame(width: 350)
    }

    private func apply() {
        switch request.action {
        case .skip(let day): model.changeHabitOccurrence(request.habitID, action: .skip(day: day, note: note))
        case .pause: model.changeHabitOccurrence(request.habitID, action: .pause(until: Dates.toKey(date)))
        }
        model.habitDecision = nil
    }
}
