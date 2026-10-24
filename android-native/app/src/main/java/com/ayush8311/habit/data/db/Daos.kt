package com.ayush8311.habit.data.db

import androidx.room.Dao
import androidx.room.Insert
import androidx.room.OnConflictStrategy
import androidx.room.Query
import androidx.room.Upsert
import kotlinx.coroutines.flow.Flow

@Dao
interface HabitDao {
    @Query("SELECT * FROM habits WHERE deleted = 0 ORDER BY position, id")
    fun observe(): Flow<List<HabitEntity>>

    @Query("SELECT * FROM habits WHERE deleted = 0 ORDER BY position, id")
    suspend fun active(): List<HabitEntity>

    @Query("SELECT * FROM habits WHERE id = :id")
    suspend fun get(id: String): HabitEntity?

    @Query("SELECT COALESCE(MAX(position), -1) FROM habits")
    suspend fun maxPosition(): Double

    @Upsert
    suspend fun upsert(entity: HabitEntity)

    @Upsert
    suspend fun upsertAll(entities: List<HabitEntity>)

    @Query("SELECT * FROM habits WHERE dirty = 1 LIMIT :limit")
    suspend fun dirty(limit: Int): List<HabitEntity>

    @Query("UPDATE habits SET dirty = 0 WHERE id = :id AND updatedAt = :updatedAt")
    suspend fun markClean(id: String, updatedAt: Long)

    @Query("SELECT COUNT(*) FROM habits WHERE dirty = 1")
    suspend fun dirtyCount(): Int

    @Query("SELECT COUNT(*) FROM habits WHERE deleted = 0")
    suspend fun count(): Int

    @Query("DELETE FROM habits")
    suspend fun clear()
}

@Dao
interface CompletionDao {
    @Query("SELECT habitId, day FROM completions WHERE done = 1")
    fun observeDone(): Flow<List<HabitDay>>

    @Query("SELECT habitId, day FROM completions WHERE done = 1")
    suspend fun done(): List<HabitDay>

    @Query("SELECT habitId, day FROM completions WHERE done = 1 AND day = :day")
    suspend fun doneOn(day: String): List<HabitDay>

    @Query("SELECT * FROM completions WHERE habitId = :habitId AND day = :day")
    suspend fun get(habitId: String, day: String): CompletionEntity?

    @Upsert
    suspend fun upsert(entity: CompletionEntity)

    @Upsert
    suspend fun upsertAll(entities: List<CompletionEntity>)

    @Query("SELECT * FROM completions WHERE dirty = 1 LIMIT :limit")
    suspend fun dirty(limit: Int): List<CompletionEntity>

    @Query("UPDATE completions SET dirty = 0 WHERE habitId = :habitId AND day = :day AND updatedAt = :updatedAt")
    suspend fun markClean(habitId: String, day: String, updatedAt: Long)

    @Query("SELECT COUNT(*) FROM completions WHERE dirty = 1")
    suspend fun dirtyCount(): Int

    @Query("SELECT COUNT(*) FROM completions WHERE done = 1")
    suspend fun count(): Int

    @Query("SELECT * FROM completions WHERE habitId = :habitId AND done = 1")
    suspend fun doneFor(habitId: String): List<CompletionEntity>

    @Query("DELETE FROM completions")
    suspend fun clear()
}

data class HabitDay(val habitId: String, val day: String)

@Dao
interface TaskListDao {
    @Query("SELECT * FROM task_lists WHERE deleted = 0 ORDER BY position, createdAt, id")
    fun observe(): Flow<List<TaskListEntity>>

    @Query("SELECT * FROM task_lists WHERE deleted = 0 ORDER BY position, createdAt, id")
    suspend fun active(): List<TaskListEntity>

    @Query("SELECT * FROM task_lists WHERE id = :id")
    suspend fun get(id: String): TaskListEntity?

    @Query("SELECT COALESCE(MAX(position), -1) FROM task_lists")
    suspend fun maxPosition(): Double

    @Upsert
    suspend fun upsert(entity: TaskListEntity)

    @Upsert
    suspend fun upsertAll(entities: List<TaskListEntity>)

    @Query("SELECT * FROM task_lists WHERE dirty = 1 LIMIT :limit")
    suspend fun dirty(limit: Int): List<TaskListEntity>

    @Query("UPDATE task_lists SET dirty = 0 WHERE id = :id AND updatedAt = :updatedAt")
    suspend fun markClean(id: String, updatedAt: Long)

    @Query("SELECT COUNT(*) FROM task_lists WHERE dirty = 1")
    suspend fun dirtyCount(): Int

    @Query("DELETE FROM task_lists")
    suspend fun clear()
}

