import Foundation
import Testing
@testable import MINKCore

@Suite struct StoreTests {
    @Test func addTaskIsIdempotentByEditorId() async throws {
        let d = try Device(server: FakeSupabase())
        let id = IDs.new()
        #expect(try await d.store.addTask(id: id, TaskFields(name: "Buy milk")))
        #expect(try await !d.store.addTask(id: id, TaskFields(name: "Buy milk")))
        #expect(try await !d.store.addTask(id: IDs.new(), TaskFields(name: "   ")))
        #expect(try await d.store.snapshot().tasks.count == 1)
    }

    @Test func bulkTaskChangesReplayInOrder() async throws {
        let device = try Device(server: FakeSupabase())
        let first = IDs.new(), second = IDs.new()
        let list = try #require(try await device.store.addTaskList("Work"))
        try await device.store.addTask(id: first, TaskFields(name: "A", dueDate: "2026-11-28", dueTime: "09:00"))
        try await device.store.addTask(id: second, TaskFields(name: "B"))
        let initial = try await device.store.snapshot().tasks
        let moved = try await device.store.changeTasks([first, second], action: .list(list))
        let finished = try await device.store.changeTasks([first, second], action: .completion(true))
        let final = try await device.store.snapshot().tasks

        try await device.store.replayTaskChanges(finished, undo: true)
        try await device.store.replayTaskChanges(moved, undo: true)
        #expect(try await device.store.snapshot().tasks == initial)
        try await device.store.replayTaskChanges(moved, undo: false)
        try await device.store.replayTaskChanges(finished, undo: false)
        #expect(try await device.store.snapshot().tasks == final)
    }

