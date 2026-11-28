import MINKCore
import SwiftUI

/// The Tasks page: Inbox (Today, then General Tasks) or one list, completed tasks
/// collapsed at the bottom. Today and General are views of the same stored tasks, so a
/// change anywhere shows everywhere. Order is the user's own (drag to reorder).
struct TasksView: View {
    @Environment(AppModel.self) private var model
    @State private var lingering = Lingering()
    @State private var editing: String?
    @State private var showCompleted = false
    @State private var newList: String?
    @State private var renaming: String?
    @State private var listError: String?
    @State private var confirmDelete: TaskList?

    private var openList: TaskList? { model.openListId.flatMap { id in model.lists.first { $0.id == id } } }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            scopes
            QuickAdd(placeholder: openList.map { "Add to \($0.name)" } ?? "Add a task", page: .tasks) { name in
                model.addTask(TaskFields(name: name, listId: openList?.id))
            }
            taskList
        }
        .padding(.top, 16).padding(.horizontal, 12)
        .confirmationDialog("Delete “\(confirmDelete?.name ?? "")”?", isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } })) {
            Button("Delete List", role: .destructive) { if let l = confirmDelete { model.deleteList(l.id) } }
        } message: {
            Text("Its tasks stay and move to General Tasks.")
        }
    }

    // MARK: Header and list scopes

    @ViewBuilder private var header: some View {
        if let list = openList, renaming == list.id {
            ListNameField(initial: list.name, existing: model.lists.filter { $0.id != list.id }) { name in
                if let name { model.renameList(list.id, name) }
                renaming = nil
            }
        } else {
            PageHeader(title: openList?.name ?? "Tasks", caption: Dates.formatFullDate(model.today)) {
                if let list = openList {
                    Menu {
                        Button("Rename List") { renaming = list.id }
                        Button("Delete List…", role: .destructive) { confirmDelete = list }
                    } label: { Image(systemName: "ellipsis.circle") }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                        .help("List actions").accessibilityLabel("List actions")
                }
            }
        }
    }

    private var scopes: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ScopeChip(title: "General", symbol: "tray", selected: model.openListId == nil) { open(nil) }
                ForEach(Array(model.lists.enumerated()), id: \.element.id) { index, list in
                    ScopeChip(title: list.name, symbol: "list.bullet", selected: model.openListId == list.id) { open(list.id) }
                        .contextMenu {
                            Button("Rename") { open(list.id); renaming = list.id }
                            if index > 0 { Button("Move Left") { move(list, by: -1) } }
                            if index < model.lists.count - 1 { Button("Move Right") { move(list, by: 1) } }
                            Divider()
                            Button("Delete List…", role: .destructive) { confirmDelete = list }
                        }
                }
                if newList != nil {
                    ListNameField(initial: "", existing: model.lists, compact: true) { name in
                        if let name { model.addList(name) }
                        newList = nil
                    }
                    .frame(width: 130)
                } else {
                    IconButton(symbol: "plus", label: "New list") { newList = "" }
                }
            }
            .padding(.horizontal, 2).padding(.vertical, 1)
        }
    }

    private func open(_ id: String?) {
        editing = nil
        withAnimation(.smooth(duration: 0.25)) { model.openListId = id }
    }

    private func move(_ list: TaskList, by delta: Int) {
        var ids = model.lists.map(\.id)
        guard let i = ids.firstIndex(of: list.id) else { return }
        ids.swapAt(i, i + delta)
        model.reorderLists(ids)
    }

    // MARK: Tasks

    private var taskList: some View {
        let today = model.today
        let names = Dictionary(uniqueKeysWithValues: model.lists.map { ($0.id, $0.name) })
        let scope: [TaskItem]
        var sections: [(String, String, [TaskItem], String)] = []
        if let list = openList {
            scope = TaskRules.inList(model.tasks, list.id)
            sections = [("todo", "To do", lingering.pending(scope), scope.isEmpty ? "No tasks in this list yet." : "All done here.")]
        } else {
            let todays = TaskRules.todays(model.tasks, today: today)
            let general = TaskRules.general(model.tasks, today: today)
            scope = todays + general
            sections = [
                ("today", "Today", lingering.pending(todays), todays.isEmpty ? "Nothing due today. Tasks from any list dated today show up here." : "All caught up for today."),
                ("general", "General Tasks", lingering.pending(general), general.isEmpty ? "Tasks you add without a list go here." : "All caught up."),
            ]
        }
        let completed = lingering.completed(scope).sorted { $0.position < $1.position }

        return List {
            ForEach(sections, id: \.0) { section in
                // Headers are plain rows: no sticky header bar or separator.
                SectionHeader(section.1).padding(.top, 4).plainRow()
                if section.2.isEmpty {
                    EmptyLine(symbol: section.0 == "today" ? "sun.max" : "tray", text: section.3)
                        .background(Mink.card, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .plainRow()
                }
                ForEach(section.2) { task in
                    TaskRowView(task: task, listName: openList == nil && section.0 == "today" ? task.listId.flatMap { names[$0] } : nil,
                                lingering: lingering, editing: $editing, todayImplied: section.0 == "today")
                        .plainRow()
                        .swipeActions(edge: .leading) {
                            Button { lingering.toggled(task.id, done: true); model.setTaskDone(task.id, true) } label: { Label("Done", systemImage: "checkmark") }.tint(.green)
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) { model.deleteTask(task.id) } label: { Label("Delete", systemImage: "trash") }
                            Button { model.postpone(task.id, to: Dates.addDays(today, 1)) } label: { Label("Tomorrow", systemImage: "calendar.badge.clock") }.tint(.orange)
                        }
                }
                .onMove { from, to in
                    var ids = section.2.map(\.id)
                    ids.move(fromOffsets: from, toOffset: to)
                    model.reorderTasks(ids)
                }
            }
            if !completed.isEmpty {
                completedHeader(completed).plainRow()
                if showCompleted {
                    ForEach(completed) { task in
                        TaskRowView(task: task, listName: nil, lingering: lingering, editing: $editing)
                            .plainRow()
                            .swipeActions(edge: .leading) {
                                Button { model.setTaskDone(task.id, false) } label: { Label("Not Done", systemImage: "arrow.uturn.backward") }
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) { model.deleteTask(task.id) } label: { Label("Delete", systemImage: "trash") }
                            }
                    }
                }
            }
            Color.clear.frame(height: 40).plainRow()
        }
        .padding(.horizontal, -8) // the plain List's own row inset; aligns rows with the field above
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .contentMargins(.horizontal, 0, for: .scrollContent)
        .scrollIndicators(.automatic)
        .environment(\.defaultMinListRowHeight, 1)
        .animation(.smooth(duration: 0.3), value: model.tasks)
        .animation(.smooth(duration: 0.3), value: lingering.ids)
    }

    private func completedHeader(_ completed: [TaskItem]) -> some View {
        HStack {
            Button {
                withAnimation(.smooth(duration: 0.25)) { showCompleted.toggle() }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.right").rotationEffect(.degrees(showCompleted ? 90 : 0)).font(.system(size: 9, weight: .bold))
                    Text("Completed  \(completed.count)").font(.system(size: 11, weight: .semibold)).textCase(.uppercase).kerning(0.4)
                }
                .foregroundStyle(.secondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(showCompleted ? "Hide completed tasks" : "Show \(completed.count) completed tasks")
            Spacer()
            if showCompleted {
                Button("Clear") { model.clearCompleted(Set(completed.map(\.id))) }
                    .buttonStyle(.borderless).controlSize(.small)
                    .help("Delete these completed tasks")
            }
        }
        .padding(.horizontal, 4).padding(.top, 10)
    }
}

