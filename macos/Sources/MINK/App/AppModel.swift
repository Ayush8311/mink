import AppKit
import MINKCore
import Network
import Observation
import os

private let log = Logger(subsystem: "com.ayush8311.mink", category: "app")

/// Everything the interface shows and every action it can take. Main-actor state holds
/// plain snapshots; all disk and network work happens on the store and sync actors.
@MainActor @Observable
final class AppModel {
    // Data (snapshots of the database)
    private(set) var habits: [Habit] = []
    private(set) var completions: Completions = [:]
    private(set) var lists: [TaskList] = []
    private(set) var tasks: [TaskItem] = []
    private(set) var settings = AppSettings()
    private(set) var loaded = false

    let notifications = NotificationScheduler()
    let appleCalendar: AppleCalendar
    let focus: FocusManager
    var focusHistoryTarget: ComposerRequest.Target?
    private(set) var focusSessions: [FocusSession] = []
    var calendarExportRequest: CalendarExportRequest?
    private var reminderConfigurations: [String: ReminderConfiguration] = [:]
    private var reminderRefresh: Task<Void, Never>?

    func reminders(for id: String?, habit: Bool) -> ReminderConfiguration {
        if let id { return reminderConfigurations[ReminderConfiguration.key(id, habit: habit)] ?? .init() }
        let enabled = habit ? settings.notifyNewHabits : settings.notifyNewTasks
        return .init(enabled: enabled, reminders: enabled ? [Reminder()] : [])
    }

    func setNotificationDefault(_ enabled: Bool, habit: Bool) {
        let key = habit ? ReminderConfiguration.habitDefault : ReminderConfiguration.taskDefault
        perform { try await $0.setSetting(key, json: enabled ? "true" : "false") }
    }

    func requestNotificationPermission() {
        Task {
            await notifications.requestPermission()
            refreshNotifications()
        }
    }

    var reminderOwner: String? {
        searchHasCurrentAccountData ? snapshotOwner ?? "local" : nil
    }

    func notificationPreferencesChanged() {
        notifications.registerActions()
        refreshNotifications()
    }

    private func refreshNotifications() {
        // Offscreen fixture capture must never touch the running app's pending requests.
        guard !Config.isPreview else { return }
        reminderRefresh?.cancel()
        guard let owner = reminderOwner else {
            notifications.reconcile([], owner: nil) { _ in nil }
            return
        }
        let tasks = tasks, habits = habits, completions = completions
        let configurations = reminderConfigurations
        reminderRefresh = Task {
            let events = await Task.detached(priority: .utility) {
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = .autoupdatingCurrent
                let now = Date()
                let today = Dates.toKey(now, calendar: calendar)
                let taskEvents = tasks.flatMap { item -> [ReminderSchedule.Event] in
                    guard let value = configurations[ReminderConfiguration.key(item.id, habit: false)] else { return [] }
                    return ReminderSchedule.task(item, configuration: value, now: now, calendar: calendar)
                }
                let habitEvents = habits.flatMap { item -> [ReminderSchedule.Event] in
                    guard let value = configurations[ReminderConfiguration.key(item.id, habit: true)] else { return [] }
                    return ReminderSchedule.habit(item, configuration: value, completions: completions,
                                                  today: today, days: 14, now: now, calendar: calendar)
                }
                return taskEvents + habitEvents
            }.value
            if !Task.isCancelled && reminderOwner == owner {
                let nowDay = today
                notifications.reconcile(events, owner: owner) { target in
                    let key = ReminderConfiguration.key(target.id, habit: target.kind == .habit)
                    guard configurations[key]?.enabled == true else { return nil }
                    return target.snoozeTitle(tasks: tasks, habits: habits, completions: completions, today: nowDay)
                }
            }
        }
    }

    // Time
    private(set) var todayPriorities: [String] = []
    private(set) var today = Dates.todayKey()
    private(set) var nowClock = TaskRules.clock(Date())

    // Account and sync
    private(set) var auth: AuthState = .signedOut
    private var snapshotOwner: String?
    private(set) var signingOut = false
    var deviceAccountScope: String? {
        guard searchHasCurrentAccountData else { return nil }
        return (snapshotOwner ?? "local") + ":"
    }
    var linkedCalendarEvents: Set<String> {
        guard let scope = deviceAccountScope else { return [] }
        return Set(appleCalendar.links.compactMap { $0.key.hasPrefix(scope) ? $0.value : nil })
    }
    var searchHasCurrentAccountData: Bool {
        guard loaded, !signingOut else { return false }
        switch auth {
        case .signedIn(let id, _), .expired(let id, _): return snapshotOwner == id
        case .signedOut: return snapshotOwner == nil
        }
    }
    private(set) var sync = SyncStatus(.signedOut)
    private(set) var pending = 0
    var syncAvailable: Bool { api.isConfigured }

