import AppKit
import MINKCore
import Observation
import SwiftUI

@MainActor @Observable
final class PaletteState {
    var query = ""
    var selected = 0
    var count = 0
    private(set) var recent: [String] = []

    func move(_ offset: Int) {
        selected = min(max(0, count - 1), max(0, selected + offset))
    }

    func remember(_ id: String) {
        recent.removeAll { $0 == id }
        recent.insert(id, at: 0)
        recent = Array(recent.prefix(8))
    }

    func clearAccountData() {
        query = ""
        selected = 0
        recent.removeAll()
    }
}

enum PaletteDisposition { case restoreFocus, navigate, replace }

private struct PaletteCommand: Identifiable {
    let id: String
    let title: String
    let group: String
    let symbol: String
    var detail = ""
    var keywords = ""
    var shortcut: Shortcut?
    var disposition: PaletteDisposition = .restoreFocus
    let perform: @MainActor () -> Void
}

struct CommandPalette: View {
    @Environment(AppModel.self) private var model
    @Environment(Shell.self) private var shell
    @Environment(\.accentTokens) private var accent
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Bindable var state: PaletteState
    let target: ComposerRequest.Target
    let select: (PaletteDisposition, @MainActor () -> Void) -> Void
    let dismiss: () -> Void
    @FocusState private var searching: Bool

