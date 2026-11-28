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
    /** [finishing]: ids among [tasks] drawn done (ticked, struck through) for a moment before they leave. */
    data class TaskSelection(
        val title: String,
        val tasks: List<TaskItem>,
        val listId: String?,
        val dueToday: Boolean,
        val finishing: Set<String> = emptySet(),
    )

    /**
     * A task ticked off on a widget a moment ago. [startedAt] is when the circle was
     * tapped; [saved] turns true once the completion is stored.
     */
    data class Finishing(val startedAt: Long, val saved: Boolean = false)

    /** The completion may be stamped a little before the tap was recorded (clock steps). */
    private const val CLOCK_SLACK_MS = 2_000L

    /**
     * Whether [task] is still shown, drawn done, after a tap on its circle:
     *  - before the completion is saved, yes (so it never flashes back to pending);
     *  - once saved, only while it is completed by that tap. Undone elsewhere, or
     *    completed earlier (another task that reused an id), it is shown as it is.
     */
    fun isFinishing(task: TaskItem, entry: Finishing?): Boolean {
        entry ?: return false
        val completedAt = task.completedAt ?: return !entry.saved
        return completedAt >= entry.startedAt - CLOCK_SLACK_MS
    }

    /**
     * The task widget's rows: pending tasks due today (or in the chosen list), minus
     * the ones hidden from this widget. A list from another account, or a deleted
     * one, falls back to Today. A task just ticked off on a widget stays in its place,
     * drawn done, while it is in [finishing].
     */
    fun selectTasks(
        widgetId: Int,
        config: WidgetConfigEntity?,
        lists: List<TaskList>,
        all: List<TaskItem>,
        hidden: Set<String>,
        todayKey: String,
        finishing: Map<String, Finishing> = emptyMap(),
    ): TaskSelection {
        val chosen = config ?: WidgetConfigEntity(widgetId, "tasks", "today", null)
        val list = chosen.listId?.let { id -> lists.firstOrNull { it.id == id } }?.takeIf { chosen.source == "list" }
        val source = if (list != null) TaskRules.inList(all, list.id) else TaskRules.todays(all, todayKey)
        val leaving = source.filter { it.id !in hidden && isFinishing(it, finishing[it.id]) }.map { it.id }.toSet()
        return TaskSelection(
            title = list?.name ?: "Today",
            tasks = source.filter { it.id !in hidden && (!it.isDone || it.id in leaving) },
            listId = list?.id,
            dueToday = list == null,
            finishing = leaving,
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
