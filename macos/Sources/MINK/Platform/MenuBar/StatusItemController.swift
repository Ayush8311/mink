import AppKit
import MINKCore

/// The optional menu bar item ("Show MINK in menu bar", off by default). Created only
/// while enabled and removed completely when turned off.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private var item: NSStatusItem?
    private let model: AppModel
    private var tick: Timer?
    private var tickInterval: TimeInterval?
    private let toggle: () -> Void
    private let open: (Page) -> Void
    private let openWindow: () -> Void
    private let capture: () -> Void
    private let pin: () -> Void
    private let palette: () -> Void

    init(model: AppModel, toggle: @escaping () -> Void, open: @escaping (Page) -> Void, openWindow: @escaping () -> Void,
         capture: @escaping () -> Void, palette: @escaping () -> Void, pin: @escaping () -> Void) {
        self.model = model
        self.toggle = toggle
        self.open = open
        self.openWindow = openWindow
        self.capture = capture
        self.palette = palette
        self.pin = pin
    }

    func setVisible(_ visible: Bool) {
        if visible, item == nil {
            let i = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            i.button?.image = NSImage(systemSymbolName: "checklist", accessibilityDescription: "MINK")
            i.button?.target = self
            i.button?.action = #selector(clicked(_:))
            i.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
            i.button?.toolTip = Config.isDevelopment ? "MINK Dev" : "MINK"
            item = i
        } else if !visible, let i = item {
            NSStatusBar.system.removeStatusItem(i)
            item = nil
            tick?.invalidate()
            tick = nil
            tickInterval = nil
        }
    }

    func refresh() {
        setVisible(model.prefs.showInMenuBar)
        guard let item else { return }
        let mode = model.prefs.menuBarMode
        let focusVisible = model.focus.active != nil && (model.prefs.menuBarTimerTakeover || mode == .timer)
        let title = displayText(mode: mode, focusVisible: focusVisible)
        item.length = title.isEmpty ? NSStatusItem.squareLength : NSStatusItem.variableLength
        item.button?.title = title
        item.button?.imagePosition = title.isEmpty ? .imageOnly : .imageLeading
        item.button?.setAccessibilityLabel("MINK")
        item.button?.setAccessibilityValue(title)
        let desired: TimeInterval? = focusVisible && model.focus.isRunning ? 1
            : !focusVisible && mode == .next ? 30 : nil
        if tickInterval != desired {
            tick?.invalidate()
            tick = nil
            tickInterval = desired
            if let desired {
                let timer = Timer(timeInterval: desired, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        if desired == 1 {
                            let title = FocusStatistics.clock(self.model.focus.displaySeconds())
                            if title != self.item?.button?.title {
                                self.item?.button?.title = title
                                self.item?.button?.setAccessibilityValue(title)
                            }
                        } else { self.refresh() }
                    }
                }
                timer.tolerance = desired == 1 ? 0.1 : 3
                RunLoop.main.add(timer, forMode: .common)
                tick = timer
            }
        }
    }

    func displayText(mode: MenuBarMode, focusVisible: Bool = false) -> String {
        if focusVisible { return FocusStatistics.clock(model.focus.displaySeconds()) }
        guard model.searchHasCurrentAccountData else { return "" }
        let today = model.today
        let tasks = TaskRules.todays(model.tasks, today: today)
        let taskProgress = "\(tasks.filter(\.isDone).count)/\(tasks.count)"
        let habits = Stats.applicable(model.habits, model.completions, today)
        let habitProgress = "\(habits.filter { model.isDone($0.id, today) }.count)/\(habits.count)"
        switch mode {
        case .icon, .timer: return ""
        case .taskProgress: return tasks.isEmpty ? "" : taskProgress
        case .habitProgress: return habits.isEmpty ? "" : habitProgress
        case .combined:
            return [tasks.isEmpty ? nil : taskProgress, habits.isEmpty ? nil : habitProgress].compactMap { $0 }.joined(separator: " · ")
        case .remaining: return tasks.isEmpty ? "" : "\(tasks.filter { !$0.isDone }.count) left"
        case .next:
            let now = Date.now
            let day = Dates.todayKey(now: now)
            let clock = TaskRules.clock(now)
            guard let task = model.tasks.filter({ !$0.isDone && ($0.dueDate ?? "") >= day && $0.dueTime != nil &&
                (($0.dueDate ?? "") > day || ($0.dueTime ?? "") >= clock) }).min(by: {
                    ($0.dueDate ?? "", $0.dueTime ?? "", $0.position) < ($1.dueDate ?? "", $1.dueTime ?? "", $1.position)
                }) else { return "" }
            let limit = model.prefs.menuBarMaxCharacters
            return task.name.count > limit ? String(task.name.prefix(limit - 1)) + "…" : task.name
        }
    }

    @objc private func clicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        // Left click opens the panel; right click (or Control-click) shows the menu.
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            showMenu()
        } else {
            toggle()
        }
    }

    private func showMenu() {
        let menu = NSMenu()
        menu.addItem(withTitle: "Quick Capture Task…", action: #selector(openCapture), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Command Palette…", action: #selector(openPalette), keyEquivalent: "").target = self
        menu.addItem(.separator())
        if model.focus.active != nil {
            menu.addItem(withTitle: model.focus.isRunning ? "Pause Focus" : "Resume Focus",
                         action: #selector(toggleTimer), keyEquivalent: "").target = self
            menu.addItem(withTitle: "Stop Focus…", action: #selector(stopTimer), keyEquivalent: "").target = self
        } else if model.focus.canStart {
            menu.addItem(withTitle: "Start Focus", action: #selector(startTimer), keyEquivalent: "").target = self
        }
        menu.addItem(withTitle: model.prefs.panelOptions.pinned ? "Unpin Panel" : "Pin Panel",
                     action: #selector(togglePanelPin), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: Page.today.title, action: #selector(openToday), keyEquivalent: "").target = self
        menu.addItem(withTitle: Page.tasks.title, action: #selector(openTasks), keyEquivalent: "").target = self
        menu.addItem(withTitle: Page.habits.title, action: #selector(openHabits), keyEquivalent: "").target = self
        menu.addItem(withTitle: Page.settings.title, action: #selector(openSettings), keyEquivalent: "").target = self
        menu.addItem(withTitle: Page.account.title, action: #selector(openAccount), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Open MINK Window", action: #selector(openMainWindow), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit MINK", action: #selector(quit), keyEquivalent: "q").target = self
        item?.menu = menu
        item?.button?.performClick(nil)
        item?.menu = nil
    }

    @objc private func startTimer() { model.startFocus() }
    @objc private func toggleTimer() {
        if model.focus.isRunning { model.focus.pause() } else { model.focus.resume() }
    }
    @objc private func stopTimer() {
        guard let run = model.focus.active else { return }
        let confirm = NSAlert()
        confirm.messageText = "Stop Focus Session?"
        confirm.addButton(withTitle: run.stage == .focus ? "Save and Stop" : "Stop")
        if run.stage == .focus { confirm.addButton(withTitle: "Discard") }
        confirm.addButton(withTitle: "Cancel")
        let selection = confirm.runModal()
        guard model.focus.active?.id == run.id else { return }
        if selection == .alertFirstButtonReturn { model.focus.stop(save: run.stage == .focus) }
        else if selection == .alertSecondButtonReturn && run.stage == .focus { model.focus.stop() }
    }
    @objc private func togglePanelPin() { pin() }
    @objc private func openCapture() { capture() }
    @objc private func openPalette() { palette() }
    @objc private func openToday() { open(.today) }
    @objc private func openMainWindow() { openWindow() }
    @objc private func openTasks() { open(.tasks) }
    @objc private func openHabits() { open(.habits) }
    @objc private func openAccount() { open(.account) }
    @objc private func openSettings() { open(.settings) }
    @objc private func quit() { NSApp.terminate(nil) }
}
