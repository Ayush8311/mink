package com.ayush8311.habit.ui

import androidx.room.withTransaction
import com.ayush8311.habit.data.MinkRepository
import com.ayush8311.habit.data.db.CompletionEntity
import com.ayush8311.habit.data.db.HabitEntity
import com.ayush8311.habit.data.db.MinkDatabase
import com.ayush8311.habit.data.db.TaskEntity
import com.ayush8311.habit.data.db.TaskListEntity
import com.ayush8311.habit.data.legacy.BackupFormat

/**
 * Import backup, with the web app's rules (src/lib/backup.js applyBackup): habits
 * and check-ins come from the backup; tasks and lists only when the backup has them
 * (an older backup never deletes tasks); preferences are merged. Every change is a
 * normal synced change. A record deleted earlier comes back under a new id, since
 * deletions are permanent across devices.
 */
class BackupRestore(private val db: MinkDatabase, private val repository: MinkRepository) {
    suspend fun restore(state: BackupFormat.State) {
        val now = System.currentTimeMillis()
        fun stamp(previous: Long?) = maxOf(now, (previous ?: 0) + 1)
        db.withTransaction {
            // Habits.
            val keep = state.habits.map { it.id }.toSet()
            db.habits().active().filter { it.id !in keep }.forEach {
                db.habits().upsert(it.copy(deleted = true, updatedAt = stamp(it.updatedAt), dirty = true))
            }
            state.habits.forEachIndexed { index, h ->
                val existing = db.habits().get(h.id)
                val id = if (existing?.deleted == true) MinkRepository.newId() else h.id
                db.habits().upsert(
                    HabitEntity(id, h.name, h.icon, h.emoji, h.color, h.createdOn, h.schedule?.joinToString(","),
                        index.toDouble(), false, stamp(existing?.updatedAt), true),
                )
                val wanted = state.completions[h.id].orEmpty()
                db.completions().doneFor(id).filter { it.day !in wanted }.forEach {
                    db.completions().upsert(it.copy(done = false, updatedAt = stamp(it.updatedAt), dirty = true))
                }
                wanted.forEach { day ->
                    val current = db.completions().get(id, day)
                    if (current?.done != true) db.completions().upsert(CompletionEntity(id, day, true, stamp(current?.updatedAt), true))
                }
            }

            // Lists, then tasks (only when the backup has them).
            val listIds = HashMap<String, String>()
            if (state.hasTaskLists) {
                val keepLists = state.taskLists.map { it.id }.toSet()
                db.taskLists().active().filter { it.id !in keepLists }.forEach {
                    db.taskLists().upsert(it.copy(deleted = true, updatedAt = stamp(it.updatedAt), dirty = true))
                }
                state.taskLists.forEachIndexed { index, l ->
                    val existing = db.taskLists().get(l.id)
                    val id = if (existing?.deleted == true) MinkRepository.newId() else l.id
                    listIds[l.id] = id
                    db.taskLists().upsert(TaskListEntity(id, l.name, l.createdAt, index.toDouble(), false, stamp(existing?.updatedAt), true))
                }
            } else {
                db.taskLists().active().forEach { listIds[it.id] = it.id }
            }
            if (state.hasTasks) {
                val keepTasks = state.tasks.map { it.id }.toSet()
                db.tasks().active().filter { it.id !in keepTasks }.forEach {
                    db.tasks().upsert(it.copy(deleted = true, updatedAt = stamp(it.updatedAt), dirty = true))
                }
                state.tasks.forEachIndexed { index, t ->
                    val existing = db.tasks().get(t.id)
                    val id = if (existing?.deleted == true) MinkRepository.newId() else t.id
                    db.tasks().upsert(
                        TaskEntity(id, t.listId?.let { listIds[it] }, t.name, t.notes, t.dueDate, t.dueTime, t.priority,
                            t.completedAt, t.createdAt, index.toDouble(), false, stamp(existing?.updatedAt), true),
                    )
                }
            }
        }
        state.preferences.forEach { (key, value) -> repository.setSetting(key, value) }
        repository.onLocalChange(MinkRepository.Kind.HABITS)
        repository.onLocalChange(MinkRepository.Kind.TASKS)
    }
}
