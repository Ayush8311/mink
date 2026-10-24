package com.ayush8311.habit.domain

import com.ayush8311.habit.core.Dates

/**
 * Habit statistics, a direct port of the web app's src/lib/stats.js and
 * src/lib/schedule.js, so both apps show the same figures for the same data.
 *
 * A habit is expected ("applicable") on a day when the day is on or after its
 * start and one of its scheduled weekdays. Rates count completed applicable days
 * over applicable days.
 */
object Schedule {
    /** Any input → sorted 1–6 weekdays, or null for every day / nothing usable. */
    fun normalize(days: Collection<Int>?): List<Int>? {
        if (days == null) return null
        val clean = days.filter { it in 0..6 }.toSortedSet().toList()
        return if (clean.isEmpty() || clean.size == 7) null else clean
    }

    fun days(schedule: List<Int>?): List<Int> = schedule ?: listOf(0, 1, 2, 3, 4, 5, 6)

    fun isScheduledOn(schedule: List<Int>?, key: String): Boolean = schedule == null || Dates.weekday(key) in schedule

    /** Monday-first order for display. */
    val WEEKDAYS = listOf(1 to "Monday", 2 to "Tuesday", 3 to "Wednesday", 4 to "Thursday", 5 to "Friday", 6 to "Saturday", 0 to "Sunday")

    fun describe(schedule: List<Int>?): String {
        if (schedule == null) return "Every day"
        if (schedule == listOf(1, 2, 3, 4, 5)) return "Weekdays"
        if (schedule == listOf(0, 6)) return "Weekends"
        return WEEKDAYS.filter { it.first in schedule }.joinToString(", ") { it.second.take(3) }
    }

    fun describeFrequency(schedule: List<Int>?): String {
        val count = days(schedule).size
        return "$count ${if (count == 1) "day" else "days"} per week"
    }
}

data class Progress(val done: Int, val total: Int) {
    val rate: Double? get() = if (total > 0) done.toDouble() / total else null
}

data class Streaks(val current: Int, val best: Int)

object Stats {
    fun isCompleted(completions: Completions, habitId: String, key: String): Boolean =
        completions[habitId]?.contains(key) == true

    fun eligibleKeys(keys: List<String>, todayKey: String): List<String> = keys.filter { it <= todayKey }

    /** Creation date, else (legacy data) the first check-in; null means "always". */
    fun trackingStart(habit: Habit, completions: Completions): String? =
        habit.createdOn ?: completions[habit.id]?.minOrNull()

    fun isApplicable(habit: Habit, completions: Completions, key: String): Boolean {
        if (!Schedule.isScheduledOn(habit.schedule, key)) return false
        val start = trackingStart(habit, completions)
        return start == null || key >= start
    }

    fun applicableHabits(habits: List<Habit>, completions: Completions, key: String): List<Habit> =
        habits.filter { isApplicable(it, completions, key) }

    fun countCompletedOn(habits: List<Habit>, completions: Completions, key: String): Int =
        applicableHabits(habits, completions, key).count { isCompleted(completions, it.id, key) }

    fun habitProgress(habit: Habit, completions: Completions, keys: List<String>): Progress {
        val start = trackingStart(habit, completions)
        val applicable = keys.filter { (start == null || it >= start) && Schedule.isScheduledOn(habit.schedule, it) }
        return Progress(applicable.count { isCompleted(completions, habit.id, it) }, applicable.size)
    }

    fun overallProgress(habits: List<Habit>, completions: Completions, keys: List<String>): Progress {
        var done = 0
        var total = 0
        habits.forEach {
            val p = habitProgress(it, completions, keys)
            done += p.done
            total += p.total
        }
        return Progress(done, total)
    }

    /** The calendar's shade for a day: every habit scheduled that weekday, plus off-schedule check-ins. */
    fun calendarDay(habits: List<Habit>, completions: Completions, key: String): Progress {
        var done = 0
        var total = 0
        for (habit in habits) {
            val checked = isCompleted(completions, habit.id, key)
            if (!checked && !Schedule.isScheduledOn(habit.schedule, key)) continue
            total += 1
            if (checked) done += 1
        }
        return Progress(done, total)
    }

    fun currentStreak(record: Set<String>?, todayKey: String, schedule: List<Int>?): Int {
        if (record.isNullOrEmpty()) return 0
        val first = record.min()
        var streak = 0
        var key = todayKey
        while (key >= first) {
            if (Schedule.isScheduledOn(schedule, key)) {
                if (key in record) streak += 1 else if (key != todayKey) break
            }
            key = Dates.addDays(key, -1)
        }
        return streak
    }

