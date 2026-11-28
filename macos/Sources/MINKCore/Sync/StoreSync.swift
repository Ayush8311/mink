import Foundation

/// The five synced tables, in dependency order (lists → tasks, habits → check-ins, settings).
public enum SyncTable: String, CaseIterable, Sendable {
    case taskLists = "task_lists", tasks, habits, habitCompletions = "habit_completions", userSettings = "user_settings"

    public var onConflict: String {
        switch self {
        case .habitCompletions: "user_id,habit_id,day"
        case .userSettings: "user_id,key"
        default: "user_id,id"
        }
    }
}

/// Sync bookkeeping and merging, on the store actor so each page merges in one transaction.
extension MinkStore {
    // MARK: Push

    /// Up to `limit` dirty rows of `table` as JSON, plus the keys to confirm afterwards.
    func dirtyBatch(_ table: SyncTable, userId: String, limit: Int, excluding: Set<String>) throws -> [(key: String, updatedAt: Int64, json: Data)] {
        let enc = JSONEncoder()
        // Fetch a little more than the limit so refused rows can be skipped without starving the rest.
        let fetch = limit + excluding.count
        switch table {
        case .taskLists:
            return try db.query("SELECT \(Self.listCols) FROM task_lists WHERE dirty = 1 LIMIT ?", .int(Int64(fetch)), map: Self.list)
                .filter { !excluding.contains($0.id) }.prefix(limit).map { ($0.id, $0.updatedAt, try enc.encode(TaskListRow($0, userId: userId))) }
        case .tasks:
            return try db.query("SELECT \(Self.taskCols) FROM tasks WHERE dirty = 1 LIMIT ?", .int(Int64(fetch)), map: Self.task)
                .filter { !excluding.contains($0.id) }.prefix(limit).map { ($0.id, $0.updatedAt, try enc.encode(TaskRow($0, userId: userId))) }
        case .habits:
            return try db.query("SELECT \(Self.habitCols) FROM habits WHERE dirty = 1 LIMIT ?", .int(Int64(fetch)), map: Self.habit)
                .filter { !excluding.contains($0.id) }.prefix(limit).map { ($0.id, $0.updatedAt, try enc.encode(HabitRow($0, userId: userId))) }
        case .habitCompletions:
            return try db.query("SELECT habitId, day, done, updatedAt, dirty FROM completions WHERE dirty = 1 LIMIT ?", .int(Int64(fetch)), map: Self.completion)
                .map { (key: "\($0.habitId)|\($0.day)", entity: $0) }
                .filter { !excluding.contains($0.key) }.prefix(limit)
                .map { ($0.key, $0.entity.updatedAt, try enc.encode(CompletionRow($0.entity, userId: userId))) }
        case .userSettings:
            return try db.query("SELECT key, value, updatedAt, dirty FROM settings WHERE dirty = 1 LIMIT ?", .int(Int64(fetch))) {
                SettingEntity(key: $0.text(0), value: $0.text(1), updatedAt: $0.int64(2), dirty: $0.bool(3))
            }.filter { !excluding.contains($0.key) }.prefix(limit).map { ($0.key, $0.updatedAt, try enc.encode(SettingRow($0, userId: userId))) }
        }
    }

    /// Marks rows clean only if they weren't changed again while the push was in flight.
    func markClean(_ table: SyncTable, _ rows: [(key: String, updatedAt: Int64)]) throws {
        try db.transaction {
            for r in rows {
                switch table {
                case .taskLists: try db.run("UPDATE task_lists SET dirty = 0 WHERE id = ? AND updatedAt = ?", .text(r.key), .int(r.updatedAt))
                case .tasks: try db.run("UPDATE tasks SET dirty = 0 WHERE id = ? AND updatedAt = ?", .text(r.key), .int(r.updatedAt))
                case .habits: try db.run("UPDATE habits SET dirty = 0 WHERE id = ? AND updatedAt = ?", .text(r.key), .int(r.updatedAt))
                case .habitCompletions:
                    let at = r.key.lastIndex(of: "|")!
                    try db.run("UPDATE completions SET dirty = 0 WHERE habitId = ? AND day = ? AND updatedAt = ?",
                               .text(String(r.key[..<at])), .text(String(r.key[r.key.index(after: at)...])), .int(r.updatedAt))
                case .userSettings: try db.run("UPDATE settings SET dirty = 0 WHERE key = ? AND updatedAt = ?", .text(r.key), .int(r.updatedAt))
                }
            }
        }
    }

