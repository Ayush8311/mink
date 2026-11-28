import AppKit

/// The optional menu bar item ("Show MINK in menu bar", off by default). Created only
/// while enabled and removed completely when turned off.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private var item: NSStatusItem?
    private let toggle: () -> Void
    private let open: (Page) -> Void
    private let openWindow: () -> Void
    private let capture: () -> Void
    private let palette: () -> Void

    init(toggle: @escaping () -> Void, open: @escaping (Page) -> Void, openWindow: @escaping () -> Void,
         capture: @escaping () -> Void, palette: @escaping () -> Void) {
        self.toggle = toggle
        self.open = open
        self.openWindow = openWindow
        self.capture = capture
        self.palette = palette
    }

    func setVisible(_ visible: Bool) {
        if visible, item == nil {
            let i = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            i.button?.image = NSImage(systemSymbolName: "checklist", accessibilityDescription: "MINK")
            i.button?.target = self
            i.button?.action = #selector(clicked(_:))
            i.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
            i.button?.toolTip = Config.isDevelopment ? "MINK Dev" : "MINK"
            item = i
        } else if !visible, let i = item {
            NSStatusBar.system.removeStatusItem(i)
            item = nil
        }
    }

    @objc private func clicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        // Left click opens the panel; right click (or Control-click) shows the menu.
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            showMenu()
        } else {
            toggle()
        }
    }

    private func showMenu() {
        let menu = NSMenu()
        menu.addItem(withTitle: "Quick Capture Task…", action: #selector(openCapture), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Command Palette…", action: #selector(openPalette), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: Page.today.title, action: #selector(openToday), keyEquivalent: "").target = self
        menu.addItem(withTitle: Page.tasks.title, action: #selector(openTasks), keyEquivalent: "").target = self
        menu.addItem(withTitle: Page.habits.title, action: #selector(openHabits), keyEquivalent: "").target = self
        menu.addItem(withTitle: Page.settings.title, action: #selector(openSettings), keyEquivalent: "").target = self
        menu.addItem(withTitle: Page.account.title, action: #selector(openAccount), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Open MINK Window", action: #selector(openMainWindow), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit MINK", action: #selector(quit), keyEquivalent: "q").target = self
        item?.menu = menu
        item?.button?.performClick(nil)
        item?.menu = nil
    }

    @objc private func openCapture() { capture() }
    @objc private func openPalette() { palette() }
    @objc private func openToday() { open(.today) }
    @objc private func openMainWindow() { openWindow() }
    @objc private func openTasks() { open(.tasks) }
    @objc private func openHabits() { open(.habits) }
    @objc private func openAccount() { open(.account) }
    @objc private func openSettings() { open(.settings) }
    @objc private func quit() { NSApp.terminate(nil) }
}
