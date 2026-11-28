import AppKit
import MINKCore
import Observation
import UserNotifications

/// Device-local running timer. SwiftUI and the menu bar read the same monotonic
/// anchor, and only lifecycle transitions publish observable state.
@MainActor @Observable
final class FocusManager {
    private struct DeviceState: Codable {
        var run: FocusRun?
        var next: FocusStage?
        var completed = 0
        var pending: [FocusSession] = []
        var interrupted = false
    }

    private struct Account: Equatable {
        let owner: String?
        var key: String { "focus.active." + (owner ?? "local") }
    }

    private var state = DeviceState()
    private var account: Account?
    private(set) var writeFailed = false
    private let prefs: Preferences
    private let store: MinkStore?
    @ObservationIgnored private var anchor: ContinuousClock.Instant?
    @ObservationIgnored private var expiry: Task<Void, Never>?
    @ObservationIgnored private var writing: Task<Void, Never>?
    @ObservationIgnored private var lifeObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var pausedForSleep = false

    init(prefs: Preferences, store: MinkStore?) {
        self.prefs = prefs
        self.store = store
    }

    var active: FocusRun? { state.run }
    var suggested: FocusStage? { state.next }
    var interrupted: Bool { state.interrupted }
    var cycleNumber: Int { state.completed % prefs.focusOptions.normalized().sessionsBeforeLongBreak + 1 }
    var canStart: Bool { account != nil && active == nil }
    var isRunning: Bool { active?.runningSince != nil }
    var options: FocusOptions { prefs.focusOptions.normalized() }

    func startObserving() {
        guard !Config.isPreview else { return }
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification] {
            lifeObservers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    if name == NSWorkspace.willSleepNotification { self?.willSleep() }
                    else { self?.didWake() }
                }
            })
        }
    }

    func useAccount(_ owner: String?, available: Bool) {
        let next = available ? Account(owner: owner) : nil
        guard next != account else { drain(); return }
        checkpointRunning()
        persist()
        expiry?.cancel()
        writing?.cancel()
        writing = nil
        anchor = nil
        pausedForSleep = false
        writeFailed = false
        state = DeviceState()
        account = next
        if let next, let data = prefs.d.data(forKey: next.key),
           let decoded = try? JSONDecoder().decode(DeviceState.self, from: data) {
            state = decoded
            recover()
        }
        drain()
    }

    func start(_ mode: FocusMode, stage: FocusStage = .focus, association: FocusAssociation? = nil) {
        guard canStart else { return }
        let actualStage = mode == .stopwatch ? .focus : stage
        state.run = FocusRun(mode: mode, stage: actualStage, association: association, started: .now, options: options)
        state.next = nil
        state.interrupted = false
        anchor = .now
        persist()
        scheduleExpiry()
    }

    func pause() {
        guard isRunning else { return }
        pausedForSleep = false
        checkpointRunning()
        expiry?.cancel()
        persist()
    }

    func resume() {
        guard state.run != nil, !isRunning else { return }
        state.run?.resume(at: .now)
        state.interrupted = false
        anchor = .now
        persist()
        scheduleExpiry()
    }

    func stop(save: Bool = false) {
        guard active != nil else { return }
        checkpointRunning()
        if save, let session = state.run?.session(outcome: interrupted ? .interrupted : .saved) {
            state.pending.append(session)
        }
        expiry?.cancel()
        state.run = nil
        state.interrupted = false
        pausedForSleep = false
        persist()
        drain()
    }

    func reset() {
        guard let current = state.run else { return }
        stop()
        start(current.mode, stage: current.stage, association: current.association)
    }

    func skipBreak() {
        if let active, active.stage != .focus { stop() }
        guard active == nil else { return }
        state.next = .focus
        persist()
    }

    func displaySeconds() -> TimeInterval {
        guard let active else { return 0 }
        let delta = secondsSinceAnchor()
        return active.remaining(sinceAnchor: delta).map(ceil) ?? active.elapsed(sinceAnchor: delta)
    }

    func progress() -> Double? {
        guard let active, let limit = active.limit, limit > 0 else { return nil }
        return active.elapsed(sinceAnchor: secondsSinceAnchor()) / limit
    }

    var hasPendingWrite: Bool { !state.pending.isEmpty }

    func retryHistory() { drain() }

    private func secondsSinceAnchor() -> TimeInterval {
        guard let anchor else { return 0 }
        let components = anchor.duration(to: .now).components
        return Double(components.seconds) + Double(components.attoseconds) / 1e18
    }

    private func checkpointRunning() {
        guard isRunning else { return }
        let elapsed = secondsSinceAnchor()
        state.run?.pause(sinceAnchor: elapsed)
        anchor = nil
    }

    private func recover() {
        guard var run = state.run else { return }
        let outcome = run.recover(at: .now)
        state.run = run
        switch outcome {
        case .paused: break
        case .review:
            state.interrupted = true
            persist()
        case .finished: finish()
        case .resumed:
            anchor = .now
            persist()
            scheduleExpiry()
        }
    }

    private func willSleep() {
        guard !options.countSleep && isRunning else { return }
        pause()
        pausedForSleep = true
    }

    private func didWake() {
        if pausedForSleep { pausedForSleep = false; resume() }
        else { scheduleExpiry() }
    }

    private func scheduleExpiry() {
        expiry?.cancel()
        guard let run = state.run, isRunning, let remaining = run.remaining(sinceAnchor: secondsSinceAnchor()) else { return }
        if remaining <= 0 { finish(); return }
        expiry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(remaining))
            guard !Task.isCancelled, let self, self.state.run?.id == run.id, self.isRunning else { return }
            self.scheduleExpiry()
        }
    }

    private func finish() {
        checkpointRunning()
        guard let current = state.run else { return }
        if let session = current.session(outcome: .completed) {
            state.pending.append(session)
            state.completed += 1
            state.next = state.completed % options.sessionsBeforeLongBreak == 0 ? .longBreak : .shortBreak
        } else {
            state.next = .focus
        }
        state.run = nil
        state.interrupted = false
        expiry?.cancel()
        persist()
        drain()
        notify(current.stage)
    }

    private func persist() {
        guard let account, !Config.isPreview else { return }
        if let data = try? JSONEncoder().encode(state) { prefs.d.set(data, forKey: account.key) }
    }

    private func drain() {
        guard writing == nil, let account, let store, !state.pending.isEmpty else { return }
        writing = Task {
            while self.account == account, let pending = state.pending.first, !Task.isCancelled {
                do {
                    try await store.recordFocusSession(pending, expectedOwner: account.owner)
                } catch {
                    if self.account == account { writeFailed = true }
                    break
                }
                guard self.account == account, !Task.isCancelled else { return }
                state.pending.removeFirst()
                writeFailed = false
                persist()
            }
            if !Task.isCancelled { writing = nil }
        }
    }

    private func notify(_ stage: FocusStage) {
        guard options.notifyOnCompletion, !Config.isPreview else { return }
        Task {
            let center = UNUserNotificationCenter.current()
            let auth = await center.notificationSettings().authorizationStatus
            guard auth == .authorized || auth == .provisional else { return }
            let content = UNMutableNotificationContent()
            content.title = stage == .focus ? "Focus session complete" : "Break complete"
            content.sound = .default
            try? await center.add(UNNotificationRequest(identifier: "mink.focus." + UUID().uuidString, content: content, trigger: nil))
        }
    }
}
