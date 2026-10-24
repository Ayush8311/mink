package com.ayush8311.habit.core

import java.time.DayOfWeek
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.YearMonth
import java.time.format.DateTimeFormatter
import java.time.format.DateTimeParseException
import java.time.temporal.TemporalAdjusters
import java.util.Locale

/**
 * Local calendar days as "YYYY-MM-DD" keys, exactly like the web app (src/lib/dates.js).
 * A key is a calendar day, never a timestamp, so it can't shift with the time zone.
 * Keys compare correctly as plain strings.
 */
object Dates {
    private val keyFormat = DateTimeFormatter.ISO_LOCAL_DATE
    private val keyPattern = Regex("""^\d{4}-\d{2}-\d{2}$""")

    fun todayKey(): String = LocalDate.now().format(keyFormat)
    fun toKey(date: LocalDate): String = date.format(keyFormat)
    fun parse(key: String): LocalDate = LocalDate.parse(key, keyFormat)

    fun isDateKey(value: String?): Boolean {
        if (value == null || !keyPattern.matches(value)) return false
        return try {
            toKey(parse(value)) == value
        } catch (_: DateTimeParseException) {
            false
        }
    }

    fun addDays(key: String, amount: Long): String = toKey(parse(key).plusDays(amount))

    /** 0 = Sunday … 6 = Saturday, like JavaScript's Date#getDay(). */
    fun weekday(key: String): Int = parse(key).dayOfWeek.value % 7

    /** Weeks start on Monday. */
    fun weekStart(key: String): String = toKey(parse(key).with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY)))

    fun weekDays(key: String): List<String> {
        val start = parse(weekStart(key))
        return (0L until 7L).map { toKey(start.plusDays(it)) }
    }

    fun range(startKey: String, endKey: String): List<String> {
        val keys = ArrayList<String>()
        var date = parse(startKey)
        val end = parse(endKey)
        while (!date.isAfter(end)) {
            keys.add(toKey(date))
            date = date.plusDays(1)
        }
        return keys
    }

    /** The `count` days ending on endKey, oldest first. */
    fun recentDays(endKey: String, count: Int): List<String> {
        val end = parse(endKey)
        return (count - 1 downTo 0).map { toKey(end.minusDays(it.toLong())) }
    }

    fun monthDays(key: String): List<String> {
        val month = YearMonth.from(parse(key))
        return (1..month.lengthOfMonth()).map { toKey(month.atDay(it)) }
    }

    fun monthStart(key: String): String = toKey(YearMonth.from(parse(key)).atDay(1))

    /** First day of the month `delta` months away from the month containing key. */
    fun shiftMonth(key: String, delta: Long): String = toKey(YearMonth.from(parse(key)).plusMonths(delta).atDay(1))

    fun sameMonth(a: String, b: String): Boolean = a.substring(0, 7) == b.substring(0, 7)

    private val en = Locale.US
    private val monthYear = DateTimeFormatter.ofPattern("MMMM yyyy", en)
    private val monthName = DateTimeFormatter.ofPattern("MMMM", en)
    private val monthDay = DateTimeFormatter.ofPattern("MMM d", en)
    private val fullDate = DateTimeFormatter.ofPattern("EEEE, MMMM d", en)
    private val fullDateYear = DateTimeFormatter.ofPattern("EEEE, MMMM d, yyyy", en)
    private val weekdayShort = DateTimeFormatter.ofPattern("EEE", en)
    private val weekdayLong = DateTimeFormatter.ofPattern("EEEE", en)
    private val weekdayMonthDay = DateTimeFormatter.ofPattern("EEE, MMM d", en)
    private val weekdayMonthDayYear = DateTimeFormatter.ofPattern("EEE, MMM d, yyyy", en)
    private val monthDayYear = DateTimeFormatter.ofPattern("MMM d, yyyy", en)
    private val weekdayLongMonthDay = DateTimeFormatter.ofPattern("EEEE, MMM d", en)

    fun formatMonthYear(key: String): String = parse(key).format(monthYear)
    fun formatMonthName(key: String): String = parse(key).format(monthName)
    fun formatMonthDay(key: String): String = parse(key).format(monthDay)
    fun formatFullDate(key: String): String = parse(key).format(fullDate)
    fun formatFullDateWithYear(key: String): String = parse(key).format(fullDateYear)
    fun formatWeekdayShort(key: String): String = parse(key).format(weekdayShort)
    fun formatWeekdayLong(key: String): String = parse(key).format(weekdayLong)
    fun formatWeekdayNarrow(key: String): String = parse(key).format(weekdayShort).take(1)
    fun formatSummary(key: String): String = parse(key).format(weekdayMonthDayYear)
    fun formatPostpone(key: String): String = parse(key).format(weekdayLongMonthDay)

    /** "Oct 12 – 18" or "Sep 28 – Oct 4". */
    fun formatWeekRange(startKey: String): String {
        val endKey = addDays(startKey, 6)
        val end = if (sameMonth(startKey, endKey)) parse(endKey).dayOfMonth.toString() else formatMonthDay(endKey)
        return "${formatMonthDay(startKey)} – $end"
    }

    /** "Today", "Tomorrow", "Yesterday", "Wed, Oct 21", "Jan 4, 2027" (tasks.js formatDueDate). */
    fun formatDueDate(dateKey: String, todayKey: String): String {
        if (dateKey == todayKey) return "Today"
        if (dateKey == addDays(todayKey, 1)) return "Tomorrow"
        if (dateKey == addDays(todayKey, -1)) return "Yesterday"
        if (dateKey.substring(0, 4) != todayKey.substring(0, 4)) return parse(dateKey).format(monthDayYear)
        val inWeek = dateKey > todayKey && dateKey <= addDays(todayKey, 6)
        return if (inWeek) parse(dateKey).format(weekdayMonthDay) else formatMonthDay(dateKey)
    }

    fun nowLocal(): LocalDateTime = LocalDateTime.now()
}
