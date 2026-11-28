import Foundation
import Testing
@testable import MINKCore

/// Timings for the work the app does on every change and every sync, on data the size
/// of the Android performance set (12 habits, ~1,000 check-ins, 4 lists, 80 tasks), and
/// on a 10× larger set. Prints the numbers; the limits only catch gross regressions.
@Suite struct PerformanceTests {
    func seed(_ store: MinkStore, scale: Int) async throws {
        for i in 0..<(12 * scale) {
            let h = try await store.addHabit(HabitFields(name: "Habit \(i)", icon: "leaf", emoji: nil, color: "sage", schedule: nil))!
            for d in 0..<90 where (d + i) % 4 != 0 {
                try await store.setCompletion(h, day: Dates.addDays("2026-11-09", -d), done: true)
            }
        }
        var lists: [String] = []
        for i in 0..<4 { lists.append(try await store.addTaskList("List \(i)")!) }
        for i in 0..<(80 * scale) {
            try await store.addTask(id: IDs.new(), TaskFields(name: "Task \(i)", dueDate: i % 3 == 0 ? "2026-11-09" : nil, listId: i % 2 == 0 ? lists[i % 4] : nil))
        }
    }

    func ms(_ start: ContinuousClock.Instant) -> Double {
        let d = ContinuousClock.now - start
        return Double(d.components.seconds) * 1000 + Double(d.components.attoseconds) / 1e15
    }

    @Test(arguments: [1, 10]) func snapshotWriteAndStats(scale: Int) async throws {
        let d = try Device(server: FakeSupabase())
        var t = ContinuousClock.now
        try await seed(d.store, scale: scale)
        let seedMs = ms(t)

        t = ContinuousClock.now
        var snap = Snapshot()
        for _ in 0..<20 { snap = try await d.store.snapshot() }
        let snapshotMs = ms(t) / 20

        let id = snap.tasks[0].id
        t = ContinuousClock.now
        for i in 0..<100 { try await d.store.setTaskCompleted(id, i % 2 == 0) }
        let writeMs = ms(t) / 100

        t = ContinuousClock.now
        _ = Stats.weekComparison(snap.habits, snap.completions, today: "2026-11-09")
        _ = Stats.streakLeaders(snap.habits, snap.completions, today: "2026-11-09")
        let statsMs = ms(t)

        let checkIns = snap.completions.values.reduce(0) { $0 + $1.count }
        print(String(format: "[perf ×%d] %d habits, %d check-ins, %d tasks — seed %.0f ms, snapshot %.2f ms, one write %.3f ms, week+streak stats %.2f ms",
                     scale, snap.habits.count, checkIns, snap.tasks.count, seedMs, snapshotMs, writeMs, statsMs))
        #expect(snapshotMs < 250 * Double(scale))
        #expect(writeMs < 20)
    }

    @Test func heatmapAndCommandRankingFixtureCost() {
        let habits = (0..<120).map { index in
            var habit = Habit(id: "h\(index)", name: "Habit \(index)", icon: "leaf", emoji: nil, color: "sage",
                              createdOn: "2026-01-01", schedule: [1, 3, 5], position: Double(index))
            habit.exceptions = .init(skips: ["2026-10-14": .init()], pauses: [.init(start: "2026-06-01", resume: "2026-06-08")])
            return habit
        }
        let days = HabitHeatmap.days(period: .calendarYear, year: 2026, today: "2026-12-31")
        let start = ContinuousClock.now
        let heatmap = HabitHeatmap.series(habits: habits, completions: [:], selected: nil, today: "2026-12-31", days: days)
        let heatmapCost = ms(start)
        let query = CommandSearch("report 7")
        let searchStart = ContinuousClock.now
        let matches = (0..<800).compactMap { index in
            query.score(title: "Item \(index)", keywords: "College report")
        }
        print(String(format: "[perf phase 3] yearly heatmap across 120 habits %.2f ms, ranking 800 items %.2f ms",
                     heatmapCost, ms(searchStart)))
        #expect(heatmap.count == 365 && !matches.isEmpty)
    }

    @Test func fullSyncThroughput() async throws {
        let server = FakeSupabase()
        let a = try Device(server: server), b = try Device(server: server)
        try await a.signIn("a@x.com"); try await b.signIn("a@x.com")
        try await seed(a.store, scale: 1)
        var t = ContinuousClock.now
        #expect(await a.engine.sync() == .done)
        let pushMs = ms(t)
        t = ContinuousClock.now
        #expect(await b.engine.sync(full: true) == .done)
        let pullMs = ms(t)
        t = ContinuousClock.now
        #expect(await b.engine.sync() == .done)
        let idleMs = ms(t)
        let rows = await server.count("habit_completions") + server.count("tasks") + server.count("habits") + server.count("task_lists")
        print(String(format: "[perf sync] %d rows — first push %.0f ms, full pull into empty device %.0f ms, no-change sync %.1f ms (fake in-process server, so this is client cost only)",
                     rows, pushMs, pullMs, idleMs))
    }
}
