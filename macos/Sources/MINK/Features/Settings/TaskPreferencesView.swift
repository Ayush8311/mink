import MINKCore
import SwiftUI

struct TaskPreferencesView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var prefs = model.prefs
        VStack(alignment: .leading, spacing: 11) {
            Picker("Default list", selection: Binding(get: { model.defaultTaskListID }, set: { model.setDefaultTaskList($0) })) {
                Text("General").tag(String?.none)
                ForEach(model.lists) { list in Text(list.displayName).tag(Optional(list.id)) }
            }
            Picker("Default priority", selection: $prefs.defaultTaskPriority) {
                Text("None").tag(Priority?.none)
                ForEach(Priority.allCases) { priority in Text(priority.label).tag(Optional(priority)) }
            }
            Stepper(value: $prefs.defaultTaskEffort, in: 0...1440, step: 5) {
                Text(prefs.defaultTaskEffort > 0 ? "Default effort: \(prefs.defaultTaskEffort) min" : "Default effort: None")
            }
            Picker("Command–T inside MINK", selection: $prefs.contextualComposer) {
                Text("Quick Capture").tag(false)
                Text("Task Editor in Current Window").tag(true)
            }
            Toggle("Interpret dates and task attributes when creating tasks", isOn: $prefs.parseTaskInput)
            Toggle("Show notes indicators on task rows", isOn: $prefs.showTaskNotesBadge)
            Toggle("Expand newly created task lists", isOn: $prefs.expandNewLists)
            Button("Open Notification Defaults") {
                if let entry = SettingsSearchEntry.category(.notifications) { model.openSetting(entry) }
            }
            Button("Reset Task Preferences") {
                model.setDefaultTaskList(nil)
                prefs.defaultTaskPriority = nil
                prefs.defaultTaskEffort = 0
                prefs.parseTaskInput = true
                prefs.contextualComposer = false
                prefs.showTaskNotesBadge = true
                prefs.expandNewLists = true
            }
        }
    }
}

struct SettingsAnchor: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let id: String

    func body(content: Content) -> some View {
        content
            .id(id)
            .background(model.settingsHighlight == id ? Color.accentColor.opacity(0.11) : .clear,
                        in: RoundedRectangle(cornerRadius: 7))
            .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: model.settingsHighlight)
    }
}

extension View {
    func settingsAnchor(_ id: String) -> some View { modifier(SettingsAnchor(id: id)) }
}
