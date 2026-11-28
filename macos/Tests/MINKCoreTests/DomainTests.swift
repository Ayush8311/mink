import Foundation
import Testing
@testable import MINKCore

@Suite struct DatesTests {
    @Test func weekdayMatchesJavaScript() {
        #expect(Dates.weekday("2026-11-09") == 1) // Monday
        #expect(Dates.weekday("2026-11-08") == 0) // Sunday
        #expect(Dates.weekday("1970-01-01") == 4)
        #expect(Dates.weekday("2024-02-29") == 4)
    }

    @Test func arithmetic() {
        #expect(Dates.addDays("2026-12-31", 1) == "2027-01-01")
        #expect(Dates.addDays("2024-03-01", -1) == "2024-02-29")
        #expect(Dates.weekStart("2026-11-08") == "2026-11-02") // Sunday → previous Monday
        #expect(Dates.weekStart("2026-11-09") == "2026-11-09")
        #expect(Dates.shiftMonth("2026-01-15", -1) == "2025-12-01")
        #expect(Dates.shiftMonth("2026-11-30", 2) == "2027-01-01")
        #expect(Dates.monthDays("2024-02-10").count == 29)
        #expect(Dates.range("2026-11-01", "2026-11-03") == ["2026-11-01", "2026-11-02", "2026-11-03"])
        #expect(Dates.recentDays("2026-11-09", 3) == ["2026-11-07", "2026-11-08", "2026-11-09"])
    }

    @Test func validation() {
        #expect(Dates.isDateKey("2026-02-28"))
        #expect(!Dates.isDateKey("2026-02-30"))
        #expect(!Dates.isDateKey("2026-2-03"))
        #expect(!Dates.isDateKey(nil))
    }

    @Test func dueDateLabels() {
        let today = "2026-11-09"
        #expect(Dates.formatDueDate(today, today: today) == "Today")
        #expect(Dates.formatDueDate("2026-11-10", today: today) == "Tomorrow")
        #expect(Dates.formatDueDate("2026-11-08", today: today) == "Yesterday")
        #expect(Dates.formatDueDate("2026-11-12", today: today) == "Thu, Nov 12")
        #expect(Dates.formatDueDate("2026-12-25", today: today) == "Dec 25")
        #expect(Dates.formatDueDate("2027-01-04", today: today) == "Jan 4, 2027")
        #expect(Dates.formatWeekRange("2026-09-28") == "Sep 28 – Oct 4")
        #expect(Dates.formatWeekRange("2026-10-12") == "Oct 12 – 18")
    }

    @Test func serverTimeRoundTrip() {
        let m = ServerTime.micros("2026-10-24T12:00:00.123456+00:00")!
        #expect(ServerTime.format(m) == "2026-10-24T12:00:00.123456Z")
        #expect(ServerTime.micros("2026-10-24 17:30:00+05:30") == ServerTime.micros("2026-10-24T12:00:00Z"))
        #expect(ServerTime.micros("2026-10-24T12:00:00.5Z")! - ServerTime.micros("2026-10-24T12:00:00Z")! == 500_000)
        #expect(ServerTime.micros("2026-10-24T14:00:00+02")! == ServerTime.micros("2026-10-24T12:00:00Z")!)
    }
}

@Suite struct TaskRuleTests {
    func task(_ due: String?, _ time: String? = nil, done: Bool = false, list: String? = nil) -> TaskItem {
        TaskItem(id: IDs.new(), listId: list, name: "T", notes: "", dueDate: due, dueTime: time, priority: nil,
                 completedAt: done ? 1 : nil, createdAt: 0, position: 0)
    }

    @Test func normaliseDropsTimeWithoutDate() {
        let n = TaskRules.normalise(TaskFields(name: "  Call  ", notes: " x ", dueDate: nil, dueTime: "10:00"))
        #expect(n.name == "Call" && n.notes == "x" && n.dueTime == nil)
        let m = TaskRules.normalise(TaskFields(name: "a", dueDate: "2026-11-09", dueTime: "24:00"))
        #expect(m.dueDate == "2026-11-09" && m.dueTime == nil)
        #expect(TaskRules.normalise(TaskFields(name: String(repeating: "x", count: 150))).name.count == 100)
    }

