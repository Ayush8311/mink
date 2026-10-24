package com.ayush8311.habit.widget

import android.app.Application
import com.ayush8311.habit.core.Dates
import com.ayush8311.habit.data.MinkRepository
import com.ayush8311.habit.data.db.WidgetConfigEntity
import com.ayush8311.habit.data.db.WidgetExclusionEntity
import com.ayush8311.habit.domain.Habit
import com.ayush8311.habit.domain.HabitFields
import com.ayush8311.habit.domain.TaskFields
import com.ayush8311.habit.domain.TaskItem
import com.ayush8311.habit.domain.TaskList
import com.ayush8311.habit.testing.TestClock
import com.ayush8311.habit.testing.inMemoryDb
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class WidgetRulesTest {
    private val today = "2026-10-24"
    private fun task(id: String, due: String? = null, list: String? = null, done: Boolean = false) =
        TaskItem(id, list, id, "", due, null, null, if (done) 1L else null, 1L, 0.0)

    private val lists = listOf(TaskList("l1", "Errands", 1, 0.0))
    private val tasks = listOf(
        task("today-open", due = today),
        task("today-done", due = today, done = true),
        task("today-in-list", due = today, list = "l1"),
        task("tomorrow", due = "2026-10-25"),
        task("list-open", list = "l1"),
        task("list-done", list = "l1", done = true),
    )

    @Test
    fun `default widget shows pending tasks due today from every list`() {
        val s = WidgetRules.selectTasks(7, null, lists, tasks, emptySet(), today)
        assertEquals("Today", s.title)
        assertTrue(s.dueToday)
        assertEquals(listOf("today-open", "today-in-list"), s.tasks.map { it.id })
    }

    @Test
    fun `list widget shows that list's pending tasks`() {
        val s = WidgetRules.selectTasks(7, WidgetConfigEntity(7, "tasks", "list", "l1"), lists, tasks, emptySet(), today)
        assertEquals("Errands", s.title)
        assertEquals("l1", s.listId)
        assertFalse(s.dueToday)
        assertEquals(listOf("today-in-list", "list-open"), s.tasks.map { it.id })
    }

    @Test
    fun `hidden tasks are left out of that widget only`() {
        val hidden = setOf("today-open")
        assertEquals(listOf("today-in-list"), WidgetRules.selectTasks(7, null, lists, tasks, hidden, today).tasks.map { it.id })
        assertEquals(2, WidgetRules.selectTasks(8, null, lists, tasks, emptySet(), today).tasks.size)
    }

    @Test
    fun `a deleted or foreign list falls back to Today`() {
        val s = WidgetRules.selectTasks(7, WidgetConfigEntity(7, "tasks", "list", "gone"), lists, tasks, emptySet(), today)
        assertEquals("Today", s.title)
        assertTrue(s.dueToday)
        assertEquals(null, s.listId)
    }

    @Test
    fun `habit summary matches the progress ring, honouring schedules`() {
        val everyDay = Habit("a", "A", "book", null, "sage", "2026-10-01", null, 0.0)
        // 2026-10-24 is a Saturday (6): a weekday-only habit isn't due.
        val weekdays = Habit("b", "B", "book", null, "sage", "2026-10-01", listOf(1, 2, 3, 4, 5), 1.0)
        val notStarted = Habit("c", "C", "book", null, "sage", "2026-11-01", null, 2.0)
        val summary = WidgetRules.habitSummary(listOf(everyDay, weekdays, notStarted), mapOf("a" to setOf(today), "b" to setOf(today)), today)
        assertEquals(setOf("a", "b"), summary.doneToday)
        assertEquals(1, summary.due)
        assertEquals(1, summary.doneDue)
    }

    /** The widget's live updates: the same Room flows and rules as TaskWidget.observe. */
    @Test
    fun `widget data follows changes made in the app or from the widget`() = runBlocking {
        val db = inMemoryDb()
        val repo = MinkRepository(db, TestClock())
        val todayKey = Dates.todayKey()
        val widgetId = 42
        val live = combine(
            db.widgets().observeConfig(widgetId), repo.taskLists, repo.tasks, db.widgets().observeExclusions(widgetId),
        ) { config, lists, all, hidden -> WidgetRules.selectTasks(widgetId, config, lists, all, hidden.toSet(), todayKey) }
            .distinctUntilChanged()
        suspend fun ids(predicate: (List<String>) -> Boolean) = withTimeout(5_000) { live.first { predicate(it.tasks.map { t -> t.id }) } }.tasks.map { it.id }

        repo.addTask("a", TaskFields("A", "", todayKey, null, null, null))
        repo.addTask("b", TaskFields("B", "", todayKey, null, null, null))
        assertEquals(listOf("a", "b"), ids { it.size == 2 })

        repo.setTaskCompleted("a", true) // the widget's circle tap
        assertEquals(listOf("b"), ids { "a" !in it })

        db.widgets().exclude(WidgetExclusionEntity(widgetId, "b")) // "Hide from this widget"
        assertEquals(emptyList<String>(), ids { it.isEmpty() })

        db.widgets().clearExclusions(widgetId)
        repo.setTaskCompleted("a", false)
        assertEquals(listOf("a", "b"), ids { it.size == 2 })
        db.close()
    }

    @Test
    fun `habit widget data follows check-ins`() = runBlocking {
        val db = inMemoryDb()
        val repo = MinkRepository(db, TestClock())
        val todayKey = Dates.todayKey()
        val id = repo.addHabit(HabitFields("Read", "book", null, "ocean", null))
        val live = combine(repo.habits, repo.completions) { h, c -> WidgetRules.habitSummary(h, c, todayKey) }
        repo.toggleCompletion(id, todayKey) // the widget's habit tap
        assertEquals(1, withTimeout(5_000) { live.first { it.doneDue == 1 } }.due)
        repo.toggleCompletion(id, todayKey)
        assertTrue(withTimeout(5_000) { live.first { it.doneDue == 0 } }.doneToday.isEmpty())
        db.close()
    }
}
