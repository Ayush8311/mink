import CryptoKit
import Foundation

/// Calendar duration and expected effort are independent optional values. Stored in
/// one account-scoped settings row per task so older clients preserve both values.
public struct TaskTiming: Codable, Hashable, Sendable {
    public var scheduledMinutes: Int?
    public var effortMinutes: Int?

    public init(scheduledMinutes: Int? = nil, effortMinutes: Int? = nil) {
        self.scheduledMinutes = Self.valid(scheduledMinutes)
        self.effortMinutes = Self.valid(effortMinutes)
    }

    static let prefix = "taskTiming_"

    static func key(_ id: String) -> String { TaskSettingKey.make(prefix, id: id) }

    static func fromJSON(_ data: String?) -> TaskTiming {
        guard let data, let decoded = try? JSONDecoder().decode(Self.self, from: Data(data.utf8)) else { return .init() }
        return Self(scheduledMinutes: decoded.scheduledMinutes, effortMinutes: decoded.effortMinutes)
    }

    private static func valid(_ value: Int?) -> Int? {
        value.flatMap { (1...1440).contains($0) ? $0 : nil }
    }
}

internal enum TaskSettingKey {
    static func make(_ prefix: String, id: String) -> String {
        let digest = SHA256.hash(data: Data(id.utf8)).prefix(24)
        let hex = Array("0123456789abcdef".utf8)
        let encoded = digest.flatMap { [hex[Int($0 >> 4)], hex[Int($0 & 15)]] }
        return prefix + String(decoding: encoded, as: UTF8.self)
    }

}
