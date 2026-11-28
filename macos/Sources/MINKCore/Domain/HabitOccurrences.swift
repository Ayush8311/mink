import Foundation

public struct HabitExceptions: Codable, Hashable, Sendable {
    public struct Skip: Codable, Hashable, Sendable {
        public var note: String?
        public init(note: String? = nil) {
            let clean = note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            self.note = clean.isEmpty ? nil : String(clean.prefix(160))
        }
    }

    /// Civil days. Start is inclusive and resume is exclusive.
    public struct Pause: Codable, Hashable, Sendable {
        public var start: String
        public var resume: String?
        public init(start: String, resume: String? = nil) {
            self.start = start
            self.resume = resume
        }

        public func contains(_ day: String) -> Bool {
            start <= day && (resume.map { day < $0 } ?? true)
        }
    }

    public var skips: [String: Skip]
    public var pauses: [Pause]

    public init(skips: [String: Skip] = [:], pauses: [Pause] = []) {
        self.skips = skips.filter { Dates.isDateKey($0.key) }
        var normalized: [Pause] = []
        for pause in pauses.sorted(by: { $0.start < $1.start }) {
            guard Dates.isDateKey(pause.start), pause.resume.map({ Dates.isDateKey($0) && $0 > pause.start }) ?? true else { continue }
            if let last = normalized.last, last.resume.map({ $0 >= pause.start }) ?? true {
                let end = last.resume.flatMap { previous in pause.resume.map { max(previous, $0) } }
                normalized[normalized.count - 1].resume = end
            } else {
                normalized.append(pause)
            }
        }
        self.pauses = normalized
    }

    public func pause(on day: String) -> Pause? { pauses.first { $0.contains(day) } }
    public func isNeutral(_ day: String) -> Bool { skips[day] != nil || pause(on: day) != nil }

    static let prefix = "habitExceptions_"
    static func key(_ id: String) -> String { TaskSettingKey.make(prefix, id: id) }

    static func decode(_ json: String?) -> Self {
        guard let json, let data = try? JSONDecoder().decode(Self.self, from: Data(json.utf8)) else { return .init() }
        return .init(skips: data.skips.mapValues { Skip(note: $0.note) }, pauses: data.pauses)
    }
}

public enum HabitOccurrence: Equatable, Sendable {
    case completed, incomplete, skipped(String?), paused, notScheduled, future, unavailable

    public var label: String {
        switch self {
        case .completed: "Completed"
        case .incomplete: "Scheduled, incomplete"
        case .skipped: "Skipped"
        case .paused: "Paused"
        case .notScheduled: "Not scheduled"
        case .future: "Future"
        case .unavailable: "Before tracking began"
        }
    }

    public var eligible: Bool { self == .completed || self == .incomplete }

    public var symbol: String? {
        switch self {
        case .completed: "checkmark"
        case .skipped: "arrow.uturn.forward"
        case .paused: "pause"
        default: nil
        }
    }
}
