import Foundation
import MINKCore
import Testing

@Suite struct AppleCalendarRulesTests {
    @Test func calendarDayUsesLocalMidnightsAcrossDST() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        let range = try #require(CalendarOccurrence.range("2027-03-14", through: "2027-03-14", calendar: calendar))
        #expect(range.duration == 23 * 60 * 60)
    }

    @Test func multiDayAndRecurringOccurrencesUseExclusiveEndsAndDistinctIDs() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let days = ["2026-11-27", "2026-11-28", "2026-11-29", "2026-11-30"]
        let range = try #require(CalendarOccurrence.range(days[1], through: days[2], calendar: calendar))
        let holiday = CalendarOccurrence(eventID: "test-holiday", title: "Fixture", source: "Fixture Calendar", color: nil,
                                         location: nil, start: range.start, end: range.end, allDay: true)
        let byDay = CalendarOccurrence.index([holiday], by: days, calendar: calendar)
        #expect(byDay[days[0]]?.isEmpty == true)
        #expect(byDay[days[1]] == [holiday])
        #expect(byDay[days[2]] == [holiday])
        #expect(byDay[days[3]]?.isEmpty == true)
        var nextOccurrence = holiday
        nextOccurrence.start = holiday.end
        #expect(nextOccurrence.id != holiday.id)
    }

    @Test func overlapsShareTheTimelineAndReleaseLanesForLaterEvents() {
        let slots: [CalendarLaneLayout.Slot] = [
            .init(id: "external.1", start: 540, end: 600),
            .init(id: "task", start: 575, end: 605),
            .init(id: "external.2", start: 610, end: 660),
        ]
        let placements = CalendarLaneLayout.positions(slots)
        #expect(placements.map(\.lane) == [0, 1, 0])
        #expect(placements.map(\.laneCount) == [2, 2, 1])
    }

    @Test func calendarFirstDayAndSnappingLeaveHabitWeeksAlone() {
        #expect(TaskCalendar.weekDays("2026-11-28", startsSunday: true).first == "2026-11-22")
        #expect(Dates.weekDays("2026-11-28").first == "2026-11-23")
        #expect(TaskCalendar.time(minutes: 1441, step: 5) == "23:55")
        #expect(TaskCalendar.time(minutes: 1441) == "23:45")
    }
}