    // Navigation
    var page: Page {
        didSet {
            if Page.main.contains(page) || page == .settings { prefs.lastPage = page }
            if page != oldValue {
                clearTaskSelection()
                // The current and the previous page stay alive (see PageHost).
                alivePages = Array(([page] + alivePages.filter { $0 != page }).prefix(2))
                onPageChange?()
            }
        }
    }
    private(set) var alivePages: [Page] = []
    @ObservationIgnored var onPageChange: (() -> Void)?
    /// Where a quick-add should put focus (bumped to focus the field).
    var focusQuickAdd = 0
    var settingsCategory: SettingsCategory = .general
    var settingsAnchor: String?
    var settingsHighlight: String?
    private(set) var settingsSearchRevision = 0

    func openSetting(_ entry: SettingsSearchEntry) {
        settingsCategory = entry.category
        settingsCategoryOpen = true
        settingsAnchor = entry.anchor
        settingsSearchRevision += 1
    }
    var dashboardSettingsMode = DashboardMode.compact
    var newHabitTarget: ComposerRequest.Target?
    struct HabitDetailRequest: Equatable {
        var id: String
        var target: ComposerRequest.Target
        var duplicate = false
    }
    var habitDetailRequest: HabitDetailRequest?
    var habitDecision: HabitDecision?
    private(set) var constrainedPanel = false
    private var panelModes: [String: String] = [:]
    var panelMode: PanelMode { panelMode(for: page) }

    func panelMode(for page: Page) -> PanelMode {
        constrainedPanel ? .compact : preferredPanelMode(for: page)
    }

    func preferredPanelMode(for page: Page) -> PanelMode {
        if let raw = panelModes[page.rawValue] ?? prefs.d.string(forKey: "panelMode." + page.rawValue),
           let mode = PanelMode(rawValue: raw) { return mode }
        return .compact
    }

    func setPanelConstraint(_ constrained: Bool) {
        constrainedPanel = constrained
    }

    func togglePanelMode() {
        guard !constrainedPanel else { return }
        let mode: PanelMode = panelMode == .compact ? .expanded : .compact
        setPanelMode(mode, for: page)
    }

    func setPanelMode(_ mode: PanelMode, for page: Page) {
        prefs.d.set(mode.rawValue, forKey: "panelMode." + page.rawValue)
        panelModes[page.rawValue] = mode.rawValue
        if page == self.page { onPageChange?() }
    }

    func calendarVisible(in target: ComposerRequest.Target) -> Bool {
        target == .panel ? panelMode(for: .tasks) == .expanded : prefs.calendarVisible
    }

    var habitGridPositions: [String: String] = [:]
    var taskCardScroll: [String: String] = [:]
    private var taskCardChanges = 0
    var collapsedTaskCards: Set<String> { taskCardState("collapsedTaskCards") }
    var openCompletedCards: Set<String> { taskCardState("openCompletedCards") }

    private func taskCardState(_ key: String) -> Set<String> {
        _ = taskCardChanges
        return Set(prefs.d.stringArray(forKey: key) ?? [])
    }

    func toggleTaskCard(_ id: String, completed: Bool) {
        let key = completed ? "openCompletedCards" : "collapsedTaskCards"
        var values = taskCardState(key)
        if values.remove(id) == nil { values.insert(id) }
        prefs.d.set(values.sorted(), forKey: key)
        taskCardChanges += 1
    }

    var habitPanelCursor = Dates.todayKey()
    var habitPanelWeekAnchors: [String: String] = [:]
    var habitWindowCursor = Dates.todayKey()
    var habitWindowMode: CalendarMode = .month
    var settingsCategoryOpen = false
    var openListId: String?
    var calendarDay: String?

    func composeNew(_ target: ComposerRequest.Target, page: Page) {
        let context = taskCreationContext(target, page: page)
        compose(target, date: context.date, listId: context.listID, explicitList: true)
    }

    func taskCreationContext(_ target: ComposerRequest.Target, page: Page) -> (date: String?, listID: String?) {
        let day = page == .today ? today : (page == .tasks && calendarVisible(in: target) ? calendarDay ?? today : nil)
        let list = page == .tasks ? openListId : nil
        return (day, list.map { $0.isEmpty ? nil : $0 } ?? defaultTaskListID)
    }

    var defaultTaskListID: String? {
        guard let scope = deviceAccountScope, let id = prefs.defaultTaskLists[scope],
              lists.contains(where: { $0.id == id }) else { return nil }
        return id
    }

    func setDefaultTaskList(_ id: String?) {
        if let scope = deviceAccountScope { prefs.defaultTaskLists[scope] = id }
    }

    /// The Add/Edit Task popup currently shown (⌘T, calendar, Add buttons).
    var composer: ComposerRequest?

    func compose(_ target: ComposerRequest.Target, task: TaskItem? = nil, date: String? = nil, time: String? = nil, listId: String? = nil, focusSubtasks: Bool = false, explicitList: Bool = false) {
        let resolved = explicitList ? listId : listId ?? defaultTaskListID
        composer = ComposerRequest(task: task, date: date, time: time, listId: resolved, target: target, focusSubtasks: focusSubtasks)
    }

    func duplicateTask(_ task: TaskItem, target: ComposerRequest.Target) {
        composer = ComposerRequest(task: nil, date: nil, time: nil, listId: nil, target: target, duplicate: task)
    }