    var body: some View {
        let ranked = results
        let groups = ranked.reduce(into: [String]()) { names, command in
            if !names.contains(command.group) { names.append(command.group) }
        }
        let ordered = groups.flatMap { group in ranked.filter { $0.group == group } }
        return VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField("Search commands, tasks, habits and settings", text: $state.query)
                    .textFieldStyle(.plain).font(.system(size: 17)).focused($searching)
                    .onSubmit { execute(ordered) }
                    .accessibilityLabel("Search MINK")
                if !state.query.isEmpty {
                    Button { state.query = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Clear search")
                }
            }
            .padding(16)
            FeatureGuideBanner(guide: .palette).padding(.horizontal, 8)
            Divider()
            if ordered.isEmpty {
                ContentUnavailable(symbol: "magnifyingglass", title: "No results", message: "Try a task name or a shorter search.")
                    .frame(maxHeight: .infinity)
            } else {
                ScrollViewReader { scroll in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 3) {
                            ForEach(groups, id: \.self) { group in
                                Text(group).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                                    .padding(.leading, 10).padding(.top, 8)
                                    .accessibilityAddTraits(.isHeader)
                                ForEach(ordered.filter { $0.group == group }) { command in
                                    row(command, selected: ordered.indices.contains(state.selected) && ordered[state.selected].id == command.id)
                                        .id(command.id)
                                }
                            }
                        }
                        .padding(.horizontal, 8).padding(.bottom, 8)
                    }
                    .onChange(of: state.selected) {
                        if ordered.indices.contains(state.selected) { scroll.scrollTo(ordered[state.selected].id) }
                    }
                }
            }
            Divider()
            HStack(spacing: 12) {
                Text("↑ ↓ Navigate")
                Text("↩ Run")
                Spacer()
                Button("Esc Close", action: dismiss).buttonStyle(.plain)
                    .accessibilityLabel("Close command palette")
            }
            .font(.caption).foregroundStyle(.secondary).padding(10)
        }
        .frame(width: 540, height: 388)
        .background {
            if reduceTransparency || model.prefs.glassIntensity == 0 { W.surface }
            else { Rectangle().fill(.regularMaterial).overlay(W.surface.opacity(1 - model.prefs.glassIntensity)) }
        }
        .onAppear { searching = true }
        .onChange(of: state.query) { state.selected = 0 }
        .task(id: model.today) {
            let upper = Dates.addDays(model.today, 60)
            model.appleCalendar.request(CalendarOccurrence.range(model.today, through: upper), scope: .palette)
        }
        .onDisappear { model.appleCalendar.request(nil, scope: .palette) }
        .onChange(of: ordered.map(\.id), initial: true) {
            state.count = ordered.count
            state.move(0)
        }
        .onChange(of: model.auth) { state.clearAccountData(); dismiss() }
        .onChange(of: model.signingOut) { if model.signingOut { state.clearAccountData(); dismiss() } }
    }

    private func row(_ command: PaletteCommand, selected: Bool) -> some View {
        Button {
            state.remember(command.id)
            select(command.disposition, command.perform)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: command.symbol).frame(width: 20).foregroundStyle(selected ? accent.text : .secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(command.title).lineLimit(1)
                    if !command.detail.isEmpty {
                        Text(command.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 6)
                if let shortcut = command.shortcut { Text(shortcut.display).font(.caption.monospaced()) }
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
            .background(selected ? accent.soft : Color.clear, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func execute(_ ordered: [PaletteCommand]) {
        guard ordered.indices.contains(state.selected) else { return }
        let command = ordered[state.selected]
        state.remember(command.id)
        select(command.disposition, command.perform)
    }

    private var results: [PaletteCommand] {
        let search = CommandSearch(state.query)
        let staticCommands = applicationCommands
        let maySearch = model.searchHasCurrentAccountData
        let personalCommands = maySearch && !search.isEmpty ? entityCommands : []
        let commands = staticCommands + personalCommands
        let recent = Dictionary(uniqueKeysWithValues: state.recent.enumerated().map { ($0.element, 8 - $0.offset) })
        if search.isEmpty {
            return Array(staticCommands.enumerated().sorted {
                let left = recent[$0.element.id, default: 0], right = recent[$1.element.id, default: 0]
                return left == right ? $0.offset < $1.offset : left > right
            }.prefix(12).map(\.element))
        }
        return commands.compactMap { command -> (PaletteCommand, Int)? in
            guard let rank = search.score(title: command.title, keywords: command.keywords) else { return nil }
            return (command, rank * 10 + recent[command.id, default: 0])
        }
        .sorted {
            if $0.1 != $1.1 { return $0.1 > $1.1 }
            if $0.0.title != $1.0.title { return $0.0.title.localizedStandardCompare($1.0.title) == .orderedAscending }
            return $0.0.id < $1.0.id
        }
        .prefix(30).map(\.0)
    }

    private var applicationCommands: [PaletteCommand] {
        var values: [PaletteCommand] = []
        if model.settings.sections.showsTasks && model.searchHasCurrentAccountData {
            values.append(.init(id: "capture", title: "Quick Capture Task", group: "Create", symbol: "plus.circle",
                                keywords: "new add create reminder natural language", shortcut: model.prefs.binding(for: GlobalCommand.capture),
                                disposition: .replace) { shell.openCapture(target: target) })
        }
        let pages = model.visiblePages + [.settings, .account]
        values += pages.map { page in
            PaletteCommand(id: "page." + page.rawValue, title: page.title, group: "Navigation", symbol: page.symbol,
                           keywords: "open go to " + page.title, disposition: .navigate) { shell.navigateFromPalette(to: page, target: target) }
        }
        if model.settings.sections.showsHabits && model.searchHasCurrentAccountData {
            values.append(.init(id: "habit.new", title: "New Habit", group: "Create", symbol: "leaf",
                                keywords: "add create habit routine", shortcut: model.prefs.binding(for: .newHabit), disposition: .navigate) {
                shell.navigateFromPalette(to: .habits, target: target)
                model.newHabitTarget = target
            })
        }
        values += SettingsSearchEntry.entries.map { entry in
            PaletteCommand(id: "setting." + entry.title, title: entry.title, group: "Settings", symbol: entry.symbol,
                           detail: entry.category.rawValue, keywords: entry.keywords, disposition: .navigate) {
                model.openSetting(entry)
                shell.navigateFromPalette(to: .settings, target: target)
            }
        }
        values.append(.init(id: "theme", title: "Toggle Light and Dark Appearance", group: "Settings", symbol: "circle.lefthalf.filled",
                            keywords: "appearance theme system dark mode") {
            shell.setAppearance(model.prefs.appearance == .dark ? .light : .dark)
        })
        values.append(.init(id: "panel.mode", title: "Toggle Panel Size", group: "Navigation", symbol: "sidebar.left",
                            keywords: "expanded compact width", shortcut: model.prefs.binding(for: .panelMode), disposition: .navigate) {
            if !shell.panel.isShown { shell.panel.show() }
            model.togglePanelMode()
        })
        values.append(.init(id: "panel.pin", title: model.prefs.panelOptions.pinned ? "Unpin Panel" : "Pin Panel",
                            group: "Navigation", symbol: "pin", keywords: "panel keep on top",
                            shortcut: model.prefs.binding(for: .panelPin)) { shell.panel.togglePin() })
        if model.focus.canStart {
            values.append(.init(id: "focus.start", title: "Start Pomodoro", group: "Focus", symbol: "timer",
                                keywords: "focus work countdown", shortcut: model.prefs.binding(for: .focusStart)) { model.startFocus(.pomodoro) })
            values.append(.init(id: "focus.stopwatch", title: "Start Stopwatch", group: "Focus", symbol: "stopwatch",
                                keywords: "focus work track time") { model.startFocus(.stopwatch) })
        } else if model.focus.active != nil {
            let running = model.focus.isRunning
            values.append(.init(id: "focus.pause", title: running ? "Pause Focus" : "Resume Focus", group: "Focus",
                                symbol: running ? "pause.circle" : "play.circle", shortcut: model.prefs.binding(for: .focusPause)) {
                if running { model.focus.pause() } else { model.focus.resume() }
            })
            values.append(.init(id: "focus.stop", title: "Stop and Save Focus", group: "Focus", symbol: "stop.circle") {
                model.focus.stop(save: true)
            })
        }
        values.append(.init(id: "focus.history", title: "Focus History", group: "Focus", symbol: "clock.arrow.circlepath",
                            keywords: "statistics recorded time", shortcut: model.prefs.binding(for: .focusHistory), disposition: .navigate) {
            shell.navigateFromPalette(to: .today, target: target)
            model.focusHistoryTarget = target
        })
        values.append(.init(id: "calendar.today", title: "Calendar Today", group: "Calendar", symbol: "calendar",
                            keywords: "go to current date", shortcut: model.prefs.binding(for: .calendarToday), disposition: .navigate) {
            shell.openCalendar(target: target, date: model.today)
        })
        for mode in WindowCalendarPage.CalMode.allCases {
            values.append(.init(id: "calendar." + mode.rawValue, title: mode.label + " Calendar", group: "Calendar", symbol: "calendar",
                                keywords: "open " + mode.label + " view schedule", disposition: .navigate) { shell.openCalendar(target: target, mode: mode) })
        }
        let input = state.query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !input.isEmpty {
            let parsed = TaskCapture.parse(input, lists: [], now: .now)
            if let day = parsed.day, parsed.title.isEmpty, parsed.issues.isEmpty {
                values.insert(.init(id: "calendar.date", title: "Go to " + Dates.formatFullDate(day), group: "Calendar", symbol: "calendar",
                                    detail: day, keywords: input, disposition: .navigate) { shell.openCalendar(target: target, date: day) }, at: 0)
            }
        }
        return values
    }

    private var entityCommands: [PaletteCommand] {
        var values: [PaletteCommand] = []
        let names = Dictionary(uniqueKeysWithValues: model.lists.map { ($0.id, $0.displayName) })
        let query = CommandSearch(state.query)
        for task in model.tasks where model.settings.sections.showsTasks {
            let list = task.listId.flatMap { names[$0] } ?? "General"
            let keywords = [list, task.notes, task.dueDate ?? "", task.priority?.label ?? ""].joined(separator: " ")
            let matched = query.score(title: task.name, keywords: keywords) != nil
            if matched {
                values.append(.init(id: "task." + task.id, title: task.name, group: "Tasks", symbol: task.isDone ? "checkmark.circle.fill" : "circle",
                                    detail: list, keywords: keywords, disposition: .navigate) {
                    shell.navigateFromPalette(to: .tasks, target: target)
                    model.compose(target, task: task)
                })
            }
            if model.focus.canStart && !task.isDone {
                let title = "Start Focus on " + task.name
                if query.score(title: title) != nil {
                    values.append(.init(id: "focus.task." + task.id, title: title, group: "Focus", symbol: "timer", detail: list) {
                        model.startFocus(task: task)
                    })
                }
            }
            for command in taskActions(task, detail: list, keywords: keywords) {
                if query.score(title: command.title, keywords: command.keywords) != nil { values.append(command) }
            }
        }
        for habit in model.habits where model.settings.sections.showsHabits {
            values.append(.init(id: "habit." + habit.id, title: habit.name, group: "Habits", symbol: "leaf",
                                detail: Schedule.describe(habit.schedule), keywords: "habit routine details insights", disposition: .navigate) {
                shell.openHabitFromPalette(habit.id, target: target)
            })
            values.append(.init(id: "habit.duplicate." + habit.id, title: "Duplicate " + habit.name, group: "Habits",
                                symbol: "plus.square.on.square", keywords: "copy habit schedule", disposition: .navigate) {
                shell.openHabitFromPalette(habit.id, target: target, duplicate: true)
            })
            let occurrence = Stats.occurrence(habit, model.completions, model.today, today: model.today)
            if occurrence.eligible {
                let done = model.isDone(habit.id, model.today)
                values.append(.init(id: "habit.check." + habit.id, title: (done ? "Reopen " : "Complete ") + habit.name,
                                    group: "Habits", symbol: "checkmark.circle", detail: "Today", keywords: "habit check-in") {
                    model.setCheckIn(habit.id, day: model.today, done: !done)
                })
            }
            if occurrence == .incomplete {
                values.append(.init(id: "habit.skip." + habit.id, title: "Skip " + habit.name, group: "Habits",
                                    symbol: "arrow.uturn.forward", detail: "Today") {
                    model.changeHabitOccurrence(habit.id, action: .skip(day: model.today, note: nil))
                })
            } else if case .skipped = occurrence {
                values.append(.init(id: "habit.unskip." + habit.id, title: "Remove Skip for " + habit.name, group: "Habits",
                                    symbol: "arrow.uturn.backward", detail: "Today") {
                    model.changeHabitOccurrence(habit.id, action: .unskip(day: model.today))
                })
            }
            let paused = habit.exceptions.pause(on: model.today) != nil
            values.append(.init(id: "habit.pause." + habit.id, title: (paused ? "Resume " : "Pause ") + habit.name,
                                group: "Habits", symbol: paused ? "play.circle" : "pause.circle") {
                model.changeHabitOccurrence(habit.id, action: paused ? .resume : .pause(until: nil))
            })
        }
        for event in model.appleCalendar.events(.palette) {
            values.append(.init(id: "event." + event.id, title: event.title, group: "Apple Calendar", symbol: "calendar",
                                detail: event.source + " · " + event.start.formatted(date: .abbreviated, time: .shortened),
                                keywords: "event " + event.source, disposition: .navigate) {
                model.appleCalendar.open(event)
            })
        }
        return values
    }

    private func taskActions(_ task: TaskItem, detail: String, keywords: String) -> [PaletteCommand] {
        let name = task.name
        let id = task.id
        return [
            .init(id: "task.check." + id, title: (task.isDone ? "Reopen " : "Complete ") + name, group: "Task Actions",
                  symbol: "checkmark.circle", detail: detail, keywords: "mark done " + keywords) { model.setTaskDone(id, !task.isDone) },
            .init(id: "task.schedule." + id, title: "Reschedule " + name, group: "Task Actions",
                  symbol: "calendar", detail: detail, keywords: "due time date", disposition: .navigate) {
                shell.navigateFromPalette(to: .tasks, target: target)
                model.compose(target, task: task)
            },
            .init(id: "task.move." + id, title: "Change List for " + name, group: "Task Actions",
                  symbol: "folder", detail: detail, keywords: "move task list", disposition: .navigate) {
                shell.navigateFromPalette(to: .tasks, target: target)
                model.compose(target, task: task)
            },
            .init(id: "task.duplicate." + id, title: "Duplicate " + name, group: "Task Actions",
                  symbol: "plus.square.on.square", detail: detail, keywords: "copy", disposition: .navigate) {
                shell.navigateFromPalette(to: .tasks, target: target)
                model.duplicateTask(task, target: target)
            },
        ]
    }
}
