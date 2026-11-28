import AppKit
import SwiftUI

/// The floating panel. Non-activating: it takes keyboard focus without bringing MINK to
/// the front, so the app you were using keeps its menu bar and stays frontmost, the way
/// Notification Center and Spotlight behave.
final class MinkPanel: NSPanel {
    var onEscape: (() -> Void)?
    var onScroll: ((NSEvent) -> Bool)?
    var onCommand: ((NSEvent) -> Bool)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) { onEscape?() }

    override func sendEvent(_ event: NSEvent) {
        // Page swipes are decided before the scroll view sees the event, but only claim
        // the gesture when the content can't scroll further that way (see PageSwipe).
        if event.type == .scrollWheel, let onScroll, onScroll(event) { return }
        super.sendEvent(event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if let onCommand, onCommand(event) { return true }
        return super.performKeyEquivalent(with: event)
    }
}

@MainActor
final class PanelController {
    static let margin: CGFloat = 10
    static let radius: CGFloat = 22

    private weak var material: NSView?
    private weak var opaqueSurface: NSView?
    private var accessibilityObserver: NSObjectProtocol?

    private var panel: MinkPanel?
    var snapshotWindow: NSWindow? { panel }
    private let model: AppModel
    weak var shell: Shell?
    private let swipe: PageSwipe
    private var outsideMonitor: Any?
    private var spaceObserver: NSObjectProtocol?
    private var screenObserver: NSObjectProtocol?
    private(set) var isShown = false
    private var animating = false
    private var resizeTarget: NSRect?
    private let probe = FrameProbe()

    init(model: AppModel) {
        self.model = model
        swipe = PageSwipe(model: model)
    }

    // MARK: Building (once, on first show)

