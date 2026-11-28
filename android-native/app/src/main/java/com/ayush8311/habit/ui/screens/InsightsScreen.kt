package com.ayush8311.habit.ui.screens

import androidx.annotation.DrawableRes
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import com.ayush8311.habit.R
import com.ayush8311.habit.core.Dates
import com.ayush8311.habit.domain.Completions
import com.ayush8311.habit.domain.Habit
import com.ayush8311.habit.domain.HabitOptions
import com.ayush8311.habit.domain.Insights
import com.ayush8311.habit.domain.Stats
import com.ayush8311.habit.ui.components.EmptyState
import com.ayush8311.habit.ui.components.HabitIcon
import com.ayush8311.habit.ui.components.MinkCard
import com.ayush8311.habit.ui.components.MinkIcon
import com.ayush8311.habit.ui.components.ProgressBar
import com.ayush8311.habit.ui.components.ProgressRing
import com.ayush8311.habit.ui.components.ScreenHeader
import com.ayush8311.habit.ui.components.SectionTitle
import com.ayush8311.habit.ui.theme.Mink
import com.ayush8311.habit.ui.theme.MinkType

private fun days(n: Int) = if (n == 1) "day" else "days"

/** Insights (InsightsScreen.jsx): the same figures from the same rules as the web app. */
@Composable
fun InsightsScreen(habits: List<Habit>, completions: Completions, today: String, listState: LazyListState, contentPadding: PaddingValues) {
    val colors = Mink.colors
    val data = remember(habits, completions, today) {
        val monthKeys = Stats.eligibleKeys(Dates.monthDays(today), today)
        val week = Stats.weekComparison(habits, completions, today)
        object {
            val monthKeys = monthKeys
            val week = week
            val leaders = Stats.streakLeaders(habits, completions, today)
            val month = Stats.overallProgress(habits, completions, monthKeys)
            val chart = Stats.dailySeries(habits, completions, Dates.recentDays(today, 7))
            val perHabit = habits.map { Triple(it, Stats.habitProgress(it, completions, monthKeys), Stats.streaks(it, completions, today)) }
                .sortedByDescending { it.second.rate ?: 0.0 }
            val todayDone = Stats.countCompletedOn(habits, completions, today)
            val todayDue = Stats.applicableHabits(habits, completions, today).size
            val perfect = Stats.countPerfectDays(habits, completions, monthKeys, today)
            val bestWeek = Stats.bestWeek(habits, completions, today, 8)
            val bestDay = Stats.bestDay(habits, completions, today, 30)
            val summary = Insights.summary(habits, completions, today, week, monthKeys)
        }
    }
    val monthName = Dates.formatMonthName(today)
    LazyColumn(state = listState, contentPadding = contentPadding, modifier = Modifier.fillMaxSize()) {
        if (habits.isEmpty()) {
            item { ScreenHeader("Insights") }
            item {
                MinkCard(Modifier.fillMaxWidth()) {
                    EmptyState(R.drawable.ic_chart_column, "No insights yet", "Add a habit and check in for a few days. Your progress will appear here.")
                }
            }
            return@LazyColumn
        }
        item { ScreenHeader("Insights", eyebrow = "Your progress") }
        item {
            val weekDelta = data.week.delta?.let { Math.round(it * 100).toInt() }
            val trend = when {
                weekDelta == null -> null
                weekDelta == 0 -> "Same as last week"
                weekDelta > 0 -> "+$weekDelta pts"
                else -> "−${-weekDelta} pts"
            }
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    StatTile(R.drawable.ic_calendar_check_2, "Today", Stats.toPercent(if (data.todayDue > 0) data.todayDone.toDouble() / data.todayDue else null)?.toString(), "%",
                        if (data.todayDue > 0) "${data.todayDone} of ${data.todayDue} done" else "Nothing scheduled", null, Modifier.weight(1f))
                    StatTile(R.drawable.ic_chart_column, "This week", Stats.toPercent(data.week.thisWeek.rate)?.toString(), "%",
                        if (data.week.hasPrevious) "vs last week" else "${data.week.thisWeek.done} check-ins", trend, Modifier.weight(1f))
                }
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    StatTile(R.drawable.ic_flame, "Current streak", data.leaders.first.value.toString(), days(data.leaders.first.value),
                        data.leaders.first.habit?.name ?: "Check in to start one", null, Modifier.weight(1f))
                    StatTile(R.drawable.ic_trophy, "Longest streak", data.leaders.second.value.toString(), days(data.leaders.second.value),
                        data.leaders.second.habit?.name ?: "Nothing recorded yet", null, Modifier.weight(1f))
                }
            }
        }
        item {
            MinkCard(Modifier.fillMaxWidth().padding(top = 16.dp)) {
                Row(Modifier.padding(20.dp), verticalAlignment = Alignment.CenterVertically) {
                    ProgressRing(data.month.rate, 76.dp, 8.dp, valueStyle = TextStyle(fontSize = 19.sp, fontWeight = FontWeight.SemiBold))
                    Spacer(Modifier.width(20.dp))
                    Column {
                        Text("$monthName consistency", fontSize = 16.sp, fontWeight = FontWeight.SemiBold, color = colors.text)
                        Text(
                            if (data.month.total == 0) "No days to count yet." else "${data.month.done} of ${data.month.total} possible check-ins over ${data.monthKeys.size} ${days(data.monthKeys.size)}.",
                            style = MinkType.caption, color = colors.text2,
                        )
                    }
                }
            }
        }
        item { SectionTitle("Last 7 days", Modifier.padding(top = 32.dp)) }
        item { MinkCard(Modifier.fillMaxWidth()) { WeekChart(data.chart, today) } }
        item { SectionTitle("By habit · $monthName", Modifier.padding(top = 32.dp)) }
        item {
            MinkCard(Modifier.fillMaxWidth()) {
                Column(Modifier.padding(vertical = 6.dp)) {
                    data.perHabit.forEach { (habit, progress, streak) ->
                        val percent = Stats.toPercent(progress.rate)
                        Row(Modifier.padding(horizontal = 16.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                            HabitIcon(habit, 32.dp)
                            Spacer(Modifier.width(12.dp))
                            Column(Modifier.weight(1f)) {
                                Row {
                                    Text(habit.name, style = MinkType.bodySmall.copy(fontWeight = FontWeight.Medium), color = colors.text, modifier = Modifier.weight(1f), maxLines = 1, overflow = TextOverflow.Ellipsis)
                                    Text(percent?.let { "$it%" } ?: "—", style = MinkType.bodySmall.copy(fontWeight = FontWeight.SemiBold), color = colors.text)
                                }
                                Spacer(Modifier.size(6.dp))
                                ProgressBar((progress.rate ?: 0.0).toFloat(), height = 6.dp, track = colors.fill, fill = androidx.compose.ui.graphics.Color(HabitOptions.palette(habit.color).base))
                                Text("${progress.done}/${progress.total} days · streak ${streak.current} · best ${streak.best}", fontSize = 12.sp, color = colors.text3, modifier = Modifier.padding(top = 4.dp))
                            }
                        }
                    }
                }
            }
        }
        item { SectionTitle("Personal bests", Modifier.padding(top = 32.dp)) }
        item {
            val bests = buildList {
                data.leaders.second.habit?.let { add(Triple("Longest streak", it.name, "${data.leaders.second.value} ${days(data.leaders.second.value)}")) }
                data.bestWeek?.let { add(Triple("Best week", Dates.formatWeekRange(it.start), "${Stats.toPercent(it.progress.rate)}%")) }
                data.bestDay.key?.let { add(Triple("Best day, last 30 days", Dates.formatMonthDay(it), "${data.bestDay.done} of ${data.bestDay.total}")) }
                add(Triple("Perfect days in $monthName", "Every scheduled habit done", data.perfect.toString()))
            }
            MinkCard(Modifier.fillMaxWidth()) {
                Column {
                    bests.forEachIndexed { i, (label, detail, value) ->
                        if (i > 0) Box(Modifier.fillMaxWidth().padding(start = 16.dp).height(0.5.dp).background(colors.borderStrong))
                        Row(Modifier.padding(horizontal = 16.dp, vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                            Column(Modifier.weight(1f)) {
                                Text(label, style = MinkType.bodySmall, color = colors.text)
                                Text(detail, fontSize = 12.sp, color = colors.text2)
                            }
                            Text(value, fontSize = 17.sp, fontWeight = FontWeight.SemiBold, color = colors.text)
                        }
                    }
                }
            }
        }
        item {
            MinkCard(Modifier.fillMaxWidth().padding(top = 32.dp)) {
                Column(Modifier.padding(20.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Box(Modifier.size(28.dp).clip(RoundedCornerShape(8.dp)).background(colors.accentSoft), contentAlignment = Alignment.Center) {
                            MinkIcon(R.drawable.ic_sparkles, colors.accent, 15.dp)
                        }
                        Text("Summary", fontSize = 16.sp, fontWeight = FontWeight.SemiBold, color = colors.text, modifier = Modifier.padding(start = 10.dp))
                    }
                    Text(data.summary.headline, fontSize = 20.sp, fontWeight = FontWeight.SemiBold, letterSpacing = (-0.02).em, color = colors.text, modifier = Modifier.padding(top = 12.dp))
                    Text(data.summary.detail, style = MinkType.caption, color = colors.text2, modifier = Modifier.padding(top = 2.dp))
                    data.summary.items.forEach { item ->
                        Row(Modifier.padding(top = 10.dp)) {
                            MinkIcon(
                                when (item.kind) {
                                    "today" -> R.drawable.ic_circle_check
                                    "strongest" -> R.drawable.ic_calendar_days
                                    "trend-up" -> R.drawable.ic_trending_up
                                    "trend-down" -> R.drawable.ic_trending_down
                                    "trend-flat" -> R.drawable.ic_minus
                                    "streak" -> R.drawable.ic_flame
                                    "focus" -> R.drawable.ic_target
                                    else -> R.drawable.ic_sparkles
                                },
                                colors.accent, 16.dp, Modifier.padding(top = 1.dp),
                            )
                            Text(item.text, style = MinkType.bodySmall, color = colors.text, modifier = Modifier.padding(start = 10.dp))
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun StatTile(@DrawableRes icon: Int, label: String, value: String?, unit: String, caption: String, trend: String?, modifier: Modifier) {
    val colors = Mink.colors
    MinkCard(modifier) {
        Column(Modifier.padding(16.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                MinkIcon(icon, colors.text2, 15.dp)
                Text(" $label", fontSize = 13.sp, fontWeight = FontWeight.Medium, color = colors.text2, maxLines = 1)
            }
            Row(verticalAlignment = Alignment.Bottom, modifier = Modifier.padding(top = 6.dp)) {
                Text(value ?: "—", fontSize = 28.sp, fontWeight = FontWeight.SemiBold, letterSpacing = (-0.03).em, color = colors.text)
                if (value != null) Text(" $unit", fontSize = 14.sp, fontWeight = FontWeight.Medium, color = colors.text2, modifier = Modifier.padding(bottom = 4.dp))
            }
            Row {
                if (trend != null) Text("$trend  ", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = if (trend.startsWith("−")) colors.danger else colors.accentText)
                Text(caption, fontSize = 12.sp, color = colors.text2, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        }
    }
}

/**
 * The last seven days as bars (completed of expected), today highlighted. Each day
 * gets an equal column holding its bar (the column less the gap between bars) and
 * its label (the whole column), so the labels line up under the bars and can't run
 * past the card: "Today" was clipped when labels had only the bar's width. Labels
 * that still don't fit (large font sizes) step down in size rather than clip.
 */
@Composable
private fun WeekChart(points: List<Stats.DayPoint>, today: String) {
    val colors = Mink.colors
    val grow = remember { Animatable(0f) }
    LaunchedEffect(Unit) { grow.animateTo(1f, tween(450, easing = FastOutSlowInEasing)) }
    val description = points.joinToString("; ") { "${Dates.formatWeekdayLong(it.key)}: ${it.done} of ${it.total}" }
    val gap = 12.dp
    // Half a gap on each side of every column, so the outer bars sit 16dp in, as before.
    Column(Modifier.padding(horizontal = 16.dp - gap / 2, vertical = 16.dp).semantics { contentDescription = description }) {
        Canvas(Modifier.fillMaxWidth().height(140.dp)) {
            val column = size.width / points.size
            val inset = gap.toPx() / 2
            val barWidth = column - inset * 2
            val radius = CornerRadius(6.dp.toPx())
            points.forEachIndexed { i, p ->
                val x = i * column + inset
                drawRoundRect(colors.chartTrack, Offset(x, 0f), Size(barWidth, size.height), radius)
                val rate = if (p.total > 0) p.done.toFloat() / p.total else 0f
                val h = size.height * rate * grow.value
                if (h > 0f) drawRoundRect(if (p.key == today) colors.accent else colors.chartBar, Offset(x, size.height - h), Size(barWidth, h), radius)
            }
        }
        Row(Modifier.fillMaxWidth().padding(top = 8.dp)) {
            points.forEach {
                val isToday = it.key == today
                BasicText(
                    if (isToday) "Today" else Dates.formatWeekdayShort(it.key),
                    modifier = Modifier.weight(1f).padding(horizontal = 1.dp),
                    style = TextStyle(
                        color = if (isToday) colors.accentText else colors.text3,
                        fontWeight = if (isToday) FontWeight.SemiBold else FontWeight.Normal,
                        textAlign = androidx.compose.ui.text.style.TextAlign.Center,
                    ),
                    maxLines = 1,
                    softWrap = false,
                    autoSize = TextAutoSize.StepBased(minFontSize = 8.sp, maxFontSize = 11.sp, stepSize = 0.5.sp),
                )
            }
        }
    }
}