    // MARK: Pull

    /// Merges one page of server rows in one transaction. Returns whether anything shown
    /// changed and the newest `server_updated_at` seen.
    func mergePage(_ table: SyncTable, _ data: Data) throws -> (changed: Bool, newest: String?, count: Int) {
        let dec = JSONDecoder()
        // Decode row by row so one malformed row can't block a whole page.
        guard let raw = try JSONSerialization.jsonObject(with: data) as? [Any] else { return (false, nil, 0) }
        let items = try raw.map { try JSONSerialization.data(withJSONObject: $0) }
        let (changed, newest): (Bool, String?) = try db.transaction {
            var changed = false
            var newest: String?
            func seen(_ stamp: String?) {
                guard let stamp else { return }
                if newest == nil || ServerTime.micros(stamp) ?? 0 > ServerTime.micros(newest!) ?? 0 { newest = stamp }
            }
            for item in items {
                switch table {
                case .habits:
                    guard let r = try? dec.decode(HabitRow.self, from: item) else { continue }
                    seen(r.server_updated_at)
                    if try mergeHabit(r.entity) { changed = true }
                case .taskLists:
                    guard let r = try? dec.decode(TaskListRow.self, from: item) else { continue }
                    seen(r.server_updated_at)
                    if try mergeList(r.entity) { changed = true }
                case .tasks:
                    guard let r = try? dec.decode(TaskRow.self, from: item) else { continue }
                    seen(r.server_updated_at)
                    if try mergeTask(r.entity) { changed = true }
                case .habitCompletions:
                    guard let r = try? dec.decode(CompletionRow.self, from: item) else { continue }
                    seen(r.server_updated_at)
                    if try mergeCompletion(r) { changed = true }
                case .userSettings:
                    guard let r = try? dec.decode(SettingRow.self, from: item) else { continue }
                    seen(r.server_updated_at)
                    if try mergeSetting(r) { changed = true }
                }
            }
            return (changed, newest)
        }
        if changed { notifyRemote(table == .userSettings ? .settings : (table == .habits || table == .habitCompletions) ? .habits : .tasks) }
        return (changed, newest, items.count)
    }

    /// Merge rule for rows with tombstones (`SyncEngine.resolve` on Android).
    static func resolve(exists: Bool, localDeleted: Bool, localDirty: Bool, localUpdatedAt: Int64, remoteDeleted: Bool, remoteUpdatedAt: Int64) -> Bool {
        if !exists { return true }
        if localDeleted { return false } // deleted stays deleted (and pushes if not yet sent)
        if remoteDeleted { return true }
        if localDirty && localUpdatedAt > remoteUpdatedAt { return false }
        return remoteUpdatedAt >= localUpdatedAt || !localDirty
    }

    func mergeHabit(_ remote: HabitEntity) throws -> Bool {
        let local = try getHabit(remote.id)
        guard Self.resolve(exists: local != nil, localDeleted: local?.deleted ?? false, localDirty: local?.dirty ?? false,
                           localUpdatedAt: local?.updatedAt ?? 0, remoteDeleted: remote.deleted, remoteUpdatedAt: remote.updatedAt) else { return false }
        if let local, local == { var r = remote; r.dirty = local.dirty; return r }() {
            // Our own change coming back: now confirmed by the server.
            if local.dirty { try Self.writeHabit(db, remote) }
            return false
        }
        try Self.writeHabit(db, remote)
        return true
    }

    func mergeList(_ remote: TaskListEntity) throws -> Bool {
        let local = try getList(remote.id)
        guard Self.resolve(exists: local != nil, localDeleted: local?.deleted ?? false, localDirty: local?.dirty ?? false,
                           localUpdatedAt: local?.updatedAt ?? 0, remoteDeleted: remote.deleted, remoteUpdatedAt: remote.updatedAt) else { return false }
        if let local, local == { var r = remote; r.dirty = local.dirty; return r }() {
            if local.dirty { try Self.writeList(db, remote) }
            return false
        }
        try Self.writeList(db, remote)
        return true
    }