    func quickAddToday(_ name: String, target: ComposerRequest.Target) {
        let parsed = prefs.parseTaskInput ? TaskCapture.parse(name, lists: lists) : .init()
        if settings.notifyNewTasks || !parsed.matches.isEmpty || !parsed.issues.isEmpty {
            composer = ComposerRequest(task: nil, date: today, time: nil, listId: defaultTaskListID, target: target, initialName: name)
        } else {
            var fields = TaskFields(name: name, dueDate: today, priority: prefs.defaultTaskPriority, listId: defaultTaskListID)
            fields.timing = .init(effortMinutes: prefs.defaultTaskEffort)
            addTask(fields)
        }
    }

    struct PendingUndo {
        let title: String
        let symbol: String
        let action: @MainActor () -> Void
    }

    private(set) var pendingUndo: PendingUndo?
    private struct TaskHistoryEntry {
        let title: String
        let symbol: String
        let replay: @MainActor (MinkStore, Bool) async throws -> Void
    }

    private var taskUndoHistory: [TaskHistoryEntry] = []
    private var taskRedoHistory: [TaskHistoryEntry] = []
    private var taskHistoryGeneration = 0
    private var taskReplacementIDs: [String: String] = [:]
    private var habitReplacementIDs: [String: String] = [:]
    private var taskHistoryWork: Task<Void, Never>?
    var canUndo: Bool { pendingUndo != nil || !taskUndoHistory.isEmpty }
    var canRedo: Bool { !taskRedoHistory.isEmpty }

    private var undoTimer: Task<Void, Never>?

    let prefs: Preferences
    let store: MinkStore?
    let storeError: String?
    private let api: SupabaseAPI
    private let authManager: AuthManager
    private let engine: SyncEngine?
    private let realtime: RealtimeClient
    private var syncDebounce: Task<Void, Never>?
    private var wantFullSync = false
    private var reloadPending = false
    private var minuteTimer: Timer?
    private let path = NWPathMonitor()
    private var online = true
    private var background: NSBackgroundActivityScheduler?
    private(set) var panelVisible = false

    init(prefs: Preferences) {
        self.prefs = prefs
        appleCalendar = AppleCalendar(prefs: prefs)
        page = prefs.lastPage
        alivePages = [prefs.lastPage]
        let offline = Config.isPreview || Config.isDevelopment
        api = SupabaseClient(url: offline ? "" : Config.supabaseURL, publishableKey: offline ? "" : Config.supabaseKey)
        authManager = AuthManager(api: api, store: offline ? PreviewSessionStore() : KeychainSessionStore())
        var opened: MinkStore?
        var failure: String?
        do {
            opened = try MinkStore(path: Self.databasePath(), localOnly: offline || !api.isConfigured)
        } catch {
            // Never fall back to an empty database silently: say so and keep the file.
            failure = "MINK couldn't open its database: \(error)"
            log.error("database open failed")
        }
        store = opened
        focus = FocusManager(prefs: prefs, store: opened)
        storeError = failure
        let (a, m) = (api, authManager)
        engine = opened.map { SyncEngine(store: $0, api: a, auth: m) }
        let hint = Hint()
        realtime = RealtimeClient(api: a, auth: m) { hint.fire() }
        hint.target = self
    }

    /// Bridges Realtime's change hint (on another actor) to a sync request here.
    private final class Hint: @unchecked Sendable {
        weak var target: AppModel?
        func fire() { Task { @MainActor [weak self] in self?.target?.requestSync(after: 0.4) } }
    }

    /// `MINK_DATA_DIR` points a test or profiling run at a separate database, so it never
    /// touches the real one.
    static func databasePath() -> String {
        let dir: URL
        if !Config.isDevelopment, let custom = ProcessInfo.processInfo.environment["MINK_DATA_DIR"] {
            dir = URL(fileURLWithPath: custom, isDirectory: true)
        } else if Config.isPreview {
            dir = FileManager.default.temporaryDirectory.appendingPathComponent("MINK-Preview-" + UUID().uuidString, isDirectory: true)
        } else {
            dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent(Config.isDevelopment ? "MINK Dev" : "MINK", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("mink.sqlite").path
    }

    // MARK: Lifecycle

    func start() {
        guard let store, let engine else { return }
        notifications.setup(prefs)
        Task {
            await store.setOnChange { change in
                Task { @MainActor [weak self] in self?.storeChanged(change) }
            }
            await authManager.setOnState { state in
                Task { @MainActor [weak self] in self?.authChanged(state) }
            }
            await engine.setOnStatus { status in
                Task { @MainActor [weak self] in self?.sync = status }
            }
            _ = try? await store.applyRetention()
            await reload()
            await engine.restoreStatus()
            requestSync(after: 0)
        }
        observeSystem()
        appleCalendar.start()
        focus.startObserving()
    }

    private func observeSystem() {
        let nc = NotificationCenter.default
        for name in [Notification.Name.NSSystemTimeZoneDidChange, NSApplication.didBecomeActiveNotification] {
            nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshNotifications() }
            }
        }
        nc.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { self.refreshClock(); self.refreshNotifications(); self.retentionAndSync() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { self.refreshClock(); self.refreshNotifications(); self.retentionAndSync() }
        }
        // Connectivity: event-driven, no polling. Sync when the network comes back.
        path.pathUpdateHandler = { p in
            let up = p.status == .satisfied
            Task { @MainActor [weak self] in
                guard let self else { return }
                let wasOffline = !self.online
                self.online = up
                if up && wasOffline { self.requestSync(after: 0.5) }
            }
        }
        path.start(queue: DispatchQueue(label: "mink.path", qos: .utility))
        // Periodic background sync and retention, scheduled by macOS for energy efficiency.
        let b = NSBackgroundActivityScheduler(identifier: "com.ayush8311.mink.sync")
        b.repeats = true
        b.interval = 6 * 3600
        b.tolerance = 3600
        b.qualityOfService = .utility
        b.schedule { done in
            Task { @MainActor [weak self] in
                self?.retentionAndSync()
                done(.finished)
            }
        }
        background = b
    }