    @Test func bulkTaskChangesRejectIncompleteSelectionAndStaleReplay() async throws {
        let device = try Device(server: FakeSupabase())
        let first = IDs.new(), second = IDs.new()
        try await device.store.addTask(id: first, TaskFields(name: "A"))
        await #expect(throws: MinkStore.TaskChangeError.taskUnavailable) {
            try await device.store.changeTasks([first, second], action: .completion(true))
        }
        #expect(try await device.store.task(first)?.isDone == false)
        try await device.store.addTask(id: second, TaskFields(name: "B"))
        let changes = try await device.store.changeTasks([first, second], action: .priority(.high))
        try await device.store.updateTask(second, TaskFields(name: "Edited", priority: .high))
        await #expect(throws: MinkStore.TaskChangeError.conflict) {
            try await device.store.replayTaskChanges(changes, undo: true)
        }
        #expect(try await device.store.task(first)?.priority == .high)
        #expect(try await device.store.task(second)?.name == "Edited")
    }

    @Test func groupTimelineDropUsesDraggedTaskAsAnchorAcrossMidnight() async throws {
        let device = try Device(server: FakeSupabase())
        let first = IDs.new(), anchor = IDs.new(), unscheduled = IDs.new()
        try await device.store.addTask(id: first, TaskFields(name: "A", dueDate: "2026-11-28", dueTime: "23:40"))
        try await device.store.addTask(id: anchor, TaskFields(name: "B", dueDate: "2026-11-29", dueTime: "01:00"))
        try await device.store.addTask(id: unscheduled, TaskFields(name: "C"))

        let action = MinkStore.TaskChangeAction.shiftSchedule(anchor: anchor, day: "2026-12-01", time: "00:15")
        await #expect(throws: MinkStore.TaskChangeError.mixedSchedule) {
            try await device.store.changeTasks([first, anchor, unscheduled], action: action)
        }
        #expect(try await device.store.task(first)?.dueDate == "2026-11-28")
        let changes = try await device.store.changeTasks([first, anchor], action: action)
        #expect(try await device.store.task(first)?.dueDate == "2026-11-30")
        #expect(try await device.store.task(first)?.dueTime == "22:55")
        #expect(try await device.store.task(anchor)?.dueTime == "00:15")
        try await device.store.replayTaskChanges(changes, undo: true)
        #expect(try await device.store.task(first)?.dueTime == "23:40")
    }

    @Test func taskEditReplaysFieldsAndReminders() async throws {
        let device = try Device(server: FakeSupabase())
        let id = IDs.new()
        let key = ReminderConfiguration.key(id, habit: false)
        let reminders = ReminderConfiguration(enabled: true, reminders: [Reminder(kind: .thirtyMinutes)])
        try await device.store.addTask(id: id, TaskFields(name: "Before"))
        let fields = TaskFields(name: "After", dueDate: "2026-11-30", dueTime: "14:00")
        let changes = try await device.store.changeTasks([id], action: .edit(fields, reminders: reminders))

        #expect(try await device.store.snapshot().reminderConfigurations[key] == reminders)
        try await device.store.replayTaskChanges(changes, undo: true)
        #expect(try await device.store.task(id)?.name == "Before")
        #expect(try await device.store.snapshot().reminderConfigurations[key]?.enabled == false)
        try await device.store.replayTaskChanges(changes, undo: false)
        #expect(try await device.store.task(id)?.name == "After")
        #expect(try await device.store.snapshot().reminderConfigurations[key] == reminders)
    }

    @Test func restoringBulkDeletionRetainsLocalIdentifiersAndReminders() async throws {
        let store = try MinkStore(path: ":memory:", seedDefaults: false, localOnly: true)
        let first = IDs.new(), second = IDs.new()
        let config = ReminderConfiguration(enabled: true, reminders: [Reminder()])
        try await store.addTask(id: first, TaskFields(name: "A"), reminders: config)
        try await store.addTask(id: second, TaskFields(name: "B"))

        let removed = try await store.deleteTasks([first, second])
        #expect(try await store.snapshot().tasks.isEmpty)
        let restored = try await store.restoreDeletedTasks(removed)
        #expect(Set(restored.map(\.id)) == [first, second])
        #expect(try await store.snapshot().reminderConfigurations[ReminderConfiguration.key(first, habit: false)] == config)
        try await store.deleteTasks([first, second], expected: restored)
        #expect(try await store.snapshot().tasks.isEmpty)
    }

    @Test func replayOfCheckInRefusesAnUnavailableHabit() async throws {
        let store = try MinkStore(path: ":memory:", today: { "2026-11-28" }, seedDefaults: false)
        let habit = try #require(try await store.addHabit(HabitFields(name: "Read", icon: HabitOptions.defaultIcon, emoji: nil, color: HabitOptions.defaultColor, schedule: nil)))
        #expect(try await store.changeCompletion(habit, day: "2026-11-28", done: true) == false)
        try await store.replayCompletion(habit, day: "2026-11-28", expected: true, done: false)
        try await store.replayCompletion(habit, day: "2026-11-28", expected: false, done: true)
        try await store.deleteHabit(habit)
        await #expect(throws: MinkStore.TaskChangeError.conflict) {
            try await store.replayCompletion(habit, day: "2026-11-28", expected: true, done: false)
        }
    }

    @Test(arguments: [false, true])
    func listDeletionReplayRestoresTaskRelationships(deletingTasks: Bool) async throws {
        let store = try MinkStore(path: ":memory:", seedDefaults: false, localOnly: true)
        let list = try #require(try await store.addTaskList("Work"))
        let id = IDs.new()
        try await store.addTask(id: id, TaskFields(name: "Report", listId: list))
        let initial = try await store.snapshot()

        let deletion = try #require(try await store.deleteTaskListForHistory(list, deletingTasks: deletingTasks))
        let removed = try await store.snapshot()
        #expect(removed.lists.isEmpty)
        #expect(removed.tasks.count == (deletingTasks ? 0 : 1))
        try await store.replayTaskListChange(deletion, undo: true)
        #expect(try await store.snapshot() == initial)
        try await store.replayTaskListChange(deletion, undo: false)
        #expect(try await store.snapshot() == removed)
    }

    @Test func stampsAlwaysMoveForward() async throws {
        let d = try Device(server: FakeSupabase())
        let id = IDs.new()
        try await d.store.addTask(id: id, TaskFields(name: "A"))
        let first = try await d.store.getTask(id)!.updatedAt
        d.clock.advance(-60_000) // clock turned back
        try await d.store.updateTask(id, TaskFields(name: "B"))
        let second = try await d.store.getTask(id)!.updatedAt
        #expect(second == first + 1)
    }

    @Test func deleteThenUndoMakesACopyWithNewId() async throws {
        let d = try Device(server: FakeSupabase())
        let id = IDs.new()
        try await d.store.addTask(id: id, TaskFields(name: "A", priority: .high))
        let deleted = try await d.store.deleteTask(id)!
        let restored = try await d.store.restoreTask(deleted)
        #expect(restored != id)
        #expect(try await d.store.getTask(id)!.deleted)
        let snap = try await d.store.snapshot()
        #expect(snap.tasks.map(\.id) == [restored] && snap.tasks[0].priority == .high)
    }

    @Test func deletingAListKeepsItsTasks() async throws {
        let d = try Device(server: FakeSupabase())
        let list = try await d.store.addTaskList("Work")!
        let id = IDs.new()
        try await d.store.addTask(id: id, TaskFields(name: "Report", listId: list))
        try await d.store.deleteTaskList(list)
        let t = try await d.store.getTask(id)!
        #expect(t.listId == nil && t.dirty && !t.deleted)
        #expect(try await d.store.snapshot().lists.isEmpty)
    }

    @Test func futureCheckInsAreRejected() async throws {
        let d = try Device(server: FakeSupabase(), today: "2026-11-09")
        let h = try await d.store.addHabit(HabitFields(name: "Read", icon: "book", emoji: nil, color: "ocean", schedule: nil))!
        try await d.store.setCompletion(h, day: "2026-11-10", done: true)
        try await d.store.setCompletion(h, day: "2026-11-09", done: true)
        #expect(try await d.store.snapshot().completions[h] == ["2026-11-09"])
        // Un-checking writes done = false (a row, so it syncs).
        try await d.store.setCompletion(h, day: "2026-11-09", done: false)
        let row = try await d.store.getCompletion(h, "2026-11-09")!
        #expect(!row.done && row.dirty)
    }

    @Test func retentionDeletesOnlyExpiredCompletedTasks() async throws {
        let d = try Device(server: FakeSupabase())
        try await d.store.setSetting(AppSettings.retentionSinceKey, json: "1")
        let old = IDs.new(), fresh = IDs.new(), open = IDs.new()
        for id in [old, fresh, open] { try await d.store.addTask(id: id, TaskFields(name: "t")) }
        try await d.store.setTaskCompleted(old, true)
        d.clock.advance(47 * 3_600_000)
        try await d.store.setTaskCompleted(fresh, true)
        d.clock.advance(2 * 3_600_000) // old is now 49 h past completion
        #expect(try await d.store.applyRetention() == 1)
        #expect(try await d.store.snapshot().tasks.map(\.id).sorted() == [fresh, open].sorted())
    }

    @Test func retentionSinceIsWrittenOnceAndProtectsOldCompletions() async throws {
        let d = try Device(server: FakeSupabase())
        let id = IDs.new()
        try await d.store.addTask(id: id, TaskFields(name: "t"))
        try await d.store.setTaskCompleted(id, true)
        d.clock.advance(10 * 24 * 3_600_000)
        // First run on this account: records retentionSince = now, deletes nothing.
        #expect(try await d.store.applyRetention() == 0)
        #expect(try await d.store.currentSettings().retentionSince == d.clock.now)
    }

    @Test func newDatabaseStartsWithDefaultHabitsAndIsPristine() async throws {
        let d = try Device(server: FakeSupabase(), seedDefaults: true)
        #expect(try await d.store.snapshot().habits.count == 7)
        #expect(try await d.store.isPristine())
        try await d.store.addTaskList("Errands")
        #expect(try await !d.store.isPristine())
    }

    @Test func reorderOnlyMovesNamedTasks() async throws {
        let d = try Device(server: FakeSupabase())
        var ids: [String] = []
        for n in ["a", "b", "c"] { let id = IDs.new(); ids.append(id); try await d.store.addTask(id: id, TaskFields(name: n)) }
        try await d.store.reorderTasks([ids[2], ids[0]])
        #expect(try await d.store.snapshot().tasks.map(\.name) == ["c", "b", "a"])
    }
}

