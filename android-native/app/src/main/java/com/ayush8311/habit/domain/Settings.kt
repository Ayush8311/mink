package com.ayush8311.habit.domain

import androidx.compose.runtime.Immutable

/**
 * Preferences shared by the Android and web apps. Each is stored and synced as its
 * own row (key → JSON value) in user_settings, under the same keys and values the
 * web app keeps in `state.preferences` (src/lib/preferences.js). Absent = default.
 */
enum class Theme(val id: String) { LIGHT("light"), DARK("dark"), SYSTEM("system") }

/** Which main sections are enabled. Hiding one never deletes its data. */
enum class Sections(val id: String, val label: String) {
    BOTH("both", "Both"),
    HABITS("habits", "Habits only"),
    TASKS("tasks", "Tasks only");

    val showsHabits get() = this != TASKS
    val showsTasks get() = this != HABITS
}

enum class PageLayout(val id: String) { SEPARATE("separate"), COMBINED("combined") }

enum class TaskRetention(val id: String, val label: String, val millis: Long?) {
    NEVER("never", "Never", null),
    ONE_DAY("1d", "After 1 day", 24L * 3600_000),
    TWO_DAYS("2d", "After 2 days", 48L * 3600_000),
    SEVEN_DAYS("7d", "After 7 days", 7L * 24 * 3600_000),
    THIRTY_DAYS("30d", "After 30 days", 30L * 24 * 3600_000),
}

@Immutable
data class AppSettings(
    val theme: Theme = Theme.LIGHT,
    val pageLayout: PageLayout = PageLayout.SEPARATE,
    /** Combined page: tasks above habits. */
    val combinedTasksFirst: Boolean = true,
    /** Separate pages: the page the app opens on ('tasks' or 'today'). */
    val openingPage: String = "tasks",
    /** Add new bar: task on the left. */
    val addBarTasksFirst: Boolean = false,
    /** Tab bar: Tasks before Habit. */
    val pageTasksFirst: Boolean = true,
    val sections: Sections = Sections.BOTH,
    val taskRetention: TaskRetention = TaskRetention.TWO_DAYS,
    /** When retention started on this account (epoch ms); older completions count from here. */
    val retentionSince: Long? = null,
    /** Landscape: Tasks and Habits side by side. Off by default. */
    val splitLandscape: Boolean = false,
    /** Split landscape: Tasks on the left. */
    val splitTasksLeft: Boolean = true,
) {
    companion object {
        const val THEME = "theme"
        const val PAGE_LAYOUT = "pageLayout"
        const val COMBINED_ORDER = "combinedOrder"
        const val OPENING_PAGE = "openingPage"
        const val ADD_BAR_ORDER = "addBarOrder"
        const val PAGE_ORDER = "pageOrder"
        const val SECTIONS = "sections"
        const val TASK_RETENTION = "taskRetention"
        const val RETENTION_SINCE = "retentionSince"
        const val SPLIT_LANDSCAPE = "splitLandscape"
        const val SPLIT_ORDER = "splitOrder"

        /** Builds settings from stored key → raw JSON values; unknown values fall back to defaults. */
        fun from(values: Map<String, String>): AppSettings {
            fun str(key: String): String? = values[key]?.trim()?.removeSurrounding("\"")
            val d = AppSettings()
            return AppSettings(
                theme = Theme.entries.firstOrNull { it.id == str(THEME) } ?: d.theme,
                pageLayout = PageLayout.entries.firstOrNull { it.id == str(PAGE_LAYOUT) } ?: d.pageLayout,
                combinedTasksFirst = str(COMBINED_ORDER)?.let { it != "habits-first" } ?: d.combinedTasksFirst,
                openingPage = str(OPENING_PAGE)?.takeIf { it == "tasks" || it == "today" } ?: d.openingPage,
                addBarTasksFirst = str(ADD_BAR_ORDER)?.let { it == "tasks-first" } ?: d.addBarTasksFirst,
                pageTasksFirst = str(PAGE_ORDER)?.let { it != "habits-first" } ?: d.pageTasksFirst,
                sections = Sections.entries.firstOrNull { it.id == str(SECTIONS) } ?: d.sections,
                taskRetention = TaskRetention.entries.firstOrNull { it.id == str(TASK_RETENTION) } ?: d.taskRetention,
                retentionSince = str(RETENTION_SINCE)?.toDoubleOrNull()?.toLong(),
                splitLandscape = str(SPLIT_LANDSCAPE)?.let { it == "true" } ?: d.splitLandscape,
                splitTasksLeft = str(SPLIT_ORDER)?.let { it != "habits-tasks" } ?: d.splitTasksLeft,
            )
        }

        fun json(value: String) = "\"$value\""
    }
}
