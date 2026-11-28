struct SettingsSearchEntry {
    let category: SettingsCategory
    let title: String
    let symbol: String
    let keywords: String
    var anchor: String? = nil

    static var entries: [Self] {
        [
            .init(category: .general, title: "General", symbol: "gearshape", keywords: "startup launch login navigation menu bar natural language input", anchor: nil),
            .init(category: .appearance, title: "Appearance", symbol: "paintbrush", keywords: "light dark theme accent color"),
            .init(category: .appearance, title: "Liquid Glass", symbol: "drop", keywords: "glass transparency blur material intensity", anchor: "glass"),
            .init(category: .notifications, title: "Notifications", symbol: "bell", keywords: "reminders permission schedule"),
            .init(category: .layout, title: "Layout", symbol: "rectangle.split.2x1", keywords: "panel size width calendar today dashboard habit summary window"),
            .init(category: .shortcuts, title: "Keyboard Shortcuts", symbol: "keyboard", keywords: "hotkeys command global keyboard shortcut capture palette"),
            .init(category: .sync, title: "Sync & Account", symbol: "person.crop.circle", keywords: "sign in sign out login cloud synchronization calendar sync"),
            .init(category: .calendar, title: "Apple Calendar Integration", symbol: "calendar", keywords: "calendar sync event export read only permission current time"),
            .init(category: .panelWindow, title: "Panel & Window", symbol: "sidebar.left", keywords: "pin hover edge display spaces animation compact expanded status"),
            .init(category: .menuBar, title: "Menu Bar", symbol: "menubar.rectangle", keywords: "status icon timer progress quick actions"),
            .init(category: .focus, title: "Focus Timer", symbol: "timer", keywords: "pomodoro stopwatch break mini timer goals history sleep"),
            .init(category: .todayDashboard, title: "Customize Today", symbol: "rectangle.grid.1x2", keywords: "dashboard modules layout priorities timeline progress reorder"),
            .init(category: .habitPreferences, title: "Habit Tracking", symbol: "leaf", keywords: "heatmap habits insights grid summary"),
            .init(category: .about, title: "About", symbol: "info.circle", keywords: "build version documentation"),
        ]
    }
}
