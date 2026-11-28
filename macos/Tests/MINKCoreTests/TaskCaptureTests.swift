import Foundation
import MINKCore
import Testing

@Suite struct TaskCaptureTests {
    private let now = ISO8601DateFormatter().date(from: "2026-11-30T17:00:00Z")!

    private func parse(_ text: String, now: Date? = nil, zone: String = "UTC", lists: [TaskList] = []) -> TaskCapture.Result {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return TaskCapture.parse(text, lists: lists, now: now ?? self.now, calendar: calendar, locale: Locale(identifier: "en_US"))
    }

    @Test func relativeDateTimeAndReminder() {
        let result = parse("Study algorithms tomorrow at 6pm remind me 30 minutes before")
        #expect(result.title == "Study algorithms")
        #expect(result.day == "2026-12-01")
        #expect(result.time == "18:00")
        #expect(result.reminder == .thirtyMinutes)
        #expect(result.issues.isEmpty)
        #expect(result.matches.count == 3)
    }

    @Test func namedDaysAndExplicitMonth() {
        #expect(parse("Submit assignment Friday").day == "2026-12-04")
        #expect(parse("Exercise next Monday at 7am").day == "2026-12-07")
        #expect(parse("Read notes tonight").time == "20:00")
        #expect(parse("Meeting on 12 December at 10am").day == "2026-12-12")
        #expect(parse("Upgrade on 29 February").day == "2028-02-29")
        #expect(parse("Upgrade on 2027-02-29").issues.count == 1)
    }

    @Test func timedRangeAndEffortAreIndependent() {
        let result = parse("Work on MINK today from 23:35 to 12:05am estimated 2 hours")
        #expect(result.title == "Work on MINK")
        #expect(result.time == "23:35")
        #expect(result.endTime == "00:05")
        #expect(result.scheduledMinutes == 30)
        #expect(result.effortMinutes == 120)
    }

    @Test func capturesRangesAndKeepsUnrecognizedText() {
        let list = TaskList(id: "work", name: "College Work", createdAt: 0, position: 0)
        let text = "📚 Study #\"college work\" !high #Unlisted on 03/04 at 08:30"
        let result = parse(text, lists: [list])
        #expect(result.title == "📚 Study #Unlisted on 03/04")
        #expect(result.listID == list.id)
        #expect(result.priority == .high)
        #expect(result.issues.count == 2)
        #expect(result.matches.map { (text as NSString).substring(with: $0.range) } == ["#\"college work\"", "!high", "at 08:30"])
    }

    @Test func localMidnightAndDSTForReminders() throws {
        let instant = try #require(ISO8601DateFormatter().date(from: "2027-03-14T05:00:00Z"))
        #expect(parse("Plan tomorrow", now: instant, zone: "America/Los_Angeles").day == "2027-03-14")
        let nonexistent = parse("Plan remind me tomorrow at 2:30am", now: instant, zone: "America/Los_Angeles")
        #expect(nonexistent.reminder == nil)
        #expect(nonexistent.issues.count == 1)
        let valid = parse("Plan remind me tomorrow at 3:30am", now: instant, zone: "America/Los_Angeles")
        #expect(valid.reminder == .absolute)
        #expect(valid.title == "Plan")
    }
}
