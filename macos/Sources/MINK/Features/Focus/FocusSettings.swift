import MINKCore
import SwiftUI

struct FocusSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var prefs = model.prefs
        VStack(alignment: .leading, spacing: 10) {
            Picker("Default timer", selection: $prefs.focusOptions.preferredMode) {
                ForEach(FocusMode.allCases) { Text($0.rawValue).tag($0) }
            }
            Stepper("Focus: \(prefs.focusOptions.focusMinutes) min", value: $prefs.focusOptions.focusMinutes, in: 1...180)
                .settingsAnchor("pomodoro")
            Stepper("Short break: \(prefs.focusOptions.shortBreakMinutes) min", value: $prefs.focusOptions.shortBreakMinutes, in: 1...60)
            Stepper("Long break: \(prefs.focusOptions.longBreakMinutes) min", value: $prefs.focusOptions.longBreakMinutes, in: 1...120)
            Stepper("Sessions before long break: \(prefs.focusOptions.sessionsBeforeLongBreak)", value: $prefs.focusOptions.sessionsBeforeLongBreak, in: 1...12)
            Text("MINK waits for you to start the next focus block or break.").font(.caption).foregroundStyle(.secondary)
            Stepper(value: $prefs.focusOptions.dailyGoal, in: 0...1440, step: 5) {
                Text(prefs.focusOptions.dailyGoal == 0 ? "Daily goal: Off" : "Daily goal: \(prefs.focusOptions.dailyGoal) min")
            }
            Toggle("Notify when a focus block or break ends", isOn: Binding(
                get: { prefs.focusOptions.notifyOnCompletion },
                set: { prefs.focusOptions.notifyOnCompletion = $0; if $0 { model.requestNotificationPermission() } }
            ))
            Toggle("Count time when the Mac sleeps", isOn: $prefs.focusOptions.countSleep)
            Divider()
            Toggle("Show the mini-timer during a session", isOn: $prefs.showFocusMiniTimer)
            Picker("Mini-timer position", selection: $prefs.focusMiniTimerPosition) {
                ForEach(MiniTimerPosition.allCases) { Text($0.rawValue).tag($0) }
            }
            Toggle("Keep the mini-timer above other windows", isOn: $prefs.focusMiniTimerOnTop)
            Button("Reset Focus Preferences") {
                prefs.focusOptions = .init()
                prefs.showFocusMiniTimer = false
                prefs.focusMiniTimerPosition = .topRight
                prefs.focusMiniTimerOnTop = true
            }
        }
    }
}