extension View {
    /// A List row without separators, insets or system background (cards draw their own).
    func plainRow() -> some View {
        listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}

struct ScopeChip: View {
    let title: String
    let symbol: String
    let selected: Bool
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol).labelStyle(CompactLabel())
                .font(.system(size: 12, weight: selected ? .semibold : .regular))
                .lineLimit(1)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .foregroundStyle(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                .background(selected ? AnyShapeStyle(.tint.opacity(0.16)) : AnyShapeStyle(hover ? Mink.cardHover : Mink.card), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

/// A list name field with the shared validation (non-empty, ≤ 40, unique).
struct ListNameField: View {
    let initial: String
    let existing: [TaskList]
    var compact = false
    let done: (String?) -> Void
    @State private var text = ""
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            TextField("List name", text: $text)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: compact ? 12 : 17, weight: compact ? .regular : .semibold))
                .focused($focused)
                .onSubmit {
                    if let e = TaskRules.validateListName(text, existingLower: Set(existing.map { $0.name.lowercased() })) { error = e; return }
                    done(text)
                }
                .onExitCommand { done(nil) }
            if let error { Text(error).font(.caption2).foregroundStyle(Mink.danger) }
        }
        .onAppear { text = initial; focused = true }
        .onChange(of: focused) { _, now in if !now && error == nil && text.trimmingCharacters(in: .whitespaces).isEmpty { done(nil) } }
    }
}
