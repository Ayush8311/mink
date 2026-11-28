import MINKCore

struct SettingsSearchEntry: Identifiable {
    let category: SettingsCategory
    let title: String
    let symbol: String
    let keywords: String
    var anchor: String? = nil
    var id: String { category.rawValue + ":" + (anchor ?? title) }

    static let groups: [[SettingsCategory]] = [
        [.general, .appearance, .panelWindow, .todayDashboard],
        [.taskPreferences, .calendar, .habitPreferences, .focus],
        [.notifications, .menuBar, .shortcuts, .sync],
        [.layout, .advanced, .about],
    ]

    static let entries: [Self] = [
        .init(category: .general, title: "General", symbol: "gearshape", keywords: "startup launch at login navigation menu bar natural language input"),
        .init(category: .appearance, title: "Appearance", symbol: "paintbrush", keywords: "light dark theme accent color"),
        .init(category: .appearance, title: "Liquid Glass", symbol: "drop", keywords: "glass transparency blur material intensity", anchor: "glass"),
        .init(category: .appearance, title: "Content Density and Text Size", symbol: "textformat.size", keywords: "typography zoom scale padding accessibility", anchor: "presentation"),
        .init(category: .panelWindow, title: "Panel & Window", symbol: "sidebar.left", keywords: "pin edge display spaces animation compact expanded status"),
        .init(category: .panelWindow, title: "Screen-Edge Hover", symbol: "cursorarrow.motionlines", keywords: "hover dwell activation delay sensitivity", anchor: "edge-hover"),
        .init(category: .todayDashboard, title: "Today Dashboard", symbol: "rectangle.grid.1x2", keywords: "customize daily dashboard modules layout priorities timeline progress reorder"),
        .init(category: .taskPreferences, title: "Tasks", symbol: "checklist", keywords: "default task list priority estimated effort task metadata sorting cards natural language capture"),
        .init(category: .calendar, title: "Calendar", symbol: "calendar", keywords: "view week month day current time indicator snapping"),
        .init(category: .calendar, title: "Apple Calendar Integration", symbol: "calendar.badge.plus", keywords: "calendar sync event export read only permission writable source", anchor: "calendar-access"),
        .init(category: .habitPreferences, title: "Habits", symbol: "leaf", keywords: "habit tracking grid skip pause weekly monthly summary"),
        .init(category: .habitPreferences, title: "Yearly Heatmap", symbol: "square.grid.3x3", keywords: "habit insights statistics year 365 grid", anchor: "heatmap"),
        .init(category: .focus, title: "Focus", symbol: "timer", keywords: "timer focus history stopwatch sleep goal session"),
        .init(category: .focus, title: "Pomodoro Durations", symbol: "clock", keywords: "focus short long break timer session transition", anchor: "pomodoro"),
        .init(category: .notifications, title: "Notifications", symbol: "bell", keywords: "reminders permission task habit scheduled alert"),
        .init(category: .notifications, title: "Snooze and Quick Actions", symbol: "zzz", keywords: "notification snooze complete open 5 15 30 60 minutes", anchor: "notification-actions"),
        .init(category: .menuBar, title: "Menu Bar", symbol: "menubar.rectangle", keywords: "status icon timer progress quick actions"),
        .init(category: .shortcuts, title: "Keyboard Shortcuts", symbol: "keyboard", keywords: "hotkeys command keyboard undo redo select"),
        .init(category: .shortcuts, title: "Global Shortcuts", symbol: "keyboard", keywords: "global command capture palette bindings record", anchor: "global-commands"),
        .init(category: .sync, title: "Account & Sync", symbol: "person.crop.circle", keywords: "sign in sign out login cloud synchronization calendar sync"),
        .init(category: .layout, title: "Layout", symbol: "rectangle.split.2x1", keywords: "task summary page status bar"),
        .init(category: .advanced, title: "Advanced", symbol: "slider.horizontal.3", keywords: "diagnostics device preferences reset profile guides onboarding replay"),
        .init(category: .about, title: "About", symbol: "info.circle", keywords: "build version documentation"),
    ]

    static func matching(_ text: String) -> [Self] {
        let search = CommandSearch(text)
        guard !search.isEmpty else { return [] }
        return entries.compactMap { entry in
            search.score(title: entry.title, keywords: entry.keywords).map { (entry, $0) }
        }.sorted {
            if $0.1 != $1.1 { return $0.1 > $1.1 }
            return $0.0.title < $1.0.title
        }.map(\.0)
    }

    static func category(_ category: SettingsCategory) -> Self? { entries.first { $0.category == category && $0.anchor == nil } }
}
