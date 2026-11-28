import MINKCore
import SwiftUI

extension TaskItem {
    var fields: TaskFields { TaskFields(name: name, notes: notes, dueDate: dueDate, dueTime: dueTime, priority: priority, listId: listId) }
}

/// Tasks just ticked off, kept in place for a moment so the tick and strike-through can be
/// seen, then let go so the row animates out (Android's `LingeringTasks`). Only how the list
/// looks: the completion is saved at once.
@MainActor @Observable
final class Lingering {
    private(set) var ids: Set<String> = []
    private var tokens: [String: Int] = [:]
    private var next = 0

    func toggled(_ id: String, done: Bool) {
        guard done else { ids.remove(id); tokens[id] = nil; return }
        next += 1
        let token = next
        tokens[id] = token
        ids.insert(id)
        Task {
            try? await Task.sleep(nanoseconds: 900_000_000)
            guard tokens[id] == token else { return }
            tokens[id] = nil
            withAnimation(.smooth(duration: 0.3)) { _ = ids.remove(id) }
        }
    }

    func pending(_ tasks: [TaskItem]) -> [TaskItem] { tasks.filter { !$0.isDone || ids.contains($0.id) } }
    func completed(_ tasks: [TaskItem]) -> [TaskItem] { tasks.filter { $0.isDone && !ids.contains($0.id) } }
}

struct TaskRowView: View {
    @Environment(AppModel.self) private var model
    let task: TaskItem
    var listName: String?
    var lingering: Lingering
    @Binding var editing: String?
    /// In views that only show today's tasks, "Today" is implied: show just the time.
    var todayImplied = false
    var selectionScope: [String] = []
    @State private var hover = false
    @Environment(\.priorityTint) private var priorityTint

    private var isSelected: Bool { !selectionScope.isEmpty && model.selectedTaskIDs.contains(task.id) }
    private var isEditing: Bool { editing == task.id }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            row
            if isEditing {
                TaskEditor(task: task) { withAnimation(.smooth(duration: 0.25)) { editing = nil } }
                    .padding(.top, 8)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.horizontal, 10).padding(.vertical, model.prefs.contentDensity.taskPadding)
        .background(cardBackground, in: RoundedRectangle(cornerRadius: priorityTint ? 14 : 11, style: .continuous))
        .overlay {
            let outline = RoundedRectangle(cornerRadius: priorityTint ? 14 : 11, style: .continuous)
            if isSelected { outline.strokeBorder(Color.accentColor, lineWidth: 2) }
            else if priorityTint { outline.strokeBorder(W.border) }
        }
        .onHover { hover = $0 }
        .background {
            if !selectionScope.isEmpty { TaskSelectionRegion(id: task.id, scope: selectionScope) }
        }
        .contextMenu {
            let group = model.selectedTaskIDs.intersection(selectionScope)
            if isSelected && group.count > 1 { BulkTaskActions(ids: group) }
            else { TaskMenu(task: task, editing: $editing) }
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityElement(children: .contain)
    }

    /// Window (website): priority is a soft tint over the whole card, paler once done.
    private var cardBackground: AnyShapeStyle {
        if priorityTint, let p = task.priority, !isEditing {
            return AnyShapeStyle(W.prioritySoft(p).opacity(task.isDone ? 0.45 : (hover && model.prefs.hoverEffects ? 0.8 : 1)))
        }
        return isEditing || (hover && model.prefs.hoverEffects) ? AnyShapeStyle(Mink.cardHover) : AnyShapeStyle(Mink.card)
    }

