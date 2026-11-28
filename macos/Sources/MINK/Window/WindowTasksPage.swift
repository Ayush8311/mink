import MINKCore
import SwiftUI

/// Window Tasks: Inbox (quick add, General Tasks), then Lists as square tiles. Opening a
/// tile shows that list. Today's tasks live on the Today and Calendar pages. Rows, inline
/// editing, completion, reordering and rules are the shared ones from the panel.
struct WindowTasksPage: View {
    @Environment(AppModel.self) private var model
    @State private var lingering = Lingering()
    @State private var editing: String?
    @State private var showCompleted = false
    @State private var renaming: String?
    @State private var addingList = false
    @State private var confirmDelete: TaskList?

    private var openList: TaskList? { model.openListId.flatMap { id in model.lists.first { $0.id == id } } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            QuickAdd(placeholder: openList.map { "Add to \($0.name)" } ?? "Add a task", page: .tasks) { name in
                model.addTask(TaskFields(name: name, listId: openList?.id))
            }
            list
        }
        .padding(.top, 20).padding(.horizontal, 24)
        .frame(maxWidth: 820)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(W.bg)
        .environment(\.cardColors, .solid)
        .environment(\.priorityTint, true)
        .animation(.smooth(duration: 0.25), value: model.openListId)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { model.compose(.window, listId: openList?.id) } label: { Label("New task", systemImage: "plus") }
                    .help(model.prefs.addTaskShortcut ? "New task  ⌘T" : "New task")
            }
        }
        .confirmationDialog(deleteTitle, isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }), presenting: confirmDelete) { l in
            let count = model.tasks.filter { $0.listId == l.id }.count
            if count == 0 {
                Button("Delete List", role: .destructive) { model.deleteList(l.id) }
            } else {
                Button("Delete List, Keep Tasks") { model.deleteList(l.id) }
                Button("Delete List and \(count) Task\(count == 1 ? "" : "s")", role: .destructive) { model.deleteList(l.id, deletingTasks: true) }
            }
        } message: { l in
            let count = model.tasks.filter { $0.listId == l.id }.count
            Text(count == 0 ? "This list is empty." : "Keeping its \(count) task\(count == 1 ? "" : "s") moves them to General Tasks.")
        }
    }

    private var deleteTitle: String { "Delete “\(confirmDelete?.name ?? "")”?" }

    // MARK: Header

    @ViewBuilder private var header: some View {
        if let l = openList {
            VStack(alignment: .leading, spacing: 6) {
                Button { model.openListId = nil; editing = nil } label: { Label("General", systemImage: "chevron.left") }
                    .buttonStyle(.plain).foregroundStyle(.tint).font(.system(size: 13, weight: .medium))
                    .keyboardShortcut("[", modifiers: .command)
                if renaming == l.id {
                    ListNameField(initial: l.name, existing: model.lists.filter { $0.id != l.id }) { name in
                        if let name { model.renameList(l.id, name) }
                        renaming = nil
                    }
                    .frame(maxWidth: 360)
                } else {
                    HStack(alignment: .firstTextBaseline) {
                        Text(l.name).font(.system(size: 28, weight: .semibold)).kerning(-0.6)
                        Spacer()
                        Menu {
                            Button("Rename List") { renaming = l.id }
                            Button("Delete List…", role: .destructive) { confirmDelete = l }
                        } label: { Image(systemName: "ellipsis.circle") }
                            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                            .accessibilityLabel("List actions")
                    }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 2) {
                Text(Dates.formatFullDate(model.today)).font(.system(size: 12, weight: .medium)).foregroundStyle(W.text2)
                HStack(spacing: 8) {
                    Image(systemName: "tray").font(.system(size: 18, weight: .medium)).foregroundStyle(.tint)
                    Text("General").font(.system(size: 28, weight: .semibold)).kerning(-0.6)
                }
            }
        }
    }

    // MARK: Content

    private var list: some View {
        let scope = openList.map { TaskRules.inList(model.tasks, $0.id) } ?? model.tasks.filter { $0.listId == nil }
        let pending = lingering.pending(scope)
        let completed = lingering.completed(scope).sorted { $0.position < $1.position }

        return List {
            SectionHeader(openList == nil ? "General Tasks" : "To do").padding(.top, 4).plainRow()
            if pending.isEmpty {
                EmptyLine(symbol: "tray", text: scope.isEmpty ? (openList == nil ? "Tasks you add without a list go here." : "No tasks in this list yet.") : "All caught up.")
                    .background(Mink.card, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .plainRow()
            }
            ForEach(pending) { task in
                TaskRowView(task: task, listName: nil, lingering: lingering, editing: $editing)
                    .plainRow()
                    .swipeActions(edge: .leading) {
                        Button { lingering.toggled(task.id, done: true); model.setTaskDone(task.id, true) } label: { Label("Done", systemImage: "checkmark") }.tint(.green)
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) { model.deleteTask(task.id) } label: { Label("Delete", systemImage: "trash") }
                        Button { model.postpone(task.id, to: Dates.addDays(model.today, 1)) } label: { Label("Tomorrow", systemImage: "calendar.badge.clock") }.tint(.orange)
                    }
            }
            .onMove { from, to in
                var ids = pending.map(\.id)
                ids.move(fromOffsets: from, toOffset: to)
                model.reorderTasks(ids)
            }

            if openList == nil {
                HStack {
                    SectionHeader("Lists")
                    Spacer()
                    Button { addingList = true } label: { Label("New list", systemImage: "plus") }
                        .buttonStyle(PillStyle(kind: .tertiary, small: true))
                }
                .padding(.top, 18).plainRow()
                ListTileGrid(adding: $addingList, renaming: $renaming, onOpen: { model.openListId = $0; editing = nil },
                             onDelete: { confirmDelete = $0 })
                    .plainRow()
            }

            if !completed.isEmpty {
                completedHeader(completed).plainRow()
                if showCompleted {
                    ForEach(completed) { task in
                        TaskRowView(task: task, listName: nil, lingering: lingering, editing: $editing).plainRow()
                    }
                }
            }
            Color.clear.frame(height: 40).plainRow()
        }
        .padding(.horizontal, -8)
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 1)
        .animation(.smooth(duration: 0.3), value: model.tasks)
        .animation(.smooth(duration: 0.3), value: lingering.ids)
    }

    private func completedHeader(_ completed: [TaskItem]) -> some View {
        HStack {
            Button { withAnimation(.smooth(duration: 0.25)) { showCompleted.toggle() } } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.right").rotationEffect(.degrees(showCompleted ? 90 : 0)).font(.system(size: 9, weight: .bold))
                    Text("Completed  \(completed.count)").font(.system(size: 11, weight: .semibold)).textCase(.uppercase).kerning(0.4)
                }
                .foregroundStyle(.secondary).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Spacer()
            if showCompleted {
                Button("Clear") { model.clearCompleted(Set(completed.map(\.id))) }.buttonStyle(.borderless).controlSize(.small)
            }
        }
        .padding(.horizontal, 4).padding(.top, 14)
    }
}

