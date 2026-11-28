import Foundation
import MINKCore
import Testing

@Suite struct HabitDashboardTests {
    @Test func skipsAndPausesAreNeutralAndExistingCheckInsWin() {
        var habit = Habit(id: "h", name: "Read", icon: "book", emoji: nil, color: "#abcabc",
                          createdOn: "2026-12-27", schedule: nil, position: 0)
        let completed: Completions = ["h": ["2026-12-27", "2026-12-28", "2026-12-30", "2026-12-31", "2027-01-02"]]
        habit.exceptions = .init(skips: ["2026-12-29": .init(note: "Travel")],
                                 pauses: [.init(start: "2026-12-31", resume: "2027-01-02")])
        let days = Dates.range("2026-12-27", "2027-01-03")
        #expect(Stats.habitProgress(habit, completed, days) == HabitProgress(5, 6))
        #expect(Stats.streaks(habit, completed, today: "2027-01-02").current == 5)
        #expect(Stats.occurrence(habit, completed, "2026-12-29", today: "2027-01-03") == .skipped("Travel"))
        #expect(Stats.occurrence(habit, completed, "2026-12-31", today: "2027-01-03") == .completed)
        #expect(Stats.occurrence(habit, completed, "2027-01-01", today: "2027-01-03") == .paused)
        #expect(Stats.occurrence(habit, completed, "2027-01-04", today: "2027-01-03") == .future)
    }

    @Test func skipPauseAndResumeReplayAndReconcileReminders() async throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let now = try #require(ISO8601DateFormatter().date(from: "2026-12-31T07:00:00Z"))
        let store = try MinkStore(path: ":memory:", today: { "2026-12-31" }, seedDefaults: false)
        let fields = HabitFields(name: "Read", icon: "book", emoji: nil, color: "#abcabc", schedule: nil)
        let id = try #require(try await store.addHabit(fields))
        let config = ReminderConfiguration(enabled: true, reminders: [.init()], habitTime: "08:00")
        let pause = try #require(try await store.changeHabitOccurrence(id, action: .pause(until: "2027-01-02")))
        var snapshot = try await store.snapshot()
        var habit = try #require(snapshot.habits.first)
        let pending = ReminderSchedule.habit(habit, configuration: config, completions: snapshot.completions,
                                             today: "2026-12-31", days: 3, now: now, calendar: calendar)
        #expect(pending.map { Dates.toKey($0.date, calendar: calendar) } == ["2027-01-02"])
        try await store.replayHabitOccurrence(pause, undo: true)
        _ = try await store.changeHabitOccurrence(id, action: .skip(day: "2026-12-31", note: "Travel"))
        try await store.setCompletion(id, day: "2026-12-31", done: true)
        snapshot = try await store.snapshot()
        habit = try #require(snapshot.habits.first)
        #expect(Stats.occurrence(habit, snapshot.completions, "2026-12-31", today: "2026-12-31") == .skipped("Travel"))
        _ = try await store.changeHabitOccurrence(id, action: .unskip(day: "2026-12-31"))
        try await store.setCompletion(id, day: "2026-12-31", done: true)
        #expect(try await store.snapshot().completions[id] == ["2026-12-31"])
    }

    @Test func yearlyAndRollingPeriodsKeepRealCalendarDays() {
        let leap = HabitHeatmap.days(period: .calendarYear, year: 2028, today: "2028-03-01")
        #expect(leap.count == 366 && leap.contains("2028-02-29"))
        let rolling = HabitHeatmap.days(period: .rolling, year: 2028, today: "2028-03-01")
        #expect(rolling.count == 365 && rolling.last == "2028-03-01")
        let series = HabitHeatmap.series(habits: [], completions: [:], selected: nil, today: "2028-03-01", days: leap)
        #expect(series.first?.progress.rate == nil)
        #expect(series.last?.future == true)
        let weeks = HabitHeatmap.weeks(series)
        #expect(weeks.flatMap { $0.compactMap { $0 } }.count == 366)
        #expect(weeks.first?.first! == nil) // Jan 1 falls on Saturday in 2028.
    }

    @Test func dashboardDefaultsAndPriorityDayBoundaries() async throws {
        let defaults = DashboardLayout()
        #expect(defaults.visible.count == 8 && !defaults.visible.contains(.timeline))
        #expect(defaults.rows(wide: true).contains([.tasks, .habits]))
        #expect(defaults.rows(wide: false).allSatisfy { $0.count == 1 })
        let normalized = DashboardLayout(order: [.focus, .focus], hidden: [.timeline, .progress])
        #expect(normalized.order.count == 9 && normalized.order.first == .focus)

        let clock = TestClock(1)
        let store = try MinkStore(path: ":memory:", today: { clock.now == 1 ? "2026-12-31" : "2027-01-01" }, seedDefaults: false)
        let ids = (0..<4).map { _ in IDs.new() }
        for id in ids {
            try await store.addTask(id: id, TaskFields(name: "Task"))
            try await store.updateTodayPriorities("2026-12-31", action: .add(id))
        }
        #expect(try await store.snapshot().todayPriorities == Array(ids.prefix(3)))
        try await store.updateTodayPriorities("2026-12-31", action: .move(ids[1], offset: -1))
        #expect(try await store.snapshot().todayPriorities == [ids[1], ids[0], ids[2]])
        clock.set(2)
        #expect(try await store.snapshot().todayPriorities.isEmpty)
    }

    @Test func syncedExceptionsAndDailyPrioritiesReachAnotherDevice() async throws {
        let server = FakeSupabase()
        let first = try Device(server: server), second = try Device(server: server)
        try await first.signIn("a@x.com"); try await second.signIn("a@x.com")
        let fields = HabitFields(name: "Walk", icon: "walk", emoji: nil, color: "#abcabc", schedule: nil)
        let habit = try #require(try await first.store.addHabit(fields))
        _ = try await first.store.changeHabitOccurrence(habit, action: .skip(day: "2026-11-09", note: "Travel"))
        let task = IDs.new()
        try await first.store.addTask(id: task, TaskFields(name: "Pack"))
        try await first.store.updateTodayPriorities("2026-11-09", action: .add(task))
        #expect(await first.engine.sync() == .done)
        #expect(await second.engine.sync() == .done)
        let snapshot = try await second.store.snapshot()
        #expect(snapshot.habits.first?.exceptions.skips["2026-11-09"]?.note == "Travel")
        #expect(snapshot.todayPriorities == [task])
    }
}