    private var row: some View {
        let done = task.isDone
        let due = todayImplied && task.dueDate == model.today ? task.dueTime.map(TaskRules.formatTime) : TaskRules.formatDue(task, today: model.today)
        let overdue = TaskRules.isOverdue(task, today: model.today, nowClock: model.nowClock)
        return HStack(alignment: .top, spacing: 10) {
            Button {
                lingering.toggled(task.id, done: !done)
                model.setTaskDone(task.id, !done)
            } label: {
                CheckCircle(done: done)
            }
            .buttonStyle(.plain)
            .padding(.top, 1)
            .accessibilityLabel(done ? "Mark “\(task.name)” not done" : "Mark “\(task.name)” done")

            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    if let p = task.priority, !priorityTint {
                        Text(Mink.priorityMark(p)).font(.system(size: 12, weight: .heavy)).foregroundStyle(Mink.priority(p).opacity(done ? 0.5 : 1))
                            .accessibilityLabel("\(p.label) priority")
                    }
                    Text(task.name)
                        .strikethrough(done, color: .secondary)
                        .foregroundStyle(done ? .secondary : .primary)
                        .lineLimit(isEditing ? nil : 2)
                        .animation(.easeOut(duration: 0.2), value: done)
                }
                if due != nil || listName != nil || (model.prefs.showTaskNotesBadge && !task.notes.isEmpty) || !task.subtasks.isEmpty {
                    HStack(spacing: 8) {
                        if let due {
                            Label(due, systemImage: overdue ? "exclamationmark.circle" : (todayImplied && task.dueDate == model.today ? "clock" : "calendar"))
                                .foregroundStyle(overdue ? AnyShapeStyle(Mink.danger) : AnyShapeStyle(.secondary))
                                .accessibilityLabel(overdue ? "Due \(due), overdue" : "Due \(due)")
                        }
                        if let listName { Label(listName, systemImage: "list.bullet").foregroundStyle(.secondary).lineLimit(1) }
                        SubtaskProgressLabel(subtasks: task.subtasks)
                        if model.prefs.showTaskNotesBadge && !task.notes.isEmpty { Image(systemName: "note.text").foregroundStyle(.tertiary).accessibilityLabel("Has notes") }
                    }
                    .font(.system(size: 11))
                    .labelStyle(CompactLabel())
                    .opacity(done ? 0.7 : 1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture {
                let modifiers = NSApp.currentEvent?.modifierFlags ?? []
                if !selectionScope.isEmpty && (modifiers.contains(.command) || modifiers.contains(.shift)) {
                    model.selectTask(task.id, in: selectionScope, extending: modifiers.contains(.shift))
                } else {
                    if !selectionScope.isEmpty { model.selectTasks([task.id], scope: selectionScope) }
                    else { model.clearTaskSelection() }
                    withAnimation(.smooth(duration: 0.25)) { editing = isEditing ? nil : task.id }
                }
            }
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Edit")

            if hover && !isEditing {
                HStack(spacing: 0) {
                    if !done {
                        Menu {
                            PostponeItems(task: task, editing: $editing)
                        } label: { Image(systemName: "calendar.badge.clock") }
                            .menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 24)
                            .help("Postpone").accessibilityLabel("Postpone")
                    }
                    Menu { TaskMenu(task: task, editing: $editing) } label: { Image(systemName: "ellipsis") }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 24)
                        .help("More").accessibilityLabel("More actions")
                }
                .foregroundStyle(.secondary)
                .transition(.opacity)
            }
        }
    }
}

struct CompactLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) { configuration.icon.imageScale(.small); configuration.title }
    }
}

struct PostponeItems: View {
    @Environment(AppModel.self) private var model
    let task: TaskItem
    @Binding var editing: String?
    var body: some View {
        let tomorrow = Dates.addDays(model.today, 1)
        Button("Tomorrow  ·  \(Dates.formatPostpone(tomorrow))") { model.postpone(task.id, to: tomorrow) }
        if let due = task.dueDate, due >= tomorrow {
            let next = Dates.addDays(due, 1)
            Button("A day later  ·  \(Dates.formatPostpone(next))") { model.postpone(task.id, to: next) }
        }
        Button("Choose a date…") { withAnimation(.smooth(duration: 0.25)) { editing = task.id } }
    }
}

/// The task's context menu (also behind the "…" button).
struct TaskMenu: View {
    @Environment(AppModel.self) private var model
    @Environment(\.calendarComposerTarget) private var target
    let task: TaskItem
    @Binding var editing: String?

    var body: some View {
        Button("Edit") { withAnimation(.smooth(duration: 0.25)) { editing = task.id } }
        Button("Duplicate…") { model.duplicateTask(task, target: target) }
        TaskChecklistActions(task: task)
        AppleCalendarTaskAction(task: task)
        FocusTaskActions(task: task)
        Button(task.isDone ? "Mark as Not Done" : "Mark as Done") { model.setTaskDone(task.id, !task.isDone) }
        if !task.isDone {
            Menu("Postpone") { PostponeItems(task: task, editing: $editing) }
        }
        Menu("Priority") {
            ForEach([Priority?.none] + Priority.allCases.map { Optional($0) }, id: \.self) { p in
                Toggle(p?.label ?? "None", isOn: Binding(get: { task.priority == p }, set: { _ in
                    var f = task.fields; f.priority = p; model.updateTask(task.id, f)
                }))
            }
        }
        if !model.lists.isEmpty {
            Menu("Move to") {
                Toggle("General", isOn: Binding(get: { task.listId == nil }, set: { _ in var f = task.fields; f.listId = nil; model.updateTask(task.id, f) }))
                ForEach(model.lists) { l in
                    Toggle(l.name, isOn: Binding(get: { task.listId == l.id }, set: { _ in var f = task.fields; f.listId = l.id; model.updateTask(task.id, f) }))
                }
            }
        }
        Divider()
        Button("Delete", role: .destructive) { model.deleteTask(task.id) }
    }
}

/// Inline editor for a task (new or existing). The new task's id is fixed when the editor
/// opens, so submitting twice can never add a second copy.
struct TaskEditor: View {
    @Environment(AppModel.self) private var model
    let task: TaskItem?
    var defaultListId: String? = nil
    var defaultDate: String? = nil
    let close: () -> Void

