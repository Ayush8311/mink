import Foundation
import Testing
@testable import MINKCore

@Suite struct TaskCalendarTests {
    func task(_ name: String, _ due: String?, _ time: String? = nil, done: Bool = false, position: Double = 0) -> TaskItem {
        TaskItem(id: IDs.new(), listId: nil, name: name, notes: "", dueDate: due, dueTime: time, priority: nil,
                 completedAt: done ? 1 : nil, createdAt: 0, position: position)
    }

    @Test func monthGridIsSixMondayFirstWeeks() {
        let g = TaskCalendar.monthGrid("2026-11-15")
        #expect(g.count == 42)
        #expect(g.first == "2026-10-26") // Monday before Sun Nov 1
        #expect(Dates.weekday(g[0]) == 1)
        #expect(g.contains("2026-11-30"))
        // A month starting on Monday starts the grid on the 1st.
        #expect(TaskCalendar.monthGrid("2027-02-10").first == "2027-02-01")
    }

    @Test func dayOrderTimedFirstThenUserOrder() {
        let tasks = [task("b", "2026-11-09", nil, position: 1), task("late", "2026-11-09", "18:00"),
                     task("a", "2026-11-09", nil, position: 0), task("early", "2026-11-09", "08:30"), task("x", "2026-11-10")]
        #expect(TaskCalendar.tasks(on: "2026-11-09", in: tasks).map(\.name) == ["early", "late", "b", "a"])
        let by = TaskCalendar.byDay(tasks, days: ["2026-11-09", "2026-11-10", "2026-11-11"])
        #expect(by["2026-11-10"]?.count == 1 && by["2026-11-11"] == nil)
    }

    @Test func summaryFromRealTaskFields() {
        let today = "2026-11-09"
        let tasks = [task("done", "2026-11-03", done: true), task("pending", "2026-11-20"), task("overdue", "2026-11-05"),
                     task("late today", today, "08:00"), task("later today", today, "20:00"), task("next week", "2026-11-15"),
                     task("far", "2026-12-20"), task("undated", nil)]
        let s = TaskCalendar.summary(tasks, range: Dates.monthDays(today), today: today, nowClock: "12:00")
        #expect(s.completed == 1 && s.pending == 5)
        #expect(s.overdue == 2) // Nov 5, and today 08:00 at noon
        #expect(s.rate == 1.0 / 6.0)
        #expect(s.upcoming.map(\.name) == ["later today", "next week"])
        #expect(TaskCalendar.summary([], range: Dates.monthDays(today), today: today, nowClock: "12:00").rate == nil)
    }

    @Test func timeSnapping() {
        #expect(TaskCalendar.minutes("09:45") == 585)
        #expect(TaskCalendar.time(minutes: 607) == "10:00")
        #expect(TaskCalendar.time(minutes: 2000) == "23:45")
        #expect(TaskCalendar.time(minutes: -5) == "00:00")
    }

    @Test func deletingAListCanKeepOrDeleteItsTasks() async throws {
        let d = try Device(server: FakeSupabase())
        let keep = try await d.store.addTaskList("Keep")!, drop = try await d.store.addTaskList("Drop")!
        let k = IDs.new(), x = IDs.new()
        try await d.store.addTask(id: k, TaskFields(name: "kept", listId: keep))
        try await d.store.addTask(id: x, TaskFields(name: "dropped", listId: drop))
        try await d.store.deleteTaskList(keep)
        try await d.store.deleteTaskList(drop, deletingTasks: true)
        let snap = try await d.store.snapshot()
        #expect(snap.lists.isEmpty)
        #expect(snap.tasks.map(\.name) == ["kept"] && snap.tasks[0].listId == nil)
        let gone = try await d.store.getTask(x)!
        #expect(gone.deleted && gone.dirty)
    }

    @Test func versionOneListsSurviveColorMigration() async throws {
        let path = NSTemporaryDirectory() + "mink-migration-\(UUID().uuidString).sqlite"
        let old = try SQLiteDB(path: path)
        try old.exec("""
            CREATE TABLE task_lists (id TEXT PRIMARY KEY NOT NULL, name TEXT NOT NULL, createdAt INTEGER NOT NULL,
                position REAL NOT NULL, deleted INTEGER NOT NULL, updatedAt INTEGER NOT NULL, dirty INTEGER NOT NULL);
            INSERT INTO task_lists VALUES ('legacy', 'Work', 100, 3, 0, 200, 1);
            PRAGMA user_version = 1;
            """)
        let migrated = try MinkStore(path: path, seedDefaults: false)
        let list = try #require(await migrated.getList("legacy"))
        #expect(old.userVersion == 2)
        #expect(list.name == "Work" && list.position == 3 && list.updatedAt == 200 && list.dirty && list.color == nil)
    }

