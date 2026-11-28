import AppKit

/// Optional left-edge trackpad gesture through BetterTouchTool.
///
/// macOS has no public API for system-wide trackpad edge gestures, so MINK doesn't try to
/// intercept them. BetterTouchTool (a separate app the user installs and grants
/// permissions to) recognises the swipe and opens `mink://toggle`. MINK only detects
/// whether BTT is installed and explains the setup; it never installs BTT or edits its
/// configuration.
enum BetterTouchTool {
    static let bundleIDs = ["com.hegenberg.BetterTouchTool", "com.hegenberg.BetterTouchToolSetapp"]
    static let toggleURL = "mink://toggle"
    static let website = URL(string: "https://folivora.ai")!

    static var appURL: URL? {
        bundleIDs.lazy.compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }.first
    }
    static var isInstalled: Bool { appURL != nil }
    static var isRunning: Bool {
        NSWorkspace.shared.runningApplications.contains { bundleIDs.contains($0.bundleIdentifier ?? "") }
    }

    static func open() {
        guard let url = appURL else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    static let steps: [String] = [
        "Open BetterTouchTool and choose Trackpad in the sidebar.",
        "Add a new trigger and pick a two-finger swipe from the left edge (in the edge-swipe gestures).",
        "As its action choose “Open URL / Open URL With Selection” and enter mink://toggle.",
        "Swipe in from the left edge with two fingers: MINK opens, and the same swipe closes it.",
    ]
}
