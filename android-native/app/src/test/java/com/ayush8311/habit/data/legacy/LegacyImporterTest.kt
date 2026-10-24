package com.ayush8311.habit.data.legacy

import android.app.Application
import android.content.Context
import com.ayush8311.habit.data.MinkRepository
import com.ayush8311.habit.domain.AppSettings
import com.ayush8311.habit.testing.TestClock
import com.ayush8311.habit.testing.appContext
import com.ayush8311.habit.testing.inMemoryDb
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** Upgrading from MINK 1.x (Capacitor): its data, as @capacitor/preferences stored it. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class LegacyImporterTest {
    private val db = inMemoryDb()
    private val repository = MinkRepository(db, TestClock())
    private val importer = LegacyImporter(appContext(), db, repository)
    private val prefs get() = appContext().getSharedPreferences(LegacyImporter.LEGACY_PREFS, Context.MODE_PRIVATE)

    /** A 1.0.1 state, including entries the web app's sanitizer would drop. */
    private val legacyState = """
        {
          "version": 1,
          "habits": [
            {"id": "h1", "name": "Read", "icon": "book", "color": "ocean", "createdAt": "2026-09-01"},
            {"id": "h2", "name": "Run", "icon": "not-an-icon", "color": "#zzz", "schedule": [1, 3, 5]},
            {"id": "h1", "name": "Duplicate id"},
            {"name": "No id"}
          ],
          "completions": {
            "h1": {"2026-10-01": true, "2026-10-02": false, "not-a-date": true},
            "h2": {"2026-10-03": true},
            "ghost": {"2026-10-01": true}
          },
          "taskLists": [{"id": "l1", "name": "Errands", "createdAt": 100}],
          "tasks": [
            {"id": "t1", "name": "Pay rent", "dueDate": "2026-10-24", "dueTime": "09:30", "priority": "high", "createdAt": 5, "listId": "l1"},
            {"id": "t2", "name": "Done one", "completedAt": 1700000000000, "createdAt": 6, "listId": "deleted-list"},
            {"id": "t3", "name": "   ", "createdAt": 7}
          ],
          "preferences": {"theme": "dark", "taskRetention": "7d", "sections": "bogus"}
        }
    """.trimIndent()

    private fun storeLegacy(raw: String) {
        val wrapper = buildJsonObject { put("savedAt", 1L); put("raw", JsonPrimitive(raw)) }
        prefs.edit().clear().putString(LegacyImporter.LEGACY_KEY, Json.encodeToString(wrapper)).commit()
    }

    @Before
    fun clean() {
        prefs.edit().clear().commit()
    }

    @After
    fun close() = db.close()

    @Test
    fun `imports 1_x data with the web app's validation`() = runBlocking {
        storeLegacy(legacyState)
        val outcome = importer.runAtLaunch()
        assertEquals(LegacyImporter.Outcome.Imported(habits = 2, checkIns = 2, tasks = 2, lists = 1), outcome)

        val habits = repository.currentHabits()
        assertEquals(listOf("h1", "h2"), habits.map { it.id })
        assertEquals("2026-09-01", habits[0].createdOn)
        assertEquals(listOf(1, 3, 5), habits[1].schedule)
        assertEquals(mapOf("h1" to setOf("2026-10-01"), "h2" to setOf("2026-10-03")), repository.currentCompletions())

        val rent = repository.task("t1")!!
        assertEquals("l1", rent.listId)
        assertEquals("09:30", rent.dueTime)
        // A task in a list that doesn't exist is kept, in no list.
        assertNull(repository.task("t2")!!.listId)
        assertEquals(1700000000000, repository.task("t2")!!.completedAt)

        val settings = repository.currentSettings()
        assertEquals("dark", settings.theme.id)
        assertEquals("7d", settings.taskRetention.id)
        assertEquals("both", settings.sections.id)
        // Retention starts now, so old completed tasks aren't deleted by the upgrade itself.
        assertTrue(settings.retentionSince != null)
    }

    @Test
    fun `imported rows lose to an existing cloud copy and are queued for upload`() = runBlocking {
        storeLegacy(legacyState)
        importer.runAtLaunch()
        val row = db.tasks().get("t1")!!
        assertEquals(LegacyImporter.LEGACY_STAMP, row.updatedAt)
        assertTrue(row.dirty)
        assertEquals("false", repository.meta(MinkRepository.META_PRISTINE))
    }

    @Test
    fun `a state exactly as 1_0_1 saved it (habits and check-ins only) imports`() = runBlocking {
        // 1.0.1 had no tasks, lists or preferences; colours could be custom hex values.
        storeLegacy(
            """{"version":1,"habits":[""" +
                """{"id":"a1","name":"Meditate","icon":"leaf","emoji":"🧘","color":"#3366ff","createdAt":"2026-10-01"},""" +
                """{"id":"a2","name":"Walk","icon":"leaf","emoji":null,"color":"sage","createdAt":null}],""" +
                """"completions":{"a1":{"2026-10-02":true,"2026-10-03":true},"a2":{}}}""",
        )
        assertEquals(LegacyImporter.Outcome.Imported(habits = 2, checkIns = 2, tasks = 0, lists = 0), importer.runAtLaunch())
        val meditate = repository.currentHabits().first { it.id == "a1" }
        assertEquals("🧘", meditate.emoji)
        assertEquals("#3366ff", meditate.color.lowercase())
        assertNull(repository.currentHabits().first { it.id == "a2" }.createdOn)
        assertEquals(setOf("2026-10-02", "2026-10-03"), repository.currentCompletions()["a1"])
        assertTrue(repository.currentTasks().isEmpty())
    }

    @Test
    fun `runs once, and re-running never duplicates or overwrites`() = runBlocking {
        storeLegacy(legacyState)
        importer.runAtLaunch()
        assertEquals(LegacyImporter.Outcome.AlreadyDone, importer.runAtLaunch())

        repository.updateTask("t1", com.ayush8311.habit.domain.TaskFields("Pay rent (edited)", "", null, null, null, null))
        val again = importer.reimport()
        assertEquals(LegacyImporter.Outcome.Imported(0, 0, 0, 0), again)
        assertEquals("Pay rent (edited)", repository.task("t1")!!.name)
        assertEquals(2, repository.currentHabits().size)
        assertEquals(2, repository.currentTasks().size)
    }

    @Test
    fun `the old 1_x data is never modified or deleted`() = runBlocking {
        storeLegacy(legacyState)
        val before = prefs.getString(LegacyImporter.LEGACY_KEY, null)
        importer.runAtLaunch()
        importer.reimport()
        assertEquals(before, prefs.getString(LegacyImporter.LEGACY_KEY, null))
    }

    @Test
    fun `unreadable data is reported and the import is retried next launch`() = runBlocking {
        prefs.edit().putString(LegacyImporter.LEGACY_KEY, """{"savedAt":1,"raw":"{not json"}""").commit()
        assertTrue(importer.runAtLaunch() is LegacyImporter.Outcome.Unreadable)
        assertNull(repository.meta(LegacyImporter.META_IMPORTED))
        assertEquals(0, repository.currentHabits().size)

        storeLegacy(legacyState)
        assertTrue(importer.runAtLaunch() is LegacyImporter.Outcome.Imported)
    }

    @Test
    fun `a plain state string (no wrapper) is read too`() = runBlocking {
        prefs.edit().putString(LegacyImporter.LEGACY_KEY, legacyState).commit()
        assertTrue(importer.runAtLaunch() is LegacyImporter.Outcome.Imported)
        assertEquals(2, repository.currentHabits().size)
    }

    @Test
    fun `a newer schema version is not half-read`() = runBlocking {
        storeLegacy(legacyState.replace("\"version\": 1", "\"version\": 99"))
        assertTrue(importer.runAtLaunch() is LegacyImporter.Outcome.Unreadable)
        assertEquals(0, repository.currentHabits().size)
    }

    @Test
    fun `a brand-new install starts with the default habits, marked pristine`() = runBlocking {
        assertEquals(LegacyImporter.Outcome.NoLegacyData, importer.runAtLaunch())
        assertEquals(MinkRepository.DEFAULT_HABITS.map { it.first }, repository.currentHabits().map { it.name })
        assertTrue(repository.isPristine())
        // Second launch: nothing seeded again.
        assertEquals(LegacyImporter.Outcome.AlreadyDone, importer.runAtLaunch())
        assertEquals(MinkRepository.DEFAULT_HABITS.size, repository.currentHabits().size)
    }

    @Test
    fun `backup export round-trips through the same format`() = runBlocking {
        storeLegacy(legacyState)
        importer.runAtLaunch()
        val text = BackupFormat.serialize(
            repository.currentHabits(), repository.currentCompletions(), repository.currentTasks(), repository.currentLists(),
            mapOf(AppSettings.THEME to "\"dark\""),
        )
        val parsed = BackupFormat.parse(text)!!
        assertEquals(listOf("h1", "h2"), parsed.habits.map { it.id })
        assertEquals(setOf("t1", "t2"), parsed.tasks.map { it.id }.toSet())
        assertEquals(setOf("2026-10-01"), parsed.completions["h1"])
        assertEquals("l1", parsed.tasks.first { it.id == "t1" }.listId)
    }
}