/// User lists as square tiles that adapt to the window width, plus a New list tile.
struct ListTileGrid: View {
    @Environment(AppModel.self) private var model
    @Binding var adding: Bool
    @Binding var renaming: String?
    let onOpen: (String) -> Void
    let onDelete: (TaskList) -> Void

    var body: some View {
        // A measured (non-lazy) wrapping layout: List rows need the true height.
        FlowLayout(spacing: 12) {
            ForEach(Array(model.lists.enumerated()), id: \.element.id) { index, l in
                let tasks = model.tasks.filter { $0.listId == l.id }
                if renaming == l.id {
                    tileFrame {
                        ListNameField(initial: l.name, existing: model.lists.filter { $0.id != l.id }, compact: true) { name in
                            if let name { model.renameList(l.id, name) }
                            renaming = nil
                        }
                    }
                } else {
                    ListTile(list: l, done: tasks.filter(\.isDone).count, total: tasks.count) { onOpen(l.id) }
                        .contextMenu {
                            Button("Open") { onOpen(l.id) }
                            Button("Rename") { renaming = l.id }
                            if index > 0 { Button("Move Left") { move(l, -1) } }
                            if index < model.lists.count - 1 { Button("Move Right") { move(l, 1) } }
                            Divider()
                            Button("Delete List…", role: .destructive) { onDelete(l) }
                        }
                }
            }
            if adding {
                tileFrame {
                    ListNameField(initial: "", existing: model.lists, compact: true) { name in
                        if let name { model.addList(name, open: false) }
                        adding = false
                    }
                }
            } else {
                NewListTile { adding = true }
            }
        }
        .padding(.vertical, 2)
    }

    private func tileFrame<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        c().padding(12)
            .frame(width: ListTile.size, height: ListTile.size)
            .background(W.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.tint, lineWidth: 1.5))
    }

    private func move(_ l: TaskList, _ d: Int) {
        var ids = model.lists.map(\.id)
        guard let i = ids.firstIndex(of: l.id) else { return }
        ids.swapAt(i, i + d)
        model.reorderLists(ids)
    }
}

struct ListTile: View {
    let list: TaskList
    let done: Int
    let total: Int
    let action: () -> Void
    @State private var hover = false
    static let size: CGFloat = 148

    /// A stable, subtle colour per list (from the habit swatches), derived from its id.
    private var palette: HabitPalette.Colors {
        let swatches = HabitOptions.swatches
        let n = list.id.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0x7FFF_FFFF }
        return HabitPalette.of(swatches[n % swatches.count].0)
    }

    var body: some View {
        let p = palette
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                Image(systemName: "list.bullet").font(.system(size: 15, weight: .semibold)).foregroundStyle(p.ink)
                    .frame(width: 34, height: 34).background(p.soft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                Spacer(minLength: 8)
                Text(list.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(W.text).lineLimit(2).multilineTextAlignment(.leading)
                Text(total == 0 ? "No tasks" : "\(total - done) to do · \(done) done").font(.system(size: 11)).foregroundStyle(W.text2).padding(.top, 2)
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(W.fill)
                        Capsule().fill(p.base).frame(width: total == 0 ? 0 : g.size.width * CGFloat(done) / CGFloat(total))
                    }
                }
                .frame(height: 4).padding(.top, 8)
            }
            .padding(14)
            .frame(width: Self.size, height: Self.size, alignment: .leading)
            .background(hover ? W.fill : W.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(W.border))
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(PressScale())
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.15), value: hover)
        .accessibilityLabel(list.name)
        .accessibilityValue(total == 0 ? "No tasks" : "\(total - done) to do, \(done) done")
        .accessibilityHint("Open list")
    }
}

struct NewListTile: View {
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: "plus").font(.system(size: 18, weight: .medium))
                Text("New list").font(.system(size: 13, weight: .medium))
            }
            .foregroundStyle(hover ? AnyShapeStyle(.tint) : AnyShapeStyle(W.text2))
            .frame(width: ListTile.size, height: ListTile.size)
            .background(hover ? W.fill : .clear, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(W.borderStrong, style: StrokeStyle(lineWidth: 1.2, dash: [5, 4])))
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(PressScale())
        .onHover { hover = $0 }
        .accessibilityLabel("New list")
    }
}
