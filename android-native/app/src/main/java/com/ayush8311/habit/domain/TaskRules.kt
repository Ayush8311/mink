package com.ayush8311.habit.domain

import com.ayush8311.habit.core.Dates
import java.time.LocalDateTime

/** Task views and rules, ported from src/lib/tasks.js. */
object TaskRules {
    const val MAX_TASK_NAME = 100
    const val MAX_TASK_NOTES = 1000
    const val MAX_LIST_NAME = 40

    private val timePattern = Regex("""^([01]\d|2[0-3]):[0-5]\d$""")
    fun isTime(value: String?): Boolean = value != null && timePattern.matches(value)

    /** Today's tasks from every list: due today, pending or done. A view, never a copy. */
    fun todays(tasks: List<TaskItem>, todayKey: String): List<TaskItem> = tasks.filter { it.dueDate == todayKey }

    /** General tasks: in no list, except those due today (they're under Today). */
    fun general(tasks: List<TaskItem>, todayKey: String): List<TaskItem> =
        tasks.filter { it.listId == null && it.dueDate != todayKey }

    fun inList(tasks: List<TaskItem>, listId: String?): List<TaskItem> = tasks.filter { it.listId == listId }

    fun validateTaskName(name: String): String? {
        val trimmed = name.trim()
        if (trimmed.isEmpty()) return "Give your task a name."
        if (trimmed.length > MAX_TASK_NAME) return "Keep it under $MAX_TASK_NAME characters."
        return null
    }

    fun validateListName(name: String, existingLower: Set<String>): String? {
        val trimmed = name.trim()
        if (trimmed.isEmpty()) return "Give your list a name."
        if (trimmed.length > MAX_LIST_NAME) return "Keep it under $MAX_LIST_NAME characters."
        if (trimmed.lowercase() in existingLower) return "You already have a list with this name."
        return null
    }

    /** The editable fields, cleaned: a time without a date is dropped. */
    fun normalise(fields: TaskFields): TaskFields {
        val date = fields.dueDate?.takeIf { Dates.isDateKey(it) }
        return fields.copy(
            name = fields.name.trim().take(MAX_TASK_NAME),
            notes = fields.notes.trim().take(MAX_TASK_NOTES),
            dueDate = date,
            dueTime = if (date != null && isTime(fields.dueTime)) fields.dueTime else null,
        )
    }

    fun formatTime(time: String): String {
        val (h, m) = time.split(":").map { it.toInt() }
        val hour = if (h % 12 == 0) 12 else h % 12
        return "$hour:${m.toString().padStart(2, '0')} ${if (h < 12) "AM" else "PM"}"
    }

    /** "Today · 3:30 PM", or null for an undated task. */
    fun formatDue(task: TaskItem, todayKey: String): String? {
        val date = task.dueDate ?: return null
        val label = Dates.formatDueDate(date, todayKey)
        return if (task.dueTime != null) "$label · ${formatTime(task.dueTime)}" else label
    }

    fun isOverdue(task: TaskItem, todayKey: String, now: LocalDateTime = Dates.nowLocal()): Boolean {
        if (task.completedAt != null || task.dueDate == null) return false
        if (task.dueDate != todayKey) return task.dueDate < todayKey
        val time = task.dueTime ?: return false
        val current = "%02d:%02d".format(now.hour, now.minute)
        return time < current
    }

    /** The next whole hour today (if before 11 PM), otherwise 9:00 AM. */
    fun suggestedTime(dateKey: String, todayKey: String, now: LocalDateTime = Dates.nowLocal()): String =
        if (dateKey == todayKey && now.hour < 23) "%02d:00".format(now.hour + 1) else "09:00"

    // ── Completed-task retention ──

    /**
     * Whether a completed task has passed its retention period. A task completed
     * before retention existed on this account counts from [retentionSince], so
     * upgrading never deletes old completed tasks the moment the app opens.
     */
    fun isExpired(task: TaskItem, retention: TaskRetention, retentionSince: Long, now: Long): Boolean {
        val period = retention.millis ?: return false
        val completedAt = task.completedAt ?: return false
        return maxOf(completedAt, retentionSince) + period <= now
    }
}

/** Ordering, ported from src/lib/order.js. Positions are what is stored and synced. */
object Ordering {
    /**
     * New positions after reordering a subset: the items named in [orderedIds] take
     * over, in the new order, the positions those items already occupy. Items not
     * named keep theirs, so reordering pending tasks never moves completed ones.
     */
    fun reorderSubset(current: List<Pair<String, Double>>, orderedIds: List<String>): Map<String, Double> {
        val known = current.associate { it.first to it.second }
        val named = orderedIds.distinct().filter { it in known }
        val slots = named.map { known.getValue(it) }.sorted()
        // Equal positions (two devices added at once) are spread so the order sticks.
        val distinct = if (slots.toSet().size == slots.size) slots else slots.indices.map { slots.first() + it * 1e-3 }
        return named.zip(distinct).filter { (id, position) -> known[id] != position }.toMap()
    }
}
