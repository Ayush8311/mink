import AppKit
import Carbon.HIToolbox

enum SettingsCategory: String, CaseIterable, Identifiable {
    case general = "General", appearance = "Appearance", notifications = "Notifications", layout = "Layout"
    case shortcuts = "Keyboard Shortcuts", sync = "Account & Sync", about = "About", calendar = "Calendar", focus = "Focus", panelWindow = "Panel & Window", menuBar = "Menu Bar", todayDashboard = "Today Dashboard", habitPreferences = "Habits", taskPreferences = "Tasks", advanced = "Advanced"
    var id: Self { self }
}

enum ShortcutAction: String, CaseIterable, Identifiable {
    case today, tasks, habits, settings, account
    case general, appearance, notifications, layout, shortcuts, syncSettings, about, calendarSettings, focusSettings, panelSettings, menuBarSettings, dashboardSettings, habitSettings, taskSettings, advancedSettings
    case newTask, newHabit, quickAdd, calendarToday, syncNow, panelMode, undo, redo, selectTasks, commandPalette, focusStart, focusPause, focusHistory, panelPin

    var id: Self { self }

    var page: Page? {
        switch self {
        case .today: .today
        case .tasks: .tasks
        case .habits: .habits
        case .settings: .settings
        case .account: .account
        default: nil
        }
    }

    var category: SettingsCategory? {
        switch self {
        case .general: .general
        case .appearance: .appearance
        case .notifications: .notifications
        case .layout: .layout
        case .shortcuts: .shortcuts
        case .syncSettings: .sync
        case .about: .about
        case .calendarSettings: .calendar
        case .focusSettings: .focus
        case .panelSettings: .panelWindow
        case .menuBarSettings: .menuBar
        case .dashboardSettings: .todayDashboard
        case .habitSettings: .habitPreferences
        case .taskSettings: .taskPreferences
        case .advancedSettings: .advanced
        default: nil
        }
    }

    var group: String {
        if page != nil { return "Navigation" }
        if category != nil { return "Settings" }
        switch self {
        case .newTask, .quickAdd, .selectTasks: return "Tasks"
        case .newHabit: return "Habits"
        case .calendarToday: return "Calendar"
        case .focusStart, .focusPause, .focusHistory: return "Focus"
        case .panelPin, .panelMode: return "Panel"
        default: return "Application"
        }
    }

    var title: String {
        if let page { return page.title }
        if let category { return category.rawValue }
        switch self {
        case .newTask: return "New Task"
        case .newHabit: return "New Habit"
        case .quickAdd: return "Quick Add Task"
        case .calendarToday: return "Calendar Today"
        case .syncNow: return "Sync Now"
        case .panelMode: return "Toggle Panel Size"
        case .undo: return "Undo"
        case .redo: return "Redo"
        case .selectTasks: return "Select Tasks"
        case .commandPalette: return "Command Palette"
        case .focusStart: return "Start Focus"
        case .focusPause: return "Pause or Resume Focus"
        case .focusHistory: return "Focus History"
        case .panelPin: return "Toggle Panel Pin"
        default: return rawValue
        }
    }

    var defaultShortcut: Shortcut {
        let key: Int
        var flags = cmdKey
        switch self {
        case .today: key = kVK_ANSI_1
        case .tasks: key = kVK_ANSI_2
        case .habits: key = kVK_ANSI_3
        case .settings: key = kVK_ANSI_Comma
        case .account: key = kVK_ANSI_5
        case .general, .appearance, .notifications, .layout, .shortcuts, .syncSettings, .about:
            let keys = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7]
            key = keys[SettingsCategory.allCases.firstIndex(of: category!)!]
            flags |= optionKey
        case .newTask: key = kVK_ANSI_T
        case .newHabit: key = kVK_ANSI_N; flags |= shiftKey
        case .quickAdd: key = kVK_ANSI_N
        case .calendarToday: key = kVK_ANSI_T; flags |= shiftKey
        case .syncNow: key = kVK_ANSI_R
        case .calendarSettings: key = kVK_ANSI_8; flags |= optionKey
        case .focusSettings: key = kVK_ANSI_9; flags |= optionKey
        case .panelSettings: key = kVK_ANSI_P; flags |= optionKey
        case .menuBarSettings: key = kVK_ANSI_M; flags |= optionKey
        case .dashboardSettings: key = kVK_ANSI_D; flags |= optionKey
        case .habitSettings: key = kVK_ANSI_J; flags |= optionKey
        case .taskSettings: key = kVK_ANSI_T; flags |= optionKey
        case .advancedSettings: key = kVK_ANSI_A; flags |= optionKey
        case .focusStart: key = kVK_ANSI_F; flags |= optionKey
        case .focusPause: key = kVK_ANSI_R; flags |= optionKey
        case .focusHistory: key = kVK_ANSI_H; flags |= optionKey | shiftKey
        case .panelPin: key = kVK_ANSI_P; flags |= shiftKey
        case .commandPalette: key = kVK_ANSI_K
        case .selectTasks: key = kVK_ANSI_A
        case .undo: key = kVK_ANSI_Z
        case .redo: key = kVK_ANSI_Z; flags |= shiftKey
        case .panelMode: key = kVK_ANSI_E; flags |= shiftKey
        }
        return Shortcut(keyCode: UInt32(key), modifiers: UInt32(flags))
    }
}

enum GlobalCommand: String, CaseIterable, Identifiable {
    case palette, capture

    var id: Self { self }
    var title: String { self == .palette ? "Open Command Palette" : "Quick Capture Task" }

    var defaultShortcut: Shortcut {
        let key = self == .palette ? kVK_ANSI_K : kVK_ANSI_T
        let modifiers = cmdKey | optionKey | controlKey | (Config.isDevelopment ? shiftKey : 0)
        return Shortcut(keyCode: UInt32(key), modifiers: UInt32(modifiers))
    }
}

extension Shortcut {
    var menuModifiers: NSEvent.ModifierFlags {
        var flags = NSEvent.ModifierFlags()
        if modifiers & UInt32(cmdKey) != 0 { flags.insert(.command) }
        if modifiers & UInt32(optionKey) != 0 { flags.insert(.option) }
        if modifiers & UInt32(controlKey) != 0 { flags.insert(.control) }
        if modifiers & UInt32(shiftKey) != 0 { flags.insert(.shift) }
        return flags
    }

    var menuKey: String {
        if keyCode == UInt32(kVK_Space) { return " " }
        let key = Self.keyName(keyCode).lowercased()
        return key.count == 1 ? key : ""
    }

    var isReserved: Bool {
        let code = Int(keyCode)
        let flags = Int(modifiers)
        if code == kVK_Space && (flags == cmdKey || flags == controlKey) { return true }
        if code == kVK_Tab && flags & cmdKey != 0 { return true }
        if flags == cmdKey {
            return [kVK_ANSI_A, kVK_ANSI_C, kVK_ANSI_H, kVK_ANSI_M, kVK_ANSI_Q,
                    kVK_ANSI_V, kVK_ANSI_W, kVK_ANSI_X, kVK_ANSI_Z, kVK_ANSI_Grave].contains(code)
        }
        return (code == kVK_ANSI_H && flags == cmdKey | optionKey) ||
               (code == kVK_ANSI_Z && flags == cmdKey | shiftKey) ||
               ([kVK_ANSI_F, kVK_ANSI_S, kVK_Space].contains(code) && flags == cmdKey | controlKey)
    }
}
