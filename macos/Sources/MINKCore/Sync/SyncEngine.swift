import Foundation

public struct SyncStatus: Sendable, Equatable {
    public enum Phase: Sendable { case idle, syncing, offline, error, signedOut }
    public var phase: Phase
    public var lastSyncedAt: Int64?
    public var message: String?
    public init(_ phase: Phase, lastSyncedAt: Int64? = nil, message: String? = nil) {
        self.phase = phase; self.lastSyncedAt = lastSyncedAt; self.message = message
    }
}

/// Two-way synchronisation between SQLite and Supabase: a port of Android's
/// `SyncEngine.kt` with the same rules (see docs/SYNC.md at the repository root).
///
///  push  every dirty row is upserted (idempotent) in dependency order. A row is marked
///        clean only if it wasn't changed again while the push was in flight.
///  pull  rows changed on the server since this device's cursor (a minute of overlap)
///        are merged with the server's rules.
///
/// Only one sync runs at a time: callers arriving during a sync wait for it and then
/// run one more (coalesced), so a change made mid-sync is never left behind.
public actor SyncEngine {
    public enum Result: Sendable { case done, signedOut, offline, failed }

    let store: MinkStore
    let api: SupabaseAPI
    let auth: AuthManager
    let clock: @Sendable () -> Int64
    static let batch = 200
    static let page = 1000
    static let fullPullInterval: Int64 = 24 * 3_600_000

    private var running: Task<Result, Never>?
    private var queued: (full: Bool, task: Task<Result, Never>)?
    public private(set) var status = SyncStatus(.signedOut)
    private var onStatus: (@Sendable (SyncStatus) -> Void)?

    public init(store: MinkStore, api: SupabaseAPI, auth: AuthManager, clock: @escaping @Sendable () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000) }) {
        self.store = store; self.api = api; self.auth = auth; self.clock = clock
    }

    public func setOnStatus(_ f: @escaping @Sendable (SyncStatus) -> Void) { onStatus = f; f(status) }

    private func report(_ s: SyncStatus) { status = s; onStatus?(s) }

    func metaKey(_ userId: String, _ name: String) -> String { "sync.\(userId).\(name)" }

    public func restoreStatus() async {
        guard let userId = await auth.userId else { return report(SyncStatus(.signedOut)) }
        let last = (try? await store.meta(metaKey(userId, "lastSynced"))).flatMap { $0.flatMap { Int64($0) } }
        report(SyncStatus(.idle, lastSyncedAt: last))
    }

    public func markSignedOut() { report(SyncStatus(.signedOut)) }

    @discardableResult
    public func sync(full: Bool = false) async -> Result {
        if let running {
            // Coalesce: one follow-up run after the current one, carrying `full` if anyone asked.
            if let q = queued {
                if full && !q.full { queued = (true, q.task) }
                return await q.task.value
            }
            let follow = Task { [weak self] () -> Result in
                _ = await running.value
                guard let self else { return .failed }
                return await self.runQueued()
            }
            queued = (full, follow)
            return await follow.value
        }
        let t = Task { await self.perform(full: full) }
        running = t
        let r = await t.value
        if running == t { running = nil }
        return r
    }

    private func runQueued() async -> Result {
        let full = queued?.full ?? false
        queued = nil
        let t = Task { await self.perform(full: full) }
        running = t
        let r = await t.value
        if running == t { running = nil }
        return r
    }

    private func perform(full: Bool) async -> Result {
        guard api.isConfigured else { return .signedOut }
        guard let userId = await auth.userId else {
            report(SyncStatus(.signedOut))
            return .signedOut
        }
        report(SyncStatus(.syncing, lastSyncedAt: status.lastSyncedAt))
        do {
            guard let token = try await auth.accessToken() else {
                report(SyncStatus(.signedOut))
                return .signedOut
            }
            try await adoptLocalData(userId: userId, token: token)
            let lastFull = Int64((try await store.meta(metaKey(userId, "lastFull"))) ?? "0") ?? 0
            let doFull = full || clock() - lastFull > Self.fullPullInterval
            let problems = try await push(userId: userId, token: token)
            try await pull(userId: userId, token: token, full: doFull)
            if doFull { try await store.putMeta(metaKey(userId, "lastFull"), String(clock())) }
            // Retention after pulling: decisions use the newest state of every task.
            let retention = try await store.retention()
            if retention.deleted > 0 || retention.wroteSetting { _ = try await push(userId: userId, token: token) }
            let now = clock()
            try await store.putMeta(metaKey(userId, "lastSynced"), String(now))
            report(SyncStatus(problems == nil ? .idle : .error, lastSyncedAt: now, message: problems))
            return problems == nil ? .done : .failed
        } catch let e as APIError {
            if e.isAuthError { await auth.invalidateToken() }
            report(SyncStatus(.error, lastSyncedAt: status.lastSyncedAt, message: e.message))
            return .failed
        } catch is URLError {
            report(SyncStatus(.offline, lastSyncedAt: status.lastSyncedAt, message: "Offline. Changes are saved on this Mac and sync later."))
            return .offline
        } catch {
            report(SyncStatus(.error, lastSyncedAt: status.lastSyncedAt, message: "Sync failed. It will try again."))
            return .failed
        }
    }

    /// Whose data this device holds. Local-only data is merged into the first account
    /// that signs in; the untouched default habits of a new install are dropped when that
    /// account already has data. Another account's data is never merged: it's wiped first.
    func adoptLocalData(userId: String, token: String) async throws {
        let owner = try await store.meta(MinkStore.metaOwner)
        if owner == userId { return }
        if owner != nil {
            try await store.wipeLocalData()
        } else if try await store.isPristine() {
            var remoteHasData = try await api.hasAnyRow("habits", token: token)
            if !remoteHasData { remoteHasData = try await api.hasAnyRow("tasks", token: token) }
            if !remoteHasData { remoteHasData = try await api.hasAnyRow("task_lists", token: token) }
            if remoteHasData { try await store.wipeLocalData() }
        }
        try await store.putMeta(MinkStore.metaOwner, userId)
        try await store.removeMeta(metaKey(userId, "lastFull"))
    }

    // MARK: Push

    /// Returns a description of rows the server refused, or nil when everything went up.
    func push(userId: String, token: String) async throws -> String? {
        var problems: [String] = []
        for table in SyncTable.allCases {
            problems += try await pushTable(table, userId: userId, token: token)
        }
        return problems.first
    }

    func pushTable(_ table: SyncTable, userId: String, token: String) async throws -> [String] {
        var refused = Set<String>()
        var problems: [String] = []
        while true {
            let rows = try await store.dirtyBatch(table, userId: userId, limit: Self.batch, excluding: refused)
            if rows.isEmpty { break }
            do {
                try await api.upsert(table.rawValue, onConflict: table.onConflict, body: Self.array(rows.map(\.json)), token: token)
                try await store.markClean(table, rows.map { ($0.key, $0.updatedAt) })
            } catch let e as APIError {
                if e.isAuthError || e.status >= 500 { throw e }
                // One bad row must not hold back the rest: retry one by one.
                for row in rows {
                    do {
                        try await api.upsert(table.rawValue, onConflict: table.onConflict, body: Self.array([row.json]), token: token)
                        try await store.markClean(table, [(row.key, row.updatedAt)])
                    } catch let single as APIError {
                        if single.isAuthError || single.status >= 500 { throw single }
                        // Kept dirty (never discarded) and retried on the next sync.
                        refused.insert(row.key)
                        problems.append("Some changes couldn't be synced yet (\(table.rawValue): \(single.message)).")
                    }
                }
            }
            if rows.count < Self.batch { break }
        }
        return problems
    }

    static func array(_ items: [Data]) -> Data {
        var out = Data("[".utf8)
        for (i, d) in items.enumerated() {
            if i > 0 { out.append(contentsOf: Array(",".utf8)) }
            out.append(d)
        }
        out.append(contentsOf: Array("]".utf8))
        return out
    }

    // MARK: Pull

    func pull(userId: String, token: String, full: Bool) async throws {
        for table in SyncTable.allCases {
            let cursorKey = metaKey(userId, "cursor.\(table.rawValue)")
            let cursor = full ? nil : try await store.meta(cursorKey)
            // A minute of overlap: merging is idempotent, so re-reading rows is harmless.
            let since = cursor.flatMap(ServerTime.micros).map { ServerTime.format($0 - 60_000_000) }
            var offset = 0
            var newest = cursor
            while true {
                let data = try await api.changedSince(table.rawValue, since: since, offset: offset, limit: Self.page, token: token)
                let merged = try await store.mergePage(table, data)
                if let n = merged.newest, newest == nil || (ServerTime.micros(n) ?? 0) > (ServerTime.micros(newest!) ?? 0) { newest = n }
                if merged.count < Self.page { break }
                offset += Self.page
            }
            if let newest { try await store.putMeta(cursorKey, newest) }
        }
    }
}
