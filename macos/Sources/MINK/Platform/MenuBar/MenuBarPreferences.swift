enum MenuBarMode: String, CaseIterable, Identifiable {
    case icon = "MINK Icon"
    case taskProgress = "Task Progress"
    case habitProgress = "Habit Progress"
    case combined = "Tasks and Habits"
    case remaining = "Remaining Tasks"
    case next = "Next Scheduled Task"
    case timer = "Focus Timer"

    var id: Self { self }
}
