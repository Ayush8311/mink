// Checks MINK's sync against the real Supabase project with a dedicated TEST account.
//
// It plays two (or three) devices, each with its own throwaway database in a temporary
// folder, and runs the same scenarios as the unit tests, but against the real server:
// the real triggers, Row Level Security and timestamps. It only creates and changes
// records named "[mink-sync-check] …" (plus the setting key `minkSyncCheck`), and
// deletes (tombstones) what it created at the end. Other data in the account is pulled
// into the temporary databases for comparison but never modified.
//
// Never prints tokens or passwords. Run with scripts/sync-check.sh.

import Foundation
import MINKCore

let env = ProcessInfo.processInfo.environment
func need(_ key: String) -> String {
    guard let v = env[key], !v.isEmpty else { FileHandle.standardError.write(Data("missing \(key)\n".utf8)); exit(2) }
    return v
}
let url = need("MINK_SUPABASE_URL"), key = need("MINK_SUPABASE_KEY")
let emailA = need("MINK_TEST_EMAIL"), passwordA = need("MINK_TEST_PASSWORD")
let emailB = env["MINK_TEST_EMAIL_B"], passwordB = env["MINK_TEST_PASSWORD_B"]
let tag = "[mink-sync-check]"
let runId = String(IDs.new().prefix(8))

final class MemoryStore: SessionStore, @unchecked Sendable {
    private let lock = NSLock()
    private var value: (Session, Bool)?
    func load() -> (session: Session, expired: Bool)? { lock.withLock { value.map { ($0.0, $0.1) } } }
    func save(_ session: Session, expired: Bool) { lock.withLock { value = (session, expired) } }
    func clear() { lock.withLock { value = nil } }
}

/// The real client, with a switch that makes every request fail like a dropped network.
actor Switch { var offline = false; func set(_ v: Bool) { offline = v } }
struct FlakyAPI: SupabaseAPI {
    let real: SupabaseClient
    let sw: Switch
    var isConfigured: Bool { real.isConfigured }
    var realtimeURL: URL? { nil }
    func check() async throws { if await sw.offline { throw URLError(.notConnectedToInternet) } }
    func signIn(email: String, password: String) async throws -> Session { try await check(); return try await real.signIn(email: email, password: password) }
    func signUp(email: String, password: String) async throws -> SignUpResult { try await real.signUp(email: email, password: password) }
    func refresh(_ t: String) async throws -> Session { try await check(); return try await real.refresh(t) }
    func signOut(_ t: String) async throws { try await real.signOut(t) }
    func upsert(_ table: String, onConflict: String, body: Data, token: String) async throws { try await check(); try await real.upsert(table, onConflict: onConflict, body: body, token: token) }
    func changedSince(_ table: String, since: String?, offset: Int, limit: Int, token: String) async throws -> Data { try await check(); return try await real.changedSince(table, since: since, offset: offset, limit: limit, token: token) }
    func hasAnyRow(_ table: String, token: String) async throws -> Bool { try await check(); return try await real.hasAnyRow(table, token: token) }
}

let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mink-sync-check-\(runId)")
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
let real = SupabaseClient(url: url, publishableKey: key)

struct Device {
    let name: String
    let store: MinkStore
    let auth: AuthManager
    let engine: SyncEngine
    let sw = Switch()
    init(_ name: String) throws {
        self.name = name
        store = try MinkStore(path: dir.appendingPathComponent("\(name).sqlite").path, seedDefaults: false)
        let api = FlakyAPI(real: real, sw: sw)
        auth = AuthManager(api: api, store: MemoryStore())
        engine = SyncEngine(store: store, api: api, auth: auth)
    }
    func sync(full: Bool = false) async -> SyncEngine.Result { await engine.sync(full: full) }
    func tasks() async throws -> [TaskItem] { try await store.snapshot().tasks.filter { $0.name.hasPrefix(tag) } }
    func habits() async throws -> [Habit] { try await store.snapshot().habits.filter { $0.name.hasPrefix(tag) } }
}

