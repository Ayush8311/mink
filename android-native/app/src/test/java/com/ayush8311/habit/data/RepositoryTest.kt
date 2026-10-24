package com.ayush8311.habit.data

import android.app.Application
import com.ayush8311.habit.core.Dates
import com.ayush8311.habit.domain.AppSettings
import com.ayush8311.habit.domain.HabitFields
import com.ayush8311.habit.domain.TaskFields
import com.ayush8311.habit.testing.TestClock
import com.ayush8311.habit.testing.inMemoryDb
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** Task completion, deletion (tombstones), retention and check-ins, on a real Room database. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class RepositoryTest {
    private val db = inMemoryDb()
    private val clock = TestClock()
    private val repo = MinkRepository(db, clock)
    private val changes = mutableListOf<MinkRepository.Kind>()

    init {
        repo.onLocalChange = { changes += it }
    }

    private fun fields(name: String, due: String? = null, list: String? = null) = TaskFields(name, "", due, null, null, list)

    @After
    fun close() = db.close()

    @Test
    fun `completing stamps completedAt and queues the change, reopening clears it`() = runBlocking {
        repo.addTask("t1", fields("Write report"))
        db.tasks().markClean("t1", db.tasks().get("t1")!!.updatedAt)
        clock.advance(1000)
        repo.setTaskCompleted("t1", true)
        val done = db.tasks().get("t1")!!
        assertEquals(clock.now, done.completedAt)
        assertTrue(done.dirty)
        assertTrue(MinkRepository.Kind.TASKS in changes)

        clock.advance(1000)
        repo.setTaskCompleted("t1", false)
        assertNull(db.tasks().get("t1")!!.completedAt)
    }

    @Test
    fun `completing twice is a no-op`() = runBlocking {
        repo.addTask("t1", fields("Once"))
        repo.setTaskCompleted("t1", true)
        val first = db.tasks().get("t1")!!
        clock.advance(5000)
        repo.setTaskCompleted("t1", true)
        assertEquals(first, db.tasks().get("t1"))
    }

    @Test
    fun `updatedAt always increases, even if the clock goes backwards`() = runBlocking {
        repo.addTask("t1", fields("A"))
        val first = db.tasks().get("t1")!!.updatedAt
        clock.now -= 60_000
        repo.updateTask("t1", fields("B"))
        assertTrue(db.tasks().get("t1")!!.updatedAt > first)
    }

    @Test
    fun `adding the same form twice adds one task`() = runBlocking {
        assertTrue(repo.addTask("t1", fields("Milk")))
        assertFalse(repo.addTask("t1", fields("Milk")))
        assertEquals(1, repo.currentTasks().size)
    }

    @Test
    fun `deleting leaves a tombstone that is hidden, queued and never edited again`() = runBlocking {
        repo.addTask("t1", fields("Gone"))
        assertNotNull(repo.deleteTask("t1"))
        val row = db.tasks().get("t1")!!
        assertTrue(row.deleted)
        assertTrue(row.dirty)
        assertNull(repo.task("t1"))
        assertTrue(repo.currentTasks().isEmpty())
        // Edits and completion of a deleted task are ignored.
        repo.updateTask("t1", fields("Back?"))
        repo.setTaskCompleted("t1", true)
        assertEquals(row, db.tasks().get("t1"))
        assertNull(repo.deleteTask("t1"))
    }

    @Test
    fun `undo restores a deleted task as a copy with a new id`() = runBlocking {
        repo.addTask("t1", fields("Oops", due = "2026-10-24"))
        val deleted = repo.deleteTask("t1")!!
        val id = repo.restoreTask(deleted)
        assertNotEquals("t1", id)
        val restored = repo.task(id)!!
        assertEquals("Oops", restored.name)
        assertEquals("2026-10-24", restored.dueDate)
        assertTrue(db.tasks().get("t1")!!.deleted)
    }

    @Test
    fun `deleting a list keeps its tasks, in no list`() = runBlocking {
        val list = repo.addTaskList("Errands")!!
        repo.addTask("t1", fields("Post office", list = list))
        repo.deleteTaskList(list)
        assertTrue(db.taskLists().get(list)!!.deleted)
        assertNull(repo.task("t1")!!.listId)
        // New tasks can't be put in the deleted list.
        repo.addTask("t2", fields("Later", list = list))
        assertNull(repo.task("t2")!!.listId)
    }

    @Test
    fun `clearing completed tasks deletes only completed ones`() = runBlocking {
        repo.addTask("open", fields("Open"))
        repo.addTask("done", fields("Done"))
        repo.setTaskCompleted("done", true)
        assertEquals(1, repo.clearCompletedTasks())
        assertNotNull(repo.task("open"))
        assertTrue(db.tasks().get("done")!!.deleted)
    }

    @Test
    fun `retention deletes completed tasks only after the period, never open or reopened ones`() = runBlocking {
        repo.setSetting(AppSettings.RETENTION_SINCE, "0")
        repo.addTask("old", fields("Old"))
        repo.addTask("recent", fields("Recent"))
        repo.addTask("open", fields("Open"))
        repo.addTask("reopened", fields("Reopened"))
        repo.setTaskCompleted("old", true)
        repo.setTaskCompleted("reopened", true)
        clock.advance(47 * 3600_000L)
        repo.setTaskCompleted("recent", true)
        repo.setTaskCompleted("reopened", false)
        clock.advance(2 * 3600_000L) // "old" is now 49 h past completion; default is 48 h

        assertEquals(1, repo.applyRetention())
        assertTrue(db.tasks().get("old")!!.deleted)
        assertNotNull(repo.task("recent"))
        assertNotNull(repo.task("open"))
        assertNotNull(repo.task("reopened"))
        assertEquals(0, repo.applyRetention()) // idempotent
    }

    @Test
    fun `retention counts from when it started, so an upgrade deletes nothing at once`() = runBlocking {
        repo.addTask("ancient", fields("Done long ago"))
        clock.now = 1_000L
        repo.setTaskCompleted("ancient", true)
        clock.now = 1_800_000_000_000L
        // No retentionSince yet: it starts now.
        assertEquals(0, repo.applyRetention())
        assertEquals(clock.now, repo.currentSettings().retentionSince)
        clock.advance(49 * 3600_000L)
        assertEquals(1, repo.applyRetention())
    }

    @Test
    fun `retention set to never keeps everything`() = runBlocking {
        repo.setSetting(AppSettings.TASK_RETENTION, AppSettings.json("never"))
        repo.setSetting(AppSettings.RETENTION_SINCE, "0")
        repo.addTask("t", fields("Keep"))
        repo.setTaskCompleted("t", true)
        clock.advance(365L * 24 * 3600_000)
        assertEquals(0, repo.applyRetention())
    }

    @Test
    fun `check-ins - future days and deleted habits are ignored, un-checks are recorded`() = runBlocking {
        val id = repo.addHabit(HabitFields("Read", "book", null, "ocean", null))
        val today = Dates.todayKey()
        repo.setCompletion(id, Dates.addDays(today, 1), true)
        assertTrue(repo.currentCompletions()[id].isNullOrEmpty())

        repo.toggleCompletion(id, today)
        assertEquals(setOf(today), repo.currentCompletions()[id])
        repo.toggleCompletion(id, today)
        val row = db.completions().get(id, today)!!
        assertFalse(row.done) // kept as an un-check so it syncs
        assertTrue(row.dirty)

        repo.deleteHabit(id)
        repo.setCompletion(id, today, true)
        assertFalse(db.completions().get(id, today)!!.done)
    }

    @Test
    fun `wiping the device copy removes data and sync state but marks it pristine`() = runBlocking {
        repo.addTask("t1", fields("Mine"))
        repo.putMeta(MinkRepository.META_OWNER, "someone")
        repo.putMeta("sync.someone.cursor.tasks", "x")
        repo.wipeLocalData()
        assertNull(db.tasks().get("t1"))
        assertNull(repo.meta(MinkRepository.META_OWNER))
        assertNull(repo.meta("sync.someone.cursor.tasks"))
        assertTrue(repo.isPristine())
        assertEquals(0, repo.pendingChanges())
    }
}