    @Test func overdue() {
        let today = "2026-11-09"
        #expect(TaskRules.isOverdue(task("2026-11-08"), today: today, nowClock: "08:00"))
        #expect(!TaskRules.isOverdue(task("2026-11-08", done: true), today: today, nowClock: "08:00"))
        #expect(!TaskRules.isOverdue(task(today), today: today, nowClock: "23:00"))
        #expect(TaskRules.isOverdue(task(today, "09:30"), today: today, nowClock: "09:31"))
        #expect(!TaskRules.isOverdue(task(today, "09:30"), today: today, nowClock: "09:30"))
        #expect(!TaskRules.isOverdue(task(nil), today: today, nowClock: "09:30"))
    }

    @Test func views() {
        let today = "2026-11-09"
        let tasks = [task(today, list: "L"), task(nil), task("2026-11-10"), task(nil, list: "L")]
        #expect(TaskRules.todays(tasks, today: today).count == 1)
        #expect(TaskRules.general(tasks, today: today).count == 2)
        #expect(TaskRules.formatDue(task(today, "15:05"), today: today) == "Today · 3:05 PM")
        #expect(TaskRules.formatTime("00:00") == "12:00 AM")
        #expect(TaskRules.formatTime("12:30") == "12:30 PM")
    }

    @Test func listNames() {
        #expect(TaskRules.validateListName("Work", existingLower: ["work"]) == "You already have a list with this name.")
        #expect(TaskRules.validateListName("  ", existingLower: []) == "Give your list a name.")
        #expect(TaskRules.validateListName("Home", existingLower: ["work"]) == nil)
    }

    @Test func reorderSubsetKeepsOtherSlots() {
        let current = [("a", 0.0), ("b", 1.0), ("c", 2.0), ("d", 3.0)]
        // Reorder only b and d: they swap their slots, a and c stay.
        #expect(Ordering.reorderSubset(current, ["d", "b"]) == ["d": 1.0, "b": 3.0])
        // Equal positions are spread so the order sticks.
        let tie = [("x", 5.0), ("y", 5.0)]
        #expect(Ordering.reorderSubset(tie, ["y", "x"]) == ["x": 5.001])
        // Unknown and repeated ids are ignored.
        #expect(Ordering.reorderSubset(current, ["zz", "a", "a"]).isEmpty)
    }

    @Test func retentionExpiry() {
        var t = task(nil)
        t.completedAt = 1_000
        #expect(!TaskRules.isExpired(t, retention: .twoDays, retentionSince: 0, now: 1_000 + 48 * 3_600_000 - 1))
        #expect(TaskRules.isExpired(t, retention: .twoDays, retentionSince: 0, now: 1_000 + 48 * 3_600_000))
        // Completed before retention started: counts from retentionSince.
        #expect(!TaskRules.isExpired(t, retention: .oneDay, retentionSince: 50_000_000, now: 60_000_000))
        #expect(!TaskRules.isExpired(t, retention: .never, retentionSince: 0, now: .max))
    }
}

@Suite struct StatsTests {
    func habit(_ schedule: [Int]? = nil, created: String? = "2026-10-01") -> Habit {
        Habit(id: "h", name: "Read", icon: "book", emoji: nil, color: "sage", createdOn: created, schedule: schedule, position: 0)
    }

    @Test func currentStreakSkipsUnscheduledAndToday() {
        // Mon–Fri schedule; checked Thu 5, Fri 6, Mon 9 (today) → weekend skipped.
        let record: Set = ["2026-11-05", "2026-11-06", "2026-11-09"]
        #expect(Stats.currentStreak(record, today: "2026-11-09", schedule: [1, 2, 3, 4, 5]) == 3)
        // Today not done yet doesn't break the streak.
        #expect(Stats.currentStreak(["2026-11-05", "2026-11-06"], today: "2026-11-09", schedule: [1, 2, 3, 4, 5]) == 2)
        // A missed scheduled day breaks it.
        #expect(Stats.currentStreak(["2026-11-05"], today: "2026-11-09", schedule: [1, 2, 3, 4, 5]) == 0)
        #expect(Stats.currentStreak(nil, today: "2026-11-09", schedule: nil) == 0)
    }

    @Test func bestStreak() {
        let record: Set = ["2026-11-01", "2026-11-02", "2026-11-03", "2026-11-05"]
        #expect(Stats.bestStreak(record, schedule: nil) == 3)
    }

