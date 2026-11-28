import AppKit

enum PanelEdge: String, Codable, CaseIterable, Identifiable {
    case left = "Left", right = "Right"
    var id: Self { self }
    var chevron: String { self == .left ? "chevron.left" : "chevron.right" }
}

enum PanelAnimation: String, Codable, CaseIterable, Identifiable {
    case standard = "Standard", faster = "Faster", slower = "Slower", off = "Off"
    var id: Self { self }
    var multiplier: Double {
        switch self {
        case .standard: 1
        case .faster: 0.68
        case .slower: 1.45
        case .off: 0
        }
    }
}

struct PanelPreferences: Codable, Equatable {
    var edge = PanelEdge.left
    var pinned = true
    var dismissOutside = true
    var openingPage = ""
    var display = "active"
    var animation = PanelAnimation.standard
    var allSpaces = false
    var hover = false
    var hoverDelay = 0.6
    var hoverRegion = 3.0
    var hoverAnyDisplay = false

    func normalized() -> Self {
        var result = self
        result.hoverDelay = hoverDelay.isFinite ? min(2, max(0.25, hoverDelay)) : 0.6
        result.hoverRegion = hoverRegion.isFinite ? min(12, max(1, hoverRegion)) : 3
        if !["active", "pointer", "primary"].contains(display) && !display.hasPrefix("display:") { result.display = "active" }
        return result
    }
}

extension NSScreen {
    var minkDisplayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    static var minkPrimary: NSScreen? {
        screens.first { $0.minkDisplayID == CGMainDisplayID() } ?? screens.first
    }

    static var minkPointer: NSScreen? {
        let mouse = NSEvent.mouseLocation
        return screens.first { $0.frame.contains(mouse) }
    }

    @MainActor static func minkActiveApp() -> NSScreen? {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return nil }
        if pid == ProcessInfo.processInfo.processIdentifier { return NSApp.keyWindow?.screen }
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] else { return nil }
        for window in windows {
            guard (window[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid,
                  (window[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let bounds = window[kCGWindowBounds as String] as? [String: Any],
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary), !frame.isEmpty else { continue }
            var best: (screen: NSScreen, area: CGFloat)?
            for screen in screens {
                guard let display = screen.minkDisplayID else { continue }
                let intersection = CGDisplayBounds(display).intersection(frame)
                guard !intersection.isNull else { continue }
                let area = intersection.width * intersection.height
                if area > (best?.area ?? 0) { best = (screen, area) }
            }
            if let best { return best.screen }
        }
        return nil
    }
}