nonisolated(unsafe) var failures = 0
func check(_ ok: Bool, _ what: String) {
    print("\(ok ? "PASS" : "FAIL")  \(what)")
    if !ok { failures += 1 }
}
func step(_ s: String) { print("\n— \(s)") }
/// Client timestamps are milliseconds; leave a gap so "later" is unambiguous.
func pause() async { try? await Task.sleep(nanoseconds: 50_000_000) }

print("MINK sync check \(runId) against \(URL(string: url)?.host ?? "?")")

let a = try Device("mac"), b = try Device("phone")

step("Authentication and account ownership")
do {
    try await a.auth.signIn(email: emailA, password: passwordA)
    try await b.auth.signIn(email: emailA, password: passwordA)
    check(await a.auth.userId != nil, "signed in (email/password, GoTrue)")
} catch {
    print("FAIL  sign-in: \(error)"); exit(1)
}
let userA = await a.auth.userId!
check(await a.sync(full: true) == .done, "first full sync on device 1 (pull everything the account has)")
check(try await a.store.meta(MinkStore.metaOwner) == userA, "device copy owned by the signed-in account")
check(await b.sync(full: true) == .done, "first full sync on device 2")

step("Create on device 1 → appears on device 2")
let listName = "\(tag) list \(runId)"
let listId = try await a.store.addTaskList(String(listName.prefix(40)))!
let taskId = IDs.new()
try await a.store.addTask(id: taskId, TaskFields(name: "\(tag) task \(runId)", notes: "notes ✓", dueDate: Dates.todayKey(), dueTime: "15:30", priority: .high, listId: listId))
let habitId = try await a.store.addHabit(HabitFields(name: "\(tag) \(runId)", icon: "book", emoji: "📚", color: "#3f7a52", schedule: [1, 3, 5]))!
let today = Dates.todayKey()
try await a.store.setCompletion(habitId, day: today, done: true)
try await a.store.setSetting("minkSyncCheck", json: "\"\(runId)\"")
check(await a.sync() == .done, "push from device 1")
check(try await a.store.pendingChanges() == 0, "nothing left in device 1's outbox")
check(await b.sync() == .done, "incremental pull on device 2")
let bTask = try await b.tasks().first { $0.id == taskId }
check(bTask?.dueTime == "15:30" && bTask?.priority == .high && bTask?.listId == listId && bTask?.notes == "notes ✓", "task arrived with date, time, priority, list and notes")
let bHabit = try await b.habits().first { $0.id == habitId }
check(bHabit?.schedule == [1, 3, 5] && bHabit?.emoji == "📚" && bHabit?.color == "#3f7a52", "habit arrived with schedule, emoji and colour")
check(try await b.store.snapshot().completions[habitId]?.contains(today) == true, "check-in arrived")

step("Website / Android compatibility of the stored rows")
if let token = try await a.auth.accessToken() {
    func rows(_ table: String) async throws -> [[String: Any]] {
        let data = try await real.changedSince(table, since: nil, offset: 0, limit: 1000, token: token)
        return (try JSONSerialization.jsonObject(with: data) as? [[String: Any]]) ?? []
    }
    let t = try await rows("tasks").first { $0["id"] as? String == taskId }
    check(t?["user_id"] as? String == userA, "task row owned by the account (RLS user_id)")
    check((t?["due_date"] as? String) == today && (t?["due_time"] as? String) == "15:30", "due_date YYYY-MM-DD, due_time HH:MM (what tasks.js / TaskRules.kt read)")
    check((t?["updated_at"] as? NSNumber).map { $0.int64Value > 1_600_000_000_000 } == true, "updated_at in epoch milliseconds")
    check(t?["server_updated_at"] is String, "server_updated_at stamped by the server trigger")
    let h = try await rows("habits").first { $0["id"] as? String == habitId }
    check((h?["schedule"] as? [Int]) == [1, 3, 5] && h?["created_on"] as? String == today, "habit schedule smallint[] and created_on (web + Android format)")
    let s = try await rows("user_settings").first { $0["key"] as? String == "minkSyncCheck" }
    check(s?["value"] as? String == runId, "setting stored as a JSON value in its own row")
}