    @Test func movingTasksPreservesIdentityAndOtherFields() async throws {
        let device = try Device(server: FakeSupabase())
        let formerList = try await device.store.addTaskList("Former")!
        let nextList = try await device.store.addTaskList("Next")!
        let id = IDs.new()
        try await device.store.addTask(id: id, TaskFields(name: "Report", notes: "Draft",
            dueDate: "2027-01-01", dueTime: "09:30", priority: .high, listId: formerList))
        try await device.store.setTaskCompleted(id, true)
        let original = try await device.store.task(id)!
        try await device.store.postponeTask(id, to: "2027-02-01")
        #expect(try await device.store.task(id)?.listId == formerList)
        try await device.store.moveTask(id, toList: nextList)
        let moved = try await device.store.task(id)!
        #expect(moved.listId == nextList && moved.dueDate == "2027-02-01" && moved.dueTime == original.dueTime)
        #expect(moved.completedAt == original.completedAt && moved.position == original.position)
        #expect(moved.notes == original.notes && moved.priority == original.priority)
        let version = try await device.store.getTask(id)?.updatedAt
        try await device.store.moveTask(id, toList: nextList)
        try await device.store.postponeTask(id, to: "2027-02-01")
        #expect(try await device.store.getTask(id)?.updatedAt == version)
        #expect(try await device.store.snapshot().tasks.map(\.id) == [id])
    }

    @Test func timedAndAllDayMovesSyncWithoutChangingReminderConfiguration() async throws {
        let server = FakeSupabase()
        let source = try Device(server: server)
        let other = try Device(server: server)
        try await source.signIn("a@x.com")
        try await other.signIn("a@x.com")
        let id = IDs.new()
        let list = try #require(await source.store.addTaskList("Work"))
        let configuration = ReminderConfiguration(enabled: true, reminders: [Reminder()])
        let reminderKey = ReminderConfiguration.key(id, habit: false)
        try await source.store.addTask(id: id, TaskFields(name: "Review", listId: list), reminders: configuration)

        let original = try #require(await source.store.moveTaskSchedule(id, to: .timed(day: "2027-04-07", time: "14:30")))
        #expect(original.dueDate == nil && original.dueTime == nil)
        _ = await source.engine.sync()
        _ = await other.engine.sync(full: true)
        let timed = try await other.store.snapshot()
        #expect(timed.tasks.count == 1)
        #expect(timed.tasks.first?.id == id && timed.tasks.first?.listId == list)
        #expect(timed.tasks.first?.dueDate == "2027-04-07" && timed.tasks.first?.dueTime == "14:30")
        #expect(timed.reminderConfigurations[reminderKey] == configuration)

        let stamp = try await source.store.getTask(id)?.updatedAt
        try await source.store.moveTaskSchedule(id, to: .timed(day: "2027-04-07", time: "14:30"))
        try await source.store.moveTaskSchedule(id, to: .timed(day: "2027-04-07", time: "25:00"))
        try await source.store.moveTaskSchedule(id, to: .allDay("2027-02-30"))
        #expect(try await source.store.getTask(id)?.updatedAt == stamp)

        try await source.store.moveTaskSchedule(id, to: .allDay("2027-04-08"))
        _ = await source.engine.sync()
        _ = await other.engine.sync()
        let allDay = try await other.store.snapshot()
        #expect(allDay.tasks.first?.id == id && allDay.tasks.first?.listId == list)
        #expect(allDay.tasks.first?.dueDate == "2027-04-08" && allDay.tasks.first?.dueTime == nil)
        #expect(allDay.reminderConfigurations[reminderKey] == configuration)
        let task = try #require(allDay.tasks.first)
        #expect(ReminderSchedule.task(task, configuration: configuration, now: .distantPast, calendar: .current).isEmpty)

        try await source.store.moveTaskSchedule(id, to: .unscheduled)
        let restored = try await source.store.snapshot()
        #expect(restored.tasks.first == original)
        #expect(restored.reminderConfigurations[reminderKey] == configuration)
    }

    @Test func listMembershipSurvivesReopenAndSync() async throws {
        let server = FakeSupabase()
        let path = NSTemporaryDirectory() + "mink-reopen-\(UUID().uuidString).sqlite"
        var store: MinkStore? = try MinkStore(path: path, seedDefaults: false)
        let list = try await store!.addTaskList("Work")!
        try await store!.setTaskListColor(list, "#007aff")
        try await store!.addTask(id: IDs.new(), TaskFields(name: "report", dueDate: "2026-11-09", dueTime: "09:00", priority: .high, listId: list))
        store = nil
        let reopened = try MinkStore(path: path, seedDefaults: false)
        #expect(try await reopened.snapshot().lists.first?.color == "#007aff")
        let t = try await reopened.snapshot().tasks.first
        #expect(t?.listId == list && t?.dueTime == "09:00" && t?.priority == .high)
        // …and through the server to another device.
        let auth = AuthManager(api: server, store: MemorySessionStore())
        try await auth.signIn(email: "a@x.com", password: "pw")
        _ = await SyncEngine(store: reopened, api: server, auth: auth).sync()
        let other = try Device(server: server)
        try await other.signIn("a@x.com")
        _ = await other.engine.sync(full: true)
        let o = try await other.store.snapshot()
        #expect(o.tasks.first?.listId == list && o.lists.first?.name == "Work" && o.lists.first?.color == "#007aff")
    }

    @Test func rescheduleKeepsTimeListAndPriority() async throws {
        let d = try Device(server: FakeSupabase())
        let list = try await d.store.addTaskList("L")!
        let id = IDs.new()
        try await d.store.addTask(id: id, TaskFields(name: "t", dueDate: "2026-11-09", dueTime: "14:00", priority: .medium, listId: list))
        try await d.store.postponeTask(id, to: "2026-11-12")
        let t = try await d.store.task(id)!
        #expect(t.dueDate == "2026-11-12" && t.dueTime == "14:00" && t.listId == list && t.priority == .medium)
    }
}
