import MINKCore
import SwiftUI

struct CalendarExportRequest: Identifiable {
    let id = UUID()
    let task: TaskItem
    let target: ComposerRequest.Target
    let accountScope: String
    var linkKey: String { accountScope + task.id }
}

struct AppleCalendarTaskAction: View {
    @Environment(AppModel.self) private var model
    @Environment(\.calendarComposerTarget) private var target
    let task: TaskItem

    var body: some View {
        if let account = model.deviceAccountScope {
            let linked = model.appleCalendar.link(for: account + task.id) != nil
            Button(linked ? "Manage Linked Calendar Event…" : "Add to Apple Calendar…") {
                model.calendarExportRequest = .init(task: task, target: target, accountScope: account)
            }
        }
    }
}

private struct CalendarExportPresentation: ViewModifier {
    @Environment(AppModel.self) private var model
    let target: ComposerRequest.Target

    func body(content: Content) -> some View {
        content.sheet(item: Binding(
            get: { model.calendarExportRequest?.target == target ? model.calendarExportRequest : nil },
            set: { if $0 == nil, model.calendarExportRequest?.target == target { model.calendarExportRequest = nil } }
        )) { request in
            CalendarExportForm(request: request).environment(model)
        }
    }
}

extension View {
    func calendarExportPresentation(_ target: ComposerRequest.Target) -> some View {
        modifier(CalendarExportPresentation(target: target))
    }
}

private struct CalendarExportForm: View {
    @Environment(AppModel.self) private var model
    let request: CalendarExportRequest
    @State private var title = ""
    @State private var calendarID = ""
    @State private var start = Date()
    @State private var duration = 60
    @State private var link = false
    @State private var error: String?
    @State private var saving = false
    @State private var confirmUnlink = false
    @State private var manuallySelectedCalendar = false

    private var calendar: AppleCalendar { model.appleCalendar }
    private var linked: Bool { calendar.link(for: request.linkKey) != nil }

    private var taskStart: Date? {
        guard let day = request.task.dueDate, let time = request.task.dueTime,
              TaskCapture.isValidLocalTime(day: day, time: time) else { return nil }
        let minute = TaskCalendar.minutes(time)
        return Calendar.current.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: Dates.date(day))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(linked ? "Linked Apple Calendar Event" : "Add to Apple Calendar").font(.headline)
            if taskStart == nil {
                Text("Choose a start date and time for this task first.")
                Button("Schedule Task…") {
                    model.calendarExportRequest = nil
                    Task { @MainActor in
                        model.compose(request.target, task: request.task)
                    }
                }
            } else if !calendar.available {
                Text("MINK uses Calendar access to show selected calendars and export the tasks you confirm.")
                    .foregroundStyle(.secondary)
                Text(calendar.access.label).font(.caption)
                if calendar.access == .denied || calendar.access == .restricted {
                    Button("Open Calendar Privacy Settings") { calendar.openPrivacySettings() }
                } else {
                    Button("Enable Apple Calendar") { calendar.setEnabled(true) }
                        .disabled(calendar.requesting)
                }
            } else {
                form
            }
            if let error { Text(error).font(.caption).foregroundStyle(Mink.danger) }
            HStack {
                Spacer()
                Button("Cancel") { model.calendarExportRequest = nil }.keyboardShortcut(.cancelAction)
                    .disabled(saving)
                if taskStart != nil, calendar.available {
                    Button(linked ? "Update Linked Event" : "Export", action: save)
                        .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
                        .disabled(calendarID.isEmpty || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || saving)
                }
            }
        }
        .padding(20)
        .frame(width: 420)
        .onAppear(perform: load)
        .onChange(of: calendar.writable, initial: true) { chooseCalendar() }
        .task(id: calendar.available) {
            guard linked, let original = await calendar.currentCalendarID(for: request.linkKey),
                  !Task.isCancelled, !manuallySelectedCalendar,
                  calendar.writable.contains(where: { $0.id == original }) else { return }
            calendarID = original
        }
        .alert("Unlink Calendar Event?", isPresented: $confirmUnlink) {
            Button("Cancel", role: .cancel) {}
            Button("Unlink") { calendar.unlink(request.linkKey); model.calendarExportRequest = nil }
        } message: {
            Text("The event stays in Apple Calendar. MINK removes its association with this task.")
        }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Event title", text: $title)
            Picker("Calendar", selection: Binding(get: { calendarID }, set: {
                calendarID = $0
                manuallySelectedCalendar = true
            })) {
                if calendar.writable.isEmpty { Text("No writable calendars").tag("") }
                ForEach(calendar.writable) { source in Text(source.name + " — " + source.account).tag(source.id) }
            }
            DatePicker("Start", selection: $start, displayedComponents: [.date, .hourAndMinute])
            Stepper("Duration: \(duration) minutes", value: $duration, in: 1...1440)
            if linked {
                Text("Review and update this event when the task changes. Deleting the task or unlinking it keeps the Calendar event.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Unlink Event…") { confirmUnlink = true }.disabled(saving)
            } else {
                Toggle("Link to this task on this Mac", isOn: $link)
                if link {
                    Text("Future task changes can be sent to this event by choosing Update Linked Event.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .disabled(saving)
    }

    private func load() {
        title = request.task.name
        start = taskStart ?? Date()
        duration = request.task.timing.scheduledMinutes ?? 60
        link = model.prefs.linkExportsByDefault
        chooseCalendar()
    }

    private func chooseCalendar() {
        let available = calendar.writable
        if available.contains(where: { $0.id == calendarID }) { return }
        let preferred = model.prefs.defaultExportCalendarID
        calendarID = available.first { $0.id == preferred }?.id ?? available.first?.id ?? ""
    }

    private func save() {
        guard !saving, model.deviceAccountScope == request.accountScope,
              model.tasks.contains(where: { $0.id == request.task.id }) else {
            error = "This task is no longer available in the current account."
            return
        }
        let update = linked
        let export = CalendarExport(title: title, calendarID: calendarID, start: start, end: start.addingTimeInterval(Double(duration) * 60))
        saving = true
        error = nil
        Task {
            defer { saving = false }
            do {
                try await calendar.export(export, linkKey: link || update ? request.linkKey : nil, updateLinked: update)
                if model.calendarExportRequest?.id == request.id { model.calendarExportRequest = nil }
            } catch let failure as CalendarExportError {
                error = failure.message
            } catch {
                self.error = "Apple Calendar couldn’t save the event. Review its details and try again."
            }
        }
    }
}
