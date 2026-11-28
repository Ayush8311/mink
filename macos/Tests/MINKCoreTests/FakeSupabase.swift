import Foundation
@testable import MINKCore

/// An in-process stand-in for PostgREST + GoTrue with the same write guards as
/// `supabase/migrations/20261024120000_mink_sync.sql`:
///   mink_lww_guard            (habit_completions, user_settings)
///   mink_lww_tombstone_guard  (habits, task_lists, tasks)
/// plus per-user isolation (RLS) by the token's user id.
actor FakeSupabase: SupabaseAPI {
    nonisolated var isConfigured: Bool { true }
    nonisolated var realtimeURL: URL? { nil }

    typealias Row = [String: JSONValue]
    /// table → primary key → row
    var tables: [String: [String: Row]] = [:]
    private var micros: Int64 = 1_700_000_000_000_000
    var offline = false
    /// Rows whose `name` equals this are refused with 400 (like a check constraint).
    var refuseName: String?
    var upsertCalls = 0
    var users: [String: String] = ["a@x.com": "user-a", "b@x.com": "user-b"]

    func setOffline(_ v: Bool) { offline = v }
    func setRefuseName(_ v: String?) { refuseName = v }

    static func token(_ userId: String) -> String { "token:\(userId)" }
    private func user(_ token: String) throws -> String {
        guard token.hasPrefix("token:") else { throw APIError(status: 401, code: "PGRST301", message: "JWT invalid") }
        return String(token.dropFirst(6))
    }

    func signIn(email: String, password: String) async throws -> Session {
        if offline { throw URLError(.notConnectedToInternet) }
        guard let id = users[email], password == "pw" else { throw APIError(status: 400, code: "invalid_credentials", message: "Invalid login credentials") }
        return Session(accessToken: Self.token(id), refreshToken: "r:\(id)", expiresAt: Int64(Date().timeIntervalSince1970) + 3600, userId: id, email: email)
    }
    func signUp(email: String, password: String) async throws -> SignUpResult { .confirmEmail(email) }
    func refresh(_ refreshToken: String) async throws -> Session {
        let id = String(refreshToken.dropFirst(2))
        return Session(accessToken: Self.token(id), refreshToken: refreshToken, expiresAt: Int64(Date().timeIntervalSince1970) + 3600, userId: id, email: "")
    }
    func signOut(_ accessToken: String) async throws {}

    private func pk(_ table: String, _ r: Row) -> String {
        func s(_ k: String) -> String { if case .string(let v) = r[k] { return v }; return "" }
        switch table {
        case "habit_completions": return "\(s("user_id"))|\(s("habit_id"))|\(s("day"))"
        case "user_settings": return "\(s("user_id"))|\(s("key"))"
        default: return "\(s("user_id"))|\(s("id"))"
        }
    }

    private static func num(_ v: JSONValue?) -> Int64 { if case .number(let n) = v { return Int64(n) }; return 0 }
    private static func flag(_ v: JSONValue?) -> Bool { if case .bool(let b) = v { return b }; return false }

    func upsert(_ table: String, onConflict: String, body: Data, token: String) async throws {
        if offline { throw URLError(.notConnectedToInternet) }
        upsertCalls += 1
        let uid = try user(token)
        let rows = try JSONDecoder().decode([Row].self, from: body)
        // Validate the whole batch first: PostgREST applies a batch atomically.
        for r in rows {
            if case .string(let u) = r["user_id"], u != uid { throw APIError(status: 403, code: "42501", message: "new row violates row-level security policy") }
            if let refuseName, case .string(let n) = r["name"], n == refuseName {
                throw APIError(status: 400, code: "23514", message: "violates check constraint")
            }
        }
        for var new in rows {
            new["user_id"] = .string(uid)
            let key = pk(table, new)
            var store = tables[table, default: [:]]
            let tombstoned = ["habits", "task_lists", "tasks"].contains(table)
            if let old = store[key] {
                let newAt = Self.num(new["updated_at"]), oldAt = Self.num(old["updated_at"])
                if tombstoned {
                    if Self.flag(old["deleted"]) { continue } // deleted stays deleted
                    if newAt < oldAt && !Self.flag(new["deleted"]) { continue }
                    if Self.flag(new["deleted"]) && newAt < oldAt { new["updated_at"] = .number(Double(oldAt)) }
                } else if newAt < oldAt { continue }
            }
            micros += 1_000
            new["server_updated_at"] = .string(ServerTime.format(micros))
            store[key] = new
            tables[table] = store
        }
    }

    func changedSince(_ table: String, since: String?, offset: Int, limit: Int, token: String) async throws -> Data {
        if offline { throw URLError(.notConnectedToInternet) }
        let uid = try user(token)
        let sinceMicros = since.flatMap(ServerTime.micros) ?? .min
        let rows = (tables[table] ?? [:]).values
            .filter { $0["user_id"] == .string(uid) }
            .map { r -> (Int64, Row) in
                if case .string(let s) = r["server_updated_at"] { return (ServerTime.micros(s) ?? 0, r) }
                return (0, r)
            }
            .filter { $0.0 >= sinceMicros }
            .sorted { $0.0 < $1.0 }
            .dropFirst(offset).prefix(limit).map(\.1)
        return try JSONEncoder().encode(Array(rows))
    }

    func hasAnyRow(_ table: String, token: String) async throws -> Bool {
        if offline { throw URLError(.notConnectedToInternet) }
        let uid = try user(token)
        return (tables[table] ?? [:]).values.contains { $0["user_id"] == .string(uid) && !Self.flag($0["deleted"]) }
    }

    // Test helpers
    func row(_ table: String, user: String, key: String) -> Row? { tables[table]?["\(user)|\(key)"] }
    func count(_ table: String) -> Int { tables[table]?.count ?? 0 }
}

final class MemorySessionStore: SessionStore, @unchecked Sendable {
    private let lock = NSLock()
    private var value: (Session, Bool)?
    func load() -> (session: Session, expired: Bool)? { lock.withLock { value.map { ($0.0, $0.1) } } }
    func save(_ session: Session, expired: Bool) { lock.withLock { value = (session, expired) } }
    func clear() { lock.withLock { value = nil } }
}

/// A controllable clock (epoch ms), so tests can move time and run it backwards.
final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var ms: Int64
    init(_ start: Int64 = 1_760_000_000_000) { ms = start }
    var now: Int64 { lock.withLock { ms } }
    func advance(_ by: Int64) { lock.withLock { ms += by } }
    func set(_ v: Int64) { lock.withLock { ms = v } }
}

/// One simulated device: its own database, session and sync engine.
struct Device {
    let store: MinkStore
    let auth: AuthManager
    let engine: SyncEngine
    let clock: TestClock

    init(server: FakeSupabase, clock: TestClock = TestClock(), seedDefaults: Bool = false, today: String = "2026-11-09") throws {
        let path = NSTemporaryDirectory() + "mink-test-\(UUID().uuidString).sqlite"
        let c = clock
        store = try MinkStore(path: path, clock: { c.now }, today: { today }, seedDefaults: seedDefaults)
        auth = AuthManager(api: server, store: MemorySessionStore())
        engine = SyncEngine(store: store, api: server, auth: auth, clock: { c.now })
        self.clock = clock
    }

    func signIn(_ email: String) async throws { try await auth.signIn(email: email, password: "pw") }
}