    fun bestStreak(record: Set<String>?, schedule: List<Int>?): Int {
        if (record.isNullOrEmpty()) return 0
        val sorted = record.sorted()
        var best = 0
        var run = 0
        for (key in Dates.range(sorted.first(), sorted.last())) {
            if (!Schedule.isScheduledOn(schedule, key)) continue
            run = if (key in record) run + 1 else 0
            best = maxOf(best, run)
        }
        return best
    }

    fun streaks(habit: Habit, completions: Completions, todayKey: String): Streaks {
        val record = completions[habit.id]
        return Streaks(currentStreak(record, todayKey, habit.schedule), bestStreak(record, habit.schedule))
    }

    data class Leader(val habit: Habit?, val value: Int)

    fun streakLeaders(habits: List<Habit>, completions: Completions, todayKey: String): Pair<Leader, Leader> {
        var current = Leader(null, 0)
        var best = Leader(null, 0)
        habits.forEach {
            val s = streaks(it, completions, todayKey)
            if (s.current > current.value) current = Leader(it, s.current)
            if (s.best > best.value) best = Leader(it, s.best)
        }
        return current to best
    }

    data class WeekComparison(
        val thisKeys: List<String>,
        val thisWeek: Progress,
        val previousWeek: Progress,
        val hasPrevious: Boolean,
        val delta: Double?,
    )

    fun weekComparison(habits: List<Habit>, completions: Completions, todayKey: String): WeekComparison {
        val thisStart = Dates.weekStart(todayKey)
        val thisKeys = Dates.range(thisStart, todayKey)
        val previousKeys = Dates.range(Dates.addDays(thisStart, -7), Dates.addDays(thisStart, -1))
        val thisWeek = overallProgress(habits, completions, thisKeys)
        val previousWeek = overallProgress(habits, completions, previousKeys)
        val hasPrevious = previousWeek.done > 0
        val delta = if (hasPrevious && thisWeek.rate != null) thisWeek.rate!! - previousWeek.rate!! else null
        return WeekComparison(thisKeys, thisWeek, previousWeek, hasPrevious, delta)
    }

    fun toPercent(rate: Double?): Int? = rate?.let { Math.round(it * 100).toInt() }

    fun countPerfectDays(habits: List<Habit>, completions: Completions, keys: List<String>, todayKey: String?): Int =
        keys.toSet().count { key ->
            if (todayKey != null && key > todayKey) return@count false
            val applicable = applicableHabits(habits, completions, key)
            applicable.isNotEmpty() && applicable.all { isCompleted(completions, it.id, key) }
        }

    data class WeekRate(val start: String, val progress: Progress)

    fun weeklyRates(habits: List<Habit>, completions: Completions, todayKey: String, count: Int): List<WeekRate> {
        val currentStart = Dates.weekStart(todayKey)
        return (0 until count).map { index ->
            val start = Dates.addDays(currentStart, (index - count + 1) * 7L)
            val end = if (index == count - 1) todayKey else Dates.addDays(start, 6)
            WeekRate(start, overallProgress(habits, completions, Dates.range(start, end)))
        }
    }

    fun bestWeek(habits: List<Habit>, completions: Completions, todayKey: String, count: Int = 8): WeekRate? =
        weeklyRates(habits, completions, todayKey, count)
            .filter { it.progress.total > 0 && it.progress.done > 0 }
            .fold(null as WeekRate?) { best, week -> if (best == null || week.progress.rate!! > best.progress.rate!!) week else best }

    data class BestDay(val key: String?, val done: Int, val total: Int)

    fun bestDay(habits: List<Habit>, completions: Completions, todayKey: String, count: Int = 30): BestDay {
        var best = BestDay(null, 0, 0)
        for (offset in count - 1 downTo 0) {
            val key = Dates.addDays(todayKey, -offset.toLong())
            val applicable = applicableHabits(habits, completions, key)
            val done = applicable.count { isCompleted(completions, it.id, key) }
            if (done > best.done) best = BestDay(key, done, applicable.size)
        }
        return best
    }

    data class DayPoint(val key: String, val done: Int, val total: Int)

    fun dailySeries(habits: List<Habit>, completions: Completions, days: List<String>): List<DayPoint> = days.map { key ->
        val applicable = applicableHabits(habits, completions, key)
        DayPoint(key, applicable.count { isCompleted(completions, it.id, key) }, applicable.size)
    }
}
