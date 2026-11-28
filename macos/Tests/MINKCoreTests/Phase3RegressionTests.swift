import Foundation
import Testing
@testable import MINKCore

@Suite struct Phase3RegressionTests {
    @Test func notificationCompletionIsAccountScopedAndReplaysAtMostOnce() async throws {
        let store = try MinkStore(path: ":memory:", seedDefaults: false)
        let id = IDs.new()
        try await store.putMeta(MinkStore.metaOwner, "owner-a")
        try await store.addTask(id: id, TaskFields(name: "Reminded task"))
        let target = ReminderDestination(kind: .task, id: id)
        #expect(try await store.completeReminder(target, expectedOwner: "owner-b", actionID: "delivery") == nil)
        let action = try #require(try await store.completeReminder(target, expectedOwner: "owner-a", actionID: "delivery"))
        if case .tasks(let changes) = action {
            #expect(try await store.task(id)?.isDone == true)
            try await store.replayTaskChanges(changes, undo: true)
            #expect(try await store.task(id)?.isDone == false)
        } else {
            Issue.record("The action must return reversible task changes")
        }
        #expect(try await store.completeReminder(target, expectedOwner: "owner-a", actionID: "delivery") == nil)
        #expect(try await store.task(id)?.isDone == false)
    }

    @Test func snoozeQueueRoundTripsAndInvalidatesChangedOrSkippedItems() throws {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        var task = TaskItem(id: "task", listId: nil, name: "Scheduled", notes: "", dueDate: "2026-12-01",
                            dueTime: "08:00", priority: nil, completedAt: nil, createdAt: 0, position: 0)
        let target = ReminderDestination(kind: .task, id: task.id, day: task.dueDate, time: task.dueTime)
        for delay in [5, 15, 30, 60] {
            let value = try #require(ReminderSnooze(id: "request", owner: "a", target: target, minutes: delay, from: now))
            #expect(value.date.timeIntervalSince(now) == Double(delay * 60))
            #expect(try JSONDecoder().decode(ReminderSnooze.self, from: JSONEncoder().encode(value)) == value)
        }
        #expect(ReminderSnooze(id: "request", owner: "a", target: target, minutes: 8, from: now) == nil)
        #expect(target.snoozeTitle(tasks: [task], habits: [], completions: [:], today: "2026-12-01") == task.name)
        task.dueTime = "10:00"
        #expect(target.snoozeTitle(tasks: [task], habits: [], completions: [:], today: "2026-12-01") == nil)

        var habit = Habit(id: "habit", name: "Read", icon: "book", emoji: nil, color: "#abcabc",
                          createdOn: "2026-12-01", schedule: nil, position: 0)
        let occurrence = ReminderDestination(kind: .habit, id: habit.id, day: "2026-12-01")
        #expect(occurrence.snoozeTitle(tasks: [], habits: [habit], completions: [:], today: "2026-12-01") == habit.name)
        habit.exceptions = .init(skips: ["2026-12-01": .init()])
        #expect(occurrence.snoozeTitle(tasks: [], habits: [habit], completions: [:], today: "2026-12-01") == nil)
    }

    @Test func mixedDropRequiresUnchangedSourceAndPreservesAllDayIntent() async throws {
        let store = try MinkStore(path: ":memory:", seedDefaults: false)
        let first = IDs.new(), second = IDs.new(), third = IDs.new()
        try await store.addTask(id: first, TaskFields(name: "Anchor", dueDate: "2026-11-27", dueTime: "09:00"))
        try await store.addTask(id: second, TaskFields(name: "Timed", dueDate: "2026-11-27", dueTime: "09:45"))
        try await store.addTask(id: third, TaskFields(name: "Untimed"))
        let current = try await store.snapshot().tasks
        let preview = TaskCalendar.preview(current, anchor: first, day: "2026-11-28", time: "16:00")
        #expect(preview.map(\.time) == ["16:00", "16:45", nil])
        try await store.moveTaskSchedule(second, to: .timed(day: "2026-11-27", time: "10:00"))
        await #expect(throws: MinkStore.TaskChangeError.conflict) {
            try await store.changeTasks([first, second, third], action: .previewedSchedule(preview))
        }
        #expect(try await store.task(first)?.dueTime == "09:00")
        let updated = try await store.snapshot().tasks
        let checked = TaskCalendar.preview(updated, anchor: first, day: "2026-11-28", time: "16:00")
        let changes = try await store.changeTasks([first, second, third], action: .previewedSchedule(checked))
        #expect(try await store.task(third)?.dueDate == "2026-11-28")
        try await store.replayTaskChanges(changes, undo: true)
        #expect(try await store.snapshot().tasks == updated)
    }

    @Test func syncedHabitCreationReplaysWithoutRevivingATombstone() async throws {
        let server = FakeSupabase()
        let first = try Device(server: server), second = try Device(server: server)
        try await first.signIn("a@x.com")
        try await second.signIn("a@x.com")
        let config = ReminderConfiguration(enabled: true, reminders: [.init()], habitTime: "08:00")
        let fields = HabitFields(name: "Read", icon: "book", emoji: nil, color: "#abcabc", schedule: nil)
        let original = try #require(try await first.store.createHabitForHistory(fields, reminders: config))
        #expect(await first.engine.sync() == .done)
        let deleted = try await first.store.replayHabitCreation(original, undo: true)
        #expect(await first.engine.sync() == .done)
        let restored = try await first.store.replayHabitCreation(deleted, undo: false)
        #expect(restored.id != original.id)
        #expect(await first.engine.sync() == .done)
        #expect(await second.engine.sync() == .done)
        let snapshot = try await second.store.snapshot()
        #expect(snapshot.habits.map(\.id) == [restored.id])
        #expect(snapshot.reminderConfigurations[ReminderConfiguration.key(restored.id, habit: true)] == config)
    }

    @Test func legacyDatabaseUpgradePreservesExistingEntitiesAndReminders() async throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("mink-legacy-" + UUID().uuidString).path
        defer {
            for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: path + suffix) }
        }
        let id = IDs.new()
        let original = try MinkStore(path: path, seedDefaults: false)
        let list = try #require(try await original.addTaskList("Legacy"))
        let fields = HabitFields(name: "Read", icon: "book", emoji: nil, color: "#abcabc", schedule: [1, 3])
        let habit = try #require(try await original.addHabit(fields))
        try await original.setCompletion(habit, day: "2026-11-23", done: true)
        let reminder = ReminderConfiguration(enabled: true, reminders: [.init()])
        try await original.addTask(id: id, TaskFields(name: "Report", dueDate: "2026-12-01", dueTime: "08:00", listId: list),
                                   reminders: reminder)
        try await original.setTaskCompleted(id, true)
        try await original.setSetting(AppSettings.taskRetentionKey, json: "\"never\"")
        let before = try await original.snapshot()
        try await original.execForTesting("ALTER TABLE task_lists DROP COLUMN color; PRAGMA user_version = 1;")
        let reopened = try MinkStore(path: path, seedDefaults: false)
        #expect(try await reopened.snapshot() == before)
    }
}
