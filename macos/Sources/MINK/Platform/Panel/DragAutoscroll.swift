import AppKit
import SwiftUI

/// Scrolls the enclosing AppKit clip view while a SwiftUI drag hovers near its edges.
@MainActor
final class DragAutoscroll {
    weak var probe: NSView?
    private var timer: Timer?
    private var destination: String?
    var didScroll: ((CGFloat) -> Void)?

    func enter(_ id: String) {
        destination = id
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            MainActor.assumeIsolated { self.tick() }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func exit(_ id: String) {
        if destination == id { stop() }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        destination = nil
        didScroll = nil
    }

    private func tick() {
        guard let probe, let window = probe.window, window.isVisible,
              let scroll = probe.enclosingScrollView,
              let document = scroll.documentView else {
            stop()
            return
        }
        let clip = scroll.contentView
        let mouse = clip.convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
        let visible = clip.visibleRect
        guard visible.contains(mouse) else { return }
        let edge: CGFloat = min(36, visible.height / 4)
        let lower = max(0, edge - (mouse.y - visible.minY))
        let upper = max(0, edge - (visible.maxY - mouse.y))
        let speed = (upper - lower) / max(1, edge) * 8
        guard speed != 0 else { return }
        let old = clip.bounds.origin
        let next = clip.constrainBoundsRect(clip.bounds.offsetBy(dx: 0, dy: speed)).origin
        guard next != old else { return }
        clip.scroll(to: next)
        scroll.reflectScrolledClipView(clip)
        didScroll?(document.isFlipped ? next.y - old.y : old.y - next.y)
    }
}

struct DragScrollProbe: NSViewRepresentable {
    let driver: DragAutoscroll

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        driver.probe = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}
