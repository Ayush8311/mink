import MINKCore
import SwiftUI

/// A request to show the Add/Edit Task popup (⌘T, calendar, "Add task" buttons).
struct ComposerRequest: Identifiable, Equatable {
    enum Target { case window, panel, capture }
    let id = UUID()
    var task: TaskItem?
    var date: String?
    var time: String?
    var listId: String?
    var target: Target
    var initialName = ""
    var duplicate: TaskItem?
    var focusSubtasks = false
}

/// The Add Task popup, adapted from Android's `TaskFormSheet`: name, priority chips (tap
/// again for none), list chips (General + lists), optional due date with "Add time",
/// notes. Saves through the same `AppModel.addTask` / `updateTask` as every other path.
/// Return creates, Esc cancels, Tab moves between fields.
struct TaskComposer: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accentTokens) private var accent
    let request: ComposerRequest
    var captured: (() -> Void)? = nil
    let close: () -> Void

    @State private var reminders = ReminderConfiguration()
    @State private var newId = IDs.new()
    @State private var name = ""
    @State private var notes = ""
    @State private var priority: Priority?
    @State private var listId: String?
    @State private var date: String?
    @State private var time: String?
    @State private var pickingDate = false
    @State private var error: String?
    @State private var loaded = false
    @State private var parsed = TaskCapture.Result()
    @State private var parseInput = false
    @State private var manual: Set<TaskCapture.Attribute> = []
    @State private var parsedReminderID = UUID()
    @State private var effort = ""
    @State private var duration = ""
    @State private var showDetails = true
    @State private var saving = false
    @State private var subtasks: [SubtaskDraft] = []
    @State private var showSubtasks = false
    @State private var interpretAsBlock = false
    @FocusState private var focus: Field?
    enum Field { case name, notes }

    private var editing: TaskItem? { request.task }

    private var taskTitle: String { parseInput ? parsed.title : name }

    private var taskDate: String? {
        if !parseInput || manual.contains(.date) { return date }
        return parsed.day ?? date ?? (parsed.time != nil && !manual.contains(.time) ? model.today : nil)
    }

    private var taskTime: String? {
        guard taskDate != nil else { return nil }
        if !parseInput || manual.contains(.time) { return time }
        return parsed.time ?? time
    }

    private var taskPriority: Priority? {
        if !parseInput || manual.contains(.priority) { return priority }
        return parsed.priority ?? priority
    }

    private var taskListID: String? {
        parseInput && !manual.contains(.list) && parsed.has(.list) ? parsed.listID : listId
    }

    private var taskReminders: ReminderConfiguration {
        if parseInput && !manual.contains(.reminder), let kind = parsed.reminder {
            return .init(enabled: true, reminders: [Reminder(id: parsedReminderID, kind: kind, epochMillis: parsed.absoluteReminder)])
        }
        return reminders
    }

    private var estimatedMinutes: String {
        if parseInput && !manual.contains(.estimate), let minutes = parsed.effortMinutes {
            return interpretAsBlock ? "" : String(minutes)
        }
        return effort
    }

    private var scheduledMinutes: String {
        if parseInput && !manual.contains(.timeRange) {
            if let minutes = parsed.scheduledMinutes { return String(minutes) }
            if interpretAsBlock, let minutes = parsed.effortMinutes { return String(minutes) }
        }
        return duration
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider().overlay(W.border)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    nameField
                    if request.target == .capture { FeatureGuideBanner(guide: .capture) }
                    section("Priority", optional: true) {
                        HStack(spacing: 8) {
                            ForEach(Priority.allCases) { p in
                                chip(p.label, selected: taskPriority == p, bg: W.prioritySoft(p), fg: W.priorityInk(p)) {
                                    priority = taskPriority == p ? nil : p
                                    manual.insert(.priority)
                                }
                            }
                        }
                    }
                    section("List") {
                        FlowLayout(spacing: 8) {
                            chip("General", symbol: "tray", selected: taskListID == nil) { listId = nil; manual.insert(.list) }
                            ForEach(model.lists) { list in
                                chip(list.displayName, symbol: "circle.fill", selected: taskListID == list.id, fg: list.color.map(Mink.habit)) {
                                    listId = list.id
                                    manual.insert(.list)
                                }
                            }
                        }
                    }
                    section("Due", optional: true) { dueControls }
                    SubtaskEditor(items: $subtasks, expanded: $showSubtasks)
                    DisclosureGroup("Timing, Reminders and Notes", isExpanded: $showDetails) {
                        VStack(alignment: .leading, spacing: 14) {
                            timingControls
                            ReminderEditor(configuration: Binding(get: { taskReminders }, set: {
                                reminders = $0; manual.insert(.reminder)
                            }), hasTaskTime: taskDate != nil && taskTime != nil)
                            section("Notes", optional: true) {
                                TextField("Add details", text: $notes, axis: .vertical)
                                    .lineLimit(2...6).textFieldStyle(.plain).font(.system(size: 14))
                                    .focused($focus, equals: .notes)
                                    .padding(10)
                                    .background(W.surfaceMuted, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(focus == .notes ? accent.base : W.borderStrong))
                                    .onChange(of: notes) { _, v in if v.count > TaskRules.maxTaskNotes { notes = String(v.prefix(TaskRules.maxTaskNotes)) } }
                            }
                        }
                        .padding(.top, 8)
                    }
                }
                .padding(20)
            }
            if editing != nil {
                Divider().overlay(W.border)
                HStack {
                    Button { if let editing { model.deleteTask(editing.id) }; close() } label: { Label("Delete", systemImage: "trash") }.buttonStyle(PillStyle(kind: .dangerGhost, small: true))
                    Spacer()
                    if let t = editing {
                        Button(t.isDone ? "Mark as not done" : "Mark as done") { model.setTaskDone(t.id, !t.isDone); close() }
                            .buttonStyle(PillStyle(kind: .tertiary, small: true))
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
            }
        }
        .frame(width: 460)
        .frame(minHeight: 420, maxHeight: 640)
        .background(W.surface)
        .onAppear(perform: load)
        .onChange(of: parseInput) { updateParsing() }
        .onChange(of: model.lists) { if parseInput { updateParsing() } }
    }

    // MARK: Parts

    private var header: some View {
        HStack {
            Button("Cancel", action: close).buttonStyle(PillStyle(kind: .ghost, small: true)).keyboardShortcut(.cancelAction)
            Spacer()
            Text(editing != nil ? "Edit Task" : request.target == .capture ? "Quick Capture" : "New Task").font(.system(size: 15, weight: .semibold))
            Spacer()
            Button(editing == nil ? "Create" : "Save", action: save).buttonStyle(PillStyle(small: true)).keyboardShortcut(.defaultAction)
                .disabled(saving || taskTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
    }

    private var nameField: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("What needs doing?", text: $name)
                .textFieldStyle(.plain).font(.system(size: 18, weight: .medium))
                .focused($focus, equals: .name)
                .onSubmit(save)
                .onChange(of: name) { _, v in
                    let limit = parseInput ? TaskRules.maxTaskName + 360 : TaskRules.maxTaskName
                    if v.count > limit { name = String(v.prefix(limit)) }
                    updateParsing()
                    error = nil
                }
                .accessibilityLabel("Task name")
            Rectangle().fill(error != nil ? W.danger : (focus == .name ? accent.base : W.borderStrong)).frame(height: focus == .name ? 2 : 1)
            if let error { Text(error).font(.system(size: 12)).foregroundStyle(W.danger) }
            if editing == nil && request.duplicate == nil {
                Toggle("Interpret dates and task attributes", isOn: $parseInput).toggleStyle(.checkbox).font(.caption)
                if parseInput { interpretation }
            }
        }
    }

    @ViewBuilder private var interpretation: some View {
        if !parsed.matches.isEmpty {
            let text = name as NSString
            Text("Title: " + parsed.title).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            FlowLayout(spacing: 5) {
                ForEach(parsed.matches, id: \.range) { match in
                    if NSMaxRange(match.range) <= text.length {
                        let overridden = manual.contains(match.attribute)
                            || (match.attribute == .timeRange && manual.contains(.time))
                        Text(text.substring(with: match.range))
                            .font(.caption).padding(.horizontal, 7).padding(.vertical, 3)
                            .foregroundStyle(overridden ? .secondary : accent.text)
                            .background(overridden ? W.fill : accent.soft, in: Capsule())
                            .accessibilityHint(overridden ? "Replaced by your edits below." : "Applied to this task.")
                    }
                }
            }
        }
        ForEach(parsed.issues, id: \.range) { issue in
            Label(issue.message, systemImage: "exclamationmark.circle")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var timingControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            minutesField("Estimated effort", text: Binding(get: { estimatedMinutes }, set: {
                effort = $0; manual.insert(.estimate)
            }))
            Menu("Effort Presets") {
                ForEach([15, 30, 60, 120], id: \.self) { minutes in
                    Button("\(minutes) minutes") { effort = String(minutes); manual.insert(.estimate) }
                }
            }
            .controlSize(.small)
            if let editing {
                LabeledContent("Recorded focus", value: Duration.seconds(model.recordedFocus(taskID: editing.id))
                    .formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))).font(.caption)
            }
            minutesField("Calendar duration", text: Binding(get: { scheduledMinutes }, set: {
                duration = $0; manual.insert(.timeRange)
            }))
            if parseInput && parsed.effortMayBeSchedule && parsed.scheduledMinutes == nil && taskTime != nil {
                Toggle("Use the parsed duration for the calendar block", isOn: $interpretAsBlock)
                    .toggleStyle(.checkbox)
            }
        }
    }

    private func minutesField(_ label: String, text: Binding<String>) -> some View {
        HStack {
            Text(label)
            Spacer()
            TextField("Minutes", text: text).textFieldStyle(.roundedBorder)
                .monospacedDigit().frame(width: 80).accessibilityLabel(label + " in minutes")
        }
        .font(.caption)
    }

    private func setDate(_ value: String?) { date = value; manual.insert(.date) }
    private func setTime(_ value: String?) { time = value; manual.insert(.time) }

    @ViewBuilder private var dueControls: some View {
        if let d = taskDate {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    chip(Dates.formatDueDate(d, today: model.today), symbol: "calendar", selected: pickingDate) { withAnimation(.easeOut(duration: 0.18)) { pickingDate.toggle() } }
                    if let t = taskTime {
                        DatePicker("Time", selection: Binding(get: { TaskEditor.time(t) }, set: { setTime(TaskRules.clock($0)) }), displayedComponents: .hourAndMinute)
                            .labelsHidden().datePickerStyle(.stepperField)
                        Button("Remove time") { setTime(nil) }.buttonStyle(PillStyle(kind: .tertiary, small: true))
                    } else {
                        Button { setTime(TaskRules.suggestedTime(day: d, today: model.today)) } label: { Label("Add time", systemImage: "clock") }
                            .buttonStyle(PillStyle(kind: .tertiary, small: true))
                    }
                    Spacer(minLength: 0)
                    Button("Clear") { setDate(nil); setTime(nil); pickingDate = false }.buttonStyle(PillStyle(kind: .ghost, small: true))
                }
                if pickingDate {
                    DatePicker("Date", selection: Binding(get: { Dates.date(d) }, set: { setDate(Dates.toKey($0)) }), displayedComponents: .date)
                        .labelsHidden().datePickerStyle(.graphical).frame(maxWidth: 260)
                        .transition(.opacity)
                }
            }
        } else {
            HStack(spacing: 8) {
                quickDate("Today", model.today)
                quickDate("Tomorrow", Dates.addDays(model.today, 1))
                quickDate("Next week", Dates.addDays(Dates.weekStart(model.today), 7))
                Button { setDate(model.today); pickingDate = true } label: { Label("Pick a date", systemImage: "calendar") }
                    .buttonStyle(PillStyle(kind: .tertiary, small: true))
            }
        }
    }

    private func quickDate(_ label: String, _ key: String) -> some View {
        chip(label, selected: false) { setDate(key) }
    }

    private func section<C: View>(_ title: String, optional: Bool = false, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(W.text2)
                if optional { Text("Optional").font(.system(size: 11)).foregroundStyle(W.text3) }
            }
            content()
        }
    }

    private func chip(_ label: String, symbol: String? = nil, selected: Bool, bg: Color? = nil, fg: Color? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol { Image(systemName: symbol).font(.system(size: 11)).foregroundStyle(fg ?? (selected ? accent.text : W.text2)) }
                Text(label).lineLimit(1)
            }
            .font(.system(size: 13, weight: selected ? .semibold : .medium))
            .padding(.horizontal, 12).frame(height: 30)
            .foregroundStyle(selected ? (fg ?? accent.text) : W.text2)
            .background(selected ? (bg ?? accent.soft) : W.fill, in: Capsule())
            .overlay(Capsule().strokeBorder(selected ? (fg ?? accent.base).opacity(0.5) : .clear))
            .contentShape(Capsule())
        }
        .buttonStyle(PressScale())
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .animation(.easeOut(duration: 0.12), value: selected)
    }

    // MARK: Actions

    private func load() {
        guard !loaded else { return }
        loaded = true
        showDetails = request.target != .capture
        showSubtasks = request.focusSubtasks
        reminders = model.reminders(for: editing?.id, habit: false)
        if let t = editing ?? request.duplicate {
            if request.duplicate != nil { reminders = model.reminders(for: t.id, habit: false) }
            name = t.name; notes = t.notes; priority = t.priority; listId = t.listId; date = t.dueDate; time = t.dueTime
            effort = t.timing.effortMinutes.map(String.init) ?? ""
            duration = t.timing.scheduledMinutes.map(String.init) ?? ""
            subtasks = t.subtasks.map { item in
                request.duplicate != nil ? SubtaskDraft(title: item.title) : SubtaskDraft(item)
            }
        } else {
            parseInput = model.prefs.parseTaskInput
            name = request.initialName
            date = request.date
            time = request.date != nil ? request.time : nil
            priority = model.prefs.defaultTaskPriority
            effort = model.prefs.defaultTaskEffort > 0 ? String(model.prefs.defaultTaskEffort) : ""
            listId = request.listId.flatMap { id in model.lists.contains { $0.id == id } ? id : nil }
        }
        updateParsing()
        DispatchQueue.main.async { focus = .name }
    }

    private func updateParsing() {
        parsed = parseInput ? TaskCapture.parse(name, lists: model.lists) : .init()
    }

    private func save() {
        guard !saving else { return }
        if let e = TaskRules.validateTaskName(taskTitle) { error = e; focus = .name; return }
        let effort = Int(estimatedMinutes)
        let duration = Int(scheduledMinutes)
        if (!estimatedMinutes.isEmpty && !(effort.map { (1...1440).contains($0) } ?? false)) ||
            (!scheduledMinutes.isEmpty && !(duration.map { (1...1440).contains($0) } ?? false)) {
            error = "Enter timing values between 1 and 1440 minutes."
            showDetails = true
            return
        }
        if let date = taskDate, let time = taskTime, parseInput, !TaskCapture.isValidLocalTime(day: date, time: time) {
            error = "That clock time does not occur on the chosen date. Select another time."
            return
        }
        if parseInput && !manual.contains(.reminder), let reminder = parsed.reminder,
           reminder != .absolute && taskTime == nil {
            error = "Choose a date and time for the relative reminder."
            return
        }
        var fields = TaskFields(name: taskTitle, notes: notes, dueDate: taskDate, dueTime: taskTime, priority: taskPriority, listId: taskListID)
        fields.timing = .init(scheduledMinutes: duration, effortMinutes: effort)
        guard subtasks.allSatisfy({ TaskRules.validateTaskName($0.title) == nil }) else {
            error = "Give each subtask a name, or remove the empty entry."
            showSubtasks = true
            return
        }
        fields.subtasks = subtasks
        if taskReminders.enabled { model.requestNotificationPermission() }
        if let t = editing {
            model.updateTask(t.id, fields, reminders: taskReminders)
            close()
        } else {
            saving = true
            model.addTask(fields, id: newId, reminders: taskReminders) { success in
                saving = false
                if success {
                    if let captured { captured() } else { close() }
                } else {
                    error = "MINK couldn’t save this task. Your draft is still here."
                }
            }
        }
    }
}

/// Wraps chips onto as many lines as needed.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        rows(proposal.width ?? .infinity, subviews).size
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (i, p) in rows(bounds.width, subviews).points.enumerated() {
            subviews[i].place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: .unspecified)
        }
    }
    private func rows(_ width: CGFloat, _ subviews: Subviews) -> (points: [CGPoint], size: CGSize) {
        var points: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width { x = 0; y += line + spacing; line = 0 }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            widest = max(widest, x - spacing)
            line = max(line, size.height)
        }
        return (points, CGSize(width: widest, height: y + line))
    }
}
