package com.ayush8311.habit.data.db

import android.content.Context
import androidx.room.Database
import androidx.room.Room
import androidx.room.RoomDatabase
import androidx.room.migration.Migration
import androidx.sqlite.db.SupportSQLiteDatabase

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
    version = 2,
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

        private val migration1To2 = object : Migration(1, 2) {
            override fun migrate(db: SupportSQLiteDatabase) {
                db.execSQL("ALTER TABLE task_lists ADD COLUMN color TEXT")
            }
        }

        fun build(context: Context): MinkDatabase =
            Room.databaseBuilder(context.applicationContext, MinkDatabase::class.java, NAME)
                // Write-ahead logging: reads (UI, widgets) never wait for a write.
                .setJournalMode(JournalMode.WRITE_AHEAD_LOGGING)
                .addMigrations(migration1To2)
                .build()
    }
}
