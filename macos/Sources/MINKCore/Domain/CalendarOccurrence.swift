import Foundation

/// A device-local event occurrence projection. It is deliberately non-Codable.
public struct CalendarOccurrence: Equatable, Sendable, Identifiable {
    public var eventID: String
    public var title: String
    public var source: String
    public var color: String?
    public var location: String?
    public var start: Date
    public var end: Date
    public var allDay: Bool

    public var id: String { eventID + ":" + String(start.timeIntervalSinceReferenceDate) }

    public init(eventID: String, title: String, source: String, color: String?, location: String?,
                start: Date, end: Date, allDay: Bool) {
        self.eventID = eventID
        self.title = title
        self.source = source
        self.color = color
        self.location = location
        self.start = start
        self.end = end
        self.allDay = allDay
    }

    public func intersects(_ range: DateInterval) -> Bool {
        start < range.end && (end > range.start || (end == start && start >= range.start))
    }

    public func intersects(day: String, calendar: Calendar = .current) -> Bool {
        guard let range = Self.range(day, through: day, calendar: calendar) else { return false }
        return intersects(range)
    }

    public static func index(_ events: [Self], by days: [String], calendar: Calendar = .current) -> [String: [Self]] {
        guard !events.isEmpty else { return [:] }
        return Dictionary(uniqueKeysWithValues: days.map { day in
            let interval = range(day, through: day, calendar: calendar)
            return (day, interval.map { range in events.filter { $0.intersects(range) } } ?? [])
        })
    }

    public static func range(_ start: String, through end: String, calendar: Calendar = .current) -> DateInterval? {
        guard Dates.isDateKey(start), Dates.isDateKey(end), start <= end else { return nil }
        let first = calendar.startOfDay(for: Dates.date(start, calendar: calendar))
        let last = Dates.date(end, calendar: calendar)
        guard let next = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: last)), next > first else { return nil }
        return DateInterval(start: first, end: next)
    }
}

public enum CalendarLaneLayout {
    public struct Slot: Sendable {
        public let id: String
        public let start: Int
        public let end: Int

        public init(id: String, start: Int, end: Int) {
            self.id = id
            self.start = start
            self.end = end
        }
    }

    public struct Placement: Sendable, Equatable {
        public var id: String
        public var lane: Int
        public var laneCount: Int
    }

    public static func positions(_ slots: [Slot]) -> [Placement] {
        let sorted = slots.enumerated().sorted {
            ($0.element.start, $0.offset) < ($1.element.start, $1.offset)
        }.map(\.element)
        var placements: [Placement] = []
        var laneEnds: [Int] = []
        var start = 0
        func finishGroup() {
            for index in start..<placements.count { placements[index].laneCount = laneEnds.count }
        }
        for slot in sorted {
            if !laneEnds.isEmpty && laneEnds.allSatisfy({ $0 <= slot.start }) {
                finishGroup()
                start = placements.count
                laneEnds.removeAll(keepingCapacity: true)
            }
            let lane = laneEnds.firstIndex { $0 <= slot.start } ?? laneEnds.count
            if lane == laneEnds.count { laneEnds.append(slot.end) }
            else { laneEnds[lane] = slot.end }
            placements.append(Placement(id: slot.id, lane: lane, laneCount: 1))
        }
        finishGroup()
        return placements
    }
}
