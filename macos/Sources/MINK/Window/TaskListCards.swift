import MINKCore
import SwiftUI
import UniformTypeIdentifiers

extension TaskList {
    var displayName: String {
        name.caseInsensitiveCompare("General") == .orderedSame ? name + " (custom list)" : name
    }
}

private struct ListCardDrag: Codable, Transferable {
    let id: String
    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: UTType(exportedAs: "com.ayush8311.mink.task-list", conformingTo: .data))
    }
}

struct TaskListCards: View {
    @Environment(AppModel.self) private var model
    @State private var editingList: TaskList?
    @State private var addingList = false
    @State private var dragScroll = DragAutoscroll()
    @State private var deletingList: TaskList?
    @State private var name = ""
    @State private var coloringList: TaskList?
    @State private var color = "#8e8e93"
    @AppStorage("generalCardIndex") private var generalIndex = 0
    @Environment(\.calendarComposerTarget) private var target
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var orderedIDs: [String] {
        var ids = model.lists.map(\.id)
        ids.insert(Self.inbox, at: min(max(0, generalIndex), ids.count))
        return ids
    }

    private static let inbox = ""

    var body: some View {
        let activeIDs = Set(model.lists.map(\.id))
        let groups = Dictionary(grouping: model.tasks) {
            $0.listId.flatMap { activeIDs.contains($0) ? $0 : nil } ?? Self.inbox
        }
        let scope = orderedIDs.flatMap { id -> [String] in
            guard !model.collapsedTaskCards.contains(id) else { return [] }
            let tasks = groups[id] ?? []
            let active = tasks.filter { !$0.isDone }
            let completed = model.openCompletedCards.contains(id) ? tasks.filter(\.isDone) : []
            return (active + completed).map(\.id)
        }
        let selected = model.selectedTaskIDs.intersection(scope)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Task Lists").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                IconButton(symbol: "folder.badge.plus", label: "New list") { name = ""; addingList = true }
            }
            if selected.count > 1 {
                HStack {
                    Text("\(selected.count) selected").monospacedDigit()
                    Spacer()
                    Menu("Actions") { BulkTaskActions(ids: selected) }
                    Button("Clear") { model.clearTaskSelection() }.buttonStyle(.borderless)
                }
                .font(.caption)
            }
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(orderedIDs, id: \.self) { id in
                        insertion(before: id)
                        let list = model.lists.first { $0.id == id }
                        card(id: id, name: list?.displayName ?? "General", tasks: groups[id] ?? [], list: list, scope: scope)
                            .id(id)
                    }
                    insertion(before: nil)
                }
                .scrollTargetLayout()
                .background(alignment: .topLeading) { DragScrollProbe(driver: dragScroll).frame(width: 1, height: 1) }
                .animation(reduceMotion ? nil : .smooth(duration: 0.22), value: orderedIDs)
            }
            .onDisappear { dragScroll.stop() }
            .scrollPosition(id: Binding(get: { model.taskCardScroll[target == .panel ? "panel" : "window"] },
                                        set: { model.taskCardScroll[target == .panel ? "panel" : "window"] = $0 }))

        }
        .focusable()
        .onKeyPress(keys: ["a"], phases: .down) { press in
            guard press.modifiers == .command, !scope.isEmpty else { return .ignored }
            model.selectTasks(scope)
            return .handled
        }
        .onExitCommand { model.clearTaskSelection() }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .sheet(item: $coloringList) { list in
            VStack(alignment: .leading, spacing: 12) {
                Text("Color for " + list.name).font(.headline)
                PalettePicker(selection: $color)
                HStack {
                    Spacer()
                    Button("Cancel") { coloringList = nil }.keyboardShortcut(.cancelAction)
                    Button("Save") { model.setListColor(list.id, color); coloringList = nil }
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding(20).frame(width: 330)
        }
        .alert("New List", isPresented: $addingList) {
            TextField("Name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Create") { model.addList(name) }
        }
        .alert("Rename List", isPresented: Binding(get: { editingList != nil }, set: { if !$0 { editingList = nil } }), presenting: editingList) { list in
            TextField("Name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Save") { model.renameList(list.id, name) }
        }
        .alert("Delete List?", isPresented: Binding(get: { deletingList != nil }, set: { if !$0 { deletingList = nil } }), presenting: deletingList) { list in
            Button("Cancel", role: .cancel) {}
            Button("Keep Tasks") { model.deleteList(list.id) }
            Button("Delete List and Tasks", role: .destructive) { model.deleteList(list.id, deletingTasks: true) }
        } message: { _ in
            Text("Kept tasks move to General.")
        }
    }

    private func card(id: String, name: String, tasks: [TaskItem], list: TaskList?, scope: [String]) -> some View {
        TaskListCard(id: id, name: name, tasks: tasks, color: list?.color, dragScroll: dragScroll, scope: scope,
                     moveUp: orderedIDs.first == id ? nil : { moveList(id, offset: -1) },
                     moveDown: orderedIDs.last == id ? nil : { moveList(id, offset: 1) },
                     management: list.map { list in
            ListActions(
                rename: { self.name = list.name; editingList = list },
                color: { color = list.color ?? "#8e8e93"; coloringList = list },
                delete: { deletingList = list }
            )
        })
    }

    private func insertion(before destination: String?) -> some View {
        ListCardInsertion(id: "insert:" + (destination ?? "end"), dragScroll: dragScroll) { drag in
            var ids = orderedIDs
            guard drag.id != destination, let source = ids.firstIndex(of: drag.id) else { return false }
            ids.remove(at: source)
            ids.insert(drag.id, at: destination.flatMap { ids.firstIndex(of: $0) } ?? ids.count)
            applyOrder(ids)
            return true
        }
    }

    private func moveList(_ id: String, offset: Int) {
        var ids = orderedIDs
        guard let index = ids.firstIndex(of: id), ids.indices.contains(index + offset) else { return }
        ids.swapAt(index, index + offset)
        applyOrder(ids)
    }

    private func applyOrder(_ ids: [String]) {
        model.reorderTaskCards(ids.filter { !$0.isEmpty },
                               generalIndex: ids.firstIndex(of: Self.inbox) ?? 0,
                               previousGeneralIndex: generalIndex)
    }
}

