import MINKCore
import SwiftUI

struct SubtaskEditor: View {
    @Binding var items: [SubtaskDraft]
    @Binding var expanded: Bool
    @FocusState private var focused: String?

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach($items) { $item in
                    let index = items.firstIndex { $0.id == item.id } ?? 0
                    HStack(spacing: 6) {
                        Toggle("Complete subtask", isOn: $item.isDone)
                            .labelsHidden().toggleStyle(.checkbox)
                            .accessibilityLabel(item.title.isEmpty ? "Complete subtask" : "Complete " + item.title)
                        TextField("Subtask title", text: $item.title)
                            .textFieldStyle(.roundedBorder)
                            .focused($focused, equals: item.id)
                            .strikethrough(item.isDone)
                        IconButton(symbol: "chevron.up", label: "Move subtask up", size: 10) {
                            items.swapAt(index, index - 1)
                        }.disabled(index == 0)
                        IconButton(symbol: "chevron.down", label: "Move subtask down", size: 10) {
                            items.swapAt(index, index + 1)
                        }.disabled(index >= items.count - 1)
                        IconButton(symbol: "minus.circle", label: "Remove subtask", size: 11) {
                            let id = item.id
                            items.removeAll { $0.id == id }
                        }
                    }
                }
                Button {
                    let item = SubtaskDraft()
                    items.append(item)
                    focused = item.id
                } label: {
                    Label("Add Subtask", systemImage: "plus")
                }
                .buttonStyle(.borderless)
                .disabled(items.count >= SubtaskChecklist.limit)
            }
            .padding(.top, 8)
        } label: {
            Text(items.isEmpty ? "Subtasks" : "Subtasks · \(items.filter(\.isDone).count) of \(items.count) complete")
        }
    }
}

struct TaskChecklistActions: View {
    @Environment(AppModel.self) private var model
    @Environment(\.calendarComposerTarget) private var target
    let task: TaskItem

    var body: some View {
        Button("Add or Edit Subtasks…") { model.compose(target, task: task, focusSubtasks: true) }
        if !task.subtasks.isEmpty {
            Menu("Subtasks") {
                ForEach(task.subtasks) { item in
                    Toggle(item.title, isOn: Binding(get: { item.isDone }, set: { model.setSubtaskDone(item, $0) }))
                }
            }
        }
    }
}

struct SubtaskProgressLabel: View {
    let subtasks: [Subtask]

    var body: some View {
        if !subtasks.isEmpty {
            let done = subtasks.filter(\.isDone).count
            Label("\(done)/\(subtasks.count)", systemImage: "list.bullet")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .accessibilityLabel("\(done) of \(subtasks.count) subtasks complete")
        }
    }
}
