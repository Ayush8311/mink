import SwiftUI

struct CalendarSettings: View {
    @Environment(AppModel.self) private var model
    @Environment(Shell.self) private var shell
    var panel: Bool
    @AppStorage("calendarMode") private var view = WindowCalendarPage.CalMode.month.rawValue

    var body: some View {
        @Bindable var prefs = model.prefs
        let integration = model.appleCalendar
        VStack(alignment: .leading, spacing: 12) {
            Toggle("Enable Apple Calendar integration", isOn: Binding(
                get: { integration.enabled },
                set: { integration.setEnabled($0) }
            ))
            .disabled(integration.requesting)
            .settingsAnchor("calendar-access")
            LabeledContent("Calendar access", value: integration.access.label)
            FeatureGuideBanner(guide: .calendar)
            Text("Selected calendar events stay on this Mac. MINK exports a task when you confirm it.")
                .font(.caption).foregroundStyle(.secondary)
            if integration.access == .denied || integration.access == .restricted {
                Button("Open Calendar Privacy Settings") { integration.openPrivacySettings() }
            } else if integration.enabled && !integration.available && !integration.requesting {
                Button("Request Calendar Access") { integration.setEnabled(true) }
            }
            if integration.available {
                Divider()
                Text("Visible Calendars").font(.headline)
                if integration.sources.isEmpty { Text("No calendars are available.").foregroundStyle(.secondary) }
                ForEach(integration.sources) { source in
                    Toggle(isOn: Binding(
                        get: { !prefs.hiddenCalendarIDs.contains(source.id) },
                        set: { integration.setVisible($0, source: source) }
                    )) {
                        Label(source.name + " — " + source.account, systemImage: "circle.fill")
                            .foregroundStyle(source.color.map(Mink.habit) ?? .primary)
                    }
                }
                Picker("Export calendar", selection: Binding(
                    get: { integration.writable.contains { $0.id == prefs.defaultExportCalendarID } ? prefs.defaultExportCalendarID : "" },
                    set: { prefs.defaultExportCalendarID = $0 }
                )) {
                    Text("Choose on Export").tag("")
                    ForEach(integration.writable) { source in Text(source.name + " — " + source.account).tag(source.id) }
                }
                Toggle("Link new exports by default", isOn: $prefs.linkExportsByDefault)
            }
            Divider()
            Picker("Calendar view", selection: $view) {
                ForEach(WindowCalendarPage.CalMode.allCases, id: \.rawValue) { mode in Text(mode.label).tag(mode.rawValue) }
            }
            if !panel {
                Toggle("Show task calendar in the full window", isOn: Binding(
                    get: { prefs.calendarVisible },
                    set: { shell.setCalendarVisible($0, target: .window) }
                ))
            }
            Picker("First day of week", selection: $prefs.calendarStartsSunday) {
                Text("Monday").tag(false)
                Text("Sunday").tag(true)
            }
            Picker("Time display", selection: $prefs.calendarClock) {
                ForEach(CalendarClock.allCases) { mode in Text(mode.rawValue).tag(mode) }
            }
            Picker("Snap time slots", selection: $prefs.calendarSnapMinutes) {
                ForEach([5, 10, 15, 30, 60], id: \.self) { minutes in Text("\(minutes) minutes").tag(minutes) }
            }
            Toggle("Show current time on Week and Day views", isOn: $prefs.showCurrentTime)
        }
    }
}
