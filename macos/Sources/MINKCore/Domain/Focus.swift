import Foundation

public enum FocusMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case pomodoro = "Pomodoro", stopwatch = "Stopwatch"
    public var id: Self { self }
}

public enum FocusStage: String, Codable, CaseIterable, Sendable {
    case focus, shortBreak, longBreak
    public var label: String {
        switch self {
        case .focus: "Focus"
        case .shortBreak: "Short Break"
        case .longBreak: "Long Break"
        }
    }
}

public struct FocusOptions: Codable, Equatable, Sendable {
    public var preferredMode: FocusMode = .pomodoro
    public var focusMinutes = 25
    public var shortBreakMinutes = 5
    public var longBreakMinutes = 15
    public var sessionsBeforeLongBreak = 4
    public var dailyGoal = 0
    public var notifyOnCompletion = false
    public var countSleep = true

    public init() {}

    public func normalized() -> Self {
        var options = self
        options.focusMinutes = min(180, max(1, focusMinutes))
        options.shortBreakMinutes = min(60, max(1, shortBreakMinutes))
        options.longBreakMinutes = min(120, max(1, longBreakMinutes))
        options.sessionsBeforeLongBreak = min(12, max(1, sessionsBeforeLongBreak))
        options.dailyGoal = min(1440, max(0, dailyGoal))
        return options
    }

    public func duration(_ stage: FocusStage) -> TimeInterval {
        let options = normalized()
        switch stage {
        case .focus: return Double(options.focusMinutes) * 60
        case .shortBreak: return Double(options.shortBreakMinutes) * 60
        case .longBreak: return Double(options.longBreakMinutes) * 60
        }
    }
}

public struct FocusAssociation: Codable, Equatable, Sendable {
    public var taskID: String
    public var taskName: String
    public var listID: String?
    public var listName: String

    public init(task: TaskItem, listName: String) {
        taskID = task.id
        taskName = task.name
        listID = task.listId
        self.listName = listName
    }
}

public struct FocusInterval: Codable, Equatable, Sendable {
    public var start: Date
    public var end: Date
    public var seconds: TimeInterval { max(0, end.timeIntervalSince(start)) }
}

public struct FocusSession: Codable, Equatable, Identifiable, Sendable {
    public enum Outcome: String, Codable, Sendable { case completed, saved, interrupted }

    public var id: String
    public var mode: FocusMode
    public var association: FocusAssociation?
    public var began: Date
    public var ended: Date
    public var intervals: [FocusInterval]
    public var outcome: Outcome
    public var activeSeconds: TimeInterval { intervals.reduce(0) { $0 + $1.seconds } }

    static let prefix = "focusSession_"
    static func key(_ id: String) -> String { TaskSettingKey.make(prefix, id: id) }
}

public struct FocusRun: Codable, Equatable, Sendable {
    public var id: String
    public var mode: FocusMode
    public var stage: FocusStage
    public var association: FocusAssociation?
    public var started: Date
    public var runningSince: Date?
    public var limit: TimeInterval?
    public var intervals: [FocusInterval]

    public init(id: String = IDs.new(), mode: FocusMode, stage: FocusStage = .focus,
                association: FocusAssociation? = nil, started: Date, options: FocusOptions) {
        self.id = id
        self.mode = mode
        self.stage = stage
        self.association = stage == .focus ? association : nil
        self.started = started
        self.runningSince = started
        self.limit = mode == .pomodoro ? options.duration(stage) : nil
        self.intervals = []
    }

    public var accumulated: TimeInterval { intervals.reduce(0) { $0 + $1.seconds } }

    public func elapsed(sinceAnchor: TimeInterval) -> TimeInterval {
        let raw = accumulated + (runningSince == nil || !sinceAnchor.isFinite ? 0 : max(0, sinceAnchor))
        return limit.map { min($0, raw) } ?? raw
    }

    public func remaining(sinceAnchor: TimeInterval) -> TimeInterval? {
        limit.map { max(0, $0 - elapsed(sinceAnchor: sinceAnchor)) }
    }

    public mutating func pause(sinceAnchor: TimeInterval) {
        guard let start = runningSince else { return }
        let seconds = elapsed(sinceAnchor: sinceAnchor) - accumulated
        if seconds > 0 { intervals.append(FocusInterval(start: start, end: start.addingTimeInterval(seconds))) }
        runningSince = nil
    }

    public mutating func resume(at now: Date) {
        if runningSince == nil { runningSince = now }
    }

    public enum Recovery: Equatable, Sendable { case paused, resumed, finished, review }

    /// After a restart the monotonic clock cannot be reused. A countdown is capped
    /// at its limit, while a large or negative stopwatch wall-clock gap needs review.
    public mutating func recover(at now: Date) -> Recovery {
        guard let started = runningSince else { return .paused }
        let gap = now.timeIntervalSince(started)
        if gap < 0 || (mode == .stopwatch && gap > 2 * 3600) {
            pause(sinceAnchor: 0)
            return .review
        }
        pause(sinceAnchor: gap)
        if remaining(sinceAnchor: 0) == 0 { return .finished }
        resume(at: now)
        return .resumed
    }

    public func session(outcome: FocusSession.Outcome) -> FocusSession? {
        guard stage == .focus, accumulated > 0 else { return nil }
        return FocusSession(id: id, mode: mode, association: association, began: started,
                            ended: intervals.map(\.end).max() ?? started, intervals: intervals, outcome: outcome)
    }
}

public enum FocusStatistics {
    /// Count the union of work intervals. Concurrent sessions on different Macs
    /// do not turn one elapsed minute into two minutes in an aggregate.
    public static func seconds(_ sessions: [FocusSession], during range: DateInterval? = nil) -> TimeInterval {
        let intervals = sessions.flatMap(\.intervals).compactMap { interval -> FocusInterval? in
            let start = max(interval.start, range?.start ?? interval.start)
            let end = min(interval.end, range?.end ?? interval.end)
            return start < end ? FocusInterval(start: start, end: end) : nil
        }.sorted { $0.start < $1.start }
        guard var current = intervals.first else { return 0 }
        var total: TimeInterval = 0
        for next in intervals.dropFirst() {
            if next.start <= current.end { current.end = max(current.end, next.end) }
            else { total += current.seconds; current = next }
        }
        return total + current.seconds
    }

    public static func clock(_ seconds: TimeInterval) -> String {
        let whole = Int(max(0, seconds.isFinite ? min(seconds, Double(Int32.max)) : 0))
        let minutes = whole / 60
        return minutes >= 60 ? String(format: "%d:%02d:%02d", minutes / 60, minutes % 60, whole % 60)
            : String(format: "%02d:%02d", minutes, whole % 60)
    }
}
