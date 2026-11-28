import AppKit
import MINKCore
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
    private var hoverTimer: Timer?
    private var hoverSince: Date?
    private var hoverDisplay: CGDirectDisplayID?
    private var hoverArmed = true
    private var transition = 0
    private var shownDisplayID: CGDirectDisplayID?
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
        configure(p)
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

    private var settings: PanelPreferences { model.prefs.panelOptions.normalized() }

    private var animationScale: Double {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : settings.animation.multiplier
    }

    private func targetScreen() -> NSScreen? {
        let pointer = NSScreen.minkPointer
        let primary = NSScreen.minkPrimary
        let display = settings.display
        if display == "pointer" { return pointer ?? primary }
        if display == "primary" { return primary ?? pointer }
        if display.hasPrefix("display:"), let id = UInt32(display.dropFirst("display:".count)),
           let screen = NSScreen.screens.first(where: { $0.minkDisplayID == id }) { return screen }
        return NSScreen.minkActiveApp() ?? pointer ?? primary
    }

    private func frames(on screen: NSScreen) -> (shown: NSRect, hidden: NSRect) {
        let visible = screen.visibleFrame
        let available = max(1, visible.width - Self.margin * 2)
        model.setPanelConstraint(available < PanelMode.minimumExpandedWidth)
        let width = model.panelMode == .expanded ? PanelMode.expandedWidth : PanelMode.compactWidth
        let frames = PanelGeometry.frames(in: visible, preferredWidth: width, margin: Self.margin, right: settings.edge == .right)
        let adjacent = NSScreen.screens.contains { $0.minkDisplayID != screen.minkDisplayID && $0.frame.intersects(frames.hidden) }
        return (frames.shown, adjacent ? frames.shown : frames.hidden)
    }

    private func configure(_ panel: MinkPanel) {
        panel.level = settings.pinned ? .floating : .normal
        panel.collectionBehavior = settings.allSpaces
            ? [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle] : [.moveToActiveSpace, .ignoresCycle]
    }

    func applyPreferences(chooseDisplay: Bool = false) {
        if let panel {
            configure(panel)
            let current = NSScreen.screens.first { $0.minkDisplayID == shownDisplayID }
            if isShown, let screen = (chooseDisplay ? targetScreen() : current ?? targetScreen()) {
                shownDisplayID = screen.minkDisplayID
                resizeTarget = frames(on: screen).shown
                if let resizeTarget { panel.setFrame(resizeTarget, display: true) }
                panel.invalidateShadow()
                refreshOutsideMonitor()
            }
        }
        updateHoverTimer()
    }

    func togglePin() { model.prefs.panelOptions.pinned.toggle(); applyPreferences() }

    private func updateHoverTimer() {
        if settings.hover && !Config.isPreview {
            guard hoverTimer == nil else { return }
            let timer = Timer(timeInterval: 0.14, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.pollHover() }
            }
            timer.tolerance = 0.04
            RunLoop.main.add(timer, forMode: .common)
            hoverTimer = timer
        } else {
            hoverTimer?.invalidate()
            hoverTimer = nil
            hoverSince = nil
            hoverDisplay = nil
            hoverArmed = true
        }
    }

    private func pollHover() {
        guard let screen = NSScreen.minkPointer else { hoverSince = nil; return }
        let point = NSEvent.mouseLocation
        let edge = settings.edge == .left ? screen.frame.minX : screen.frame.maxX
        let region = settings.hoverRegion
        guard abs(point.x - edge) <= region, point.y >= screen.visibleFrame.minY + 30,
              point.y <= screen.visibleFrame.maxY - 30 else {
            hoverSince = nil
            hoverDisplay = nil
            hoverArmed = true
            return
        }
        guard hoverArmed, !isShown, !animating, NSEvent.pressedMouseButtons == 0,
              settings.hoverAnyDisplay || targetScreen()?.minkDisplayID == screen.minkDisplayID else {
            hoverSince = nil
            return
        }
        if hoverDisplay != screen.minkDisplayID { hoverSince = nil; hoverDisplay = screen.minkDisplayID }
        if let since = hoverSince, Date.now.timeIntervalSince(since) >= settings.hoverDelay {
            hoverSince = nil
            hoverArmed = false
            show(on: screen)
        } else if hoverSince == nil { hoverSince = .now }
    }

    private func resizeForMode() {
        guard isShown, let panel, let screen = panel.screen ?? targetScreen() else { return }
        let frame = frames(on: screen).shown
        guard frame != resizeTarget else { return }
        resizeTarget = frame
        if animationScale == 0 {
            panel.setFrame(frame, display: true)
        } else {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.22 * animationScale
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                panel.animator().setFrame(frame, display: true)
            }
        }
    }

    /// Builds and renders the panel once, off screen and invisible, shortly after launch,
    /// so the first open animates as smoothly as every later one.
    func prewarm() {
        guard panel == nil, let screen = targetScreen() else { return }
        let p = makePanel()
        panel = p
        p.setFrame(frames(on: screen).hidden, display: false)
        p.alphaValue = 0
        p.orderFrontRegardless()
        p.displayIfNeeded()
        p.orderOut(nil)
    }

    // MARK: Show / hide

    func toggle() { isShown ? hide() : show() }

    func show(page: Page? = nil) { show(page: page, on: nil) }

    private func show(page: Page? = nil, on preferred: NSScreen?) {
        if let page { model.page = page }
        if isShown { panel?.makeKey(); return }
        guard let screen = preferred ?? targetScreen() else { return }
        if page == nil, let opening = Page.destination(settings.openingPage),
           model.visiblePages.contains(opening) || opening == .settings || opening == .account { model.page = opening }
        let p = panel ?? makePanel()
        panel = p
        configure(p)
        isShown = true
        transition += 1
        let current = transition
        shownDisplayID = screen.minkDisplayID
        let f = frames(on: screen)
        let scale = animationScale
        resizeTarget = f.shown
        p.setFrame(scale == 0 ? f.shown : f.hidden, display: false)
        p.alphaValue = scale == 0 ? 1 : 0
        p.orderFrontRegardless()
        p.makeKey()
        model.panelDidShow()
        startMonitoring()
        animating = scale > 0
        guard animating else { p.invalidateShadow(); return }
        probe.begin(p.contentView, label: "open")
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.34 * scale
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 1, 0.3, 1)
            ctx.allowsImplicitAnimation = false
            p.animator().setFrame(f.shown, display: true)
            p.animator().alphaValue = 1
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.transition == current else { return }
                self.animating = false
                self.probe.end()
                p.invalidateShadow()
                self.relayout()
                if ProcessInfo.processInfo.environment["MINK_DEBUG_VIEWS"] == "1" { Self.dumpScrollViews(p.contentView) }
            }
        })
    }

    func hide() {
        guard isShown, let p = panel else { return }
        isShown = false
        transition += 1
        let current = transition
        stopMonitoring()
        let scale = animationScale
        if scale == 0 {
            animating = false
            p.orderOut(nil)
            model.panelDidHide()
            return
        }
        let screen = p.screen ?? NSScreen.screens.first { $0.minkDisplayID == shownDisplayID } ?? targetScreen()
        let target = screen.map { frames(on: $0).hidden } ?? p.frame
        animating = true
        probe.begin(p.contentView, label: "close")
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.24 * scale
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.4, 0, 0.9, 0.6)
            p.animator().setFrame(target, display: true)
            p.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.transition == current, !self.isShown else { return }
                self.animating = false
                self.probe.end()
                p.orderOut(nil)
                self.model.panelDidHide()
            }
        })
    }

    // MARK: Dismissal and environment changes (only while shown)

    private func startMonitoring() {
        refreshOutsideMonitor()
        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.settings.allSpaces else { return }
                self.hide()
            }
        }
        screenObserver = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.relayout() }
        }
    }

    private func refreshOutsideMonitor() {
        if let outsideMonitor { NSEvent.removeMonitor(outsideMonitor); self.outsideMonitor = nil }
        guard isShown, !settings.pinned, settings.dismissOutside else { return }
        outsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.panel?.attachedSheet == nil, NSApp.modalWindow == nil,
                      !(NSApp.keyWindow is NSColorPanel), self.model.composer == nil,
                      self.model.bulkTaskRequest == nil, self.model.calendarDropPreview == nil, self.model.calendarExportRequest == nil,
                      self.model.focusHistoryTarget == nil, self.model.habitDecision == nil, self.shell?.commandWindowVisible != true else { return }
                self.hide()
            }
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
        guard let screen = NSScreen.screens.first(where: { $0.minkDisplayID == shownDisplayID }) ?? targetScreen() else { return }
        shownDisplayID = screen.minkDisplayID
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
