package com.ayush8311.habit.data.sync

import androidx.room.withTransaction
import com.ayush8311.habit.data.MinkRepository
import com.ayush8311.habit.data.db.CompletionEntity
import com.ayush8311.habit.data.db.HabitEntity
import com.ayush8311.habit.data.db.MinkDatabase
import com.ayush8311.habit.data.db.SettingEntity
import com.ayush8311.habit.data.db.TaskEntity
import com.ayush8311.habit.data.db.TaskListEntity
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put
import java.io.IOException
import java.time.Instant
import java.time.OffsetDateTime
import java.time.format.DateTimeFormatter

data class SyncStatus(
    val phase: Phase = Phase.IDLE,
    val lastSyncedAt: Long? = null,
    val message: String? = null,
) {
    enum class Phase { IDLE, SYNCING, OFFLINE, ERROR, SIGNED_OUT }
}

/**
 * Two-way synchronisation between Room and Supabase. See docs/SYNC.md.
 *
 *  push   every row marked dirty is upserted (idempotent) in dependency order:
 *         lists → tasks, habits → check-ins, settings. A row is marked clean only
 *         if it wasn't changed again while the push was in flight.
 *  pull   rows changed on the server since this device's cursor (with a minute of
 *         overlap, so a slow concurrent commit can't be skipped) are merged with
 *         the same rules the server enforces: deletions are permanent, otherwise
 *         the newer updatedAt wins, and a local change not yet pushed is kept
 *         when it is newer.
 *
 * Only one sync runs at a time. A full pull (cursor reset) runs after sign-in and
 * once a day, which also recovers anything missed by incremental pulls.
 */
