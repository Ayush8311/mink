import CoreGraphics
import Foundation
import MINKCore
import Testing

@Suite struct FocusTests {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    @Test func pomodoroUsesElapsedTimeAndExcludesPauseAndBreak() throws {
        var run = FocusRun(mode: .pomodoro, started: start, options: .init())
        #expect(run.remaining(sinceAnchor: 600) == 900)
        run.pause(sinceAnchor: 600)
        #expect(run.remaining(sinceAnchor: 3600) == 900)
        run.resume(at: start.addingTimeInterval(1800))
        run.pause(sinceAnchor: 1500)
        let session = try #require(run.session(outcome: .completed))
        #expect(session.activeSeconds == 1500)
        #expect(session.intervals.count == 2)
        var rest = FocusRun(mode: .pomodoro, stage: .shortBreak, started: start, options: .init())
        rest.pause(sinceAnchor: 500)
        #expect(rest.accumulated == 300)
        #expect(rest.session(outcome: .completed) == nil)
    }

    @Test func restartReconcilesCountdownAndFlagsLongStopwatchGap() throws {
        var countdown = FocusRun(mode: .pomodoro, started: start, options: .init())
        #expect(countdown.recover(at: start.addingTimeInterval(3000)) == .finished)
        #expect(countdown.session(outcome: .completed)?.activeSeconds == 1500)

        var stopwatch = FocusRun(mode: .stopwatch, started: start, options: .init())
        stopwatch.pause(sinceAnchor: 120)
        stopwatch.resume(at: start.addingTimeInterval(300))
        #expect(stopwatch.recover(at: start.addingTimeInterval(9000)) == .review)
        #expect(stopwatch.accumulated == 120)
        #expect(stopwatch.runningSince == nil)
    }

    @Test func concurrentWorkCountsOnceAndRespectsDayRange() throws {
        var first = FocusRun(mode: .stopwatch, started: start, options: .init())
        var second = FocusRun(mode: .stopwatch, started: start.addingTimeInterval(300), options: .init())
        first.pause(sinceAnchor: 600)
        second.pause(sinceAnchor: 600)
        let sessions = try [#require(first.session(outcome: .saved)), #require(second.session(outcome: .saved))]
        #expect(FocusStatistics.seconds(sessions) == 900)
        let range = DateInterval(start: start.addingTimeInterval(450), duration: 120)
        #expect(FocusStatistics.seconds(sessions, during: range) == 120)
    }

    @Test func recordingIsIdempotentAndAccountScopedAcrossSync() async throws {
        let server = FakeSupabase()
        let first = try Device(server: server), second = try Device(server: server)
        try await first.signIn("a@x.com")
        try await second.signIn("a@x.com")
        #expect(await first.engine.sync() == .done)
        let owner = try #require(try await first.store.meta(MinkStore.metaOwner))
        var stopwatch = FocusRun(mode: .stopwatch, started: start, options: .init())
        stopwatch.pause(sinceAnchor: 360)
        let session = try #require(stopwatch.session(outcome: .saved))
        await #expect(throws: MinkStore.FocusWriteError.accountChanged) {
            try await first.store.recordFocusSession(session, expectedOwner: "another")
        }
        try await first.store.recordFocusSession(session, expectedOwner: owner)
        try await first.store.recordFocusSession(session, expectedOwner: owner)
        #expect(await first.engine.sync() == .done)
        #expect(await second.engine.sync() == .done)
        #expect(try await second.store.snapshot().focusSessions == [session])
    }

    @Test func panelGeometryAnchorsFixedWidthsAndStaysOnSmallScreens() {
        let visible = CGRect(x: -1500, y: 20, width: 1500, height: 900)
        let left = PanelGeometry.frames(in: visible, preferredWidth: 420, margin: 10, right: false)
        let right = PanelGeometry.frames(in: visible, preferredWidth: 920, margin: 10, right: true)
        #expect(left.shown.width == 420 && left.hidden.maxX < visible.minX)
        #expect(right.shown.width == 920 && right.shown.maxX == -10 && right.hidden.minX > visible.maxX)
        let tight = PanelGeometry.frames(in: CGRect(x: 0, y: 0, width: 380, height: 600),
                                         preferredWidth: 420, margin: 10, right: true)
        #expect(tight.shown.width == 360 && tight.shown.minX == 10)
    }
}