@Dao
interface TaskDao {
    @Query("SELECT * FROM tasks WHERE deleted = 0 ORDER BY position, createdAt, id")
    fun observe(): Flow<List<TaskEntity>>

    @Query("SELECT * FROM tasks WHERE deleted = 0 ORDER BY position, createdAt, id")
    suspend fun active(): List<TaskEntity>

    @Query("SELECT * FROM tasks WHERE id = :id")
    suspend fun get(id: String): TaskEntity?

    @Query("SELECT * FROM tasks WHERE deleted = 0 AND listId = :listId")
    suspend fun inList(listId: String): List<TaskEntity>

    @Query("SELECT * FROM tasks WHERE deleted = 0 AND completedAt IS NOT NULL")
    suspend fun completed(): List<TaskEntity>

    @Query("SELECT COALESCE(MAX(position), -1) FROM tasks")
    suspend fun maxPosition(): Double

    @Upsert
    suspend fun upsert(entity: TaskEntity)

    @Upsert
    suspend fun upsertAll(entities: List<TaskEntity>)

    @Query("SELECT * FROM tasks WHERE dirty = 1 LIMIT :limit")
    suspend fun dirty(limit: Int): List<TaskEntity>

    @Query("UPDATE tasks SET dirty = 0 WHERE id = :id AND updatedAt = :updatedAt")
    suspend fun markClean(id: String, updatedAt: Long)

    @Query("SELECT COUNT(*) FROM tasks WHERE dirty = 1")
    suspend fun dirtyCount(): Int

    @Query("SELECT COUNT(*) FROM tasks WHERE deleted = 0")
    suspend fun count(): Int

    @Query("DELETE FROM tasks")
    suspend fun clear()
}

@Dao
interface SettingDao {
    @Query("SELECT * FROM settings")
    fun observe(): Flow<List<SettingEntity>>

    @Query("SELECT * FROM settings")
    suspend fun all(): List<SettingEntity>

    @Query("SELECT * FROM settings WHERE `key` = :key")
    suspend fun get(key: String): SettingEntity?

    @Upsert
    suspend fun upsert(entity: SettingEntity)

    @Query("SELECT * FROM settings WHERE dirty = 1")
    suspend fun dirty(): List<SettingEntity>

    @Query("UPDATE settings SET dirty = 0 WHERE `key` = :key AND updatedAt = :updatedAt")
    suspend fun markClean(key: String, updatedAt: Long)

    @Query("SELECT COUNT(*) FROM settings WHERE dirty = 1")
    suspend fun dirtyCount(): Int

    @Query("DELETE FROM settings")
    suspend fun clear()
}

@Dao
interface WidgetDao {
    @Query("SELECT * FROM widget_configs WHERE widgetId = :widgetId")
    suspend fun config(widgetId: Int): WidgetConfigEntity?

    @Query("SELECT * FROM widget_configs WHERE widgetId = :widgetId")
    fun observeConfig(widgetId: Int): Flow<WidgetConfigEntity?>

    @Upsert
    suspend fun saveConfig(config: WidgetConfigEntity)

    @Query("DELETE FROM widget_configs WHERE widgetId = :widgetId")
    suspend fun deleteConfig(widgetId: Int)

    @Query("SELECT taskId FROM widget_exclusions WHERE widgetId = :widgetId")
    suspend fun exclusions(widgetId: Int): List<String>

    @Query("SELECT taskId FROM widget_exclusions WHERE widgetId = :widgetId")
    fun observeExclusions(widgetId: Int): Flow<List<String>>

    @Query("SELECT COUNT(*) FROM widget_exclusions WHERE widgetId = :widgetId")
    suspend fun exclusionCount(widgetId: Int): Int

    @Insert(onConflict = OnConflictStrategy.IGNORE)
    suspend fun exclude(exclusion: WidgetExclusionEntity)

    @Query("DELETE FROM widget_exclusions WHERE widgetId = :widgetId")
    suspend fun clearExclusions(widgetId: Int)

    @Query("DELETE FROM widget_exclusions")
    suspend fun clearAllExclusions()
}

@Dao
interface MetaDao {
    @Query("SELECT value FROM meta WHERE `key` = :key")
    suspend fun get(key: String): String?

    @Query("SELECT value FROM meta WHERE `key` = :key")
    fun observe(key: String): Flow<String?>

    @Upsert
    suspend fun put(entity: MetaEntity)

    @Query("DELETE FROM meta WHERE `key` = :key")
    suspend fun remove(key: String)

    @Query("DELETE FROM meta WHERE `key` LIKE :prefix || '%'")
    suspend fun removePrefix(prefix: String)
}