class SyncEngine(
    private val db: MinkDatabase,
    private val repository: MinkRepository,
    private val api: SupabaseApi,
    private val auth: AuthManager,
    private val clock: () -> Long = System::currentTimeMillis,
) {
    private val mutex = Mutex()
    private val json = Json { ignoreUnknownKeys = true }

    private val _status = MutableStateFlow(SyncStatus(phase = SyncStatus.Phase.SIGNED_OUT))
    val status: StateFlow<SyncStatus> = _status.asStateFlow()

    /** Called after a sync changed local data (widgets refresh). */
    @Volatile
    var onRemoteChanges: () -> Unit = {}

    enum class Result { DONE, SIGNED_OUT, OFFLINE, FAILED }

    suspend fun sync(full: Boolean = false): Result = mutex.withLock {
        if (!api.isConfigured) return@withLock Result.SIGNED_OUT
        val userId = auth.userId
        if (userId == null) {
            _status.value = _status.value.copy(phase = SyncStatus.Phase.SIGNED_OUT)
            return@withLock Result.SIGNED_OUT
        }
        _status.value = _status.value.copy(phase = SyncStatus.Phase.SYNCING, message = null)
        try {
            val token = auth.accessToken() ?: run {
                _status.value = _status.value.copy(phase = SyncStatus.Phase.SIGNED_OUT)
                return@withLock Result.SIGNED_OUT
            }
            adoptLocalData(userId, token)
            val lastFull = repository.meta(metaKey(userId, "lastFull"))?.toLongOrNull() ?: 0
            val doFull = full || clock() - lastFull > FULL_PULL_INTERVAL
            val pushProblems = push(userId, token)
            val changed = pull(userId, token, doFull)
            if (doFull) repository.putMeta(metaKey(userId, "lastFull"), clock().toString())
            // Retention after pulling: decisions use the newest state of every task.
            if (repository.applyRetention() > 0) push(userId, token)
            if (changed) onRemoteChanges()
            val now = clock()
            repository.putMeta(metaKey(userId, "lastSynced"), now.toString())
            _status.value = if (pushProblems != null) {
                SyncStatus(SyncStatus.Phase.ERROR, now, pushProblems)
            } else {
                SyncStatus(SyncStatus.Phase.IDLE, now, null)
            }
            if (pushProblems != null) Result.FAILED else Result.DONE
        } catch (e: IOException) {
            _status.value = _status.value.copy(phase = SyncStatus.Phase.OFFLINE, message = "Offline. Changes are saved on this phone and sync later.")
            Result.OFFLINE
        } catch (e: ApiException) {
            if (e.isAuthError) auth.invalidateToken()
            _status.value = _status.value.copy(phase = SyncStatus.Phase.ERROR, message = e.message)
            Result.FAILED
        }
    }

    fun markSignedOut() {
        _status.value = SyncStatus(SyncStatus.Phase.SIGNED_OUT)
    }

    suspend fun restoreStatus() {
        val userId = auth.userId ?: return markSignedOut()
        val last = repository.meta(metaKey(userId, "lastSynced"))?.toLongOrNull()
        _status.value = SyncStatus(SyncStatus.Phase.IDLE, last)
    }

    /**
     * Whose data this device holds. Local-only data (an upgrade from 1.x or use
     * without an account) is merged into the first account that signs in; the
     * untouched default habits of a new install are dropped when that account
     * already has data. Another account's data is never merged: it is wiped first.
     */
    private suspend fun adoptLocalData(userId: String, token: String) {
        val owner = repository.meta(MinkRepository.META_OWNER)
        if (owner == userId) return
        if (owner != null) {
            repository.wipeLocalData()
        } else if (repository.isPristine()) {
            val remoteHasData = api.hasAnyRow("habits", token) || api.hasAnyRow("tasks", token) || api.hasAnyRow("task_lists", token)
            if (remoteHasData) repository.wipeLocalData()
        }
        repository.putMeta(MinkRepository.META_OWNER, userId)
        repository.removeMeta(metaKey(userId, "lastFull"))
    }

    // ── Push ────────────────────────────────────────────────────────────────

    /** Returns a description of rows the server refused, or null when everything went up. */
    private suspend fun push(userId: String, token: String): String? {
        val problems = mutableListOf<String>()
        problems += pushTable("task_lists", "user_id,id", { db.taskLists().dirty(BATCH) }, { listJson(it, userId) },
            { db.taskLists().markClean(it.id, it.updatedAt) }, token)
        problems += pushTable("tasks", "user_id,id", { db.tasks().dirty(BATCH) }, { taskJson(it, userId) },
            { db.tasks().markClean(it.id, it.updatedAt) }, token)
        problems += pushTable("habits", "user_id,id", { db.habits().dirty(BATCH) }, { habitJson(it, userId) },
            { db.habits().markClean(it.id, it.updatedAt) }, token)
        problems += pushTable("habit_completions", "user_id,habit_id,day", { db.completions().dirty(BATCH) }, { completionJson(it, userId) },
            { db.completions().markClean(it.habitId, it.day, it.updatedAt) }, token)
        problems += pushTable("user_settings", "user_id,key", { db.settings().dirty() }, { settingJson(it, userId) },
            { db.settings().markClean(it.key, it.updatedAt) }, token)
        return problems.firstOrNull()
    }

    private suspend fun <T> pushTable(
        table: String,
        onConflict: String,
        load: suspend () -> List<T>,
        toJson: (T) -> JsonObject,
        markClean: suspend (T) -> Unit,
        token: String,
    ): List<String> {
        val refused = HashSet<T>()
        val problems = mutableListOf<String>()
        while (true) {
            val rows = load().filter { it !in refused }
            if (rows.isEmpty()) break
            try {
                api.upsert(table, onConflict, JsonArray(rows.map(toJson)), token)
                db.withTransaction { rows.forEach { markClean(it) } }
            } catch (e: ApiException) {
                if (e.isAuthError || e.status >= 500) throw e
                // One bad row must not hold back the rest: retry one by one.
                for (row in rows) {
                    try {
                        api.upsert(table, onConflict, JsonArray(listOf(toJson(row))), token)
                        markClean(row)
                    } catch (single: ApiException) {
                        if (single.isAuthError || single.status >= 500) throw single
                        // Kept dirty (never discarded) and retried on the next sync.
                        refused += row
                        problems += "Some changes couldn't be synced yet ($table: ${single.message})."
                    }
                }
            }
            if (rows.size < BATCH) break
        }
        return problems
    }

    private fun habitJson(h: HabitEntity, userId: String) = buildJsonObject {
        put("user_id", userId); put("id", h.id); put("name", h.name); put("icon", h.icon)
        put("emoji", h.emoji?.let { JsonPrimitive(it) } ?: JsonNull); put("color", h.color)
        put("created_on", h.createdOn?.let { JsonPrimitive(it) } ?: JsonNull)
        put("schedule", h.schedule?.let { s -> JsonArray(s.split(",").mapNotNull { it.toIntOrNull() }.map { JsonPrimitive(it) }) } ?: JsonNull)
        put("position", h.position); put("deleted", h.deleted); put("updated_at", h.updatedAt)
    }

    private fun completionJson(c: CompletionEntity, userId: String) = buildJsonObject {
        put("user_id", userId); put("habit_id", c.habitId); put("day", c.day); put("done", c.done); put("updated_at", c.updatedAt)
    }

    private fun listJson(l: TaskListEntity, userId: String) = buildJsonObject {
        put("user_id", userId); put("id", l.id); put("name", l.name); put("created_at", l.createdAt)
        l.color?.let { put("color", it) }
        put("position", l.position); put("deleted", l.deleted); put("updated_at", l.updatedAt)
    }

    private fun taskJson(t: TaskEntity, userId: String) = buildJsonObject {
        put("user_id", userId); put("id", t.id); put("list_id", t.listId?.let { JsonPrimitive(it) } ?: JsonNull)
        put("name", t.name); put("notes", t.notes)
        put("due_date", t.dueDate?.let { JsonPrimitive(it) } ?: JsonNull)
        put("due_time", t.dueTime?.let { JsonPrimitive(it) } ?: JsonNull)
        put("priority", t.priority?.let { JsonPrimitive(it) } ?: JsonNull)
        put("completed_at", t.completedAt?.let { JsonPrimitive(it) } ?: JsonNull)
        put("created_at", t.createdAt); put("position", t.position); put("deleted", t.deleted); put("updated_at", t.updatedAt)
    }

    private fun settingJson(s: SettingEntity, userId: String) = buildJsonObject {
        put("user_id", userId); put("key", s.key)
        put("value", try { json.parseToJsonElement(s.value) } catch (_: Exception) { JsonPrimitive(s.value) })
        put("updated_at", s.updatedAt)
    }

    // ── Pull ────────────────────────────────────────────────────────────────

    /** Returns whether anything local changed. */
    private suspend fun pull(userId: String, token: String, full: Boolean): Boolean {
        var changed = false
        changed = pullTable(userId, "task_lists", token, full) { mergeList(it) } || changed
        changed = pullTable(userId, "tasks", token, full) { mergeTask(it) } || changed
        changed = pullTable(userId, "habits", token, full) { mergeHabit(it) } || changed
        changed = pullTable(userId, "habit_completions", token, full) { mergeCompletion(it) } || changed
        changed = pullTable(userId, "user_settings", token, full) { mergeSetting(it) } || changed
        return changed
    }

    private suspend fun pullTable(userId: String, table: String, token: String, full: Boolean, merge: suspend (JsonObject) -> Boolean): Boolean {
        val cursorKey = metaKey(userId, "cursor.$table")
        val cursor = if (full) null else repository.meta(cursorKey)
        // A minute of overlap: merging is idempotent, so re-reading rows is harmless.
        val since = cursor?.let { formatIso(parseIso(it).minusSeconds(60)) }
        var offset = 0
        var newest = cursor
        var changed = false
        while (true) {
            val page = api.changedSince(table, since, offset, PAGE, token)
            db.withTransaction {
                for (element in page) {
                    val row = element.jsonObject
                    if (merge(row)) changed = true
                    val stamp = row.str("server_updated_at")
                    if (stamp != null && (newest == null || parseIso(stamp).isAfter(parseIso(newest!!)))) newest = stamp
                }
            }
            if (page.size < PAGE) break
            offset += PAGE
        }
        newest?.let { repository.putMeta(cursorKey, it) }
        return changed
    }

    /** Merge rule for rows with tombstones; returns whether the local row changed. */
    private fun <T> resolve(local: T?, localDeleted: Boolean, localDirty: Boolean, localUpdatedAt: Long, remoteDeleted: Boolean, remoteUpdatedAt: Long): Boolean {
        if (local == null) return true
        if (localDeleted) return false // deleted stays deleted (and pushes if not yet sent)
        if (remoteDeleted) return true
        if (localDirty && localUpdatedAt > remoteUpdatedAt) return false
        return remoteUpdatedAt >= localUpdatedAt || !localDirty
    }

    private suspend fun mergeHabit(r: JsonObject): Boolean {
        val id = r.str("id") ?: return false
        val local = db.habits().get(id)
        val remote = HabitEntity(
            id = id, name = r.str("name") ?: return false, icon = r.str("icon") ?: "leaf", emoji = r.str("emoji"),
            color = r.str("color") ?: "sage", createdOn = r.str("created_on"),
            schedule = (r["schedule"] as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.intOrNull }?.joinToString(","),
            position = r.dbl("position") ?: 0.0, deleted = r.bool("deleted") ?: false, updatedAt = r.long("updated_at") ?: 0, dirty = false,
        )
        if (!resolve(local, local?.deleted ?: false, local?.dirty ?: false, local?.updatedAt ?: 0, remote.deleted, remote.updatedAt)) return false
        if (local != null && local == remote.copy(dirty = local.dirty)) {
            // Our own change coming back: now confirmed by the server.
            if (local.dirty) db.habits().upsert(remote)
            return false
        }
        db.habits().upsert(remote)
        return true
    }

    private suspend fun mergeCompletion(r: JsonObject): Boolean {
        val habitId = r.str("habit_id") ?: return false
        val day = r.str("day") ?: return false
        val remote = CompletionEntity(habitId, day, r.bool("done") ?: false, r.long("updated_at") ?: 0, dirty = false)
        val local = db.completions().get(habitId, day)
        // A newer local version (pending or already confirmed) is kept.
        if (local != null && local.updatedAt > remote.updatedAt) return false
        db.completions().upsert(remote)
        return local?.done != remote.done
    }

    private suspend fun mergeList(r: JsonObject): Boolean {
        val id = r.str("id") ?: return false
        val local = db.taskLists().get(id)
        val remote = TaskListEntity(
            id, r.str("name") ?: return false, r.long("created_at") ?: 0, r.dbl("position") ?: 0.0,
            r.bool("deleted") ?: false, r.long("updated_at") ?: 0, dirty = false, color = r.str("color"),
        )
        if (!resolve(local, local?.deleted ?: false, local?.dirty ?: false, local?.updatedAt ?: 0, remote.deleted, remote.updatedAt)) return false
        if (local != null && local == remote.copy(dirty = local.dirty)) {
            // Our own change coming back: now confirmed by the server.
            if (local.dirty) db.taskLists().upsert(remote)
            return false
        }
        db.taskLists().upsert(remote)
        return true
    }

    private suspend fun mergeTask(r: JsonObject): Boolean {
        val id = r.str("id") ?: return false
        val local = db.tasks().get(id)
        val remote = TaskEntity(
            id = id, listId = r.str("list_id"), name = r.str("name") ?: return false, notes = r.str("notes") ?: "",
            dueDate = r.str("due_date"), dueTime = r.str("due_time"), priority = r.str("priority"),
            completedAt = r.long("completed_at"), createdAt = r.long("created_at") ?: 0, position = r.dbl("position") ?: 0.0,
            deleted = r.bool("deleted") ?: false, updatedAt = r.long("updated_at") ?: 0, dirty = false,
        )
        if (!resolve(local, local?.deleted ?: false, local?.dirty ?: false, local?.updatedAt ?: 0, remote.deleted, remote.updatedAt)) return false
        if (local != null && local == remote.copy(dirty = local.dirty)) {
            // Our own change coming back: now confirmed by the server.
            if (local.dirty) db.tasks().upsert(remote)
            return false
        }
        db.tasks().upsert(remote)
        return true
    }

    private suspend fun mergeSetting(r: JsonObject): Boolean {
        val key = r.str("key") ?: return false
        val value = r["value"]?.toString() ?: return false
        val updatedAt = r.long("updated_at") ?: 0
        val local = db.settings().get(key)
        if (local != null && local.updatedAt > updatedAt) return false
        db.settings().upsert(SettingEntity(key, value, updatedAt, dirty = false))
        return local?.value != value
    }

    // ── Helpers ─────────────────────────────────────────────────────────────

    private fun JsonObject.str(key: String): String? = (this[key] as? JsonPrimitive)?.takeIf { it !is JsonNull }?.contentOrNull
    private fun JsonObject.long(key: String): Long? = (this[key] as? JsonPrimitive)?.let { it.longOrNull ?: it.doubleOrNull?.toLong() }
    private fun JsonObject.dbl(key: String): Double? = (this[key] as? JsonPrimitive)?.doubleOrNull
    private fun JsonObject.bool(key: String): Boolean? = (this[key] as? JsonPrimitive)?.booleanOrNull

    private fun parseIso(value: String): Instant = OffsetDateTime.parse(value.replace(" ", "T").let {
        if (Regex("""[+-]\d{2}$""").containsMatchIn(it)) "$it:00" else it
    }).toInstant()

    private fun formatIso(instant: Instant): String = DateTimeFormatter.ISO_INSTANT.format(instant)

    private fun metaKey(userId: String, name: String) = "sync.$userId.$name"

    companion object {
        private const val BATCH = 200
        private const val PAGE = 1000
        private const val FULL_PULL_INTERVAL = 24L * 3600_000
    }
}
