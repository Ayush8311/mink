package com.ayush8311.habit.domain

import com.ayush8311.habit.core.Dates

/** Short factual observations, ported from src/lib/insights.js. */
object Insights {
    private fun plural(count: Int, word: String) = "$count $word${if (count == 1) "" else "s"}"

    data class Item(val id: String, val kind: String, val text: String)
    data class Summary(val headline: String, val detail: String, val items: List<Item>)

    private data class Trend(val text: String, val direction: String)

    private fun describeTrend(week: Stats.WeekComparison): Trend? {
        val delta = week.delta ?: return null
        val points = Math.round(delta * 100).toInt()
        return when {
            points >= 3 -> Trend("This week is up $points points on last week.", "up")
            points <= -3 -> Trend("This week is ${-points} points behind last week.", "down")
            else -> Trend("You’re holding steady with last week.", "flat")
        }
    }

    /** One line for the Habit page's progress card. */
    fun today(habits: List<Habit>, completions: Completions, todayKey: String, week: Stats.WeekComparison): String {
        if (habits.isEmpty()) return "Add a habit to start tracking your day."
        val due = Stats.applicableHabits(habits, completions, todayKey)
        if (due.isEmpty()) return "Nothing scheduled today. Enjoy the rest day."
        val done = Stats.countCompletedOn(habits, completions, todayKey)
        if (done == due.size) {
            return if (due.size == 1) "Done for today. Nicely kept." else "All ${due.size} habits done. A complete day."
        }
        val atRisk = due
            .filter { completions[it.id]?.contains(todayKey) != true }
            .map { it to Stats.streaks(it, completions, todayKey).current }
            .maxByOrNull { it.second }
        if (atRisk != null && atRisk.second >= 3) {
            return "${atRisk.first.name} is on a ${atRisk.second}-day streak. Keep it going today."
        }
        val trend = describeTrend(week)
        if (trend != null && trend.direction != "flat") return trend.text
        val remaining = due.size - done
        return if (done == 0) "${plural(due.size, "habit")} lined up for today." else "$done done, $remaining to go."
    }

    fun summary(habits: List<Habit>, completions: Completions, todayKey: String, week: Stats.WeekComparison, monthKeys: List<String>): Summary {
        if (habits.isEmpty()) return Summary("Add a habit to begin.", "Insights appear once you start checking in.", emptyList())
        val recent = Stats.overallProgress(habits, completions, Dates.recentDays(todayKey, 14))
        val items = mutableListOf(Item("today", "today", describeToday(habits, completions, todayKey)))
        describeStrongestDay(habits, completions, week, todayKey)?.let { items += Item("strongest", "strongest", it) }
        describeTrend(week)?.let { items += Item("trend", "trend-${it.direction}", it.text) }
        val (current, _) = Stats.streakLeaders(habits, completions, todayKey)
        if (current.value >= 3 && current.habit != null) {
            items += Item("streak", "streak", "${current.habit.name} is on a ${current.value}-day streak.")
        }
        describeFocus(habits, completions, monthKeys)?.let { items += Item("focus", "focus", it) }
        val rate = recent.rate
        val headline = when {
            rate == null || rate == 0.0 -> "A fresh page."
            rate >= 0.8 -> "You’re remarkably consistent."
            rate >= 0.6 -> "You’re building consistency."
            rate >= 0.35 -> "Momentum is forming."
            else -> "Small steps still count."
        }
        val detail = if (recent.done == 0) "No check-ins in the last 14 days yet." else "${Stats.toPercent(rate)}% of possible check-ins over the last 14 days."
        return Summary(headline, detail, items)
    }

    private fun describeToday(habits: List<Habit>, completions: Completions, todayKey: String): String {
        val total = Stats.applicableHabits(habits, completions, todayKey).size
        val done = Stats.countCompletedOn(habits, completions, todayKey)
        if (total == 0) return "No habits are scheduled today."
        if (done == total) return if (total == 1) "You completed your habit today." else "You completed all $total habits today."
        if (done == 0) return "Nothing checked off yet today — ${plural(total, "habit")} to go."
        return "You completed $done of $total habits today."
    }

    private fun describeStrongestDay(habits: List<Habit>, completions: Completions, week: Stats.WeekComparison, todayKey: String): String? {
        if (week.thisKeys.size < 2) return null
        val counts = week.thisKeys.map { it to Stats.countCompletedOn(habits, completions, it) }
        val top = counts.reduce { best, day -> if (day.second > best.second) day else best }
        if (top.second == 0 || counts.all { it.second == top.second }) return null
        if (top.first == todayKey) return "Today is your strongest day this week so far."
        return "Your strongest day this week was ${Dates.formatWeekdayLong(top.first)}."
    }

    private fun describeFocus(habits: List<Habit>, completions: Completions, monthKeys: List<String>): String? {
        if (habits.size < 2 || monthKeys.size < 3) return null
        val ranked = habits.map { it to (Stats.habitProgress(it, completions, monthKeys).rate ?: 0.0) }.sortedBy { it.second }
        val lowest = ranked.first()
        if (lowest.second >= 0.6 || lowest.second == ranked.last().second) return null
        return "${lowest.first.name} has the most room to grow this month, at ${Stats.toPercent(lowest.second)}%."
    }
}
