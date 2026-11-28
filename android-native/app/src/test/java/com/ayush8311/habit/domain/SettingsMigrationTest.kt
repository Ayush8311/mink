package com.ayush8311.habit.domain

import com.ayush8311.habit.data.legacy.BackupFormat
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Settings after the 2.0 layout changes: split view removed, Add bar slide side kept. */
class SettingsMigrationTest {
    @Test
    fun `saved split view rows open in the normal layout and change nothing else`() {
        val stored = mapOf(
            "splitLandscape" to "true",
            "splitOrder" to "\"habits-tasks\"",
            "theme" to "\"dark\"",
            "pageLayout" to "\"separate\"",
            "pageOrder" to "\"habits-first\"",
            "sections" to "\"both\"",
        )
        val settings = AppSettings.from(stored)
        assertEquals(Theme.DARK, settings.theme)
        assertEquals(PageLayout.SEPARATE, settings.pageLayout)
        assertFalse(settings.pageTasksFirst)
        assertEquals(Sections.BOTH, settings.sections)
        // Everything else is the default: the old keys are not read at all.
        assertEquals(AppSettings(theme = Theme.DARK, pageTasksFirst = false), settings)
    }

    @Test
    fun `the Add bar slide keeps each user's current side`() {
        // Default (and "habits-first"): the task side is on the right, slide left to right.
        assertFalse(AppSettings.from(emptyMap()).addBarTasksFirst)
        assertFalse(AppSettings.from(mapOf("addBarOrder" to "\"habits-first\"")).addBarTasksFirst)
        // "tasks-first": the task side is on the left, slide right to left.
        assertTrue(AppSettings.from(mapOf("addBarOrder" to "\"tasks-first\"")).addBarTasksFirst)
    }

    @Test
    fun `backups with split view preferences import without them`() {
        val backup = """
            {"version":1,"habits":[{"id":"h1","name":"Read"}],"completions":{"h1":{"2026-10-01":true}},
             "preferences":{"theme":"dark","splitLandscape":true,"splitOrder":"habits-tasks","addBarOrder":"tasks-first"}}
        """.trimIndent()
        val parsed = BackupFormat.parse(backup)!!
        assertEquals(mapOf("theme" to "\"dark\"", "addBarOrder" to "\"tasks-first\""), parsed.preferences)
        assertEquals(listOf("h1"), parsed.habits.map { it.id })
        assertEquals(setOf("2026-10-01"), parsed.completions["h1"])
    }
}
