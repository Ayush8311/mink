package com.ayush8311.habit.data.db

import android.content.Context
import androidx.room.Database
import androidx.room.Room
import androidx.room.RoomDatabase

@Database(
    entities = [
        HabitEntity::class,
        CompletionEntity::class,
        TaskListEntity::class,
        TaskEntity::class,
        SettingEntity::class,
        WidgetConfigEntity::class,
        WidgetExclusionEntity::class,
        MetaEntity::class,
    ],
    version = 1,
    exportSchema = true,
)
abstract class MinkDatabase : RoomDatabase() {
    abstract fun habits(): HabitDao
    abstract fun completions(): CompletionDao
    abstract fun taskLists(): TaskListDao
    abstract fun tasks(): TaskDao
    abstract fun settings(): SettingDao
    abstract fun widgets(): WidgetDao
    abstract fun meta(): MetaDao

    companion object {
        const val NAME = "mink.db"

        fun build(context: Context): MinkDatabase =
            Room.databaseBuilder(context.applicationContext, MinkDatabase::class.java, NAME)
                // Write-ahead logging: reads (UI, widgets) never wait for a write.
                .setJournalMode(JournalMode.WRITE_AHEAD_LOGGING)
                // Future schema changes must ship explicit migrations; data is never dropped.
                .build()
    }
}