    func mergeTask(_ remote: TaskEntity) throws -> Bool {
        let local = try getTask(remote.id)
        guard Self.resolve(exists: local != nil, localDeleted: local?.deleted ?? false, localDirty: local?.dirty ?? false,
                           localUpdatedAt: local?.updatedAt ?? 0, remoteDeleted: remote.deleted, remoteUpdatedAt: remote.updatedAt) else { return false }
        if let local, local == { var r = remote; r.dirty = local.dirty; return r }() {
            if local.dirty { try Self.writeTask(db, remote) }
            return false
        }
        try Self.writeTask(db, remote)
        return true
    }

    func mergeCompletion(_ r: CompletionRow) throws -> Bool {
        let local = try getCompletion(r.habit_id, r.day)
        // A newer local version (pending or already confirmed) is kept.
        if let local, local.updatedAt > r.updated_at { return false }
        try Self.writeCompletion(db, CompletionEntity(habitId: r.habit_id, day: r.day, done: r.done, updatedAt: r.updated_at, dirty: false))
        return local?.done != r.done
    }

    func mergeSetting(_ r: SettingRow) throws -> Bool {
        let value = r.value.text
        let local = try getSetting(r.key)
        if let local, local.updatedAt > r.updated_at { return false }
        try Self.writeSetting(db, SettingEntity(key: r.key, value: value, updatedAt: r.updated_at, dirty: false))
        return local?.value != value
    }
}

/// `server_updated_at` (timestamptz as PostgREST prints it) ↔ microseconds since 1970.
public enum ServerTime {
    /// Parses "2026-10-24T12:00:00.123456+00:00", "… 12:00:00Z", "+05:30", "+05".
    public static func micros(_ s: String) -> Int64? {
        let u = Array(s.utf8)
        guard u.count >= 19 else { return nil }
        func num(_ a: Int, _ n: Int) -> Int? {
            guard a + n <= u.count else { return nil }
            var v = 0
            for i in a..<(a + n) { let c = Int(u[i]) - 48; guard c >= 0, c <= 9 else { return nil }; v = v * 10 + c }
            return v
        }
        guard let y = num(0, 4), let mo = num(5, 2), let d = num(8, 2), let h = num(11, 2), let mi = num(14, 2), let se = num(17, 2) else { return nil }
        var i = 19
        var frac: Int64 = 0
        if i < u.count, u[i] == 46 {
            i += 1
            var digits = 0
            while i < u.count, u[i] >= 48, u[i] <= 57 {
                if digits < 6 { frac = frac * 10 + Int64(u[i] - 48); digits += 1 }
                i += 1
            }
            while digits < 6 { frac *= 10; digits += 1 }
        }
        var offset = 0
        if i < u.count, u[i] == 43 || u[i] == 45 {
            let sign = u[i] == 45 ? -1 : 1
            let oh = num(i + 1, 2) ?? 0
            var om = 0
            if i + 3 < u.count { om = (u[i + 3] == 58 ? num(i + 4, 2) : num(i + 3, 2)) ?? 0 }
            offset = sign * (oh * 3600 + om * 60)
        }
        let days = Int64(Dates.dayNumber(y, mo, d))
        let secs = days * 86400 + Int64(h * 3600 + mi * 60 + se) - Int64(offset)
        return secs * 1_000_000 + frac
    }

    /// ISO 8601 in UTC with microseconds and "Z" (safe in a URL query).
    public static func format(_ micros: Int64) -> String {
        let secs = micros >= 0 ? micros / 1_000_000 : (micros - 999_999) / 1_000_000
        let frac = micros - secs * 1_000_000
        let day = secs >= 0 ? secs / 86400 : (secs - 86399) / 86400
        let rem = secs - day * 86400
        let (y, m, d) = Dates.civil(Int(day))
        return String(format: "%04d-%02d-%02dT%02d:%02d:%02d.%06dZ", y, m, d, Int(rem / 3600), Int(rem % 3600 / 60), Int(rem % 60), Int(frac))
    }
}
