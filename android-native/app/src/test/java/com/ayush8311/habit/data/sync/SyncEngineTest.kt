package com.ayush8311.habit.data.sync

import android.app.Application
import com.ayush8311.habit.core.Dates
import com.ayush8311.habit.data.MinkRepository
import com.ayush8311.habit.domain.AppSettings
import com.ayush8311.habit.domain.TaskFields
import com.ayush8311.habit.domain.Theme
import com.ayush8311.habit.testing.Device
import com.ayush8311.habit.testing.FakeSupabase
import com.ayush8311.habit.testing.USER_A
import com.ayush8311.habit.testing.USER_B
import com.ayush8311.habit.testing.bool
import com.ayush8311.habit.testing.str
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class SyncEngineTest {
    private val server = FakeSupabase()
    private val devices = mutableListOf<Device>()

    private fun device(userId: String? = USER_A): Device = Device(server, userId).also { devices += it }
    private fun Device.engine() = SyncEngine(db, repository, api, auth, clock)
    private fun fields(name: String, due: String? = null) = TaskFields(name, "", due, null, null, null)

    /** Queued habit, check-in, list and task changes (settings such as retentionSince are housekeeping). */
    private suspend fun Device.pendingData() =
        db.habits().dirtyCount() + db.completions().dirtyCount() + db.taskLists().dirtyCount() + db.tasks().dirtyCount()

    @After
    fun tearDown() = devices.forEach { it.close() }

    @Test
    fun `offline changes stay in the outbox and are pushed once online`() = runBlocking {
        val phone = device()
        val engine = phone.engine()
        phone.repository.addTask("t1", fields("Buy milk"))
        server.offline = true
        assertEquals(SyncEngine.Result.OFFLINE, engine.sync())
        assertEquals(SyncStatus.Phase.OFFLINE, engine.status.value.phase)
        assertEquals(1, phone.repository.pendingChanges())
        assertTrue(server.rows("tasks").isEmpty())

        server.offline = false
        assertEquals(SyncEngine.Result.DONE, engine.sync())
        assertEquals("Buy milk", server.row("tasks", "t1")?.str("name"))
        assertEquals(USER_A, server.row("tasks", "t1")?.str("user_id"))
        assertEquals(0, phone.pendingData())
        // Housekeeping recorded during that sync (retentionSince) goes up with the next one.
        engine.sync()
        assertEquals(0, phone.repository.pendingChanges())
    }

    @Test
    fun `settings sync per key as JSON values`() = runBlocking {
        val phone = device()
        val laptop = device()
        phone.repository.setSetting(AppSettings.THEME, AppSettings.json("dark"))
        phone.engine().sync()
        assertEquals("\"dark\"", server.rows("user_settings").first { it.str("key") == "theme" }["value"].toString())
        laptop.engine().sync()
        assertEquals(Theme.DARK, laptop.repository.currentSettings().theme)
    }

    @Test
    fun `a retried push is idempotent`() = runBlocking {
        val phone = device()
        phone.repository.addTask("t1", fields("Once"))
        phone.engine().sync()
        phone.engine().sync()
        assertEquals(1, server.rows("tasks").size)
    }

    @Test
    fun `changes from another device are pulled and not marked dirty`() = runBlocking {
        val phone = device()
        server.write("tasks", FakeSupabase.task("web-1", "From the laptop", updatedAt = 500))
        server.write("habits", FakeSupabase.habit("h1", "Read", updatedAt = 500))
        server.write("habit_completions", FakeSupabase.completion("h1", "2026-10-20", done = true, updatedAt = 500))
        assertEquals(SyncEngine.Result.DONE, phone.engine().sync())
        assertEquals("From the laptop", phone.repository.task("web-1")?.name)
        assertEquals(setOf("2026-10-20"), phone.repository.currentCompletions()["h1"])
        assertEquals(0, phone.pendingData())
    }

    @Test
    fun `newer write wins in both directions`() = runBlocking {
        val phone = device()
        val engine = phone.engine()
        phone.repository.addTask("t1", fields("Original"))
        engine.sync()
        val stamp = phone.db.tasks().get("t1")!!.updatedAt

        // Another device renamed it later: the phone takes the server's version.
        server.write("tasks", FakeSupabase.task("t1", "Renamed on web", updatedAt = stamp + 1000))
        engine.sync()
        assertEquals("Renamed on web", phone.repository.task("t1")?.name)

        // The phone renames it again, later still: its version wins on the server.
        phone.clock.now = stamp + 5000
        phone.repository.updateTask("t1", fields("Renamed on phone"))
        engine.sync()
        assertEquals("Renamed on phone", server.row("tasks", "t1")?.str("name"))
        assertEquals("Renamed on phone", phone.repository.task("t1")?.name)
    }

    @Test
    fun `a stale offline edit never overwrites a newer server version`() = runBlocking {
        val phone = device()
        val engine = phone.engine()
        phone.repository.addTask("t1", fields("v1"))
        engine.sync()
        val stamp = phone.db.tasks().get("t1")!!.updatedAt
        server.write("tasks", FakeSupabase.task("t1", "v3 from web", updatedAt = stamp + 10_000))
        // Phone edits offline with an older clock.
        phone.clock.now = stamp + 10
        phone.repository.updateTask("t1", fields("v2 offline"))
        engine.sync()
        assertEquals("v3 from web", server.row("tasks", "t1")?.str("name"))
        assertEquals("v3 from web", phone.repository.task("t1")?.name)
        assertEquals(0, phone.pendingData())
    }

    @Test
    fun `deletions are sticky across devices`() = runBlocking {
        val phone = device()
        val tablet = device()
        phone.repository.addTask("t1", fields("Shared"))
        phone.engine().sync()
        tablet.engine().sync()
        assertNotNull(tablet.repository.task("t1"))

        // Phone deletes; the tablet (offline, clock ahead) edits the same task.
        phone.repository.deleteTask("t1")
        tablet.clock.now = phone.clock.now + 60_000
        tablet.repository.updateTask("t1", fields("Edited later on tablet"))
        phone.engine().sync()
        tablet.engine().sync()
        phone.engine().sync()

        assertEquals(true, server.row("tasks", "t1")?.bool("deleted"))
        assertNull(phone.repository.task("t1"))
        assertNull(tablet.repository.task("t1"))
        // The tombstone stays in Room (so it can never be resurrected by a pull).
        assertTrue(tablet.db.tasks().get("t1")!!.deleted)
    }

    @Test
    fun `a deletion from a device whose clock is behind still wins`() = runBlocking {
        val phone = device()
        phone.repository.addTask("t1", fields("Shared"))
        phone.engine().sync()
        val stamp = phone.db.tasks().get("t1")!!.updatedAt
        server.write("tasks", FakeSupabase.task("t1", "Edited on web", updatedAt = stamp + 100_000))
        // Phone deletes before pulling that edit, with an older timestamp.
        phone.repository.deleteTask("t1")
        phone.engine().sync()
        assertEquals(true, server.row("tasks", "t1")?.bool("deleted"))
        assertNull(phone.repository.task("t1"))
    }

    @Test
    fun `an edit made during a pull loses to a deletion from another device`() = runBlocking {
        val phone = device()
        phone.repository.addTask("t1", fields("Shared"))
        phone.engine().sync()
        val stamp = phone.db.tasks().get("t1")!!.updatedAt
        server.write("tasks", FakeSupabase.task("t1", "Shared", updatedAt = stamp + 1, deleted = true))
        server.onGet = { table ->
            if (table == "tasks") {
                server.onGet = {}
                phone.clock.now = stamp + 50_000
                runBlocking { phone.repository.updateTask("t1", fields("Edited during the pull")) }
            }
        }
        phone.engine().sync()
        // Applied in the same sync that brought the deletion, not only after a later one.
        assertNull(phone.repository.task("t1"))
        phone.engine().sync()
        assertNull(phone.repository.task("t1"))
        assertEquals(true, server.row("tasks", "t1")?.bool("deleted"))
    }

    @Test
    fun `a deletion made during a pull survives a newer edit from another device`() = runBlocking {
        val phone = device()
        phone.repository.addTask("t1", fields("Shared"))
        phone.engine().sync()
        val stamp = phone.db.tasks().get("t1")!!.updatedAt
        server.write("tasks", FakeSupabase.task("t1", "Edited on web", updatedAt = stamp + 100_000))
        server.onGet = { table ->
            if (table == "tasks") {
                server.onGet = {}
                runBlocking { phone.repository.deleteTask("t1") }
            }
        }
        phone.engine().sync()
        phone.engine().sync()
        assertNull(phone.repository.task("t1"))
        assertEquals(true, server.row("tasks", "t1")?.bool("deleted"))
    }

    @Test
    fun `undoing a delete creates a new task instead of resurrecting the tombstone`() = runBlocking {
        val phone = device()
        phone.repository.addTask("t1", fields("Oops"))
        phone.engine().sync()
        val deleted = phone.repository.deleteTask("t1")!!
        val newId = phone.repository.restoreTask(deleted)
        phone.engine().sync()
        assertEquals(true, server.row("tasks", "t1")?.bool("deleted"))
        assertEquals("Oops", server.row("tasks", newId)?.str("name"))
        assertEquals(false, server.row("tasks", newId)?.bool("deleted"))
    }

    @Test
    fun `an un-check propagates like any other change`() = runBlocking {
        val phone = device()
        val laptop = device()
        server.write("habits", FakeSupabase.habit("h1", "Read", updatedAt = 1))
        phone.engine().sync()
        val today = Dates.todayKey()
        phone.repository.setCompletion("h1", today, true)
        phone.engine().sync()
        laptop.engine().sync()
        assertEquals(setOf(today), laptop.repository.currentCompletions()["h1"])

        phone.clock.advance(1000)
        phone.repository.setCompletion("h1", today, false)
        phone.engine().sync()
        laptop.engine().sync()
        assertEquals(false, server.rows("habit_completions").single().bool("done"))
        assertTrue(laptop.repository.currentCompletions()["h1"].isNullOrEmpty())
    }

    @Test
    fun `one refused row does not block the others and stays queued`() = runBlocking {
        val phone = device()
        val engine = phone.engine()
        server.refuse = { table, row -> table == "tasks" && row.str("name") == "Bad" }
        phone.repository.addTask("good", fields("Good"))
        phone.repository.addTask("bad", fields("Bad"))
        assertEquals(SyncEngine.Result.FAILED, engine.sync())
        assertEquals(SyncStatus.Phase.ERROR, engine.status.value.phase)
        assertNotNull(server.row("tasks", "good"))
        assertNull(server.row("tasks", "bad"))
        assertTrue(phone.db.tasks().get("bad")!!.dirty)
        assertFalse(phone.db.tasks().get("good")!!.dirty)

        server.refuse = { _, _ -> false }
        assertEquals(SyncEngine.Result.DONE, engine.sync())
        assertNotNull(server.row("tasks", "bad"))
    }

    @Test
    fun `a change made while its push is in flight is not lost`() = runBlocking {
        val phone = device()
        phone.repository.addTask("t1", fields("First"))
        var edited = false
        server.onUpsert = { table ->
            if (table == "tasks" && !edited) {
                edited = true
                phone.clock.advance(10)
                runBlocking { phone.repository.updateTask("t1", fields("Second")) }
            }
        }
        phone.engine().sync()
        // The first push confirmed "First" only; "Second" must still be queued or already pushed.
        server.onUpsert = {}
        phone.engine().sync()
        assertEquals("Second", server.row("tasks", "t1")?.str("name"))
        assertEquals("Second", phone.repository.task("t1")?.name)
        assertEquals(0, phone.pendingData())
    }

    @Test
    fun `rows of another account are never sent or shown`() = runBlocking {
        server.write("tasks", FakeSupabase.task("b-task", "B's secret", updatedAt = 1, userId = USER_B))
        val phone = device(USER_A)
        phone.repository.addTask("a-task", fields("A's task"))
        phone.engine().sync()
        assertNull(phone.repository.task("b-task"))
        assertEquals(USER_A, server.row("tasks", "a-task")?.str("user_id"))
        assertNull(server.row("tasks", "a-task", USER_B))
    }

    @Test
    fun `switching accounts wipes the previous account's local copy first`() = runBlocking {
        val phone = device(USER_A)
        phone.repository.addTask("a-task", fields("A's task"))
        phone.engine().sync()
        assertEquals(USER_A, phone.repository.meta(MinkRepository.META_OWNER))

        // Same database, now signed in as B.
        val asB = Device(server, USER_B)
        devices += asB
        val engineB = SyncEngine(phone.db, phone.repository, asB.api, asB.auth, phone.clock)
        engineB.sync()
        assertNull(phone.repository.task("a-task"))
        assertEquals(USER_B, phone.repository.meta(MinkRepository.META_OWNER))
        assertTrue(server.rows("tasks", USER_B).isEmpty())
        // A's cloud copy is untouched.
        assertEquals(false, server.row("tasks", "a-task")?.bool("deleted"))
    }

    @Test
    fun `untouched default habits are dropped when the account already has data`() = runBlocking {
        server.write("habits", FakeSupabase.habit("cloud-h", "Cloud habit", updatedAt = 1))
        val phone = device()
        phone.repository.seedDefaultHabits()
        phone.repository.putMeta(MinkRepository.META_PRISTINE, "true")
        phone.engine().sync()
        assertEquals(listOf("Cloud habit"), phone.repository.currentHabits().map { it.name })
        assertEquals(1, server.rows("habits").size)
    }

    @Test
    fun `local data from before signing in is merged into the first account`() = runBlocking {
        server.write("habits", FakeSupabase.habit("cloud-h", "Cloud habit", updatedAt = 1))
        val phone = device()
        phone.repository.addTask("offline-task", fields("Made before signing in"))
        assertFalse(phone.repository.isPristine())
        phone.engine().sync()
        assertNotNull(phone.repository.task("offline-task"))
        assertNotNull(server.row("tasks", "offline-task"))
        assertEquals(listOf("Cloud habit"), phone.repository.currentHabits().map { it.name })
    }

    @Test
    fun `signed out, sync does nothing and touches no server`() = runBlocking {
        val phone = device(userId = null)
        phone.repository.addTask("t1", fields("Local only"))
        assertEquals(SyncEngine.Result.SIGNED_OUT, phone.engine().sync())
        assertTrue(server.requests.isEmpty())
        assertEquals(1, phone.repository.pendingChanges())
    }

    @Test
    fun `incremental pulls only ask for rows changed since the cursor`() = runBlocking {
        val phone = device()
        val engine = phone.engine()
        server.write("tasks", FakeSupabase.task("early", "Already there", updatedAt = 1))
        engine.sync()
        server.requests.clear()
        server.write("tasks", FakeSupabase.task("late", "Arrived later", updatedAt = 5))
        engine.sync()
        assertEquals("Arrived later", phone.repository.task("late")?.name)
        val taskPulls = server.requests.filter { it.startsWith("GET") && "/rest/v1/tasks" in it && "select=user_id" !in it }
        assertTrue(taskPulls.isNotEmpty())
        assertTrue("incremental pull uses the cursor: $taskPulls", taskPulls.all { "server_updated_at=gte." in it })
    }
}

