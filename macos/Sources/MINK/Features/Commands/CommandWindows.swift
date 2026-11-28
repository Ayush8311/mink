import AppKit
import Carbon.HIToolbox
import SwiftUI
import MINKCore

@MainActor
final class CommandWindows: NSObject, NSWindowDelegate {
    private final class CommandPanel: NSPanel {
        override var canBecomeKey: Bool { true }
    }

    private enum Kind { case palette, capture }
    private let palette = PaletteState()
    private unowned let shell: Shell
    private var panel: CommandPanel?
    private var kind: Kind?
    private weak var previousWindow: NSWindow?
    private var previousApp: NSRunningApplication?
    private var captureID: UUID?
    private var dismissTask: Task<Void, Never>?

    init(shell: Shell) { self.shell = shell }

    var isVisible: Bool { panel?.isVisible == true }

    var target: ComposerRequest.Target {
        let source = panel != nil ? previousWindow : NSApp.keyWindow
        if source is MinkPanel { return .panel }
        if source != nil || shell.window.isVisible { return .window }
        return .panel
    }

    func openPalette() {
        if kind == .palette { close(); return }
        if kind == .capture { return }
        let origin = target
        prepare()
        palette.query = ""
        palette.selected = 0
        let content = CommandPalette(state: palette, target: origin, select: { [weak self] disposition, action in
            if disposition != .replace { self?.close(restoreFocus: disposition == .restoreFocus) }
            action()
        }, dismiss: { [weak self] in self?.close() })
        present(content, kind: .palette, size: NSSize(width: 540, height: 388), title: "Command Palette")
    }

    func openCapture(date: String?, listID: String?) {
        if kind == .capture { panel?.makeKeyAndOrderFront(nil); return }
        prepare()
        let request = ComposerRequest(task: nil, date: date, time: nil, listId: listID, target: .capture)
        captureID = request.id
        let content = TaskComposer(request: request, captured: { [weak self] in self?.confirmCapture(request.id) }) { [weak self] in
            if self?.captureID == request.id { self?.close() }
        }
            .onChange(of: shell.model.auth) { [weak self] in self?.resetAccount() }
            .onChange(of: shell.model.signingOut) { [weak self] in
                if self?.shell.model.signingOut == true { self?.resetAccount() }
            }
        present(content, kind: .capture, size: NSSize(width: 460, height: 450), title: "Quick Capture")
    }

    func resetAccount() {
        palette.clearAccountData()
        close()
    }

    func handle(_ event: NSEvent) -> Bool {
        guard let panel, event.window === panel else { return false }
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        guard modifiers.isEmpty else { return false }
        switch Int(event.keyCode) {
        case kVK_Escape:
            close()
            return true
        case kVK_UpArrow where kind == .palette:
            palette.move(-1)
            return true
        case kVK_DownArrow where kind == .palette:
            palette.move(1)
            return true
        default:
            return false
        }
    }

    func windowWillClose(_ notification: Notification) {
        close()
    }

    private func prepare() {
        if panel == nil {
            previousWindow = NSApp.keyWindow
            previousApp = NSWorkspace.shared.frontmostApplication
        } else {
            dismissTask?.cancel()
            panel?.delegate = nil
            panel?.orderOut(nil)
            panel = nil
        }
    }

    private func present<Content: View>(_ root: Content, kind: Kind, size: NSSize, title: String) {
        let window = CommandPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .fullSizeContentView],
                                  backing: .buffered, defer: false)
        window.title = title
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.appearance = shell.model.prefs.appearance.nsAppearance
        window.delegate = self
        window.contentViewController = NSHostingController(rootView: decorate(root))
        let cursor = NSEvent.mouseLocation
        let ownApp = previousApp?.processIdentifier == ProcessInfo.processInfo.processIdentifier
        let screen = (ownApp ? previousWindow?.screen : nil) ?? NSScreen.screens.first { $0.frame.contains(cursor) } ?? NSScreen.main
        if let bounds = screen?.visibleFrame {
            window.setFrameOrigin(NSPoint(x: bounds.midX - size.width / 2,
                                          y: max(bounds.minY, bounds.maxY - size.height - 0.18 * bounds.height)))
        } else {
            window.center()
        }
        self.kind = kind
        panel = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func decorate<Content: View>(_ content: Content) -> some View {
        let accent = shell.accent.resolved(shell.model.prefs)
        return content.tint(accent.base).environment(\.accentTokens, accent)
            .environment(shell.model).environment(shell.model.prefs).environment(shell)
    }

    private func confirmCapture(_ id: UUID) {
        guard let panel, kind == .capture, captureID == id else { return }
        panel.contentViewController = NSHostingController(rootView: decorate(
            Label("Task created", systemImage: "checkmark.circle.fill")
                .font(.headline)
                .frame(width: 460, height: 450)
                .background(W.surface)
        ))
        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(550))
            if !Task.isCancelled { self?.close() }
        }
    }

    private func close(restoreFocus: Bool = true) {
        guard let panel else { return }
        dismissTask?.cancel()
        self.panel = nil
        kind = nil
        captureID = nil
        panel.delegate = nil
        panel.orderOut(nil)
        if restoreFocus, let previousApp, previousApp.processIdentifier != ProcessInfo.processInfo.processIdentifier,
           NSWorkspace.shared.frontmostApplication?.processIdentifier == ProcessInfo.processInfo.processIdentifier {
            previousApp.activate()
        } else if restoreFocus && previousWindow?.isVisible == true {
            previousWindow?.makeKey()
        }
        previousApp = nil
        previousWindow = nil
    }
}