    @Test func progressCountsOnlyApplicableDays() {
        let h = habit([1, 3, 5], created: "2026-11-02") // Mon, Wed, Fri from Mon Nov 2
        let c: Completions = ["h": ["2026-11-02", "2026-11-04", "2026-11-03"]] // Tue is off-schedule
        let p = Stats.habitProgress(h, c, Dates.range("2026-11-01", "2026-11-08"))
        #expect(p == HabitProgress(2, 3))
        // The calendar counts the off-schedule check-in.
        #expect(Stats.calendarDay([h], c, "2026-11-03") == HabitProgress(1, 1))
        #expect(Stats.calendarDay([h], c, "2026-11-07") == HabitProgress(0, 0))
    }

    @Test func trackingStartFallsBackToFirstCheckIn() {
        let h = habit(created: nil)
        #expect(Stats.trackingStart(h, ["h": ["2026-10-05", "2026-10-03"]]) == "2026-10-03")
        #expect(!Stats.isApplicable(h, ["h": ["2026-10-05"]], "2026-10-04"))
    }

    @Test func percentRoundsHalfUp() {
        #expect(Stats.toPercent(0.125) == 13)
        #expect(Stats.toPercent(2.0 / 3.0) == 67)
        #expect(Stats.toPercent(nil) == nil)
    }

    @Test func insightsLines() {
        let h = habit()
        let today = "2026-11-09"
        let c: Completions = ["h": [today]]
        let week = Stats.weekComparison([h], c, today: today)
        #expect(Insights.today([h], c, today: today, week: week) == "Done for today. Nicely kept.")
        #expect(Insights.today([], [:], today: today, week: week) == "Add a habit to start tracking your day.")
        let streak: Completions = ["h": ["2026-11-06", "2026-11-07", "2026-11-08"]]
        #expect(Insights.today([h], streak, today: today, week: Stats.weekComparison([h], streak, today: today))
            == "Read is on a 3-day streak. Keep it going today.")
    }

    @Test func scheduleNormalisation() {
        #expect(Schedule.normalize([0, 1, 2, 3, 4, 5, 6]) == nil)
        #expect(Schedule.normalize([]) == nil)
        #expect(Schedule.normalize([5, 1, 1, 9]) == [1, 5])
        #expect(Schedule.describe([1, 2, 3, 4, 5]) == "Weekdays")
        #expect(Schedule.describe([3, 1]) == "Mon, Wed")
    }
}

@Suite struct OptionsTests {
    @Test func colors() {
        #expect(HabitOptions.normalizeColor("ocean") == "ocean")
        #expect(HabitOptions.normalizeColor("#ABC") == "#aabbcc")
        #expect(HabitOptions.normalizeColor("nope") == "sage")
        #expect(HabitOptions.baseHex("plum") == "#8A6DA6")
    }

    @Test func emoji() {
        #expect(HabitOptions.isEmoji("🏃"))
        #expect(HabitOptions.isEmoji("👩‍💻"))
        #expect(HabitOptions.isEmoji("🇮🇳"))
        #expect(!HabitOptions.isEmoji("a"))
        #expect(!HabitOptions.isEmoji("🏃a"))
        #expect(HabitOptions.firstEmoji("go 🚴 now") == "🚴")
    }

    @Test func settingsParsing() {
        let s = AppSettings.from(["taskRetention": "\"7d\"", "sections": "\"tasks\"", "retentionSince": "1760000000000", "theme": "\"dark\""])
        #expect(s.taskRetention == .sevenDays && s.sections == .tasks && s.retentionSince == 1_760_000_000_000)
        let d = AppSettings.from(["taskRetention": "\"bogus\""])
        #expect(d.taskRetention == .twoDays && d.sections == .both)
        #expect(AppSettings.json("2d") == "\"2d\"")
    }

    @Test func jsonValueKeepsIntegers() {
        #expect(JSONValue.parse("1760000000000")?.text == "1760000000000")
        #expect(JSONValue.parse("\"light\"")?.text == "\"light\"")
        #expect(JSONValue.parse("true")?.text == "true")
        #expect(JSONValue.parse("{\"b\":1,\"a\":[1.5,null]}")?.text == "{\"a\":[1.5,null],\"b\":1}")
    }
}