    private func makePanel() -> MinkPanel {
        let p = MinkPanel(contentRect: NSRect(x: 0, y: 0, width: PanelMode.compactWidth, height: 600),
                          styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
                          backing: .buffered, defer: true)
        p.isFloatingPanel = true
        p.level = .statusBar
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.isMovable = false
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = true
        p.animationBehavior = .none
        p.becomesKeyOnlyIfNeeded = false
        p.setAccessibilityLabel("MINK")
        p.setAccessibilityRole(.popover)
        p.onEscape = { [weak self] in self?.hide() }
        p.onScroll = { [weak self, weak p] e in
            guard let p else { return false }
            return self?.swipe.handle(e, in: p) ?? false
        }
        p.onCommand = { [weak self] e in self?.handleCommand(e) ?? false }

        let root = RootView().defaultAppStorage(model.prefs.d).environment(model).environment(model.prefs).environment(shell!)
        let hosting = NSHostingView(rootView: root)
        hosting.sizingOptions = []
        p.contentView = makeBackground(hosting)
        refreshMaterial()
        accessibilityObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshMaterial() }
        }
        model.onPageChange = { [weak self] in self?.resizeForMode() }
        applyAppearance(to: p)
        return p
    }

    /// Real translucency from the window server: Liquid Glass on macOS 26, the popover
    /// vibrancy material before that. One material view for the whole panel.
    private func makeBackground(_ content: NSView) -> NSView {
        let container = NSView()
        container.wantsLayer = true
        container.layer?.cornerRadius = Self.radius
        container.layer?.cornerCurve = .continuous
        container.layer?.masksToBounds = true

        let backdrop: NSView
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.cornerRadius = Self.radius
            backdrop = glass
        } else {
            let effect = NSVisualEffectView()
            effect.material = .popover
            effect.blendingMode = .behindWindow
            effect.state = .active
            backdrop = effect
        }

        let surface = PanelSurface()
        for view in [backdrop, surface, content] {
            view.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(view)
            NSLayoutConstraint.activate([
                view.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                view.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                view.topAnchor.constraint(equalTo: container.topAnchor),
                view.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            ])
        }
        material = backdrop
        opaqueSurface = surface
        return container
    }

    func refreshMaterial() {
        let intensity = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency ? 0 : model.prefs.glassIntensity
        material?.isHidden = intensity == 0
        opaqueSurface?.alphaValue = intensity == 0 ? 1 : 0.85 * (1 - intensity)
        panel?.invalidateShadow()
    }

    func applyAppearance() { if let panel { applyAppearance(to: panel) } }

    private func applyAppearance(to p: NSPanel) {
        p.appearance = model.prefs.appearance.nsAppearance
        p.invalidateShadow()
    }

    // MARK: Geometry

    /// The screen under the pointer (where the user is looking), else the main screen.
    private func targetScreen() -> NSScreen {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    /// Full height of the usable area (below the menu bar, beside or above the Dock), left edge.
    private func frames(on screen: NSScreen) -> (shown: NSRect, hidden: NSRect) {
        let v = screen.visibleFrame
        let available = max(1, v.width - Self.margin * 2)
        model.setPanelConstraint(available < PanelMode.minimumExpandedWidth)
        let preferred = model.panelMode == .expanded ? PanelMode.expandedWidth : PanelMode.compactWidth
        let width = min(preferred, available)
        let shown = NSRect(x: v.minX + Self.margin, y: v.minY + Self.margin, width: width, height: v.height - Self.margin * 2)
        var hidden = shown
        hidden.origin.x = v.minX - width - 4
        return (shown, hidden)
    }

    private func resizeForMode() {
        guard isShown, let panel else { return }
        let frame = frames(on: panel.screen ?? targetScreen()).shown
        guard frame != resizeTarget else { return }
        resizeTarget = frame
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            panel.setFrame(frame, display: true)
        } else {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.22
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                panel.animator().setFrame(frame, display: true)
            }
        }
    }

    /// Builds and renders the panel once, off screen and invisible, shortly after launch,
    /// so the first open animates as smoothly as every later one.
    func prewarm() {
        guard panel == nil else { return }
        let p = makePanel()
        panel = p
        p.setFrame(frames(on: targetScreen()).hidden, display: false)
        p.alphaValue = 0
        p.orderFrontRegardless()
        p.displayIfNeeded()
        p.orderOut(nil)
    }

    // MARK: Show / hide

    func toggle() { isShown ? hide() : show() }

    func show(page: Page? = nil) {
        if let page { model.page = page }
        if isShown { panel?.makeKey(); return }
        let p = panel ?? makePanel()
        panel = p
        isShown = true
        let f = frames(on: targetScreen())
        resizeTarget = f.shown
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        p.setFrame(reduce ? f.shown : f.hidden, display: false)
        p.alphaValue = 0
        p.orderFrontRegardless()
        p.makeKey()
        model.panelDidShow()
        startMonitoring()
        animating = true
        probe.begin(p.contentView, label: "open")
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = reduce ? 0.15 : 0.34
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 1, 0.3, 1) // fast out, gentle settle
            ctx.allowsImplicitAnimation = false
            p.animator().setFrame(f.shown, display: true)
            p.animator().alphaValue = 1
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                self?.animating = false
                self?.probe.end()
                p.invalidateShadow()
                if ProcessInfo.processInfo.environment["MINK_DEBUG_VIEWS"] == "1" { Self.dumpScrollViews(p.contentView) }
            }
        })
    }

    func hide() {
        guard isShown, let p = panel else { return }
        isShown = false
        stopMonitoring()
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        var target = p.frame
        if !reduce { target.origin.x = (p.screen?.visibleFrame.minX ?? 0) - p.frame.width - 4 }
        probe.begin(p.contentView, label: "close")
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = reduce ? 0.12 : 0.24
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.4, 0, 0.9, 0.6) // accelerate away
            p.animator().setFrame(target, display: true)
            p.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                self?.probe.end()
                // A show() during the close animation wins.
                guard let self, !self.isShown else { return }
                p.orderOut(nil)
                self.model.panelDidHide()
            }
        })
    }

    // MARK: Dismissal and environment changes (only while shown)

    private func startMonitoring() {
        // Clicks in other apps (global monitors only see events not meant for MINK).
        // Mouse monitors need no Accessibility permission.
        outsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.hide() }
        }
        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.hide() }
        }
        screenObserver = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.relayout() }
        }
    }

    private func stopMonitoring() {
        if let outsideMonitor { NSEvent.removeMonitor(outsideMonitor) }
        outsideMonitor = nil
        if let spaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver) }
        spaceObserver = nil
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        screenObserver = nil
    }

    /// Displays added, removed or rearranged, or the Dock moved: stay on a valid screen.
    private func relayout() {
        guard isShown, !animating, let p = panel else { return }
        let screen = p.screen.flatMap { s in NSScreen.screens.contains(s) ? s : nil } ?? targetScreen()
        let frame = frames(on: screen).shown
        resizeTarget = frame
        p.setFrame(frame, display: true)
        p.invalidateShadow()
    }

    /// Debug: lists the scroll views the swipe logic can find (MINK_DEBUG_VIEWS=1).
    static func dumpScrollViews(_ root: NSView?) {
        func walk(_ v: NSView) {
            if let sv = v as? NSScrollView, !sv.isHiddenOrHasHiddenAncestor, sv.frame.height > 50 {
                let doc = sv.documentView?.frame.height ?? 0
                FileHandle.standardError.write(Data("[views] \(type(of: sv)) visible=\(Int(sv.contentView.bounds.height)) document=\(Int(doc)) flipped=\(sv.contentView.isFlipped)\n".utf8))
            }
            v.subviews.forEach(walk)
        }
        if let root { walk(root) }
    }

    // MARK: Keyboard

    private func handleCommand(_ e: NSEvent) -> Bool {
        let flags = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags == .command, let chars = e.charactersIgnoringModifiers else { return false }
        switch chars {
        case "w": hide(); return true
        case "z" where model.pendingUndo != nil && !(panel?.firstResponder is NSText): model.undoLastChange(); return true
        case "q": NSApp.terminate(nil); return true
        default: return false
        }
    }
}

private final class PanelSurface: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        dirtyRect.fill()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}
