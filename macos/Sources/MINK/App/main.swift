import AppKit

// MINK runs as an accessory app (LSUIElement): no Dock icon and no main window, just
// the floating panel, the global shortcut and the optional menu bar item.
MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