@Suite struct SyncTests {
    @Test func taskTimingSurvivesSyncAndNormalTaskWrites() async throws {
        let server = FakeSupabase()
        let first = try Device(server: server), second = try Device(server: server)
        try await first.signIn("a@x.com")
        try await second.signIn("a@x.com")
        let id = IDs.new()
        var fields = TaskFields(name: "Study", dueDate: "2026-12-01", dueTime: "14:00")
        fields.timing = .init(scheduledMinutes: 120, effortMinutes: 45)
        try await first.store.addTask(id: id, fields)
        #expect(await first.engine.sync() == .done)
        #expect(await second.engine.sync() == .done)
        #expect(try await second.store.task(id)?.timing == fields.timing)

        try await second.store.updateTask(id, TaskFields(name: "Study SQL", dueDate: "2026-12-01", dueTime: "14:00"))
        #expect(await second.engine.sync() == .done)
        #expect(await first.engine.sync() == .done)
        #expect(try await first.store.task(id)?.name == "Study SQL")
        #expect(try await first.store.task(id)?.timing == fields.timing)
    }

    @Test func historyRejectsAConcurrentRemoteTaskEdit() async throws {
        let server = FakeSupabase()
        let mac = try Device(server: server), phone = try Device(server: server)
        try await mac.signIn("a@x.com")
        try await phone.signIn("a@x.com")
        let id = IDs.new()
        try await mac.store.addTask(id: id, TaskFields(name: "Report"))
        let history = try await mac.store.changeTasks([id], action: .priority(.high))
        #expect(await mac.engine.sync() == .done)
        #expect(await phone.engine.sync() == .done)
        try await phone.store.updateTask(id, TaskFields(name: "Report", notes: "Phone notes", priority: .high))
        #expect(await phone.engine.sync() == .done)
        #expect(await mac.engine.sync() == .done)

        await #expect(throws: MinkStore.TaskChangeError.conflict) {
            try await mac.store.replayTaskChanges(history, undo: true)
        }
        #expect(try await mac.store.task(id)?.notes == "Phone notes")
    }

    @Test func changesTravelBetweenDevices() async throws {
        let server = FakeSupabase()
        let mac = try Device(server: server), phone = try Device(server: server)
        try await mac.signIn("a@x.com"); try await phone.signIn("a@x.com")
        let list = try await mac.store.addTaskList("Work")!
        let id = IDs.new()
        try await mac.store.addTask(id: id, TaskFields(name: "Ship", dueDate: "2026-11-09", dueTime: "15:00", priority: .high, listId: list))
        let h = try await mac.store.addHabit(HabitFields(name: "Run", icon: "walk", emoji: "🏃", color: "#3f7a52", schedule: [1, 3, 5]))!
        try await mac.store.setCompletion(h, day: "2026-11-09", done: true)
        #expect(await mac.engine.sync() == .done)
        #expect(try await mac.store.pendingChanges() == 0)
        #expect(await phone.engine.sync() == .done)
        let snap = try await phone.store.snapshot()
        #expect(snap.tasks.first?.name == "Ship" && snap.tasks.first?.listId == list && snap.tasks.first?.dueTime == "15:00")
        #expect(snap.habits.first?.schedule == [1, 3, 5] && snap.habits.first?.emoji == "🏃")
        #expect(snap.completions[h] == ["2026-11-09"])
        // Nothing local is dirty after a pull, and re-syncing pushes nothing.
        #expect(try await phone.store.pendingChanges() == 0)
        let calls = await server.upsertCalls
        _ = await phone.engine.sync()
        #expect(await server.upsertCalls == calls)
    }

    @Test func retriedPushNeverDuplicates() async throws {
        let server = FakeSupabase()
        let mac = try Device(server: server)
        try await mac.signIn("a@x.com")
        try await mac.store.addTask(id: IDs.new(), TaskFields(name: "Once"))
        _ = await mac.engine.sync()
        // Pretend the confirmation was lost: mark everything dirty again and push.
        try await mac.store.execForTesting("UPDATE tasks SET dirty = 1")
        _ = await mac.engine.sync()
        #expect(await server.count("tasks") == 1)
    }

    @Test func laterEditWins() async throws {
        let server = FakeSupabase()
        let clock = TestClock()
        let mac = try Device(server: server, clock: clock), phone = try Device(server: server, clock: clock)
        try await mac.signIn("a@x.com"); try await phone.signIn("a@x.com")
        let id = IDs.new()
        try await mac.store.addTask(id: id, TaskFields(name: "v1"))
        _ = await mac.engine.sync(); _ = await phone.engine.sync()
        // Both edit offline; the phone's edit is later.
        try await mac.store.updateTask(id, TaskFields(name: "mac"))
        clock.advance(1_000)
        try await phone.store.updateTask(id, TaskFields(name: "phone"))
        _ = await phone.engine.sync()
        _ = await mac.engine.sync() // mac pushes an older edit: the server keeps "phone"
        _ = await mac.engine.sync()
        #expect(try await mac.store.snapshot().tasks.first?.name == "phone")
        #expect(try await phone.store.snapshot().tasks.first?.name == "phone")
    }

    @Test func deletionsAreStickyEvenAgainstLaterEdits() async throws {
        let server = FakeSupabase()
        let clock = TestClock()
        let mac = try Device(server: server, clock: clock), phone = try Device(server: server, clock: clock)
        try await mac.signIn("a@x.com"); try await phone.signIn("a@x.com")
        let id = IDs.new()
        try await mac.store.addTask(id: id, TaskFields(name: "x"))
        _ = await mac.engine.sync(); _ = await phone.engine.sync()
        try await mac.store.deleteTask(id)
        clock.advance(5_000)
        try await phone.store.updateTask(id, TaskFields(name: "edited later"))
        _ = await mac.engine.sync()
        _ = await phone.engine.sync()
        #expect(try await phone.store.snapshot().tasks.isEmpty)
        #expect(try await mac.store.snapshot().tasks.isEmpty)
        let row = await server.row("tasks", user: "user-a", key: id)
        #expect(row?["deleted"] == .bool(true))
    }

    @Test func deletionFromASlowClockStillWins() async throws {
        let server = FakeSupabase()
        let fast = TestClock(2_000_000_000_000), slow = TestClock(1_000_000_000_000)
        let a = try Device(server: server, clock: fast), b = try Device(server: server, clock: slow)
        try await a.signIn("a@x.com"); try await b.signIn("a@x.com")
        let id = IDs.new()
        try await a.store.addTask(id: id, TaskFields(name: "x"))
        _ = await a.engine.sync(); _ = await b.engine.sync()
        try await b.store.deleteTask(id) // stamped previous + 1, but the server raises it anyway
        _ = await b.engine.sync(); _ = await a.engine.sync()
        #expect(try await a.store.snapshot().tasks.isEmpty)
    }

    @Test func uncheckPropagates() async throws {
        let server = FakeSupabase()
        let clock = TestClock()
        let mac = try Device(server: server, clock: clock), phone = try Device(server: server, clock: clock)
        try await mac.signIn("a@x.com"); try await phone.signIn("a@x.com")
        let h = try await mac.store.addHabit(HabitFields(name: "Read", icon: "book", emoji: nil, color: "ocean", schedule: nil))!
        try await mac.store.setCompletion(h, day: "2026-11-09", done: true)
        _ = await mac.engine.sync(); _ = await phone.engine.sync()
        clock.advance(10)
        try await phone.store.setCompletion(h, day: "2026-11-09", done: false)
        _ = await phone.engine.sync(); _ = await mac.engine.sync()
        #expect(try await mac.store.snapshot().completions[h, default: []].isEmpty)
    }

    @Test func differentSettingsChangedOnTwoDevicesAreBothKept() async throws {
        let server = FakeSupabase()
        let mac = try Device(server: server), phone = try Device(server: server)
        try await mac.signIn("a@x.com"); try await phone.signIn("a@x.com")
        try await mac.store.setSetting("taskRetention", json: "\"7d\"")
        try await phone.store.setSetting("theme", json: "\"dark\"")
        _ = await mac.engine.sync(); _ = await phone.engine.sync(); _ = await mac.engine.sync()
        #expect(try await mac.store.getSetting("theme")?.value == "\"dark\"")
        #expect(try await phone.store.currentSettings().taskRetention == .sevenDays)
    }

    @Test func refusedRowStaysQueuedOthersGoThrough() async throws {
        let server = FakeSupabase()
        await server.setRefuseName("BAD")
        let mac = try Device(server: server)
        try await mac.signIn("a@x.com")
        let bad = IDs.new(), good = IDs.new()
        try await mac.store.addTask(id: bad, TaskFields(name: "BAD"))
        try await mac.store.addTask(id: good, TaskFields(name: "good"))
        #expect(await mac.engine.sync() == .failed)
        #expect(await mac.engine.status.phase == .error)
        #expect(try await mac.store.getTask(bad)!.dirty)
        #expect(try await !mac.store.getTask(good)!.dirty)
        await server.setRefuseName(nil)
        #expect(await mac.engine.sync() == .done)
        #expect(try await mac.store.pendingChanges() == 0)
    }

    @Test func offlineKeepsChangesQueued() async throws {
        let server = FakeSupabase()
        let mac = try Device(server: server)
        try await mac.signIn("a@x.com")
        await server.setOffline(true)
        try await mac.store.addTask(id: IDs.new(), TaskFields(name: "offline"))
        #expect(await mac.engine.sync() == .offline)
        #expect(try await mac.store.pendingChanges() == 1)
        await server.setOffline(false)
        #expect(await mac.engine.sync() == .done)
        #expect(await server.count("tasks") == 1)
    }

    @Test func editDuringPushStaysDirty() async throws {
        let mac = try Device(server: FakeSupabase())
        let id = IDs.new()
        try await mac.store.addTask(id: id, TaskFields(name: "a"))
        let pushed = try await mac.store.getTask(id)!.updatedAt
        try await mac.store.updateTask(id, TaskFields(name: "b")) // changed while "in flight"
        try await mac.store.markClean(.tasks, [(id, pushed)])
        #expect(try await mac.store.getTask(id)!.dirty)
    }

    @Test func switchingAccountsNeverMixesData() async throws {
        let server = FakeSupabase()
        let mac = try Device(server: server)
        try await mac.signIn("a@x.com")
        try await mac.store.addTask(id: IDs.new(), TaskFields(name: "A's task"))
        _ = await mac.engine.sync()
        // B signs in on the same Mac without signing out (e.g. a stale session).
        try await mac.signIn("b@x.com")
        _ = await mac.engine.sync(full: true)
        #expect(try await mac.store.snapshot().tasks.isEmpty)
        #expect(await server.count("tasks") == 1)
        // B's own changes go to B.
        try await mac.store.addTask(id: IDs.new(), TaskFields(name: "B's task"))
        _ = await mac.engine.sync()
        let a = try Device(server: server)
        try await a.signIn("a@x.com"); _ = await a.engine.sync()
        #expect(try await a.store.snapshot().tasks.map(\.name) == ["A's task"])
    }

    @Test func pristineDefaultsAreDroppedWhenTheAccountHasData() async throws {
        let server = FakeSupabase()
        let phone = try Device(server: server)
        try await phone.signIn("a@x.com")
        _ = try await phone.store.addHabit(HabitFields(name: "Existing", icon: "leaf", emoji: nil, color: "sage", schedule: nil))
        _ = await phone.engine.sync()
        let mac = try Device(server: server, seedDefaults: true)
        try await mac.signIn("a@x.com")
        _ = await mac.engine.sync()
        #expect(try await mac.store.snapshot().habits.map(\.name) == ["Existing"])
    }

    @Test func localDataIsMergedIntoAnEmptyAccount() async throws {
        let server = FakeSupabase()
        let mac = try Device(server: server, seedDefaults: true)
        try await mac.store.addTask(id: IDs.new(), TaskFields(name: "made offline"))
        try await mac.signIn("a@x.com")
        _ = await mac.engine.sync()
        #expect(await server.count("habits") == 7)
        #expect(await server.count("tasks") == 1)
    }

    @Test func coalescedSyncsDoNotOverlap() async throws {
        let server = FakeSupabase()
        let mac = try Device(server: server)
        try await mac.signIn("a@x.com")
        for i in 0..<5 { try await mac.store.addTask(id: IDs.new(), TaskFields(name: "t\(i)")) }
        async let a = mac.engine.sync()
        async let b = mac.engine.sync()
        async let c = mac.engine.sync()
        _ = await (a, b, c)
        #expect(await server.count("tasks") == 5)
        #expect(try await mac.store.pendingChanges() == 0)
    }

    @Test func incrementalPullUsesCursorWithOverlap() async throws {
        let server = FakeSupabase()
        let mac = try Device(server: server), phone = try Device(server: server)
        try await mac.signIn("a@x.com"); try await phone.signIn("a@x.com")
        try await phone.store.addTask(id: IDs.new(), TaskFields(name: "1"))
        _ = await phone.engine.sync(); _ = await mac.engine.sync()
        let cursor = try await mac.store.meta("sync.user-a.cursor.tasks")
        #expect(cursor != nil)
        try await phone.store.addTask(id: IDs.new(), TaskFields(name: "2"))
        _ = await phone.engine.sync(); _ = await mac.engine.sync()
        #expect(try await mac.store.snapshot().tasks.count == 2)
    }
}
