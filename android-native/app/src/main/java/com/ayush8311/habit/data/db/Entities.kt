package com.ayush8311.habit.data.db

import androidx.room.Entity
import androidx.room.Index

/*
 * Local copies of the cloud tables (supabase/migrations). Every synced row carries:
 *   updatedAt  client time (epoch ms) of the last change: last-writer-wins
 *   deleted    tombstone; once deleted a row stays deleted
 *   dirty      changed here and not yet confirmed by the server (the durable
 *              outbox: survives restarts, and a retried push is an idempotent upsert)
 * The app shows rows with deleted = 0 only.
 */

@Entity(tableName = "habits", primaryKeys = ["id"], indices = [Index("deleted", "position")])
data class HabitEntity(
    val id: String,
    val name: String,
    val icon: String,
    val emoji: String?,
    val color: String,
    val createdOn: String?,
    /** Weekdays as "1,3,5"; null = every day. */
    val schedule: String?,
    val position: Double,
    val deleted: Boolean,
    val updatedAt: Long,
    val dirty: Boolean,
)

@Entity(tableName = "completions", primaryKeys = ["habitId", "day"], indices = [Index("dirty"), Index("day")])
data class CompletionEntity(
    val habitId: String,
    val day: String,
    /** false records an un-check, so it syncs like any other change. */
    val done: Boolean,
    val updatedAt: Long,
    val dirty: Boolean,
)

@Entity(tableName = "task_lists", primaryKeys = ["id"], indices = [Index("deleted", "position")])
data class TaskListEntity(
    val id: String,
    val name: String,
    val createdAt: Long,
    val position: Double,
    val deleted: Boolean,
    val updatedAt: Long,
    val dirty: Boolean,
    val color: String? = null,
)

@Entity(tableName = "tasks", primaryKeys = ["id"], indices = [Index("deleted", "position"), Index("listId"), Index("dueDate")])
data class TaskEntity(
    val id: String,
    val listId: String?,
    val name: String,
    val notes: String,
    val dueDate: String?,
    val dueTime: String?,
    val priority: String?,
    val completedAt: Long?,
    val createdAt: Long,
    val position: Double,
    val deleted: Boolean,
    val updatedAt: Long,
    val dirty: Boolean,
)

/** One synced preference: key → JSON value (see AppSettings). */
@Entity(tableName = "settings", primaryKeys = ["key"])
data class SettingEntity(
    val key: String,
    val value: String,
    val updatedAt: Long,
    val dirty: Boolean,
)

/** Home-screen widget instance configuration. Device-local: launcher ids mean nothing elsewhere. */
@Entity(tableName = "widget_configs", primaryKeys = ["widgetId"])
data class WidgetConfigEntity(
    val widgetId: Int,
    /** "tasks" or "habits". */
    val kind: String,
    /** Task widget: "today" or "list". */
    val source: String,
    val listId: String?,
)

/** A task hidden from one widget instance only. The task itself is untouched. */
@Entity(tableName = "widget_exclusions", primaryKeys = ["widgetId", "taskId"])
data class WidgetExclusionEntity(
    val widgetId: Int,
    val taskId: String,
)

/** Small key/value facts about this device's copy: data owner, sync cursors, migration state. */
@Entity(tableName = "meta", primaryKeys = ["key"])
data class MetaEntity(
    val key: String,
    val value: String,
)
