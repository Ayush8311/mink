import AppKit

/// Two-finger vertical swipes change pages: fingers up → next page, down → previous.
///
/// It reads the scroll events the trackpad already sends to the panel (no polling, no
/// permissions) and never fights list scrolling: a gesture is only claimed when, at the
/// moment it began, the scroll view under the pointer was already at the edge the
/// gesture moves towards (or there is nothing to scroll there). One page per gesture;
/// the momentum that follows is swallowed so the new page doesn't scroll by itself.
@MainActor
final class PageSwipe {
    private let model: AppModel
    private var tracking = false
    private var eligibleUp = false // may move to the next page (content can't go further down)
    private var eligibleDown = false
    private var accumulated: CGFloat = 0
    private var fired = false
    private var swallowMomentum = false
    private var lastFire = Date.distantPast
    static let threshold: CGFloat = 46

    init(model: AppModel) { self.model = model }

    /// Returns true when the event was used for page navigation.
    func handle(_ e: NSEvent, in window: NSWindow) -> Bool {
        guard model.prefs.swipeNavigation, e.hasPreciseScrollingDeltas, Page.main.contains(model.page) || model.page == .settings else { return false }

        if !e.momentumPhase.isEmpty {
            if e.momentumPhase.contains(.ended) || e.momentumPhase.contains(.cancelled) {
                let swallow = swallowMomentum
                swallowMomentum = false
                return swallow
            }
            return swallowMomentum
        }

        if e.phase.contains(.began) || e.phase.contains(.mayBegin) {
            tracking = true
            fired = false
            accumulated = 0
            let edges = scrollEdges(at: e.locationInWindow, in: window)
            eligibleUp = edges.atBottom
            eligibleDown = edges.atTop
            swallowMomentum = false
            return false
        }
        guard tracking else { return false }
        if e.phase.contains(.ended) || e.phase.contains(.cancelled) {
            tracking = false
            if fired { swallowMomentum = true; return true }
            return false
        }
        if fired { return true }
        guard abs(e.scrollingDeltaY) > abs(e.scrollingDeltaX) else { return false }

        // Finger direction, independent of the natural-scrolling setting.
        let fingersUp = e.isDirectionInvertedFromDevice ? -e.scrollingDeltaY : e.scrollingDeltaY
        // Content direction: deltaY < 0 reveals content further down.
        let towardBottom = e.scrollingDeltaY < 0
        let allowed = towardBottom ? eligibleUp : eligibleDown
        guard allowed else { accumulated = 0; return false }
        accumulated += fingersUp
        guard abs(accumulated) >= Self.threshold, Date().timeIntervalSince(lastFire) > 0.3 else { return false }
        fired = true
        lastFire = Date()
        step(accumulated > 0 ? 1 : -1)
        return true
    }

    private func step(_ delta: Int) {
        let pages = model.visiblePages
        let current = pages.firstIndex(of: model.page) ?? (model.page == .settings ? pages.count : 0)
        let next = current + delta
        guard next >= 0, next < pages.count else {
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
            return
        }
        model.page = pages[next]
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    /// Whether the scroll view under the pointer is at its top / bottom. With no scroll
    /// view (the navigation rail, a short page) both are true.
    private func scrollEdges(at point: NSPoint, in window: NSWindow) -> (atTop: Bool, atBottom: Bool) {
        guard let root = window.contentView else { return (true, true) }
        var view = root.hitTest(root.convert(point, from: nil))
        while let v = view, !(v is NSScrollView) { view = v.superview }
        guard let sv = view as? NSScrollView, let doc = sv.documentView else { return (true, true) }
        let visible = sv.contentView.bounds
        let insets = sv.contentView.contentInsets
        let docFrame = doc.frame
        let tolerance: CGFloat = 2
        if docFrame.height <= visible.height - insets.top - insets.bottom + tolerance { return (true, true) }
        let flipped = sv.contentView.isFlipped
        let minY = visible.minY + (flipped ? insets.top : insets.bottom)
        let maxY = visible.maxY - (flipped ? insets.bottom : insets.top)
        let atStart = minY <= docFrame.minY + tolerance
        let atEnd = maxY >= docFrame.maxY - tolerance
        return flipped ? (atStart, atEnd) : (atEnd, atStart)
    }
}
