import Foundation
import SQLite3

public struct SQLiteError: Error, CustomStringConvertible {
    public let code: Int32
    public let message: String
    public var description: String { "SQLite \(code): \(message)" }
}

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// A deliberately small wrapper over the system SQLite library. Not thread-safe:
/// it is owned by the `MinkStore` actor, which serialises every use.
final class SQLiteDB {
    private var handle: OpaquePointer?
    private var cache: [String: OpaquePointer] = [:]

    init(path: String) throws {
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_NOMUTEX
        guard sqlite3_open_v2(path, &handle, flags, nil) == SQLITE_OK else {
            let msg = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "open failed"
            sqlite3_close(handle)
            throw SQLiteError(code: -1, message: msg)
        }
        try exec("PRAGMA journal_mode = WAL")
        try exec("PRAGMA synchronous = NORMAL")
        try exec("PRAGMA foreign_keys = OFF")
    }

    deinit {
        for s in cache.values { sqlite3_finalize(s) }
        sqlite3_close(handle)
    }

    private func error() -> SQLiteError {
        SQLiteError(code: sqlite3_errcode(handle), message: String(cString: sqlite3_errmsg(handle)))
    }

    func exec(_ sql: String) throws {
        guard sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK else { throw error() }
    }

    var userVersion: Int {
        get { (try? query("PRAGMA user_version") { $0.int(0) }.first) ?? 0 }
        set { try? exec("PRAGMA user_version = \(newValue)") }
    }

    private func statement(_ sql: String) throws -> OpaquePointer {
        if let s = cache[sql] {
            sqlite3_reset(s)
            sqlite3_clear_bindings(s)
            return s
        }
        var s: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &s, nil) == SQLITE_OK, let s else { throw error() }
        cache[sql] = s
        return s
    }

    private func bind(_ s: OpaquePointer, _ values: [SQLValue]) {
        for (i, v) in values.enumerated() {
            let idx = Int32(i + 1)
            switch v {
            case .null: sqlite3_bind_null(s, idx)
            case .int(let x): sqlite3_bind_int64(s, idx, x)
            case .real(let x): sqlite3_bind_double(s, idx, x)
            case .text(let x): sqlite3_bind_text(s, idx, x, -1, SQLITE_TRANSIENT)
            }
        }
    }

    @discardableResult
    func run(_ sql: String, _ values: SQLValue...) throws -> Int {
        let s = try statement(sql)
        bind(s, values)
        let rc = sqlite3_step(s)
        sqlite3_reset(s)
        guard rc == SQLITE_DONE || rc == SQLITE_ROW else { throw error() }
        return Int(sqlite3_changes(handle))
    }

    func query<T>(_ sql: String, _ values: SQLValue..., map: (Row) -> T) throws -> [T] {
        let s = try statement(sql)
        bind(s, values)
        var out: [T] = []
        while true {
            let rc = sqlite3_step(s)
            if rc == SQLITE_ROW { out.append(map(Row(s: s))) }
            else if rc == SQLITE_DONE { break }
            else { sqlite3_reset(s); throw error() }
        }
        sqlite3_reset(s)
        return out
    }

    /// Runs `body` in one transaction; rolls back on error. Nested calls join the outer one.
    func transaction<T>(_ body: () throws -> T) throws -> T {
        if sqlite3_get_autocommit(handle) == 0 { return try body() }
        try exec("BEGIN IMMEDIATE")
        do {
            let r = try body()
            try exec("COMMIT")
            return r
        } catch {
            try? exec("ROLLBACK")
            throw error
        }
    }

    struct Row {
        let s: OpaquePointer
        func isNull(_ i: Int32) -> Bool { sqlite3_column_type(s, i) == SQLITE_NULL }
        func int(_ i: Int32) -> Int { Int(sqlite3_column_int64(s, i)) }
        func int64(_ i: Int32) -> Int64 { sqlite3_column_int64(s, i) }
        func int64OrNil(_ i: Int32) -> Int64? { isNull(i) ? nil : int64(i) }
        func double(_ i: Int32) -> Double { sqlite3_column_double(s, i) }
        func bool(_ i: Int32) -> Bool { sqlite3_column_int(s, i) != 0 }
        func text(_ i: Int32) -> String { sqlite3_column_text(s, i).map { String(cString: $0) } ?? "" }
        func textOrNil(_ i: Int32) -> String? { isNull(i) ? nil : text(i) }
    }
}

enum SQLValue {
    case null, int(Int64), real(Double), text(String)

    static func of(_ s: String?) -> SQLValue { s.map { .text($0) } ?? .null }
    static func of(_ i: Int64?) -> SQLValue { i.map { .int($0) } ?? .null }
    static func of(_ b: Bool) -> SQLValue { .int(b ? 1 : 0) }
}
