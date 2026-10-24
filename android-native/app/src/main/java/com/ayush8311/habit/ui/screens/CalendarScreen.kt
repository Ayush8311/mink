package com.ayush8311.habit.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.ayush8311.habit.R
import com.ayush8311.habit.core.Dates
import com.ayush8311.habit.domain.Completions
import com.ayush8311.habit.domain.Habit
import com.ayush8311.habit.domain.HabitOptions
import com.ayush8311.habit.domain.Stats
import com.ayush8311.habit.ui.components.ButtonVariant
import com.ayush8311.habit.ui.components.CircleIconButton
import com.ayush8311.habit.ui.components.EmptyState
import com.ayush8311.habit.ui.components.GroupPosition
import com.ayush8311.habit.ui.components.HabitCheck
import com.ayush8311.habit.ui.components.HabitIcon
import com.ayush8311.habit.ui.components.IconButtonVariant
import com.ayush8311.habit.ui.components.MinkCard
import com.ayush8311.habit.ui.components.PillButton
import com.ayush8311.habit.ui.components.ScreenHeader
import com.ayush8311.habit.ui.components.SegmentedControl
import com.ayush8311.habit.ui.components.groupedCard
import com.ayush8311.habit.ui.theme.Mink
import com.ayush8311.habit.ui.theme.MinkType

/** Calendar (CalendarScreen.jsx): a month heatmap with the chosen day's record, or a week grid. */
@Composable
fun CalendarScreen(
    habits: List<Habit>,
    completions: Completions,
    today: String,
    cursor: String,
    weekView: Boolean,
    onCursor: (String) -> Unit,
    onWeekView: (Boolean) -> Unit,
    listState: LazyListState,
    contentPadding: PaddingValues,
    actions: HabitActions,
) {
    val colors = Mink.colors
    val showingToday = if (weekView) Dates.weekStart(cursor) == Dates.weekStart(today) else cursor == today
    fun step(delta: Int) {
        if (weekView) {
            onCursor(Dates.addDays(cursor, delta * 7L))
        } else {
            val target = Dates.shiftMonth(cursor, delta.toLong())
            onCursor(if (Dates.sameMonth(target, today)) today else target)
        }
    }
    LazyColumn(state = listState, contentPadding = contentPadding, modifier = Modifier.fillMaxSize()) {
        item(key = "header") {
            ScreenHeader(
                title = Dates.formatMonthYear(cursor),
                eyebrow = "Calendar",
                actions = if (!showingToday) {
                    { PillButton("Today", { onCursor(today) }, variant = ButtonVariant.TERTIARY) }
                } else {
                    null
                },
            )
        }
        item(key = "controls") {
            Row(Modifier.fillMaxWidth().padding(bottom = 16.dp), verticalAlignment = Alignment.CenterVertically) {
                SegmentedControl(listOf(true to "Week", false to "Month"), weekView, onWeekView, Modifier.weight(1f), height = 32.dp)
                Spacer(Modifier.width(12.dp))
                CircleIconButton(R.drawable.ic_chevron_left, if (weekView) "Previous week" else "Previous month", { step(-1) }, variant = IconButtonVariant.SURFACE, size = 40.dp)
                if (weekView) {
                    Text(Dates.formatWeekRange(Dates.weekStart(cursor)), fontSize = 13.sp, fontWeight = FontWeight.Medium, color = colors.text2, modifier = Modifier.padding(horizontal = 8.dp))
                } else {
                    Spacer(Modifier.width(8.dp))
                }
                CircleIconButton(R.drawable.ic_chevron_right, if (weekView) "Next week" else "Next month", { step(1) }, variant = IconButtonVariant.SURFACE, size = 40.dp)
            }
        }
        if (habits.isEmpty()) {
            item(key = "empty") {
                MinkCard(Modifier.fillMaxWidth()) {
                    EmptyState(R.drawable.ic_calendar_plus, "No habits yet", "Add a habit and your history will build up here.", action = {
                        PillButton("Add a habit", actions.add, icon = R.drawable.ic_plus)
                    })
                }
            }
            return@LazyColumn
        }
        if (weekView) {
            val days = Dates.weekDays(cursor)
            item(key = "week-head") {
                MinkCard(Modifier.fillMaxWidth()) {
                    Column(Modifier.padding(16.dp)) {
                        WeekDaysHeader(days, today)
                        habits.forEach { habit ->
                            Spacer(Modifier.size(14.dp))
                            Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.clickable { actions.edit(habit.id) }) {
                                HabitIcon(habit, 28.dp)
                                Text(habit.name, style = MinkType.rowTitle.copy(fontSize = 15.sp), color = colors.text, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(start = 10.dp))
                            }
                            Spacer(Modifier.size(8.dp))
                            Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                days.forEach { day ->
                                    val done = completions[habit.id]?.contains(day) == true
                                    val future = day > today
                                    val palette = HabitOptions.palette(habit.color)
                                    Box(
                                        Modifier.weight(1f).aspectRatio(1f).clip(RoundedCornerShape(10.dp))
                                            .clickable(enabled = !future, onClickLabel = if (done) "Mark not done" else "Mark done") { actions.toggle(habit.id, day) }
                                            .semantics { contentDescription = "${habit.name}, ${Dates.formatFullDate(day)}, ${if (done) "done" else if (future) "upcoming" else "not done"}" },
                                        contentAlignment = Alignment.Center,
                                    ) {
                                        HabitCheck(done, Color(palette.base), Color(palette.on), Modifier.fillMaxSize(), future = future)
                                        if (day == today && !done) Box(Modifier.fillMaxSize().border(1.5.dp, colors.accent.copy(alpha = 0.42f), RoundedCornerShape(10.dp)))
                                    }
                                }
                            }
                        }
                    }
                }
            }
        } else {
            item(key = "month") {
                MinkCard(Modifier.fillMaxWidth()) { MonthHeatmap(habits, completions, cursor, today, onCursor) }
            }
            val future = cursor > today
            val day = Stats.calendarDay(habits, completions, cursor)
            item(key = "day-title") {
                Row(Modifier.fillMaxWidth().padding(top = 32.dp, bottom = 8.dp, start = 4.dp, end = 4.dp), verticalAlignment = Alignment.Bottom) {
                    Text(if (cursor == today) "Today" else Dates.formatFullDate(cursor), fontSize = 17.sp, fontWeight = FontWeight.SemiBold, color = colors.text, modifier = Modifier.weight(1f))
                    Text(if (future) "Upcoming" else "${day.done} of ${day.total} done", fontSize = 13.sp, color = colors.text2)
                }
            }
            itemsIndexed(habits, key = { _, h -> "day:${h.id}" }) { index, habit ->
                val done = completions[habit.id]?.contains(cursor) == true
                val expected = Stats.isApplicable(habit, completions, cursor)
                val start = Stats.trackingStart(habit, completions)
                val why = if (start != null && cursor < start) "Before this habit started" else "Not scheduled"
                val meta = when {
                    future -> "Upcoming"
                    expected -> if (done) "Completed" else "Not completed"
                    done -> "Completed · ${why.lowercase()}"
                    else -> why
                }
                Box(Modifier.groupedCard(GroupPosition.of(index, habits.size), colors, separatorInset = 72.dp)) {
                    HabitRow(
                        HabitRowModel(habit, done, expected || future, Stats.streaks(habit, completions, today)),
                        cursor, editing = false, actions = actions, reorder = null, metaOverride = meta, disabled = future,
                    )
                }
            }
            if (!future && cursor != today) {
                item(key = "foot") { Text("Tap a habit to correct this day’s record.", style = MinkType.caption, color = colors.text2, modifier = Modifier.padding(start = 16.dp, top = 8.dp)) }
            }
        }
    }
}

