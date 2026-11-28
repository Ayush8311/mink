package com.ayush8311.habit.notifications

import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.room.withTransaction
import com.ayush8311.habit.MainActivity
import com.ayush8311.habit.MinkApp
import com.ayush8311.habit.data.db.MinkDatabase
import java.security.MessageDigest
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneId
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import org.json.JSONObject

/** A single inexact alarm wakes the app for its next pending reminder. */
class ReminderDelivery(private val context: Context, private val database: MinkDatabase) {
    private val lock = Mutex()
    private val delivered = context.getSharedPreferences("reminder_delivery", Context.MODE_PRIVATE)
    private val manager = context.getSystemService(AlarmManager::class.java)
    private val alarm = PendingIntent.getBroadcast(context, 0, Intent(context, ReminderReceiver::class.java),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)

    suspend fun reconcile(deliverDue: Boolean = false) = lock.withLock {
        val notifications = NotificationManagerCompat.from(context)
        if (!notifications.areNotificationsEnabled()) {
            manager.cancel(alarm)
            return@withLock
        }
        val now = Instant.now()
        // Inexact Android alarms can run late under power restrictions.
        val oldest = now.minusSeconds(3600)
        val events = events(now).filter { it.at >= oldest }
        val deliveredKeys = delivered.all.filterValues { it is Long && it >= oldest.toEpochMilli() }.keys
        val editor = delivered.edit()
        for (expired in delivered.all.keys - deliveredKeys) editor.remove(expired)
        val pending = events.filterNot { deliveredKeys.contains(it.key) }
        if (deliverDue) {
            if (Build.VERSION.SDK_INT >= 26) {
                val channels = context.getSystemService(NotificationManager::class.java)
                channels.createNotificationChannel(NotificationChannel(CHANNEL, "MINK reminders", NotificationManager.IMPORTANCE_DEFAULT))
            }
            val launch = PendingIntent.getActivity(context, 0, Intent(context, MainActivity::class.java),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            for (event in pending.filter { it.at <= now }.distinctBy { it.key }) {
                val notification = NotificationCompat.Builder(context, CHANNEL)
                    .setContentTitle(event.title)
                    .setSmallIcon(android.R.drawable.ic_popup_reminder)
                    .setContentIntent(launch)
                    .setAutoCancel(true)
                    .build()
                try {
                    notifications.notify(event.key, 0, notification)
                    editor.putLong(event.key, event.at.toEpochMilli())
                } catch (_: SecurityException) {
                    // The user can revoke permission between checking and posting.
                }
            }
        }
        editor.apply()
        val next = pending.filter { it.at > now }.minOfOrNull { it.at }
        if (next == null) manager.cancel(alarm)
        else manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next.toEpochMilli(), alarm)
    }

    private suspend fun events(now: Instant): List<Event> = database.withTransaction {
        val configurations = database.settings().all().filter {
            it.key.startsWith("reminder.") || it.key.startsWith("habitExceptions_")
        }
            .mapNotNull { row -> runCatching { row.key to JSONObject(row.value) }.getOrNull() }.toMap()
        if (configurations.isEmpty()) return@withTransaction emptyList()
        val zone = ZoneId.systemDefault()
        val today = now.atZone(zone).toLocalDate()
        val checked = database.completions().done().map { it.habitId to it.day }.toSet()
        buildList {
            for (task in database.tasks().active()) {
                if (task.completedAt != null) continue
                val key = configurationKey("task", task.id)
                val base = localDate(task.dueDate, task.dueTime, zone)
                reminders(configurations[key]) { reminder ->
                    val at = when (reminder.optString("kind")) {
                        "absolute" -> reminder.optLong("epochMillis", Long.MIN_VALUE)
                            .takeUnless { it == Long.MIN_VALUE }?.let(Instant::ofEpochMilli)
                        "day" -> base?.minusDays(1)?.toInstant()
                        else -> offsets[reminder.optString("kind")]?.let { base?.toInstant()?.minusSeconds(it * 60L) }
                    }
                    val id = reminder.optString("id")
                    if (at != null && id.isNotEmpty()) add(Event("$key.$id", task.name, at))
                }
            }
            for (habit in database.habits().active()) {
                val key = configurationKey("habit", habit.id)
                val config = configurations[key] ?: continue
                val exceptions = configurations["habitExceptions_" + key.substringAfterLast('.').take(48)]
                val days = habit.schedule?.split(',')?.mapNotNull(String::toIntOrNull).orEmpty()
                for (offset in -1L..7L) {
                    val day = today.plusDays(offset)
                    if (days.isNotEmpty() && day.dayOfWeek.value % 7 !in days) continue
                    if (habit.createdOn?.let { day.toString() < it } == true || (habit.id to day.toString()) in checked ||
                        excludedHabitDay(exceptions, day.toString())) continue
                    reminders(config) { reminder ->
                        val time = when (reminder.optString("kind")) {
                            "clock" -> reminder.optString("localTime")
                            "scheduled" -> config.optString("habitTime")
                            else -> ""
                        }
                        val at = localDate(day.toString(), time, zone)?.toInstant()
                        val id = reminder.optString("id")
                        if (at != null && id.isNotEmpty()) add(Event("$key.$day.$id", habit.name, at))
                    }
                }
            }
        }
    }

    private fun excludedHabitDay(exceptions: JSONObject?, day: String): Boolean {
        if (exceptions?.optJSONObject("skips")?.has(day) == true) return true
        val pauses = exceptions?.optJSONArray("pauses") ?: return false
        for (index in 0 until pauses.length()) {
            val pause = pauses.optJSONObject(index) ?: continue
            val start = pause.optString("start")
            val resume = pause.optString("resume")
            if (start.length == 10 && start <= day && (pause.isNull("resume") || (resume.length == 10 && day < resume))) {
                return true
            }
        }
        return false
    }

    private inline fun reminders(config: JSONObject?, action: (JSONObject) -> Unit) {
        if (config?.optBoolean("enabled") != true) return
        val reminders = config.optJSONArray("reminders") ?: return
        for (index in 0 until reminders.length()) reminders.optJSONObject(index)?.let(action)
    }

    private fun localDate(day: String?, time: String?, zone: ZoneId) = runCatching {
        LocalDate.parse(day).atTime(LocalTime.parse(time)).atZone(zone)
    }.getOrNull()

    private data class Event(val id: String, val title: String, val at: Instant) {
        val key: String get() = "$id.${at.toEpochMilli()}"
    }

    companion object {
        private const val CHANNEL = "mink_reminders"
        private val offsets = mapOf("scheduled" to 0, "fiveMinutes" to 5, "tenMinutes" to 10,
            "fifteenMinutes" to 15, "thirtyMinutes" to 30, "hour" to 60)

        internal fun configurationKey(kind: String, id: String): String {
            val hash = MessageDigest.getInstance("SHA-256").digest(id.toByteArray(Charsets.UTF_8))
            return "reminder.$kind." + hash.joinToString("") { "%02x".format(it) }
        }
    }
}

class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val state = goAsync()
        val container = (context.applicationContext as MinkApp).container
        container.scope.launch {
            try {
                container.ready()
                container.reminders.reconcile(deliverDue = intent.action == null)
            } finally {
                state.finish()
            }
        }
    }
}
