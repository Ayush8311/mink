package com.ayush8311.habit.widget

import com.ayush8311.habit.data.db.WidgetConfigEntity
import com.ayush8311.habit.domain.Completions
import com.ayush8311.habit.domain.Habit
import com.ayush8311.habit.domain.Stats
import com.ayush8311.habit.domain.TaskItem
import com.ayush8311.habit.domain.TaskList
import com.ayush8311.habit.domain.TaskRules

/** What the widgets show, as plain functions of the data (no Android, so unit-testable). */
object WidgetRules {
    data class TaskSelection(val title: String, val tasks: List<TaskItem>, val listId: String?, val dueToday: Boolean)

    /**
     * The task widget's rows: pending tasks due today (or in the chosen list), minus
     * the ones hidden from this widget. A list from another account, or a deleted
     * one, falls back to Today.
     */
    fun selectTasks(
        widgetId: Int,
        config: WidgetConfigEntity?,
        lists: List<TaskList>,
        all: List<TaskItem>,
        hidden: Set<String>,
        todayKey: String,
    ): TaskSelection {
        val chosen = config ?: WidgetConfigEntity(widgetId, "tasks", "today", null)
        val list = chosen.listId?.let { id -> lists.firstOrNull { it.id == id } }?.takeIf { chosen.source == "list" }
        val source = if (list != null) TaskRules.inList(all, list.id) else TaskRules.todays(all, todayKey)
        return TaskSelection(
            title = list?.name ?: "Today",
            tasks = source.filter { !it.isDone && it.id !in hidden },
            listId = list?.id,
            dueToday = list == null,
        )
    }

    data class HabitSummary(val doneToday: Set<String>, val due: Int, val doneDue: Int)

    /** The same figures as the Habit page's progress ring. */
    fun habitSummary(habits: List<Habit>, completions: Completions, todayKey: String) = HabitSummary(
        doneToday = habits.filter { completions[it.id]?.contains(todayKey) == true }.map { it.id }.toSet(),
        due = Stats.applicableHabits(habits, completions, todayKey).size,
        doneDue = Stats.countCompletedOn(habits, completions, todayKey),
    )
}