    @State private var reminders = ReminderConfiguration()
    @State private var newId = IDs.new()
    @State private var name = ""
    @State private var notes = ""
    @State private var hasDate = false
    @State private var date = Date()
    @State private var hasTime = false
    @State private var time = Date()
    @State private var priority: Priority?
    @State private var listId: String?
    @State private var error: String?
    @State private var loaded = false
    @FocusState private var nameFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if task == nil {
                TextField("Task name", text: $name).textFieldStyle(.roundedBorder).focused($nameFocused).onSubmit(save)
            } else {
                TextField("Task name", text: $name).textFieldStyle(.roundedBorder).onSubmit(save)
            }
            if let error { Text(error).font(.caption).foregroundStyle(Mink.danger) }
            TextField("Notes", text: $notes, axis: .vertical).textFieldStyle(.roundedBorder).lineLimit(1...5)

            HStack(spacing: 8) {
                Toggle("Date", isOn: $hasDate.animation(.smooth(duration: 0.2))).toggleStyle(.checkbox)
                if hasDate {
                    DatePicker("Date", selection: $date, displayedComponents: .date).labelsHidden().datePickerStyle(.field)
                    Button("Today") { date = Dates.date(model.today) }.buttonStyle(.link).controlSize(.small)
                    Button("Tomorrow") { date = Dates.date(Dates.addDays(model.today, 1)) }.buttonStyle(.link).controlSize(.small)
                }
            }
            if hasDate {
                HStack(spacing: 8) {
                    Toggle("Time", isOn: $hasTime.animation(.smooth(duration: 0.2))).toggleStyle(.checkbox)
                    if hasTime { DatePicker("Time", selection: $time, displayedComponents: .hourAndMinute).labelsHidden().datePickerStyle(.field) }
                }
            }
            Picker("Priority", selection: $priority) {
                Text("None").tag(Priority?.none)
                ForEach(Priority.allCases) { Text($0.label).tag(Optional($0)) }
            }
            .pickerStyle(.segmented)
            if !model.lists.isEmpty {
                Picker("List", selection: $listId) {
                    Text("General").tag(String?.none)
                    ForEach(model.lists) { Text($0.name).tag(Optional($0.id)) }
                }
                .pickerStyle(.menu)
            }
            ReminderEditor(configuration: $reminders, hasTaskTime: hasDate && hasTime)
            HStack {
                if let task {
                    Button("Delete", role: .destructive) { model.deleteTask(task.id); close() }.buttonStyle(.borderless).foregroundStyle(Mink.danger)
                }
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button(task == nil ? "Add" : "Done", action: save).keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
            }
            .controlSize(.small)
        }
        .font(.system(size: 12))
        .onAppear(perform: load)
        .onExitCommand(perform: close)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        reminders = model.reminders(for: task?.id, habit: false)
        if let t = task {
            name = t.name; notes = t.notes; priority = t.priority; listId = t.listId
            if let d = t.dueDate { hasDate = true; date = Dates.date(d) }
            if let tm = t.dueTime { hasTime = true; time = Self.time(tm) }
        } else {
            listId = defaultListId
            if let d = defaultDate { hasDate = true; date = Dates.date(d) }
            nameFocused = true
        }
        if !hasTime { time = Self.time(TaskRules.suggestedTime(day: Dates.toKey(date), today: model.today)) }
    }

    static func time(_ hhmm: String) -> Date {
        let p = hhmm.split(separator: ":").compactMap { Int($0) }
        return Calendar.current.date(bySettingHour: p.first ?? 9, minute: p.count > 1 ? p[1] : 0, second: 0, of: Date()) ?? Date()
    }

    private func save() {
        if let e = TaskRules.validateTaskName(name) { error = e; return }
        let fields = TaskFields(name: name, notes: notes, dueDate: hasDate ? Dates.toKey(date) : nil,
                                dueTime: hasDate && hasTime ? TaskRules.clock(time) : nil, priority: priority, listId: listId)
        if reminders.enabled { model.requestNotificationPermission() }
        if let task { model.updateTask(task.id, fields, reminders: reminders) } else { model.addTask(fields, id: newId, reminders: reminders) }
        close()
    }
}

/// One-line quick add. Return adds; ⌘N focuses it.
struct QuickAdd: View {
    @Environment(AppModel.self) private var model
    let placeholder: String
    let page: Page
    let add: (String) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "plus.circle.fill").foregroundStyle(.tint).font(.system(size: 16))
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .focused($focused)
                .onSubmit {
                    let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard TaskRules.validateTaskName(name) == nil else { NSSound.beep(); return }
                    add(name)
                    text = ""
                }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(Mink.card, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(focused ? AnyShapeStyle(.tint.opacity(0.5)) : AnyShapeStyle(Color.clear)))
        .onChange(of: model.focusQuickAdd) { if model.page == page { focused = true } }
        .accessibilityLabel(placeholder)
    }
}
