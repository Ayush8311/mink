import MINKCore
import SwiftUI

struct BulkTaskActions: View {
    @Environment(AppModel.self) private var model
    @Environment(\.calendarComposerTarget) private var target
    let ids: Set<String>

    var body: some View {
        Button("Mark as Done") { apply(.completion(true), title: "Completed tasks", symbol: "checkmark.circle") }
        Button("Mark as Not Done") { apply(.completion(false), title: "Reopened tasks", symbol: "circle") }
        Menu("Move to List") {
            Button("General") { move(nil, name: "General") }
            ForEach(model.lists) { list in
                Button(list.displayName) { move(list.id, name: list.displayName) }
            }
        }
        Menu("Reschedule") {
            Button("Today") { apply(.schedule(.day(model.today)), title: "Scheduled tasks for today", symbol: "calendar") }
            Button("Tomorrow") {
                apply(.schedule(.day(Dates.addDays(model.today, 1))), title: "Scheduled tasks for tomorrow", symbol: "calendar")
            }
            Button("Choose Date…") { model.bulkTaskRequest = .init(ids: ids, target: target, action: .schedule) }
        }
        Menu("Priority") {
            Button("None") { priority(nil) }
            ForEach(Priority.allCases) { value in
                Button(value.label) { priority(value) }
            }
        }
        Button("Configure Reminders…") { model.bulkTaskRequest = .init(ids: ids, target: target, action: .reminders) }
        Divider()
        Button("Delete Tasks…", role: .destructive) { model.bulkTaskRequest = .init(ids: ids, target: target, action: .delete) }
    }

    private func move(_ id: String?, name: String) {
        apply(.list(id), title: "Moved tasks to " + name, symbol: "folder")
    }

    private func priority(_ value: Priority?) {
        apply(.priority(value), title: "Changed task priorities", symbol: "flag")
    }

    private func apply(_ action: MinkStore.TaskChangeAction, title: String, symbol: String) {
        model.changeTasks(ids, action: action, title: title, symbol: symbol)
    }
}


struct TaskSelectionBar: View {
    @Environment(AppModel.self) private var model
    let scope: [String]

    var body: some View {
        let selected = model.selectedTaskIDs.intersection(scope)
        if selected.count > 1 {
            HStack {
                Text("\(selected.count) selected").monospacedDigit()
                Spacer()
                Menu("Actions") { BulkTaskActions(ids: selected) }
                Button("Clear") { model.clearTaskSelection() }.buttonStyle(.borderless)
            }
            .font(.caption)
        }
    }
}

private struct TaskSelectionKeyboard: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.calendarComposerTarget) private var target
    let scope: [String]

    func body(content: Content) -> some View {
        content
            .focusable()
            .onKeyPress(phases: .down) { press in
                guard !(NSApp.keyWindow?.firstResponder is NSText) else { return .ignored }
                if let event = NSApp.currentEvent,
                   let shortcut = Shortcut(event: event), model.prefs.binding(for: .selectTasks) == shortcut, !scope.isEmpty {
                    model.selectTasks(scope)
                    return .handled
                }
                if [KeyEquivalent.upArrow, .downArrow].contains(press.key),
                   press.modifiers.isEmpty || press.modifiers == .shift {
                    let selected = model.selectAdjacentTask(in: scope, forward: press.key == .downArrow, extending: press.modifiers == .shift)
                    return selected ? .handled : .ignored
                }
                if press.key == .return, press.modifiers.isEmpty,
                   let id = model.selectedTaskIDs.intersection(scope).first,
                   model.selectedTaskIDs.intersection(scope).count == 1,
                   let task = model.tasks.first(where: { $0.id == id }) {
                    model.compose(target, task: task)
                    return .handled
                }
                return .ignored
            }
            .onExitCommand { model.clearTaskSelection() }
    }
}

