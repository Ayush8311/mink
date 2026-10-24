package com.ayush8311.habit.data

import androidx.room.withTransaction
import com.ayush8311.habit.core.Dates
import com.ayush8311.habit.data.db.CompletionEntity
import com.ayush8311.habit.data.db.HabitEntity
import com.ayush8311.habit.data.db.MetaEntity
import com.ayush8311.habit.data.db.MinkDatabase
import com.ayush8311.habit.data.db.SettingEntity
import com.ayush8311.habit.data.db.TaskEntity
import com.ayush8311.habit.data.db.TaskListEntity
import com.ayush8311.habit.domain.AppSettings
import com.ayush8311.habit.domain.Completions
import com.ayush8311.habit.domain.Habit
import com.ayush8311.habit.domain.HabitFields
import com.ayush8311.habit.domain.HabitOptions
import com.ayush8311.habit.domain.Ordering
import com.ayush8311.habit.domain.Priority
import com.ayush8311.habit.domain.Schedule
import com.ayush8311.habit.domain.TaskFields
import com.ayush8311.habit.domain.TaskItem
import com.ayush8311.habit.domain.TaskList
import com.ayush8311.habit.domain.TaskRetention
import com.ayush8311.habit.domain.TaskRules
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import java.util.UUID

/**
 * The only way the app and its widgets read and change data. Every change is a
 * Room write marked `dirty` (the durable outbox the sync engine pushes), so
 * everything works offline and survives restarts; the UI and the widgets observe
 * the same tables, so they can never disagree.
 */