    private func retentionAndSync() {
        Task {
            _ = try? await store?.applyRetention()
            requestSync(after: 0)
        }
    }

    func panelDidShow() {
        panelVisible = true
        refreshClock()
        // The minute only matters for "overdue today" labels; tick only while visible.
        minuteTimer?.invalidate()
        let t = Timer(timeInterval: 60, repeats: true) { _ in MainActor.assumeIsolated { self.refreshClock() } }
        t.tolerance = 5
        RunLoop.main.add(t, forMode: .common)
        minuteTimer = t
        if case .signedIn = auth { Task { await realtime.start() } }
        requestSync(after: 0)
    }

    func panelDidHide() {
        panelVisible = false
        minuteTimer?.invalidate()
        minuteTimer = nil
        Task { await realtime.stop() }
    }

    private func refreshClock() {
        let now = Date()
        let key = Dates.todayKey(now: now)
        if key != today {
            today = key
            todayPriorities = []
            Task { await reload() }
        }
        let c = TaskRules.clock(now)
        if c != nowClock { nowClock = c }
    }

    // MARK: Data flow

    private func storeChanged(_ change: StoreChange) {
        if change.local, case .signedIn = auth { requestSync(after: 1.5) }
        scheduleReload()
    }

    /// Coalesces bursts of changes into one read.
    private func scheduleReload() {
        guard !reloadPending else { return }
        reloadPending = true
        Task {
            reloadPending = false
            await reload()
        }
    }

    func reload() async {
        guard let store, let snap = try? await store.snapshot() else { return }
        let ownerChanged = snapshotOwner != snap.ownerID
        snapshotOwner = snap.ownerID
        let remindersChanged = !loaded || ownerChanged || snap.tasks != tasks || snap.habits != habits ||
            snap.completions != completions || snap.reminderConfigurations != reminderConfigurations
        // Assign only what changed, so views that read other parts don't re-render.
        if snap.habits != habits { habits = snap.habits }
        if snap.completions != completions { completions = snap.completions }
        if snap.lists != lists { lists = snap.lists }
        if snap.tasks != tasks {
            tasks = snap.tasks
            selectedTaskIDs.formIntersection(tasks.map(\.id))
        }
        if snap.settings != settings { settings = snap.settings }
        reminderConfigurations = snap.reminderConfigurations
        if !loaded { loaded = true }
        if remindersChanged { refreshNotifications() }
        let p = (try? await store.pendingChanges()) ?? 0
        if p != pending { pending = p }
        if snap.priorityDay == today { todayPriorities = snap.todayPriorities }
        if snap.focusSessions != focusSessions { focusSessions = snap.focusSessions }
        focus.useAccount(snapshotOwner, available: searchHasCurrentAccountData)
        if let openListId, !openListId.isEmpty && !lists.contains(where: { $0.id == openListId }) { self.openListId = nil }
        // A section hidden (here or on another device) takes its pages with it.
        if Page.main.contains(page) && !visiblePages.contains(page) { page = visiblePages.first ?? .today }
    }

    func requestSync(after seconds: Double, full: Bool = false) {
        guard let engine, api.isConfigured, case .signedIn = auth else { return }
        // A requested full pull survives being superseded by a later, ordinary request.
        wantFullSync = wantFullSync || full
        syncDebounce?.cancel()
        syncDebounce = Task {
            if seconds > 0 { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }
            guard !Task.isCancelled else { return }
            let full = wantFullSync
            wantFullSync = false
            await engine.sync(full: full)
            await reload()
        }
    }

    private func authChanged(_ state: AuthState) {
        let previous = auth
        auth = state
        guard previous != state else { return }
        refreshNotifications()
        focus.useAccount(snapshotOwner, available: searchHasCurrentAccountData)
        clearTaskHistory()
        Task { await realtime.stop() }
        if case .signedIn = state {
            requestSync(after: 0, full: true)
            if panelVisible { Task { await realtime.start() } }
        } else {
            Task { await engine?.markSignedOut() }
        }
    }

    // MARK: Account

