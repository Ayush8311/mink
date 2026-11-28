import MINKCore
import SwiftUI

/// A request to show the Add/Edit Task popup (⌘T, calendar, "Add task" buttons).
struct ComposerRequest: Identifiable, Equatable {
    enum Target { case window, panel }
    let id = UUID()
    var task: TaskItem?
    var date: String?
    var time: String?
    var listId: String?
    var target: Target
    var initialName = ""
    var duplicate: TaskItem?
}

/// The Add Task popup, adapted from Android's `TaskFormSheet`: name, priority chips (tap
/// again for none), list chips (General + lists), optional due date with "Add time",
/// notes. Saves through the same `AppModel.addTask` / `updateTask` as every other path.
/// Return creates, Esc cancels, Tab moves between fields.
struct TaskComposer: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accentTokens) private var accent
    let request: ComposerRequest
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
    @State private var confirmDelete = false
    @FocusState private var focus: Field?
    enum Field { case name, notes }

    private var editing: TaskItem? { request.task }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider().overlay(W.border)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    nameField
                    section("Priority", optional: true) {
                        HStack(spacing: 8) {
                            ForEach(Priority.allCases) { p in
                                chip(p.label, selected: priority == p, bg: W.prioritySoft(p), fg: W.priorityInk(p)) {
                                    priority = priority == p ? nil : p
                                }
                            }
                        }
                    }
                    section("List") {
                        FlowLayout(spacing: 8) {
                            chip("General", symbol: "tray", selected: listId == nil) { listId = nil }
                            ForEach(model.lists) { list in
                                chip(list.displayName, symbol: "circle.fill", selected: listId == list.id, fg: list.color.map(Mink.habit)) {
                                    listId = list.id
                                }
                            }
                        }
                    }
                    section("Due", optional: true) { dueControls }
                    ReminderEditor(configuration: $reminders, hasTaskTime: date != nil && time != nil)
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
                .padding(20)
            }
            if editing != nil {
                Divider().overlay(W.border)
                HStack {
                    Button { confirmDelete = true } label: { Label("Delete", systemImage: "trash") }.buttonStyle(PillStyle(kind: .dangerGhost, small: true))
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
        .confirmationDialog("Delete “\(editing?.name ?? "")”?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) { if let t = editing { model.deleteTask(t.id) }; close() }
        } message: { Text("You can undo right after.") }
    }

    // MARK: Parts

    private var header: some View {
        HStack {
            Button("Cancel", action: close).buttonStyle(PillStyle(kind: .ghost, small: true)).keyboardShortcut(.cancelAction)
            Spacer()
            Text(editing == nil ? "New Task" : "Edit Task").font(.system(size: 15, weight: .semibold))
            Spacer()
            Button(editing == nil ? "Create" : "Save", action: save).buttonStyle(PillStyle(small: true)).keyboardShortcut(.defaultAction)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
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
                    if v.count > TaskRules.maxTaskName { name = String(v.prefix(TaskRules.maxTaskName)) }
                    error = nil
                }
                .accessibilityLabel("Task name")
            Rectangle().fill(error != nil ? W.danger : (focus == .name ? accent.base : W.borderStrong)).frame(height: focus == .name ? 2 : 1)
            if let error { Text(error).font(.system(size: 12)).foregroundStyle(W.danger) }
        }
    }

    @ViewBuilder private var dueControls: some View {
        if let d = date {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    chip(Dates.formatDueDate(d, today: model.today), symbol: "calendar", selected: pickingDate) { withAnimation(.easeOut(duration: 0.18)) { pickingDate.toggle() } }
                    if let t = time {
                        DatePicker("Time", selection: Binding(get: { TaskEditor.time(t) }, set: { time = TaskRules.clock($0) }), displayedComponents: .hourAndMinute)
                            .labelsHidden().datePickerStyle(.stepperField)
                        Button("Remove time") { time = nil }.buttonStyle(PillStyle(kind: .tertiary, small: true))
                    } else {
                        Button { time = TaskRules.suggestedTime(day: d, today: model.today) } label: { Label("Add time", systemImage: "clock") }
                            .buttonStyle(PillStyle(kind: .tertiary, small: true))
                    }
                    Spacer(minLength: 0)
                    Button("Clear") { date = nil; time = nil; pickingDate = false }.buttonStyle(PillStyle(kind: .ghost, small: true))
                }
                if pickingDate {
                    DatePicker("Date", selection: Binding(get: { Dates.date(d) }, set: { date = Dates.toKey($0) }), displayedComponents: .date)
                        .labelsHidden().datePickerStyle(.graphical).frame(maxWidth: 260)
                        .transition(.opacity)
                }
            }
        } else {
            HStack(spacing: 8) {
                quickDate("Today", model.today)
                quickDate("Tomorrow", Dates.addDays(model.today, 1))
                quickDate("Next week", Dates.addDays(Dates.weekStart(model.today), 7))
                Button { date = model.today; pickingDate = true } label: { Label("Pick a date", systemImage: "calendar") }
                    .buttonStyle(PillStyle(kind: .tertiary, small: true))
            }
        }
    }

    private func quickDate(_ label: String, _ key: String) -> some View {
        chip(label, selected: false) { date = key }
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
        reminders = model.reminders(for: editing?.id, habit: false)
        if let t = editing ?? request.duplicate {
            if request.duplicate != nil { reminders = model.reminders(for: t.id, habit: false) }
            name = t.name; notes = t.notes; priority = t.priority; listId = t.listId; date = t.dueDate; time = t.dueTime
        } else {
            name = request.initialName
            date = request.date
            time = request.date != nil ? request.time : nil
            listId = request.listId.flatMap { id in model.lists.contains { $0.id == id } ? id : nil }
        }
        DispatchQueue.main.async { focus = .name }
    }

    private func save() {
        if let e = TaskRules.validateTaskName(name) { error = e; focus = .name; return }
        let fields = TaskFields(name: name, notes: notes, dueDate: date, dueTime: date == nil ? nil : time, priority: priority, listId: listId)
        if reminders.enabled { model.requestNotificationPermission() }
        if let t = editing { model.updateTask(t.id, fields, reminders: reminders) } else { model.addTask(fields, id: newId, reminders: reminders) }
        close()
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