class MinkRepository(
    private val db: MinkDatabase,
    private val clock: () -> Long = System::currentTimeMillis,
) {
    /** Called after every local change (sync scheduling, widget refresh). */
    @Volatile
    var onLocalChange: (Kind) -> Unit = {}

    enum class Kind { HABITS, TASKS, SETTINGS }

    // ── Observing ───────────────────────────────────────────────────────────

    val habits: Flow<List<Habit>> = db.habits().observe().map { list -> list.map { it.toDomain() } }.distinctUntilChanged()

    val completions: Flow<Completions> = db.completions().observeDone().map { rows ->
        val map = HashMap<String, MutableSet<String>>()
        rows.forEach { map.getOrPut(it.habitId) { HashSet() }.add(it.day) }
        map as Completions
    }.distinctUntilChanged()

    val taskLists: Flow<List<TaskList>> = db.taskLists().observe().map { list -> list.map { it.toDomain() } }.distinctUntilChanged()

    val tasks: Flow<List<TaskItem>> = db.tasks().observe().map { list -> list.map { it.toDomain() } }.distinctUntilChanged()

    val settings: Flow<AppSettings> = db.settings().observe()
        .map { rows -> AppSettings.from(rows.associate { it.key to it.value }) }
        .distinctUntilChanged()

    suspend fun currentSettings(): AppSettings = AppSettings.from(db.settings().all().associate { it.key to it.value })
    suspend fun currentHabits(): List<Habit> = db.habits().active().map { it.toDomain() }
    suspend fun currentTasks(): List<TaskItem> = db.tasks().active().map { it.toDomain() }
    suspend fun currentLists(): List<TaskList> = db.taskLists().active().map { it.toDomain() }
    suspend fun task(id: String): TaskItem? = db.tasks().get(id)?.takeUnless { it.deleted }?.toDomain()
    suspend fun currentCompletions(): Completions {
        val map = HashMap<String, MutableSet<String>>()
        db.completions().done().forEach { map.getOrPut(it.habitId) { HashSet() }.add(it.day) }
        return map
    }
    suspend fun doneOn(day: String): Set<String> = db.completions().doneOn(day).map { it.habitId }.toSet()

    /** updatedAt for a change: now, but always after the row's previous version. */
    private fun stamp(previous: Long?): Long = maxOf(clock(), (previous ?: 0) + 1)

    private suspend fun touched(kind: Kind) {
        db.meta().put(MetaEntity(META_PRISTINE, "false"))
        onLocalChange(kind)
    }

    // ── Habits ──────────────────────────────────────────────────────────────

    suspend fun addHabit(fields: HabitFields): String {
        val id = newId()
        db.withTransaction {
            val clean = normalise(fields)
            db.habits().upsert(
                HabitEntity(
                    id = id, name = clean.name, icon = clean.icon, emoji = clean.emoji, color = clean.color,
                    createdOn = Dates.todayKey(), schedule = clean.schedule?.joinToString(","),
                    position = db.habits().maxPosition() + 1, deleted = false, updatedAt = stamp(null), dirty = true,
                ),
            )
        }
        touched(Kind.HABITS)
        return id
    }

    suspend fun updateHabit(id: String, fields: HabitFields) {
        val current = db.habits().get(id)?.takeUnless { it.deleted } ?: return
        val clean = normalise(fields)
        db.habits().upsert(
            current.copy(
                name = clean.name, icon = clean.icon, emoji = clean.emoji, color = clean.color,
                schedule = clean.schedule?.joinToString(","), updatedAt = stamp(current.updatedAt), dirty = true,
            ),
        )
        touched(Kind.HABITS)
    }

    /** Removes the habit; its check-ins stay recorded (hidden with it). */
    suspend fun deleteHabit(id: String) {
        val current = db.habits().get(id) ?: return
        db.habits().upsert(current.copy(deleted = true, updatedAt = stamp(current.updatedAt), dirty = true))
        touched(Kind.HABITS)
    }

    suspend fun reorderHabits(orderedIds: List<String>) {
        db.withTransaction {
            val active = db.habits().active()
            val changes = Ordering.reorderSubset(active.map { it.id to it.position }, orderedIds)
            active.filter { it.id in changes }.forEach {
                db.habits().upsert(it.copy(position = changes.getValue(it.id), updatedAt = stamp(it.updatedAt), dirty = true))
            }
        }
        touched(Kind.HABITS)
    }

    /** Sets one habit's check-in on one day. Future days can't be checked off. */
    suspend fun setCompletion(habitId: String, day: String, done: Boolean) {
        if (day > Dates.todayKey()) return
        val habit = db.habits().get(habitId)?.takeUnless { it.deleted } ?: return
        val current = db.completions().get(habit.id, day)
        if ((current?.done ?: false) == done) return
        db.completions().upsert(CompletionEntity(habitId, day, done, stamp(current?.updatedAt), dirty = true))
        touched(Kind.HABITS)
    }

    suspend fun toggleCompletion(habitId: String, day: String) {
        val done = db.completions().get(habitId, day)?.done ?: false
        setCompletion(habitId, day, !done)
    }

    /** Clear all check-ins: habits stay. */
    suspend fun clearCompletions() {
        db.withTransaction {
            db.completions().done().forEach { row ->
                val current = db.completions().get(row.habitId, row.day) ?: return@forEach
                db.completions().upsert(current.copy(done = false, updatedAt = stamp(current.updatedAt), dirty = true))
            }
        }
        touched(Kind.HABITS)
    }

    /** Delete all habits (tasks stay). */
    suspend fun deleteAllHabits() {
        db.withTransaction {
            db.habits().active().forEach { db.habits().upsert(it.copy(deleted = true, updatedAt = stamp(it.updatedAt), dirty = true)) }
        }
        touched(Kind.HABITS)
    }

    /** Reset to default habits: existing habits go, the defaults start today with no check-ins. */
    suspend fun resetToDefaultHabits() {
        db.withTransaction {
            db.habits().active().forEach { db.habits().upsert(it.copy(deleted = true, updatedAt = stamp(it.updatedAt), dirty = true)) }
            seedDefaultHabits()
        }
        touched(Kind.HABITS)
    }

    /** The habits a brand-new installation starts with (src/data/defaultHabits.js). */
    suspend fun seedDefaultHabits() {
        val today = Dates.todayKey()
        var position = db.habits().maxPosition() + 1
        DEFAULT_HABITS.forEach { (name, icon, color) ->
            db.habits().upsert(
                HabitEntity(newId(), name, icon, null, color, today, null, position++, false, stamp(null), true),
            )
        }
    }

    private fun normalise(fields: HabitFields) = fields.copy(
        name = fields.name.trim().take(HabitOptions.MAX_NAME),
        icon = if (HabitOptions.isIcon(fields.icon)) fields.icon else HabitOptions.DEFAULT_ICON,
        emoji = fields.emoji?.takeIf { HabitOptions.isEmoji(it) },
        color = HabitOptions.normalizeColor(fields.color),
        schedule = Schedule.normalize(fields.schedule),
    )

    // ── Tasks ───────────────────────────────────────────────────────────────

    /** `id` is fixed when the form opens, so submitting twice can't add a second copy. */
    suspend fun addTask(id: String, fields: TaskFields): Boolean {
        var added = false
        db.withTransaction {
            if (db.tasks().get(id) != null) return@withTransaction
            val clean = TaskRules.normalise(fields)
            if (clean.name.isEmpty()) return@withTransaction
            val listId = clean.listId?.takeIf { listExists(it) }
            db.tasks().upsert(
                TaskEntity(
                    id = id, listId = listId, name = clean.name, notes = clean.notes, dueDate = clean.dueDate,
                    dueTime = clean.dueTime, priority = clean.priority?.id, completedAt = null, createdAt = clock(),
                    position = db.tasks().maxPosition() + 1, deleted = false, updatedAt = stamp(null), dirty = true,
                ),
            )
            added = true
        }
        if (added) touched(Kind.TASKS)
        return added
    }

    suspend fun updateTask(id: String, fields: TaskFields) {
        val current = db.tasks().get(id)?.takeUnless { it.deleted } ?: return
        val clean = TaskRules.normalise(fields)
        if (clean.name.isEmpty()) return
        val listId = clean.listId?.takeIf { listExists(it) }
        db.tasks().upsert(
            current.copy(
                listId = listId, name = clean.name, notes = clean.notes, dueDate = clean.dueDate, dueTime = clean.dueTime,
                priority = clean.priority?.id, updatedAt = stamp(current.updatedAt), dirty = true,
            ),
        )
        touched(Kind.TASKS)
    }

    /** Moves a task to another day; its time, list, priority and notes stay. */
    suspend fun postponeTask(id: String, day: String) {
        if (!Dates.isDateKey(day)) return
        val current = db.tasks().get(id)?.takeUnless { it.deleted } ?: return
        db.tasks().upsert(current.copy(dueDate = day, updatedAt = stamp(current.updatedAt), dirty = true))
        touched(Kind.TASKS)
    }

    /** Completing stamps completedAt (the retention clock); reopening clears it. */
    suspend fun setTaskCompleted(id: String, completed: Boolean) {
        val current = db.tasks().get(id)?.takeUnless { it.deleted } ?: return
        if ((current.completedAt != null) == completed) return
        db.tasks().upsert(
            current.copy(completedAt = if (completed) clock() else null, updatedAt = stamp(current.updatedAt), dirty = true),
        )
        touched(Kind.TASKS)
    }

    /** Returns the deleted task, for Undo. */
    suspend fun deleteTask(id: String): TaskItem? {
        val current = db.tasks().get(id)?.takeUnless { it.deleted } ?: return null
        db.tasks().upsert(current.copy(deleted = true, updatedAt = stamp(current.updatedAt), dirty = true))
        touched(Kind.TASKS)
        return current.toDomain()
    }

    /**
     * Undo of a deletion. Deletions are permanent once synced (so a deleted task can
     * never reappear from another device), so the task comes back as a copy with a
     * new id, in the same place, with the same content and completion.
     */
    suspend fun restoreTask(task: TaskItem): String {
        val id = newId()
        db.withTransaction {
            val listId = task.listId?.takeIf { listExists(it) }
            db.tasks().upsert(
                TaskEntity(
                    id, listId, task.name, task.notes, task.dueDate, task.dueTime, task.priority?.id, task.completedAt,
                    task.createdAt, task.position, deleted = false, updatedAt = stamp(null), dirty = true,
                ),
            )
        }
        touched(Kind.TASKS)
        return id
    }

    /** Deletes completed tasks only (optionally only those in [ids]); returns how many. */
    suspend fun clearCompletedTasks(ids: Set<String>? = null): Int {
        var count = 0
        db.withTransaction {
            db.tasks().completed().filter { ids == null || it.id in ids }.forEach {
                db.tasks().upsert(it.copy(deleted = true, updatedAt = stamp(it.updatedAt), dirty = true))
                count++
            }
        }
        if (count > 0) touched(Kind.TASKS)
        return count
    }

    /** `orderedIds` in their new order; tasks not named keep their places. */
    suspend fun reorderTasks(orderedIds: List<String>) {
        db.withTransaction {
            val active = db.tasks().active()
            val changes = Ordering.reorderSubset(active.map { it.id to it.position }, orderedIds)
            active.filter { it.id in changes }.forEach {
                db.tasks().upsert(it.copy(position = changes.getValue(it.id), updatedAt = stamp(it.updatedAt), dirty = true))
            }
        }
        touched(Kind.TASKS)
    }

    // ── Task lists ──

    private suspend fun listExists(id: String) = db.taskLists().get(id)?.deleted == false

    suspend fun addTaskList(name: String): String? {
        val clean = name.trim().take(TaskRules.MAX_LIST_NAME)
        if (clean.isEmpty()) return null
        val id = newId()
        db.taskLists().upsert(
            TaskListEntity(id, clean, clock(), db.taskLists().maxPosition() + 1, false, stamp(null), true),
        )
        touched(Kind.TASKS)
        return id
    }

    suspend fun renameTaskList(id: String, name: String) {
        val clean = name.trim().take(TaskRules.MAX_LIST_NAME)
        val current = db.taskLists().get(id)?.takeUnless { it.deleted } ?: return
        if (clean.isEmpty()) return
        db.taskLists().upsert(current.copy(name = clean, updatedAt = stamp(current.updatedAt), dirty = true))
        touched(Kind.TASKS)
    }

    /** The list goes; its tasks stay, in no list. */
    suspend fun deleteTaskList(id: String) {
        db.withTransaction {
            val current = db.taskLists().get(id) ?: return@withTransaction
            db.tasks().inList(id).forEach {
                db.tasks().upsert(it.copy(listId = null, updatedAt = stamp(it.updatedAt), dirty = true))
            }
            db.taskLists().upsert(current.copy(deleted = true, updatedAt = stamp(current.updatedAt), dirty = true))
        }
        touched(Kind.TASKS)
    }

    /** Edit mode on the Tasks page: whole lists in a new order. */
    suspend fun reorderTaskLists(orderedIds: List<String>) {
        db.withTransaction {
            val active = db.taskLists().active()
            val changes = Ordering.reorderSubset(active.map { it.id to it.position }, orderedIds)
            active.filter { it.id in changes }.forEach {
                db.taskLists().upsert(it.copy(position = changes.getValue(it.id), updatedAt = stamp(it.updatedAt), dirty = true))
            }
        }
        touched(Kind.TASKS)
    }

    // ── Settings ────────────────────────────────────────────────────────────

    /** `json` is the JSON value (e.g. "\"dark\"" or "true"). */
    suspend fun setSetting(key: String, json: String) {
        val current = db.settings().get(key)
        if (current?.value == json) return
        db.settings().upsert(SettingEntity(key, json, stamp(current?.updatedAt), dirty = true))
        onLocalChange(Kind.SETTINGS)
    }

    // ── Retention ───────────────────────────────────────────────────────────

    /**
     * Deletes completed tasks past the retention period (default: 48 hours after
     * completion). Idempotent and safe on every device: it only ever tombstones
     * tasks that are completed now, so active and reopened tasks are never touched.
     * Runs at launch, after every sync and from a daily background job, so it never
     * depends on a single timer. Returns how many tasks were deleted.
     */
    suspend fun applyRetention(): Int {
        val settings = currentSettings()
        if (settings.taskRetention == TaskRetention.NEVER) return 0
        val since = settings.retentionSince ?: clock().also { setSetting(AppSettings.RETENTION_SINCE, it.toString()) }
        val now = clock()
        val expired = db.tasks().completed().filter {
            TaskRules.isExpired(it.toDomain(), settings.taskRetention, since, now)
        }
        if (expired.isEmpty()) return 0
        db.withTransaction {
            expired.forEach {
                // Re-read inside the transaction: never delete a task reopened meanwhile.
                val fresh = db.tasks().get(it.id) ?: return@forEach
                if (fresh.deleted || fresh.completedAt == null) return@forEach
                db.tasks().upsert(fresh.copy(deleted = true, updatedAt = stamp(fresh.updatedAt), dirty = true))
            }
        }
        onLocalChange(Kind.TASKS)
        return expired.size
    }

    // ── Device copy ─────────────────────────────────────────────────────────

    suspend fun meta(key: String): String? = db.meta().get(key)
    suspend fun putMeta(key: String, value: String) = db.meta().put(MetaEntity(key, value))
    suspend fun removeMeta(key: String) = db.meta().remove(key)

    suspend fun pendingChanges(): Int = db.habits().dirtyCount() + db.completions().dirtyCount() +
        db.taskLists().dirtyCount() + db.tasks().dirtyCount() + db.settings().dirtyCount()

    /** True while the only data is the untouched default habits of a new installation. */
    suspend fun isPristine(): Boolean = db.meta().get(META_PRISTINE) == "true"

    /** Removes every habit, task, list, check-in and setting on this device (account switch, sign-out). */
    suspend fun wipeLocalData() {
        db.withTransaction {
            db.habits().clear()
            db.completions().clear()
            db.taskLists().clear()
            db.tasks().clear()
            db.settings().clear()
            db.widgets().clearAllExclusions()
            db.meta().removePrefix("sync.")
            db.meta().remove(META_OWNER)
            db.meta().put(MetaEntity(META_PRISTINE, "true"))
        }
        onLocalChange(Kind.HABITS)
        onLocalChange(Kind.TASKS)
    }

    companion object {
        const val META_OWNER = "owner.userId"
        const val META_PRISTINE = "pristine"

        fun newId(): String = UUID.randomUUID().toString()

        val DEFAULT_HABITS = listOf(
            Triple("Wake up early", "sunrise", "amber"),
            Triple("Exercise", "dumbbell", "clay"),
            Triple("Read", "book", "ocean"),
            Triple("Plan the day", "list", "sage"),
            Triple("Work on a project", "laptop", "slate"),
            Triple("Journal", "notebook", "plum"),
            Triple("Sleep on time", "moon", "ocean"),
        )
    }
}

// ── Mapping ─────────────────────────────────────────────────────────────────

fun HabitEntity.toDomain() = Habit(
    id = id, name = name, icon = icon, emoji = emoji, color = color, createdOn = createdOn,
    schedule = schedule?.split(",")?.mapNotNull { it.trim().toIntOrNull() }?.let { Schedule.normalize(it) },
    position = position,
)

fun TaskEntity.toDomain() = TaskItem(
    id = id, listId = listId, name = name, notes = notes, dueDate = dueDate, dueTime = dueTime,
    priority = Priority.from(priority), completedAt = completedAt, createdAt = createdAt, position = position,
)

fun TaskListEntity.toDomain() = TaskList(id = id, name = name, createdAt = createdAt, position = position)
