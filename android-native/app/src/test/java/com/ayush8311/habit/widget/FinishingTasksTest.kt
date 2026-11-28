package com.ayush8311.habit.widget

import com.ayush8311.habit.domain.TaskItem
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

/** A task ticked off on a widget is drawn done for a moment, then leaves; never flashes back. */
class FinishingTasksTest {
    private val today = "2026-10-25"
    private fun task(id: String, completedAt: Long? = null) = TaskItem(id, null, id, "", today, null, null, completedAt, 1L, id.hashCode().toDouble())
    private fun select(tasks: List<TaskItem>, finishing: Map<String, WidgetRules.Finishing>) =
        WidgetRules.selectTasks(1, null, emptyList(), tasks, emptySet(), today, finishing)

    @Before
    fun reset() {
        FinishingTasks.entries.value.forEach { (id, entry) -> FinishingTasks.end(id, entry) }
    }

    @Test
    fun `a ticked task stays in its place, drawn done, before and after it is saved`() {
        val tap = WidgetRules.Finishing(startedAt = 10_000)
        // Tapped, not yet saved: still shown, as done (no flash back to pending).
        val before = select(listOf(task("a"), task("b"), task("c")), mapOf("b" to tap))
        assertEquals(listOf("a", "b", "c"), before.tasks.map { it.id })
        assertEquals(setOf("b"), before.finishing)
        // Saved: still shown, in the same place, until the entry ends.
        val after = select(listOf(task("a"), task("b", completedAt = 10_050), task("c")), mapOf("b" to tap.copy(saved = true)))
        assertEquals(listOf("a", "b", "c"), after.tasks.map { it.id })
        assertEquals(setOf("b"), after.finishing)
        // Entry over: gone.
        assertEquals(listOf("a", "c"), select(listOf(task("a"), task("b", completedAt = 10_050), task("c")), emptyMap()).tasks.map { it.id })
    }

    @Test
    fun `undone elsewhere, or completed earlier, it is shown as it is`() {
        val tap = WidgetRules.Finishing(startedAt = 10_000, saved = true)
        // Un-ticked in the app meanwhile: pending again, drawn pending.
        val undone = select(listOf(task("b")), mapOf("b" to tap))
        assertEquals(listOf("b"), undone.tasks.map { it.id })
        assertTrue(undone.finishing.isEmpty())
        // A completion from long before the tap isn't this tap's: not shown.
        assertTrue(select(listOf(task("b", completedAt = 1_000)), mapOf("b" to tap)).tasks.isEmpty())
    }

    @Test
    fun `a repeated tap does nothing, and only its own entry ends it`() {
        val first = FinishingTasks.begin("t", 1_000)
        assertNotNull(first)
        assertNull(FinishingTasks.begin("t", 1_100))
        FinishingTasks.saved("t", first!!)
        assertEquals(true, FinishingTasks.entries.value["t"]?.saved)
        // An older entry for the same id can't end a newer one.
        FinishingTasks.end("t", WidgetRules.Finishing(startedAt = 500))
        assertNotNull(FinishingTasks.entries.value["t"])
        FinishingTasks.end("t", first)
        assertNull(FinishingTasks.entries.value["t"])
    }
}
