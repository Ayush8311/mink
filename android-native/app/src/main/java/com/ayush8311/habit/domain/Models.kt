package com.ayush8311.habit.domain

import androidx.compose.runtime.Immutable

/** A habit, as in the web app's state (src/lib/storage.js). Ordered by [position]. */
@Immutable
data class Habit(
    val id: String,
    val name: String,
    val icon: String,
    val emoji: String?,
    val color: String,
    /** Local "YYYY-MM-DD" the habit starts; null for habits saved before this existed. */
    val createdOn: String?,
    /** Weekdays (0 = Sunday … 6 = Saturday), 1–6 of them; null = every day. */
    val schedule: List<Int>?,
    val position: Double,
)

enum class Priority(val id: String, val label: String) {
    LOW("low", "Low"),
    MEDIUM("medium", "Medium"),
    HIGH("high", "High");

    companion object {
        fun from(id: String?): Priority? = entries.firstOrNull { it.id == id }
    }
}

/** A one-off task (src/lib/tasks.js). Ordered by [position]; never part of habit statistics. */
@Immutable
data class TaskItem(
    val id: String,
    /** null: in no list (shown under General Tasks). */
    val listId: String?,
    val name: String,
    val notes: String,
    /** Local "YYYY-MM-DD" or null. */
    val dueDate: String?,
    /** Local "HH:MM" (24-hour), only with a dueDate. */
    val dueTime: String?,
    val priority: Priority?,
    /** Epoch ms when completed; null while pending. */
    val completedAt: Long?,
    val createdAt: Long,
    val position: Double,
) {
    val isDone: Boolean get() = completedAt != null
}

@Immutable
data class TaskList(
    val id: String,
    val name: String,
    val createdAt: Long,
    val position: Double,
)

/** habitId → the days it was checked off. */
typealias Completions = Map<String, Set<String>>

/** Editable habit fields, as the habit form submits them. */
data class HabitFields(
    val name: String,
    val icon: String,
    val emoji: String?,
    val color: String,
    val schedule: List<Int>?,
)

/** Editable task fields, as the task form submits them. */
data class TaskFields(
    val name: String,
    val notes: String,
    val dueDate: String?,
    val dueTime: String?,
    val priority: Priority?,
    val listId: String?,
)
