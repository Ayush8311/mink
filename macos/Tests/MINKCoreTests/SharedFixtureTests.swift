import Foundation
import Testing
@testable import MINKCore

/// The shared rule cases (shared/fixtures/rules.json) that the web, Windows and Linux test suites
/// also run, so every client is checked against the same expectations. Read straight from the
/// repository (no bundle resource), so Package.swift doesn't change.
@Suite struct SharedFixtureTests {
    // Read-only after loading, so sharing it across test tasks is safe.
    nonisolated(unsafe) static let f: [String: Any] = {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../shared/fixtures/rules.json").standardizedFileURL
        return (try? JSONSerialization.jsonObject(with: Data(contentsOf: url))) as? [String: Any] ?? [:]
    }()

    func a(_ k: String) -> [Any] { Self.f[k] as? [Any] ?? [] }
    func s(_ v: Any?) -> String? { v as? String }
    func i(_ v: Any?) -> Int { (v as? NSNumber)?.intValue ?? 0 }
    func ints(_ v: Any?) -> [Int]? { (v as? [Any])?.map { i($0) } }
    func strs(_ v: Any?) -> [String] { (v as? [Any])?.compactMap { $0 as? String } ?? [] }
    func task(_ d: [String: Any]) -> TaskItem {
        TaskItem(id: IDs.new(), listId: s(d["list"]), name: s(d["name"]) ?? "T", notes: "", dueDate: s(d["due"]), dueTime: s(d["time"]),
                 priority: nil, completedAt: (d["done"] as? Bool) == true ? 1 : nil, createdAt: 0, position: (d["position"] as? NSNumber)?.doubleValue ?? 0)
    }
    func habit(_ d: [String: Any]) -> Habit {
        Habit(id: s(d["id"]) ?? "h", name: s(d["name"]) ?? "Read", icon: "book", emoji: nil, color: "sage", createdOn: s(d["createdOn"]), schedule: ints(d["schedule"]), position: 0)
    }

    @Test func fixtureLoads() { #expect(!Self.f.isEmpty) }

    @Test func dates() {
        for case let c as [Any] in a("weekday") { #expect(Dates.weekday(s(c[0])!) == i(c[1])) }
        for case let c as [Any] in a("addDays") { #expect(Dates.addDays(s(c[0])!, i(c[1])) == s(c[2])) }
        for case let c as [Any] in a("weekStart") { #expect(Dates.weekStart(s(c[0])!) == s(c[1])) }
        for case let c as [Any] in a("shiftMonth") { #expect(Dates.shiftMonth(s(c[0])!, i(c[1])) == s(c[2])) }
        for case let c as [Any] in a("monthLength") { #expect(Dates.monthDays(s(c[0])!).count == i(c[1])) }
        for case let c as [Any] in a("isDateKey") { #expect(Dates.isDateKey(s(c[0])) == (c[1] as? Bool)) }
        let due = Self.f["formatDueDate"] as? [String: Any] ?? [:]
        for case let c as [Any] in due["cases"] as? [Any] ?? [] { #expect(Dates.formatDueDate(s(c[0])!, today: s(due["today"])!) == s(c[1])) }
        for case let c as [Any] in a("formatWeekRange") { #expect(Dates.formatWeekRange(s(c[0])!) == s(c[1])) }
        for case let c as [Any] in a("formatFullDate") { #expect(Dates.formatFullDate(s(c[0])!) == s(c[1])) }
    }

    @Test func tasks() {
        for case let c as [Any] in a("isTime") { #expect(TaskRules.isTime(s(c[0])) == (c[1] as? Bool)) }
        for case let c as [Any] in a("formatTime") { #expect(TaskRules.formatTime(s(c[0])!) == s(c[1])) }
        for case let c as [String: Any] in a("overdue") {
            #expect(TaskRules.isOverdue(task(c), today: s(c["today"])!, nowClock: s(c["now"])!) == (c["expected"] as? Bool))
        }
        for case let c as [String: Any] in a("listNames") {
            #expect(TaskRules.validateListName(s(c["name"])!, existingLower: Set(strs(c["existing"]))) == s(c["expected"]))
        }
    }

    @Test func habitStats() {
        for case let c as [Any] in a("scheduleDescribe") { #expect(Schedule.describe(ints(c[0])) == s(c[1])) }
        for case let c as [String: Any] in a("currentStreak") {
            #expect(Stats.currentStreak(Set(strs(c["record"])), today: s(c["today"])!, schedule: ints(c["schedule"])) == i(c["expected"]))
        }
        for case let c as [String: Any] in a("bestStreak") { #expect(Stats.bestStreak(Set(strs(c["record"])), schedule: ints(c["schedule"])) == i(c["expected"])) }
        for case let c as [String: Any] in a("habitProgress") {
            let p = Stats.habitProgress(habit(c["habit"] as! [String: Any]), ["h": Set(strs(c["completions"]))], Dates.range(s(c["from"])!, s(c["to"])!))
            #expect(p == HabitProgress(i(c["done"]), i(c["total"])))
        }
        for case let c as [Any] in a("toPercent") { #expect(Stats.toPercent((c[0] as? NSNumber)?.doubleValue) == (c[1] as? NSNumber)?.intValue) }
        for case let c as [String: Any] in a("insightsToday") {
            let habits = (c["habits"] as? [[String: Any]] ?? []).map(habit)
            var comp: Completions = [:]
            for (id, days) in c["completions"] as? [String: Any] ?? [:] { comp[id] = Set(strs(days)) }
            let today = s(c["today"])!
            #expect(Insights.today(habits, comp, today: today, week: Stats.weekComparison(habits, comp, today: today)) == s(c["expected"]))
        }
    }

    @Test func calendarAndMerge() {
        let sum = Self.f["calendarSummary"] as? [String: Any] ?? [:]
        let today = s(sum["today"])!
        let all = (sum["tasks"] as? [[String: Any]] ?? []).map(task)
        let r = TaskCalendar.summary(all, range: Dates.monthDays(today), today: today, nowClock: s(sum["now"])!)
        #expect(r.completed == i(sum["completed"]) && r.pending == i(sum["pending"]) && r.overdue == i(sum["overdue"]))
        #expect(r.upcoming.map(\.name) == strs(sum["upcoming"]))
        for case let c as [Any] in (Self.f["mergeResolve"] as? [String: Any])?["cases"] as? [Any] ?? [] {
            let b = { (k: Int) in c[k] as? Bool ?? false }
            #expect(MinkStore.resolve(exists: b(0), localDeleted: b(1), localDirty: b(2), localUpdatedAt: Int64(i(c[3])), remoteDeleted: b(4), remoteUpdatedAt: Int64(i(c[5]))) == b(6))
        }
    }
}
