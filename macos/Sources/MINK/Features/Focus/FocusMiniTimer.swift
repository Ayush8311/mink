import AppKit
import SwiftUI

@MainActor
final class FocusMiniTimer: NSObject, NSWindowDelegate {
    private let model: AppModel
    private var timer: NSPanel?
    private let openToday: () -> Void
    private var previousPosition: MiniTimerPosition?

    init(model: AppModel, openToday: @escaping () -> Void) {
        self.model = model
        self.openToday = openToday
    }

    func refresh() {
        let prefs = model.prefs
        guard prefs.showFocusMiniTimer, model.focus.active != nil, !Config.isPreview else {
            timer?.orderOut(nil)
            return
        }
        let panel = timer ?? create()
        let newLevel: NSWindow.Level = prefs.focusMiniTimerOnTop ? .floating : .normal
        panel.level = newLevel
        panel.appearance = prefs.appearance.nsAppearance
        if !panel.isVisible || previousPosition != prefs.focusMiniTimerPosition {
            reposition(panel, prefs.focusMiniTimerPosition)
        }
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    func windowWillClose(_ notification: Notification) {
        model.prefs.showFocusMiniTimer = false
    }

    private func create() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 238, height: 117),
                            styleMask: [.titled, .closable, .utilityWindow, .fullSizeContentView],
                            backing: .buffered, defer: false)
        panel.title = "MINK Mini-Timer"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.delegate = self
        panel.contentViewController = NSHostingController(rootView: MiniTimerView(openToday: openToday).environment(model))
        timer = panel
        return panel
    }

    private func reposition(_ panel: NSPanel, _ position: MiniTimerPosition) {
        guard let screen = NSScreen.minkActiveApp() ?? NSScreen.minkPointer ?? NSScreen.minkPrimary else { return }
        let frame = screen.visibleFrame
        let size = panel.frame.size
        let x = position.isRight ? max(frame.minX, frame.maxX - size.width - 12) : frame.minX + 12
        let y = position.isTop ? max(frame.minY, frame.maxY - size.height - 12) : frame.minY + 12
        panel.setFrameOrigin(NSPoint(x: x, y: y))
        previousPosition = position
    }
}

private struct MiniTimerView: View {
    @Environment(AppModel.self) private var model
    @State private var askStop = false
    let openToday: () -> Void

    var body: some View {
        let focus = model.focus
        if let active = focus.active {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    FocusReadout(compact: true)
                    Spacer()
                    Button(action: openToday) { Image(systemName: "arrow.up.right.square") }
                        .buttonStyle(.plain).accessibilityLabel("Open MINK Today")
                }
                Text(active.association?.taskName ?? active.stage.label).font(.caption).lineLimit(1)
                HStack {
                    Button(focus.isRunning ? "Pause" : "Resume") {
                        if focus.isRunning { focus.pause() } else { focus.resume() }
                    }
                    Button("Stop") { askStop = true }
                }
                .controlSize(.small)
            }
            .padding(8).padding(.top, 16)
            .frame(width: 220)
            .confirmationDialog("Stop Focus Session?", isPresented: $askStop) {
                if active.stage == .focus { Button("Save Recorded Time") { focus.stop(save: true) } }
                Button("Discard", role: .destructive) { focus.stop() }
                Button("Cancel", role: .cancel) {}
            }
        }
    }
}
