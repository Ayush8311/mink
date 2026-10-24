package com.ayush8311.habit.data.legacy

import android.content.Context
import androidx.room.withTransaction
import com.ayush8311.habit.data.MinkRepository
import com.ayush8311.habit.data.db.CompletionEntity
import com.ayush8311.habit.data.db.HabitEntity
import com.ayush8311.habit.data.db.MetaEntity
import com.ayush8311.habit.data.db.MinkDatabase
import com.ayush8311.habit.data.db.SettingEntity
import com.ayush8311.habit.data.db.TaskEntity
import com.ayush8311.habit.data.db.TaskListEntity
import com.ayush8311.habit.domain.AppSettings
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonObject
import java.security.MessageDigest

/**
 * Moves the data of MINK 1.x (the Capacitor app) into this app's Room database.
 *
 * Where the old data is: the Capacitor app saved its whole state in the WebView's
 * LocalStorage and, after every save, also in Android SharedPreferences through
 * @capacitor/preferences (src/data/nativeMirror.js): file "CapacitorStorage",
 * key "habit.state.v1", value {"savedAt": <ms>, "raw": "<state JSON>"}. This app
 * has the same application id and signature, so it reads that file directly.
 *
 * Safety:
 *  - The import is one Room transaction together with its "done" marker: it either
 *    completes entirely or not at all, so an interrupted import simply runs again.
 *  - It only inserts records that aren't in Room yet (by their stable ids), so
 *    running it twice never duplicates anything.
 *  - The old SharedPreferences data is never modified or deleted. "Settings →
 *    Data → Restore from mink 1.x" can re-run the import at any time.
 *  - Imported records carry updatedAt = 1, so if the same record already exists in
 *    the user's cloud account, the cloud copy wins instead of being overwritten.
 */
class LegacyImporter(
    private val context: Context,
    private val db: MinkDatabase,
    private val repository: MinkRepository,
) {
    sealed interface Outcome {
        data object AlreadyDone : Outcome
        data object NoLegacyData : Outcome
        data class Imported(val habits: Int, val checkIns: Int, val tasks: Int, val lists: Int) : Outcome
        data class Unreadable(val reason: String) : Outcome
    }

    /** At launch, before anything is shown. Seeds the default habits on a brand-new install. */
    suspend fun runAtLaunch(): Outcome {
        if (db.meta().get(META_IMPORTED) != null) return Outcome.AlreadyDone
        val raw = readLegacyRaw()
        if (raw == null) {
            db.withTransaction {
                // A brand-new installation starts with the default habits, like the web app.
                if (db.meta().get(META_IMPORTED) == null && db.habits().count() == 0 && db.tasks().count() == 0) {
                    repository.seedDefaultHabits()
                    db.meta().put(MetaEntity(MinkRepository.META_PRISTINE, "true"))
                }
                db.meta().put(MetaEntity(META_IMPORTED, "none"))
            }
            return Outcome.NoLegacyData
        }
        return import(raw, markDone = true)
    }

    /** "Restore from mink 1.x": merges the old data again (adds anything missing). */
    suspend fun reimport(): Outcome {
        val raw = readLegacyRaw() ?: return Outcome.NoLegacyData
        return import(raw, markDone = true)
    }

    fun hasLegacyData(): Boolean = readLegacyRaw() != null

    private fun readLegacyRaw(): String? {
        val prefs = context.getSharedPreferences(LEGACY_PREFS, Context.MODE_PRIVATE)
        val stored = prefs.getString(LEGACY_KEY, null) ?: return null
        return try {
            val wrapper = Json.parseToJsonElement(stored).jsonObject
            (wrapper["raw"] as? JsonPrimitive)?.content
        } catch (_: Exception) {
            // Not the mirror's wrapper: maybe a plain state string.
            stored.takeIf { it.trimStart().startsWith("{") && it.contains("\"habits\"") }
        }
    }

    private suspend fun import(raw: String, markDone: Boolean): Outcome {
        val state = BackupFormat.parse(raw) ?: return Outcome.Unreadable("The saved data from mink 1.x couldn't be read.")
        var habits = 0
        var checkIns = 0
        var tasks = 0
        var lists = 0
        db.withTransaction {
            state.habits.forEachIndexed { index, h ->
                if (db.habits().get(h.id) == null) {
                    db.habits().upsert(
                        HabitEntity(h.id, h.name, h.icon, h.emoji, h.color, h.createdOn, h.schedule?.joinToString(","),
                            index.toDouble(), deleted = false, updatedAt = LEGACY_STAMP, dirty = true),
                    )
                    habits++
                }
                state.completions[h.id].orEmpty().forEach { day ->
                    if (db.completions().get(h.id, day) == null) {
                        db.completions().upsert(CompletionEntity(h.id, day, true, LEGACY_STAMP, dirty = true))
                        checkIns++
                    }
                }
            }
            state.taskLists.forEachIndexed { index, l ->
                if (db.taskLists().get(l.id) == null) {
                    db.taskLists().upsert(TaskListEntity(l.id, l.name, l.createdAt, index.toDouble(), false, LEGACY_STAMP, true))
                    lists++
                }
            }
            state.tasks.forEachIndexed { index, t ->
                if (db.tasks().get(t.id) == null) {
                    db.tasks().upsert(
                        TaskEntity(t.id, t.listId, t.name, t.notes, t.dueDate, t.dueTime, t.priority, t.completedAt,
                            t.createdAt, index.toDouble(), false, LEGACY_STAMP, true),
                    )
                    tasks++
                }
            }
            state.preferences.forEach { (key, value) ->
                if (db.settings().get(key) == null) db.settings().upsert(SettingEntity(key, value, LEGACY_STAMP, true))
            }
            // Completed tasks from 1.x get the full retention period from today, so the
            // upgrade itself never deletes anything.
            if (db.settings().get(AppSettings.RETENTION_SINCE) == null) {
                db.settings().upsert(SettingEntity(AppSettings.RETENTION_SINCE, System.currentTimeMillis().toString(), System.currentTimeMillis(), true))
            }
            if (markDone) {
                db.meta().put(MetaEntity(META_IMPORTED, fingerprint(raw)))
                db.meta().put(MetaEntity(META_IMPORTED_AT, System.currentTimeMillis().toString()))
            }
            db.meta().put(MetaEntity(MinkRepository.META_PRISTINE, "false"))
        }
        repository.onLocalChange(MinkRepository.Kind.HABITS)
        repository.onLocalChange(MinkRepository.Kind.TASKS)
        return Outcome.Imported(habits, checkIns, tasks, lists)
    }

    private fun fingerprint(raw: String): String =
        MessageDigest.getInstance("SHA-256").digest(raw.toByteArray()).joinToString("") { "%02x".format(it) }.take(16)

    companion object {
        /** Capacitor Preferences' SharedPreferences file and the app's storage key. */
        const val LEGACY_PREFS = "CapacitorStorage"
        const val LEGACY_KEY = "habit.state.v1"
        const val META_IMPORTED = "legacy.imported"
        const val META_IMPORTED_AT = "legacy.importedAt"
        const val LEGACY_STAMP = 1L
    }
}