    func signIn(email: String, password: String) async throws { try await authManager.signIn(email: email, password: password) }
    func signUp(email: String, password: String) async throws -> SignUpResult { try await authManager.signUp(email: email, password: password) }

    /// The cloud keeps the data; this Mac's copy is removed. Pending changes go up first when possible.
    func signOut() async {
        signingOut = true
        refreshNotifications()
        focus.useAccount(snapshotOwner, available: false)
        defer {
            signingOut = false
            focus.useAccount(snapshotOwner, available: searchHasCurrentAccountData)
        }
        clearTaskHistory()
        if let engine { await engine.sync() }
        await authManager.signOut()
        try? await store?.wipeLocalData()
        await reload()
    }

    func syncNow() { requestSync(after: 0, full: false) }

    // MARK: Actions (each is one local write; the UI updates from the store)

    private func perform(_ work: @escaping @Sendable (MinkStore) async throws -> Void) {
        guard let store else { return }
        taskRedoHistory.removeAll()
        Task {
            do { try await work(store) } catch { log.error("write failed: \(String(describing: error), privacy: .public)") }
        }
    }

    func addTask(_ fields: TaskFields, id: String = IDs.new(), reminders: ReminderConfiguration? = nil,
                 completion: (@MainActor (Bool) -> Void)? = nil) {
        guard store != nil else { completion?(false); return }
        enqueueTaskHistory { [weak self] store, generation in
            do {
                let item = try await store.createTaskForHistory(id: id, fields, reminders: reminders)
                guard let self, self.taskHistoryGeneration == generation else { return }
                guard let item else { completion?(false); return }
                self.registerTaskLifetime([item], deleted: false, title: "Created task", symbol: "plus.circle")
                completion?(true)
            } catch {
                completion?(false)
                throw error
            }
        }
    }
    func updateTask(_ id: String, _ fields: TaskFields, reminders: ReminderConfiguration? = nil) {
        changeTasks([id], action: .edit(fields, reminders: reminders), title: "Edited task", symbol: "pencil")
    }
    func setTaskDone(_ id: String, _ done: Bool) {
        changeTasks([id], action: .completion(done), title: done ? "Completed task" : "Reopened task", symbol: "checkmark.circle")
    }

    func setSubtaskDone(_ subtask: Subtask, _ done: Bool) {
        changeTasks([subtask.taskID], action: .completeSubtask(subtask.id, done),
                    title: done ? "Completed subtask" : "Reopened subtask", symbol: "checkmark.circle")
    }

    func postpone(_ id: String, to day: String) { moveTaskSchedule(id, to: .day(day)) }

    func moveTaskSchedule(_ id: String, to destination: MinkStore.TaskScheduleDestination) {
        changeTasks([id], action: .schedule(destination), title: "Rescheduled task", symbol: "calendar")
    }

    var timelineHours: [String: Int] = [:]

    func moveTask(_ id: String, toList listID: String?) {
        changeTasks([id], action: .list(listID), title: "Moved task", symbol: "folder")
    }

    func changeTasks(_ ids: Set<String>, action: MinkStore.TaskChangeAction, title: String, symbol: String) {
        enqueueTaskHistory { [weak self] store, generation in
            let changes = try await store.changeTasks(ids, action: action)
            guard let self, self.taskHistoryGeneration == generation, !changes.isEmpty else { return }
            self.registerHistory(title, symbol: symbol) { [weak self] store, undo in
                try await store.replayTaskChanges(changes, undo: undo, replacementIDs: self?.taskReplacementIDs ?? [:])
            }
        }
    }

    private func registerHistory(_ title: String, symbol: String,
                                 replay: @escaping @MainActor (MinkStore, Bool) async throws -> Void) {
        taskUndoHistory.append(TaskHistoryEntry(title: title, symbol: symbol, replay: replay))
        if taskUndoHistory.count > 50 { taskUndoHistory.removeFirst() }
        taskRedoHistory.removeAll()
        taskChangeError = nil
        showUndo(title, symbol: symbol) { [weak self] in self?.replayTaskHistory(undo: true) }
    }

    private func enqueueTaskHistory(_ work: @escaping @MainActor (MinkStore, Int) async throws -> Void) {
        guard let store else { return }
        let previous = taskHistoryWork
        let generation = taskHistoryGeneration
        taskHistoryWork = Task { [weak self] in
            await previous?.value
            guard let self, self.taskHistoryGeneration == generation else { return }
            do { try await work(store, generation) }
            catch MinkStore.TaskChangeError.incompatibleReminders {
                guard self.taskHistoryGeneration == generation else { return }
                self.taskChangeError = "Relative reminders require a date and time on every selected task."
            }
            catch MinkStore.TaskChangeError.mixedSchedule {
                guard self.taskHistoryGeneration == generation else { return }
                self.taskChangeError = "For a timeline drop, select tasks that already have dates and times. Month view can assign dates to a mixed group."
            }
            catch {
                guard self.taskHistoryGeneration == generation else { return }
                log.error("reversible change failed")
                self.taskChangeError = "The change couldn’t be applied. An item or destination may have changed."
            }
        }
    }

