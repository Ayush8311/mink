import SwiftUI

struct MenuBarSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(Shell.self) private var shell

    var body: some View {
        @Bindable var prefs = model.prefs
        VStack(alignment: .leading, spacing: 10) {
            Toggle("Show MINK in the menu bar", isOn: Binding(get: { prefs.showInMenuBar }, set: { shell.setMenuBar($0) }))
            Picker("Display", selection: $prefs.menuBarMode) {
                ForEach(MenuBarMode.allCases) { Text($0.rawValue).tag($0) }
            }
            Toggle("Show the timer during an active session", isOn: $prefs.menuBarTimerTakeover)
            if prefs.menuBarMode == .next {
                Stepper("Task name length: \(prefs.menuBarMaxCharacters) characters", value: $prefs.menuBarMaxCharacters, in: 8...32)
            }
            let preview = shell.menuBarPreview(prefs.menuBarMode)
            LabeledContent("Preview") {
                HStack(spacing: 5) {
                    Image(systemName: "checklist")
                    if !preview.isEmpty { Text(preview).monospacedDigit() }
                }
            }
            Text("Click to toggle the panel. Control-click or right-click for quick actions.")
                .font(.caption).foregroundStyle(.secondary)
            Button("Reset Menu Bar Appearance") {
                prefs.menuBarMode = .icon
                prefs.menuBarTimerTakeover = true
                prefs.menuBarMaxCharacters = 18
            }
        }
    }
}
