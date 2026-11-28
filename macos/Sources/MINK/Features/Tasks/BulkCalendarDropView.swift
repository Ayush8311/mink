import MINKCore
import SwiftUI

struct BulkCalendarDropRequest: Identifiable {
    let id = UUID()
    let proposals: [TaskScheduleProposal]
    let target: ComposerRequest.Target
}

struct BulkCalendarDropPresentation: ViewModifier {
    @Environment(AppModel.self) private var model
    let target: ComposerRequest.Target

    func body(content: Content) -> some View {
        content.sheet(item: Binding(
            get: { model.calendarDropPreview?.target == target ? model.calendarDropPreview : nil },
            set: { if $0 == nil && model.calendarDropPreview?.target == target { model.calendarDropPreview = nil } }
        )) { request in
            BulkCalendarDropForm(request: request).environment(model)
        }
    }
}

private struct BulkCalendarDropForm: View {
    @Environment(AppModel.self) private var model
    let request: BulkCalendarDropRequest

    private var overlappingStarts: Bool {
        let timed = request.proposals.compactMap { proposal in proposal.time.map { proposal.day + " " + $0 } }
        return Set(timed).count < timed.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Schedule \(request.proposals.count) Tasks").font(.headline)
            Text("Review each destination before moving the group.").font(.caption).foregroundStyle(.secondary)
            List(request.proposals) { proposal in
                LabeledContent(proposal.title) {
                    Text(Dates.formatDueDate(proposal.day, today: model.today) + " · " +
                         (proposal.time.map(model.prefs.formatCalendarTime) ?? "All day"))
                }
            }.frame(height: min(270, CGFloat(request.proposals.count * 34 + 10)))
            if overlappingStarts {
                Label("Some tasks start at the same time.", systemImage: "exclamationmark.circle").font(.caption)
            }
            HStack {
                Spacer()
                Button("Cancel") { model.calendarDropPreview = nil }.keyboardShortcut(.cancelAction)
                Button("Move Tasks") {
                    model.changeTasks(Set(request.proposals.map(\.id)), action: .previewedSchedule(request.proposals),
                                      title: "Rescheduled \(request.proposals.count) tasks", symbol: "calendar")
                    model.calendarDropPreview = nil
                }
                .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
            }
        }
        .padding(16)
        .frame(width: 430)
    }
}