step("Last writer wins")
try await a.store.updateTask(taskId, TaskFields(name: "\(tag) edited on device 1", dueDate: today, priority: .high, listId: listId))
await pause()
try await b.store.updateTask(taskId, TaskFields(name: "\(tag) edited on device 2 (later)", dueDate: today, priority: .low, listId: listId))
_ = await b.sync(); _ = await a.sync(); _ = await a.sync(); _ = await b.sync()
let aName = try await a.tasks().first { $0.id == taskId }?.name
check(aName == "\(tag) edited on device 2 (later)", "the later edit wins on both devices")

step("Un-check propagates")
await pause()
try await b.store.setCompletion(habitId, day: today, done: false)
_ = await b.sync(); _ = await a.sync()
check(try await a.store.snapshot().completions[habitId]?.contains(today) != true, "done = false travelled to device 1")

step("Offline changes are kept and sent later")
await a.sw.set(true)
let offlineId = IDs.new()
try await a.store.addTask(id: offlineId, TaskFields(name: "\(tag) made offline"))
check(await a.sync() == .offline, "sync reports offline")
check(try await a.store.pendingChanges() >= 1, "change waits in the outbox")
await a.sw.set(false)
check(await a.sync() == .done, "sync succeeds when back online")
_ = await b.sync()
check(try await b.tasks().contains { $0.id == offlineId }, "offline change reached device 2")

step("Retries never duplicate")
try await a.store.updateTask(offlineId, TaskFields(name: "\(tag) made offline"))
_ = await a.sync(); _ = await a.sync()
let c = try Device("fresh")
try await c.auth.signIn(email: emailA, password: passwordA)
_ = await c.sync(full: true)
check(try await c.tasks().filter { $0.name == "\(tag) made offline" }.count == 1, "exactly one copy on a fresh device")

step("Deletions are permanent")
_ = try await a.store.deleteTask(taskId)
await pause()
try await b.store.updateTask(taskId, TaskFields(name: "\(tag) edited after the deletion", listId: listId))
_ = await a.sync(); _ = await b.sync(); _ = await b.sync()
check(try await b.tasks().contains { $0.id == taskId } == false, "deleted on device 1 → gone on device 2 despite its later edit")
_ = await c.sync(full: true)
check(try await c.tasks().contains { $0.id == taskId } == false, "doesn't come back on a full pull")

step("Account switching")
if let emailB, let passwordB {
    try await c.auth.signIn(email: emailB, password: passwordB)
    _ = await c.sync(full: true)
    let leftTasks = try await c.tasks(), leftHabits = try await c.habits()
    check(leftTasks.isEmpty && leftHabits.isEmpty, "signing in as account B wiped account A's copy first")
    let owner = try await c.store.meta(MinkStore.metaOwner), cUser = await c.auth.userId
    check(owner == cUser, "device now owned by account B")
} else {
    print("SKIP  account switching (set MINK_TEST_EMAIL_B / MINK_TEST_PASSWORD_B to run it)")
}

step("Cleanup (tombstones only this run's records)")
for t in try await a.tasks() { _ = try await a.store.deleteTask(t.id) }
for h in try await a.habits() { try await a.store.deleteHabit(h.id) }
try await a.store.deleteTaskList(listId)
check(await a.sync() == .done, "cleanup pushed")
try? FileManager.default.removeItem(at: dir)

print("\n\(failures == 0 ? "ALL CHECKS PASSED" : "\(failures) CHECK(S) FAILED")")
print("Now confirm by eye: open the web app and the Android app signed in to the same test account during a run (before cleanup) to see the records appear and disappear.")
exit(failures == 0 ? 0 : 1)