    var calendarDropPreview: BulkCalendarDropRequest?
    var bulkTaskRequest: BulkTaskRequest?
    private(set) var selectedTaskIDs: Set<String> = []
    private var taskSelectionAnchor: String?
    private var taskNavigationID: String?
    private var activeTaskScope: [String] = []

    func clearTaskSelection() {
        selectedTaskIDs = []
        taskSelectionAnchor = nil
        taskNavigationID = nil
        activeTaskScope = []
    }

    func selectTasks(_ ids: [String], scope: [String]? = nil) {
        selectedTaskIDs = Set(ids)
        taskSelectionAnchor = ids.first
        taskNavigationID = ids.first
        activeTaskScope = scope ?? ids
    }

    func selectAllInActiveTaskScope() -> Bool {
        guard !activeTaskScope.isEmpty else { return false }
        let available = Set(tasks.map(\.id))
        selectTasks(activeTaskScope.filter { available.contains($0) })
        return true
    }

    func selectTask(_ id: String, in scope: [String], extending: Bool) {
        activeTaskScope = scope
        taskNavigationID = id
        if extending, let taskSelectionAnchor,
           let start = scope.firstIndex(of: taskSelectionAnchor),
           let end = scope.firstIndex(of: id) {
            selectedTaskIDs = Set(scope[min(start, end)...max(start, end)])
        } else {
            if selectedTaskIDs.remove(id) == nil { selectedTaskIDs.insert(id) }
            taskSelectionAnchor = id
        }
    }

    func selectAdjacentTask(in scope: [String], forward: Bool, extending: Bool) -> Bool {
        guard !scope.isEmpty else { return false }
        let offset = forward ? 1 : -1
        let current = taskNavigationID.flatMap { scope.firstIndex(of: $0) } ?? (forward ? -1 : scope.count)
        let index = min(max(current + offset, 0), scope.count - 1)
        let id = scope[index]
        if extending { selectTask(id, in: scope, extending: true) }
        else { selectTasks([id], scope: scope) }
        return true
    }

    var taskChangeError: String?

    private func clearTaskHistory() {
        bulkTaskRequest = nil
        calendarDropPreview = nil
        calendarExportRequest = nil
        focusHistoryTarget = nil
        habitDetailRequest = nil
        habitDecision = nil
        clearTaskSelection()
        taskHistoryGeneration += 1
        taskUndoHistory.removeAll()
        taskRedoHistory.removeAll()
        taskReplacementIDs.removeAll()
        habitReplacementIDs.removeAll()
        taskChangeError = nil
        dismissUndo()
    }

    private func replayTaskHistory(undo: Bool) {
        enqueueTaskHistory { [weak self] store, generation in
            guard let self, let entry = (undo ? self.taskUndoHistory : self.taskRedoHistory).last else { return }
            do {
                try await entry.replay(store, undo)
            } catch {
                if self.taskHistoryGeneration == generation {
                    if undo { self.taskUndoHistory.removeLast() }
                    self.taskRedoHistory.removeAll()
                }
                throw error
            }
            guard self.taskHistoryGeneration == generation else { return }
            if undo {
                self.taskUndoHistory.removeLast()
                self.taskRedoHistory.append(entry)
            } else {
                _ = self.taskRedoHistory.popLast()
                self.taskUndoHistory.append(entry)
                self.showUndo(entry.title, symbol: entry.symbol) { [weak self] in self?.replayTaskHistory(undo: true) }
            }
        }
    }

    func reorderTasks(_ ids: [String]) { perform { try await $0.reorderTasks(ids) } }
    func clearCompleted(_ ids: Set<String>?) { perform { try await $0.clearCompletedTasks(ids) } }

    func deleteTask(_ id: String) { deleteTasks([id]) }

    func deleteTasks(_ ids: Set<String>) {
        enqueueTaskHistory { [weak self] store, generation in
            let items = try await store.deleteTasks(ids)
            guard let self, self.taskHistoryGeneration == generation, !items.isEmpty else { return }
            let title = items.count == 1 ? "Deleted task" : "Deleted \(items.count) tasks"
            self.registerTaskLifetime(items, deleted: true, title: title, symbol: "trash")
        }
    }

    private func registerTaskLifetime(_ originals: [TaskItem], deleted: Bool, title: String, symbol: String) {
        var items = originals
        registerHistory(title, symbol: symbol) { [weak self] store, undo in
            guard let self else { return }
            let generation = self.taskHistoryGeneration
            if undo == deleted {
                let restored = try await store.restoreDeletedTasks(items)
                guard self.taskHistoryGeneration == generation else { return }
                for (old, new) in zip(items, restored) where old.id != new.id {
                    let ancestors = self.taskReplacementIDs.filter { $0.value == old.id }.keys
                    for ancestor in ancestors { self.taskReplacementIDs[ancestor] = new.id }
                    self.taskReplacementIDs[old.id] = new.id
                    if let scope = self.deviceAccountScope {
                        self.appleCalendar.moveLink(from: scope + old.id, to: scope + new.id)
                    }
                }
                items = restored
            } else {
                let current = items.map { item -> TaskItem in
                    var item = item
                    if let replacement = self.taskReplacementIDs[item.id] {
                        item.id = replacement
                        item.subtasks = item.subtasks.map { child in
                            var child = child
                            child.taskID = replacement
                            return child
                        }
                    }
                    return item
                }
                items = try await store.deleteTasks(Set(current.map(\.id)), expected: current)
            }
        }
    }