private struct ListCardInsertion: View {
    let id: String
    let dragScroll: DragAutoscroll
    let move: (ListCardDrag) -> Bool
    @State private var targeted = false

    var body: some View {
        Color.clear.frame(height: 10)
            .overlay { Capsule().fill(.tint).frame(height: 2).opacity(targeted ? 1 : 0) }
            .contentShape(Rectangle())
            .dropDestination(for: ListCardDrag.self) { cards, _ in
                targeted = false
                dragScroll.stop()
                guard cards.count == 1, let card = cards.first else { return false }
                return move(card)
            } isTargeted: { active in
                targeted = active
                if active { dragScroll.enter(id) } else { dragScroll.exit(id) }
            }
    }
}

private struct ListActions {
    var rename: () -> Void
    var color: () -> Void
    var delete: () -> Void
}

private struct TaskListCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.calendarComposerTarget) private var target
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var targeted = false
    let id: String
    let name: String
    let tasks: [TaskItem]
    let color: String?
    let dragScroll: DragAutoscroll
    let scope: [String]
    let moveUp: (() -> Void)?
    let moveDown: (() -> Void)?
    let management: ListActions?
    @State private var hover = false

    private var expanded: Bool { !model.collapsedTaskCards.contains(id) }
    private var showingCompleted: Bool { model.openCompletedCards.contains(id) }
    private var listID: String? { id.isEmpty ? nil : id }
    private var motion: Animation? { reduceMotion ? nil : .smooth(duration: 0.22) }

    var body: some View {
        let active = tasks.filter { !$0.isDone }
        let completed = tasks.filter(\.isDone)
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "line.3.horizontal")
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(width: 20, height: 28)
                    .contentShape(Rectangle())
                    .draggable(ListCardDrag(id: id))
                    .help("Drag to reorder " + name)
                    .accessibilityLabel("Reorder " + name)
                Button {
                    withAnimation(motion) { model.toggleTaskCard(id, completed: false) }
                } label: {
                    HStack {
                        Image(systemName: expanded ? "chevron.down" : "chevron.right")
                            .font(.caption).frame(width: 10)
                        Image(systemName: id.isEmpty ? "tray" : "folder.fill")
                            .foregroundStyle(color.map(Mink.habit) ?? .secondary)
                        Text(name).fontWeight(.medium).lineLimit(1)
                        Spacer(minLength: 4)
                        Text(active.count, format: .number).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(expanded ? "Expanded" : "Collapsed")
                IconButton(symbol: "plus", label: "Add task to \(name)", action: compose)
                Menu {
                    if let management {
                        Button("Rename…", action: management.rename)
                        Button("Color…", action: management.color)
                    }
                    Button("Select Visible Tasks") { model.selectTasks(scope.filter(Set(tasks.map(\.id)).contains)) }
                        .disabled(!tasks.contains { scope.contains($0.id) })
                    if let moveUp { Button("Move Up", action: moveUp) }
                    if let moveDown { Button("Move Down", action: moveDown) }
                    if !completed.isEmpty {
                        Button("Clear Completed", role: .destructive) { model.clearCompleted(Set(completed.map(\.id))) }
                    }
                    if let management { Button("Delete…", role: .destructive, action: management.delete) }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("Manage \(name)")
            }
            .padding(.horizontal, 8)
            .frame(height: 36)
            if expanded {
                if active.isEmpty {
                    HStack {
                        Text(completed.isEmpty ? "No tasks yet" : "No active tasks")
                            .font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        if completed.isEmpty { Button("Add Task", action: compose).buttonStyle(.borderless) }
                    }
                    .padding(.horizontal, 12).padding(.vertical, 6)
                } else {
                    rows(active)
                }
                if !completed.isEmpty {
                    Button {
                        withAnimation(motion) { model.toggleTaskCard(id, completed: true) }
                    } label: {
                        Label("Completed (\(completed.count))", systemImage: showingCompleted ? "chevron.down" : "chevron.right")
                            .font(.caption).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(showingCompleted ? "Expanded" : "Collapsed")
                    if showingCompleted { rows(completed) }
                }
            }
        }
        .padding(.bottom, expanded ? 4 : 0)
        .background(targeted ? Color.accentColor.opacity(0.18) : Color.primary.opacity(hover ? 0.075 : 0.045),
                    in: RoundedRectangle(cornerRadius: 9))
        .onHover { hover = $0 }
        .dropDestination(for: TaskDrag.self) { ids, _ in
            targeted = false
            dragScroll.stop()
            let candidates = TaskDrag.taskIDs(ids)
            model.changeTasks(candidates, action: .list(listID),
                              title: candidates.count == 1 ? "Moved task to " + name : "Moved \(candidates.count) tasks to " + name,
                              symbol: "folder")
            return !candidates.isEmpty
        } isTargeted: { active in
            targeted = active
            let key = "task:" + id
            if active { dragScroll.enter(key) } else { dragScroll.exit(key) }
        }
        .animation(motion, value: targeted)
    }

    private func compose() {
        model.compose(target, date: model.calendarVisible(in: target) ? model.calendarDay ?? model.today : nil, listId: listID)
    }

    private func rows(_ tasks: [TaskItem]) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(tasks) { task in
                HStack(spacing: 6) {
                    Button {
                        model.setTaskDone(task.id, !task.isDone)
                    } label: {
                        Image(systemName: task.isDone ? "checkmark.circle.fill" : "circle")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(task.isDone ? "Reopen \(task.name)" : "Complete \(task.name)")
                    TaskChip(task: task, showDate: true, compact: false, showListBorder: false, selectionScope: scope)
                }
                .frame(height: 30)
                .padding(.horizontal, 8)
            }
        }
    }
}
