import MINKCore
import SwiftUI

struct BulkTaskActions: View {
    @Environment(AppModel.self) private var model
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
        }
        Menu("Priority") {
            Button("None") { priority(nil) }
            ForEach(Priority.allCases) { value in
                Button(value.label) { priority(value) }
            }
        }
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