    private func showUndo(_ title: String, symbol: String, action: @escaping @MainActor () -> Void) {
        pendingUndo = PendingUndo(title: title, symbol: symbol, action: action)
        undoTimer?.cancel()
        undoTimer = Task {
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { pendingUndo = nil }
        }
    }

    func undoLastChange() {
        let action = pendingUndo?.action
        dismissUndo()
        if let action { action() } else { replayTaskHistory(undo: true) }
    }

    func redoLastChange() {
        dismissUndo()
        replayTaskHistory(undo: false)
    }

    func dismissUndo() { pendingUndo = nil; undoTimer?.cancel() }

    func reorderTaskCards(_ ids: [String], generalIndex: Int, previousGeneralIndex: Int) {
        let oldIds = lists.map(\.id)
        guard ids != oldIds || generalIndex != previousGeneralIndex else { return }
        enqueueTaskHistory { [weak self] store, generation in
            guard let self, self.prefs.d.integer(forKey: "generalCardIndex") == previousGeneralIndex else {
                throw MinkStore.TaskChangeError.conflict
            }
            if ids != oldIds { try await store.replayTaskListOrder(expected: oldIds, order: ids) }
            guard self.taskHistoryGeneration == generation else { return }
            self.prefs.d.set(generalIndex, forKey: "generalCardIndex")
            self.registerHistory("Reordered task lists", symbol: "arrow.up.arrow.down") { [weak self] store, undo in
                guard let self, self.prefs.d.integer(forKey: "generalCardIndex") == (undo ? generalIndex : previousGeneralIndex) else {
                    throw MinkStore.TaskChangeError.conflict
                }
                let generation = self.taskHistoryGeneration
                if ids != oldIds {
                    try await store.replayTaskListOrder(expected: undo ? ids : oldIds, order: undo ? oldIds : ids)
                }
                if self.taskHistoryGeneration == generation {
                    self.prefs.d.set(undo ? previousGeneralIndex : generalIndex, forKey: "generalCardIndex")
                }
            }
        }
    }

    func addList(_ name: String, open: Bool = true) {
        enqueueTaskHistory { [weak self] store, generation in
            guard let result = try await store.createTaskListForHistory(name),
                  let self, self.taskHistoryGeneration == generation else { return }
            if open { self.openListId = result.id }
            if !self.prefs.expandNewLists && !self.collapsedTaskCards.contains(result.id) {
                self.toggleTaskCard(result.id, completed: false)
            }
            self.registerListChange(result.change, title: "Created task list")
        }
    }

    func renameList(_ id: String, _ name: String) { editList(id, name: name, title: "Renamed task list") }
    func setListColor(_ id: String, _ color: String) { editList(id, color: color, title: "Changed list colour") }

    private func editList(_ id: String, name: String? = nil, color: String? = nil, title: String) {
        enqueueTaskHistory { [weak self] store, generation in
            let change = try await store.editTaskListForHistory(id, name: name, color: color)
            guard let self, self.taskHistoryGeneration == generation, let change else { return }
            self.registerListChange(change, title: title)
        }
    }

    func deleteList(_ id: String, deletingTasks: Bool = false) {
        if openListId == id { openListId = nil }
        enqueueTaskHistory { [weak self] store, generation in
            let change = try await store.deleteTaskListForHistory(id, deletingTasks: deletingTasks)
            guard let self, self.taskHistoryGeneration == generation else { return }
            self.registerListChange(change, title: "Deleted task list")
        }
    }

    private func registerListChange(_ change: MinkStore.TaskListChange?, title: String) {
        guard let change else { taskRedoHistory.removeAll(); return }
        registerHistory(title, symbol: "folder") { store, undo in
            try await store.replayTaskListChange(change, undo: undo)
        }
    }

    func reorderLists(_ ids: [String]) { perform { try await $0.reorderTaskLists(ids) } }

