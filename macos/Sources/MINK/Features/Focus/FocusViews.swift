import MINKCore
import SwiftUI

struct FocusModule: View {
    @Environment(AppModel.self) private var model
    @Environment(\.calendarComposerTarget) private var target
    @State private var mode = FocusMode.pomodoro
    @State private var askStop = false

    private var focus: FocusManager { model.focus }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Focus").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Button("History") { model.focusHistoryTarget = target }.buttonStyle(.borderless)
            }
            if let active = focus.active {
                timer(active)
            } else {
                FeatureGuideBanner(guide: .focus)
                ready
            }
            let interval = CalendarOccurrence.range(model.today, through: model.today)
            let seconds = model.recordedFocus(during: interval)
            let goal = focus.options.dailyGoal
            LabeledContent("Recorded today", value: Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)))
                .font(.caption)
            if goal > 0 {
                ProgressView(value: min(1, seconds / Double(goal * 60))) {
                    Text("Daily goal: \(goal) min").font(.caption)
                }
            }
            if focus.writeFailed {
                Button("Retry Saving Focus History") { focus.retryHistory() }.buttonStyle(.borderless)
            }
        }
        .padding(12)
        .background(Mink.card, in: RoundedRectangle(cornerRadius: 10))
        .onAppear { mode = focus.options.preferredMode }
        .confirmationDialog("Stop Focus Session?", isPresented: $askStop) {
            if focus.active?.stage == .focus {
                Button("Save Recorded Time") { focus.stop(save: true) }
            }
            Button("Discard Session", role: .destructive) { focus.stop() }
            Button("Keep Session", role: .cancel) {}
        } message: {
            Text("Pause to continue later, or stop to finish this session.")
        }
    }

    private var ready: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Timer", selection: $mode) {
                ForEach(FocusMode.allCases) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented)
            if mode == .pomodoro, let next = focus.suggested, next != .focus {
                HStack {
                    Button("Start " + next.label) { focus.start(.pomodoro, stage: next) }.buttonStyle(.borderedProminent)
                    Button("Skip Break") { focus.skipBreak() }.buttonStyle(.borderless)
                }
            } else {
                Button(mode == .pomodoro ? "Start Focus" : "Start Stopwatch") { model.startFocus(mode) }
                    .buttonStyle(.borderedProminent)
                    .disabled(!focus.canStart)
            }
        }
    }

    private func timer(_ active: FocusRun) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Label(active.association?.taskName ?? (active.mode == .stopwatch ? "Independent stopwatch" : active.stage.label),
                  systemImage: active.stage == .focus ? "timer" : "cup.and.saucer")
                .font(.subheadline.weight(.medium)).lineLimit(1)
            if let association = active.association {
                Text(association.listName).font(.caption).foregroundStyle(.secondary)
            }
            if active.mode == .pomodoro && active.stage == .focus {
                Text("Session \(focus.cycleNumber) of \(focus.options.sessionsBeforeLongBreak)").font(.caption).foregroundStyle(.secondary)
            }
            if focus.interrupted {
                Text("Review this interrupted session. Resume from saved time or stop to save or discard it.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            FocusReadout(showProgress: true)
            HStack {
                Button(focus.isRunning ? "Pause" : "Resume") {
                    if focus.isRunning { focus.pause() } else { focus.resume() }
                }.buttonStyle(.borderedProminent)
                Button("Stop") { askStop = true }.buttonStyle(.bordered)
                Menu {
                    Button("Reset Timer") { focus.reset() }
                    if active.stage != .focus { Button("Skip Break") { focus.skipBreak() } }
                    Button(model.prefs.showFocusMiniTimer ? "Hide Mini-Timer" : "Show Mini-Timer") {
                        model.prefs.showFocusMiniTimer.toggle()
                    }
                } label: { Image(systemName: "ellipsis.circle") }
                .menuStyle(.borderlessButton).accessibilityLabel("Focus options")
            }
        }
    }
}

struct FocusReadout: View {
    @Environment(AppModel.self) private var model
    var showProgress = false
    var compact = false

    var body: some View {
        SwiftUI.TimelineView(.periodic(from: .now, by: 1)) { _ in
            let focus = model.focus
            VStack(alignment: .leading, spacing: 4) {
                Text(FocusStatistics.clock(focus.displaySeconds()))
                    .font(compact ? .headline.monospacedDigit() : .title2.monospacedDigit().weight(.semibold))
                    .accessibilityLabel(focus.isRunning ? "Running" : "Paused")
                    .accessibilityValue(FocusStatistics.clock(focus.displaySeconds()))
                if showProgress, let progress = focus.progress() { ProgressView(value: progress).labelsHidden() }
            }
        }
    }
}

struct FocusTaskActions: View {
    @Environment(AppModel.self) private var model
    let task: TaskItem

    var body: some View {
        if model.focus.canStart && !task.isDone {
            Menu("Start Focus") {
                Button("Pomodoro") { model.startFocus(.pomodoro, task: task) }
                Button("Stopwatch") { model.startFocus(.stopwatch, task: task) }
            }
        }
    }
}

struct FocusHistoryPresentation: ViewModifier {
    @Environment(AppModel.self) private var model
    let target: ComposerRequest.Target

    func body(content: Content) -> some View {
        content.sheet(isPresented: Binding(
            get: { model.focusHistoryTarget == target },
            set: { if !$0 && model.focusHistoryTarget == target { model.focusHistoryTarget = nil } }
        )) { FocusHistoryView().environment(model) }
    }
}

private struct FocusHistoryView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let sessions = model.searchHasCurrentAccountData ? model.focusSessions : []
        let today = CalendarOccurrence.range(model.today, through: model.today)
        let week = CalendarOccurrence.range(Dates.weekStart(model.today), through: model.today)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Focus History").font(.headline)
                Spacer()
                Button("Done") { model.focusHistoryTarget = nil }.keyboardShortcut(.cancelAction)
            }
            LabeledContent("Today", value: format(model.recordedFocus(during: today)))
            LabeledContent("This week", value: format(model.recordedFocus(during: week)))
            if sessions.isEmpty {
                ContentUnavailable(symbol: "timer", title: "No saved sessions", message: "Completed focus blocks and saved stopwatch sessions appear here.")
            } else {
                List {
                    Section("Sessions") {
                        ForEach(sessions) { session in
                            LabeledContent {
                                Text(format(session.activeSeconds)).monospacedDigit()
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(session.association?.taskName ?? session.mode.rawValue)
                                    Text(session.began.formatted(date: .abbreviated, time: .shortened) +
                                         (session.association.map { " · " + $0.listName } ?? ""))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    Section("By Task List") {
                        let grouped = Dictionary(grouping: sessions) { session in
                            session.association.map { "list:" + ($0.listID ?? "general") } ?? "independent"
                        }
                        ForEach(grouped.keys.sorted(), id: \.self) { id in
                            let records = grouped[id] ?? []
                            let name = records.first?.association?.listName ?? "Independent"
                            LabeledContent(name, value: format(FocusStatistics.seconds(records)))
                        }
                    }
                }
            }
        }
        .frame(width: 465, height: 390)
        .padding(16)
    }

    private func format(_ seconds: Double) -> String {
        Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated, maximumUnitCount: 2))
    }
}