extension View {
    func taskSelectionKeyboard(scope: [String]) -> some View {
        modifier(TaskSelectionKeyboard(scope: scope))
    }
}


struct BulkTaskRequest: Identifiable {
    enum Action { case delete, reminders, schedule }
    let id = UUID()
    let ids: Set<String>
    let target: ComposerRequest.Target
    let action: Action
}

private struct BulkTaskPresentation: ViewModifier {
    @Environment(AppModel.self) private var model
    let target: ComposerRequest.Target

    private func request(_ action: BulkTaskRequest.Action) -> BulkTaskRequest? {
        guard let request = model.bulkTaskRequest, request.target == target, request.action == action else { return nil }
        return request
    }

    func body(content: Content) -> some View {
        content
            .alert("Delete Selected Tasks?", isPresented: Binding(
                get: { request(.delete) != nil },
                set: { if !$0 && request(.delete) != nil { model.bulkTaskRequest = nil } }
            ), presenting: request(.delete)) { captured in
                Button("Cancel", role: .cancel) {}
                Button("Delete \(captured.ids.count) Tasks", role: .destructive) { model.deleteTasks(captured.ids) }
            } message: { captured in
                Text("This removes \(captured.ids.count) tasks and cancels their pending reminders. You can undo this during this session.")
            }
            .sheet(item: Binding(
                get: { request(.reminders) ?? request(.schedule) },
                set: { if $0 == nil, request(.reminders) != nil || request(.schedule) != nil { model.bulkTaskRequest = nil } }
            )) { request in
                if request.action == .schedule { BulkScheduleForm(ids: request.ids).environment(model) }
                else { BulkReminderForm(request: request).environment(model) }
            }
    }
}

private struct BulkScheduleForm: View {
    @Environment(AppModel.self) private var model
    let ids: Set<String>
    @State private var date = Date()
    @State private var allDay = false

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text("Reschedule \(ids.count) Tasks").font(.headline)
            DatePicker("Date", selection: $date, displayedComponents: .date)
            Toggle("Make every task all-day", isOn: $allDay)
            Text(allDay ? "Removes the selected tasks’ start times." : "Scheduled tasks keep their current start times.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel") { model.bulkTaskRequest = nil }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    let day = Dates.toKey(date)
                    let destination: MinkStore.TaskScheduleDestination = allDay ? .allDay(day) : .day(day)
                    model.changeTasks(ids, action: .schedule(destination), title: "Rescheduled \(ids.count) tasks", symbol: "calendar")
                    model.bulkTaskRequest = nil
                }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
            }
        }
        .padding(17)
        .frame(width: 375)
    }
}

private struct BulkReminderForm: View {
    @Environment(AppModel.self) private var model
    @State private var configuration = ReminderConfiguration()
    let request: BulkTaskRequest

    private var hasTaskTime: Bool {
        let tasks = model.tasks.filter { request.ids.contains($0.id) }
        return tasks.count == request.ids.count && tasks.allSatisfy { $0.dueDate != nil && $0.dueTime != nil }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Reminders for \(request.ids.count) Tasks").font(.headline)
            Text("Save replaces the reminder configuration for every selected task.").font(.caption).foregroundStyle(.secondary)
            ReminderEditor(configuration: $configuration, hasTaskTime: hasTaskTime)
            HStack {
                Spacer()
                Button("Cancel") { model.bulkTaskRequest = nil }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    model.changeTasks(request.ids, action: .reminders(configuration), title: "Updated task reminders", symbol: "bell")
                    model.bulkTaskRequest = nil
                }
                .keyboardShortcut(.defaultAction)
                .disabled(configuration.enabled && !hasTaskTime && configuration.reminders.contains { $0.kind != .absolute })
            }
        }
        .padding(20)
        .frame(width: 390)
    }
}

extension View {
    func bulkTaskPresentation(target: ComposerRequest.Target) -> some View {
        modifier(BulkTaskPresentation(target: target))
    }
}