    func addHabit(_ f: HabitFields, reminders: ReminderConfiguration? = nil) {
        enqueueTaskHistory { [weak self] store, generation in
            guard let habit = try await store.createHabitForHistory(f, reminders: reminders),
                  let self, self.taskHistoryGeneration == generation else { return }
            var current = habit
            self.registerHistory("Created habit", symbol: "plus.circle") { [weak self] store, undo in
                guard let self else { return }
                let generation = self.taskHistoryGeneration
                let result = try await store.replayHabitCreation(current, undo: undo)
                guard generation == self.taskHistoryGeneration else { return }
                if result.id != current.id {
                    let ancestors = self.habitReplacementIDs.filter { $0.value == current.id }.keys
                    for ancestor in ancestors { self.habitReplacementIDs[ancestor] = result.id }
                    self.habitReplacementIDs[current.id] = result.id
                }
                current = result
            }
        }
    }
    func updateHabit(_ id: String, _ f: HabitFields, reminders: ReminderConfiguration? = nil) {
        enqueueTaskHistory { [weak self] store, generation in
            guard let edit = try await store.editHabitForHistory(id, f, reminders: reminders),
                  let self, self.taskHistoryGeneration == generation else { return }
            self.registerHistory("Edited habit", symbol: "pencil") { [weak self] store, undo in
                try await store.replayHabitEdit(edit, undo: undo, replacementID: self?.habitReplacementIDs[id])
            }
        }
    }
    func deleteHabit(_ id: String) { perform { try await $0.deleteHabit(id) } }
    func reorderHabits(_ ids: [String]) { perform { try await $0.reorderHabits(ids) } }
    func setCheckIn(_ habitId: String, day: String, done: Bool) {
        enqueueTaskHistory { [weak self] store, generation in
            guard let previous = try await store.changeCompletion(habitId, day: day, done: done),
                  let self, self.taskHistoryGeneration == generation else { return }
            self.registerHistory(done ? "Completed habit" : "Reopened habit", symbol: "checkmark.circle") { [weak self] store, undo in
                try await store.replayCompletion(self?.habitReplacementIDs[habitId] ?? habitId, day: day, expected: undo ? done : previous, done: undo ? previous : done)
            }
        }
    }

    func setRetention(_ r: TaskRetention) { perform { try await $0.setSetting(AppSettings.taskRetentionKey, json: AppSettings.json(r.rawValue)) } }
    func setSections(_ s: Sections) { perform { try await $0.setSetting(AppSettings.sectionsKey, json: AppSettings.json(s.rawValue)) } }

    func changeHabitOccurrence(_ id: String, action: MinkStore.HabitOccurrenceAction) {
        let title: String
        let symbol: String
        switch action {
        case .skip: (title, symbol) = ("Skipped habit", "arrow.uturn.forward")
        case .unskip: (title, symbol) = ("Removed habit skip", "arrow.uturn.backward")
        case .pause: (title, symbol) = ("Paused habit", "pause.circle")
        case .resume: (title, symbol) = ("Resumed habit", "play.circle")
        }
        enqueueTaskHistory { [weak self] store, generation in
            guard let change = try await store.changeHabitOccurrence(id, action: action),
                  let self, self.taskHistoryGeneration == generation else { return }
            self.registerHistory(title, symbol: symbol) { [weak self] store, undo in
                try await store.replayHabitOccurrence(change, undo: undo, replacementID: self?.habitReplacementIDs[id])
            }
        }
    }

    func respondToReminder(_ response: ReminderResponse) {
        guard reminderOwner == response.owner else { return }
        switch response.action {
        case NotificationScheduler.completeAction where prefs.notificationQuickActions:
            let owner = snapshotOwner
            enqueueTaskHistory { [weak self] store, generation in
                guard let result = try await store.completeReminder(response.target, expectedOwner: owner, actionID: response.identifier),
                      let self, self.taskHistoryGeneration == generation else { return }
                switch result {
                case .tasks(let changes):
                    self.registerHistory("Completed task", symbol: "checkmark.circle") { store, undo in
                        try await store.replayTaskChanges(changes, undo: undo)
                    }
                case .habit(let id, let day):
                    self.registerHistory("Completed habit", symbol: "checkmark.circle") { [weak self] store, undo in
                        try await store.replayCompletion(self?.habitReplacementIDs[id] ?? id, day: day, expected: undo, done: !undo)
                    }
                }
            }
        case NotificationScheduler.snoozeAction where prefs.notificationQuickActions:
            let target = response.target
            let configuration = reminders(for: target.id, habit: target.kind == .habit)
            guard configuration.enabled,
                  target.snoozeTitle(tasks: tasks, habits: habits, completions: completions, today: today) != nil else { return }
            notifications.snooze(response)
            refreshNotifications()
        default: break
        }
    }

    func changeTodayPriorities(_ action: TodayPriorityAction) {
        let day = today
        perform { try await $0.updateTodayPriorities(day, action: action) }
    }

    func startFocus(_ mode: FocusMode? = nil, task: TaskItem? = nil) {
        let association = task.map { item in
            let listName = lists.first { $0.id == item.listId }?.displayName ?? "General"
            return FocusAssociation(task: item, listName: listName)
        }
        focus.start(mode ?? prefs.focusOptions.preferredMode, association: association)
    }

    func recordedFocus(taskID: String? = nil, during interval: DateInterval? = nil) -> TimeInterval {
        guard searchHasCurrentAccountData else { return 0 }
        let sessions = taskID.map { id in focusSessions.filter { $0.association?.taskID == id } } ?? focusSessions
        return FocusStatistics.seconds(sessions, during: interval)
    }

    // MARK: Derived

    var visiblePages: [Page] {
        Page.main.filter { p in
            switch p {
            case .tasks: settings.sections.showsTasks
            case .habits: settings.sections.showsHabits
            default: true
            }
        }
    }

    func isDone(_ habitId: String, _ day: String) -> Bool { completions[habitId]?.contains(day) == true }
}