@Composable
private fun WeekDaysHeader(days: List<String>, today: String) {
    val colors = Mink.colors
    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        days.forEach { day ->
            Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
                Text(Dates.formatWeekdayNarrow(day), fontSize = 11.sp, fontWeight = FontWeight.SemiBold, color = if (day == today) colors.accentText else colors.text3)
                Text(Dates.parse(day).dayOfMonth.toString(), fontSize = 14.sp, fontWeight = if (day == today) FontWeight.SemiBold else FontWeight.Normal, color = if (day == today) colors.accentText else colors.text2)
            }
        }
    }
}

/** Monday-first month; each day shaded by the share of habits completed. */
@Composable
private fun MonthHeatmap(habits: List<Habit>, completions: Completions, cursor: String, today: String, onSelect: (String) -> Unit) {
    val colors = Mink.colors
    val days = remember(cursor.substring(0, 7)) { Dates.monthDays(cursor) }
    val leading = (Dates.weekday(days.first()) + 6) % 7
    val cells: List<String?> = List(leading) { null } + days
    Column(Modifier.padding(16.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            listOf("M", "T", "W", "T", "F", "S", "S").forEach {
                Text(it, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = colors.text3, modifier = Modifier.weight(1f), textAlign = androidx.compose.ui.text.style.TextAlign.Center)
            }
        }
        Spacer(Modifier.size(8.dp))
        cells.chunked(7).forEach { week ->
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp), modifier = Modifier.padding(bottom = 6.dp)) {
                week.forEach { day ->
                    if (day == null) {
                        Spacer(Modifier.weight(1f))
                    } else {
                        val future = day > today
                        val p = Stats.calendarDay(habits, completions, day)
                        val level = if (future || p.rate == null) 0f else p.rate!!.toFloat()
                        val selected = day == cursor
                        val bg = if (future) Color.Transparent else lerp(colors.fill, colors.accent, level)
                        Box(
                            Modifier
                                .weight(1f)
                                .heightIn(min = 40.dp)
                                .aspectRatio(1f)
                                .clip(RoundedCornerShape(11.dp))
                                .background(bg)
                                .then(if (selected) Modifier.border(2.dp, colors.text, RoundedCornerShape(11.dp)) else if (day == today) Modifier.border(1.5.dp, colors.accent, RoundedCornerShape(11.dp)) else Modifier)
                                .clickable { onSelect(day) }
                                .semantics {
                                    this.selected = selected
                                    contentDescription = "${Dates.formatFullDate(day)}, ${if (future) "upcoming" else "${p.done} of ${p.total} habits done"}"
                                },
                            contentAlignment = Alignment.Center,
                        ) {
                            Text(
                                Dates.parse(day).dayOfMonth.toString(),
                                fontSize = 15.sp,
                                fontWeight = if (day == today) FontWeight.SemiBold else FontWeight.Normal,
                                color = when {
                                    future -> colors.text3
                                    level >= 0.6f -> colors.onAccent
                                    else -> colors.text
                                },
                            )
                        }
                    }
                }
                repeat(7 - week.size) { Spacer(Modifier.weight(1f)) }
            }
        }
        Row(Modifier.fillMaxWidth().padding(top = 6.dp), horizontalArrangement = Arrangement.End, verticalAlignment = Alignment.CenterVertically) {
            Text("Less ", fontSize = 12.sp, color = colors.text3)
            listOf(0f, 0.25f, 0.5f, 0.75f, 1f).forEach {
                Box(Modifier.padding(horizontal = 2.dp).size(12.dp).clip(RoundedCornerShape(4.dp)).background(lerp(colors.fill, colors.accent, it)))
            }
            Text(" More", fontSize = 12.sp, color = colors.text3)
        }
    }
}
