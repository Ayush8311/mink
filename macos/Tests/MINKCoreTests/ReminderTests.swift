import Foundation
import Testing
@testable import MINKCore

@Suite struct ReminderTests {
    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/New_York")!
        return cal
    }

    @Test func relativeAndAbsoluteRemindersAcrossDaylightSaving() throws {
        let scheduled = try #require(ReminderSchedule.localDate("2027-03-14", "09:00", calendar))
        let absolute = Reminder(kind: .absolute, epochMillis: Int64(scheduled.timeIntervalSince1970 * 1000))
        let reminders = ReminderConfiguration(enabled: true, reminders: [
            Reminder(), Reminder(kind: .fifteenMinutes), Reminder(kind: .day), absolute,
        ])
        var task = TaskItem(id: IDs.new(), listId: nil, name: "Test", notes: "", dueDate: "2027-03-14", dueTime: "09:00",
                            priority: nil, completedAt: nil, createdAt: 0, position: 0)
        let now = scheduled.addingTimeInterval(-48 * 3600)
        let events = ReminderSchedule.task(task, configuration: reminders, now: now, calendar: calendar)
        #expect(events.map { $0.date.timeIntervalSince(scheduled) } == [0, -900, -23 * 3600, 0])
        #expect(Set(events.map(\.id)).count == 4)
        task.completedAt = 1
        #expect(ReminderSchedule.task(task, configuration: reminders, now: now, calendar: calendar).isEmpty)
    }

    @Test func habitRemindersRespectScheduleAndCompletion() throws {
        let habit = Habit(id: IDs.new(), name: "Read", icon: "book", emoji: nil, color: "ocean", createdOn: "2027-03-15",
                          schedule: [1, 3], position: 0)
        let now = try #require(ReminderSchedule.localDate("2027-03-15", "07:00", calendar))
        let reminders = ReminderConfiguration(enabled: true, reminders: [Reminder(), Reminder(kind: .clock, localTime: "20:00")], habitTime: "08:00")
        let events = ReminderSchedule.habit(habit, configuration: reminders, completions: [habit.id: ["2027-03-15"]],
                                             today: "2027-03-15", days: 4, now: now, calendar: calendar)
        #expect(events.count == 2)
        #expect(events.allSatisfy { Dates.toKey($0.date, calendar: calendar) == "2027-03-17" })
    }

    @Test func remindersSyncAndSurviveUndoCopy() async throws {
        let server = FakeSupabase()
        let source = try Device(server: server)
        try await source.signIn("a@x.com")
        let id = IDs.new()
        let configuration = ReminderConfiguration(enabled: true, reminders: [Reminder(kind: .hour)])
        try await source.store.addTask(id: id, TaskFields(name: "Test"), reminders: configuration)
        try await source.store.setSetting(ReminderConfiguration.taskDefault, json: "true")
        _ = await source.engine.sync()
        let replica = try Device(server: server)
        try await replica.signIn("a@x.com")
        _ = await replica.engine.sync(full: true)
        let snapshot = try await replica.store.snapshot()
        #expect(snapshot.settings.notifyNewTasks && !snapshot.settings.notifyNewHabits)
        #expect(snapshot.reminderConfigurations[ReminderConfiguration.key(id, habit: false)] == configuration)
        let deleted = try #require(await source.store.deleteTask(id))
        let restored = try await source.store.restoreTask(deleted)
        #expect(try await source.store.snapshot().reminderConfigurations[ReminderConfiguration.key(restored, habit: false)] == configuration)
    }
}
