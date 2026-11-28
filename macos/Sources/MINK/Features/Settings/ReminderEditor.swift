import MINKCore
import SwiftUI

struct ReminderEditor: View {
    @Environment(AppModel.self) private var model
    @Binding var configuration: ReminderConfiguration
    var habit = false
    var hasTaskTime = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Notifications", isOn: Binding(get: { configuration.enabled }, set: { enabled in
                configuration.enabled = enabled
                if enabled {
                    if configuration.reminders.isEmpty { configuration.reminders = [Reminder()] }
                    model.requestNotificationPermission()
                }
            }))
            if configuration.enabled {
                if habit {
                    if configuration.habitTime != nil {
                        DatePicker("Habit time", selection: clockBinding($configuration.habitTime), displayedComponents: .hourAndMinute)
                            .datePickerStyle(.field)
                    } else {
                        Button("Set habit time…") { configuration.habitTime = TaskRules.clock(Date()) }
                    }
                } else if !hasTaskTime && configuration.reminders.contains(where: { $0.kind != .absolute }) {
                    Text("Choose a due date and time above or use a custom reminder date.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                ForEach($configuration.reminders) { $reminder in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Picker("Timing", selection: $reminder.kind) {
                                ForEach(kinds, id: \.self) { kind in Text(kind.label).tag(kind) }
                            }
                            .labelsHidden()
                            IconButton(symbol: "minus.circle", label: "Remove reminder") {
                                configuration.reminders.removeAll { $0.id == reminder.id }
                            }
                        }
                        if reminder.kind == .clock {
                            DatePicker("Reminder time", selection: clockBinding($reminder.localTime), displayedComponents: .hourAndMinute)
                                .datePickerStyle(.field)
                        } else if reminder.kind == .absolute {
                            DatePicker("Reminder date and time", selection: Binding(
                                get: { Date(timeIntervalSince1970: Double(reminder.epochMillis ?? 0) / 1000) },
                                set: { reminder.epochMillis = Int64($0.timeIntervalSince1970 * 1000) }
                            ))
                            .datePickerStyle(.field)
                        }
                    }
                    .onChange(of: reminder.kind) { _, kind in
                        if kind == .clock && reminder.localTime == nil {
                            reminder.localTime = configuration.habitTime ?? TaskRules.clock(Date())
                        }
                        if kind == .absolute && reminder.epochMillis == nil {
                            reminder.epochMillis = Int64(Date().addingTimeInterval(3600).timeIntervalSince1970 * 1000)
                        }
                    }
                }
                Button {
                    configuration.reminders.append(Reminder())
                } label: {
                    Label("Add Reminder", systemImage: "plus")
                }
                if model.notifications.authorization == .denied {
                    NotificationAuthorizationRow()
                }
            }
        }
    }

    private var kinds: [Reminder.Kind] {
        habit ? [.scheduled, .clock] : Reminder.Kind.allCases.filter { $0 != .clock }
    }

    private func clockBinding(_ time: Binding<String?>) -> Binding<Date> {
        Binding(get: {
            let parts = (time.wrappedValue ?? "00:00").split(separator: ":").compactMap { Int($0) }
            guard parts.count == 2 else { return Date() }
            return Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: Date()) ?? Date()
        }, set: { time.wrappedValue = TaskRules.clock($0) })
    }
}

struct NotificationAuthorizationRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch model.notifications.authorization {
            case .authorized, .provisional:
                Label("macOS notifications allowed", systemImage: "bell")
            case .denied:
                Label("macOS notifications are blocked", systemImage: "bell.slash")
                Button("Open Notification Settings") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                        NSWorkspace.shared.open(url)
                    }
                }
            default:
                Text("macOS asks for permission when you enable a reminder.")
            }
        }
        .font(.caption)
        .task { await model.notifications.refreshAuthorization() }
    }
}
