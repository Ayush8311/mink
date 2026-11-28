package com.ayush8311.habit.ui.screens

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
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
import com.ayush8311.habit.domain.Streaks
import com.ayush8311.habit.domain.TaskItem
import com.ayush8311.habit.domain.TaskList
import com.ayush8311.habit.ui.components.ButtonVariant
import com.ayush8311.habit.ui.components.CircleIconButton
import com.ayush8311.habit.ui.components.IconButtonVariant
import com.ayush8311.habit.ui.components.EmptyState
import com.ayush8311.habit.ui.components.GroupPosition
import com.ayush8311.habit.ui.components.HabitCheck
import com.ayush8311.habit.ui.components.HabitIcon
import com.ayush8311.habit.ui.components.MinkCard
import com.ayush8311.habit.ui.components.MinkIcon
import com.ayush8311.habit.ui.components.PillButton
import com.ayush8311.habit.ui.components.ProgressRing
import com.ayush8311.habit.ui.components.ReorderHandle
import com.ayush8311.habit.ui.components.ReorderList
import com.ayush8311.habit.ui.components.ReorderState
import com.ayush8311.habit.ui.components.rememberReorderList
import com.ayush8311.habit.ui.components.ScreenHeader
import com.ayush8311.habit.ui.components.SectionTitle
import com.ayush8311.habit.ui.components.SwipeAction
import com.ayush8311.habit.ui.components.SwipeRow
import com.ayush8311.habit.ui.components.groupedCard
import com.ayush8311.habit.ui.components.rememberReorderState
import com.ayush8311.habit.ui.components.reorderable
import com.ayush8311.habit.ui.theme.Mink
import com.ayush8311.habit.ui.theme.MinkType

/** Callbacks of the habits page; stable lambdas from the ViewModel. */
@Immutable
data class HabitActions(
    val toggle: (habitId: String, day: String) -> Unit,
    val setDone: (habitId: String, day: String, done: Boolean) -> Unit,
    val edit: (habitId: String) -> Unit,
    val add: () -> Unit,
    val reorder: (List<String>) -> Unit,
    val openCalendar: () -> Unit,
)

/** Per-habit figures for today, computed once per data change (not per row). */
@Immutable
data class HabitRowModel(
    val habit: Habit,
    val done: Boolean,
    val scheduled: Boolean,
    val streaks: Streaks,
)

fun habitRows(habits: List<Habit>, completions: Completions, today: String): List<HabitRowModel> = habits.map {
    HabitRowModel(
        habit = it,
        done = completions[it.id]?.contains(today) == true,
        scheduled = Stats.isApplicable(it, completions, today),
        streaks = Stats.streaks(it, completions, today),
    )
}

/**
 * The Habit page. A single LazyColumn that takes the whole screen and pads its
 * content (not itself) for the system bars, the tab bar and the Add bar: the last
 * habit can always scroll clear of them, with no fixed heights, and the list
 * keeps its own scroll position across tab switches and rotation. (The web app's
 * "can't scroll to the bottom" bug came from a stuck page scroll lock left by
 * stacked dialogs; this screen has no page-level lock at all.)
 */
@Composable
fun HabitsScreen(
    habits: List<Habit>,
    completions: Completions,
    today: String,
    listState: LazyListState,
    contentPadding: PaddingValues,
    actions: HabitActions,
    combined: Boolean = false,
    tasksFirst: Boolean = false,
    tasksContent: (LazyListScope.(editing: Boolean, reorder: ReorderState) -> Unit)? = null,
    hasTasks: Boolean = false,
    /** The combined page's task groups, so one drag system serves the whole page. */
    extraReorder: List<ReorderList> = emptyList(),
) {
    var editing by rememberSaveable { mutableStateOf(false) }
    val isEditing = editing && (habits.isNotEmpty() || (combined && hasTasks))
    val rows = remember(habits, completions, today) { habitRows(habits, completions, today) }
    val due = rows.count { it.scheduled }
    val doneDue = rows.count { it.scheduled && it.done }
    val week = remember(habits, completions, today) { Stats.weekComparison(habits, completions, today) }
    val insight = remember(habits, completions, today, week) { Insights.today(habits, completions, today, week) }

    // Working order while dragging; the saved order once dropped.
    val habitOrder = rememberReorderList(habits.map { it.id }, "habit:", actions.reorder)
    val byId = remember(rows) { rows.associateBy { it.habit.id } }
    val ordered = habitOrder.order.mapNotNull { byId[it] }
    val reorder = rememberReorderState(listState, habitOrder, *extraReorder.toTypedArray())

    LazyColumn(state = listState, contentPadding = contentPadding, modifier = Modifier.fillMaxSize()) {
        if (combined) {
            item(key = "header") {
                CompactHeader(today, due, doneDue, isEditing, habits.isNotEmpty() || hasTasks, { editing = !editing }, actions.openCalendar, actions.add)
            }
        } else {
            item(key = "header") {
                ScreenHeader(
                    title = "Habit",
                    eyebrow = Dates.formatFullDateWithYear(today),
                    actions = {
                        if (habits.isNotEmpty()) PillButton(if (isEditing) "Done" else "Edit", { editing = !editing }, variant = ButtonVariant.TERTIARY)
                        AddHabitButton(actions.add)
                    },
                )
            }
            item(key = "summary") { TodaySummary(due, doneDue, insight) }
        }
        if (combined && tasksFirst) tasksContent?.invoke(this, isEditing, reorder)
        habitSection(ordered, isEditing && habits.isNotEmpty(), today, actions, reorder, combined)
        if (combined && !tasksFirst) tasksContent?.invoke(this, isEditing, reorder)
    }
}

private fun LazyListScope.habitSection(
    rows: List<HabitRowModel>,
    editing: Boolean,
    today: String,
    actions: HabitActions,
    reorder: ReorderState,
    combined: Boolean,
) {
    item(key = "habits-title") {
        SectionTitle(if (editing) "Habits · tap to edit, drag to reorder" else "Habits", Modifier.padding(top = if (combined) 16.dp else 32.dp))
    }
    if (rows.isEmpty()) {
        item(key = "habits-empty") {
            MinkCard(Modifier.fillMaxWidth()) {
                EmptyState(
                    icon = R.drawable.ic_sun_medium,
                    title = "Nothing to track yet",
                    message = "Tap + above to add one small habit you’d like to do most days.",
                )
            }
        }
    } else {
        itemsIndexed(rows, key = { _, row -> "habit:${row.habit.id}" }) { index, row ->
            val position = GroupPosition.of(index, rows.size)
            Box(
                Modifier
                    .then(if (editing) Modifier.reorderable(reorder, "habit:${row.habit.id}") else Modifier.animateItem())
                    .groupedCard(position, Mink.colors, separatorInset = 16.dp + 44.dp + 12.dp),
            ) {
                HabitRow(row, today, editing, actions, if (editing) reorder else null)
            }
        }
    }
}

/** The Habit page's one way to add a habit: a green + in the header. */
@Composable
private fun AddHabitButton(onClick: () -> Unit) {
    // 44 dp circle, the same size and green as MINK's other primary icon buttons.
    CircleIconButton(R.drawable.ic_plus, "Add habit", onClick, variant = IconButtonVariant.PRIMARY, size = 44.dp, iconSize = 22.dp)
}

@Composable
fun HabitRow(
    row: HabitRowModel,
    day: String,
    editing: Boolean,
    actions: HabitActions,
    reorder: ReorderState?,
    metaOverride: String? = null,
    disabled: Boolean = false,
) {
    val colors = Mink.colors
    val habit = row.habit
    val palette = HabitOptions.palette(habit.color)
    val quiet = !row.scheduled && !row.done
    val meta = metaOverride ?: when {
        !row.scheduled && !editing -> if (row.done) "Done · not scheduled today" else "Not scheduled today"
        row.streaks.current > 0 -> "${row.streaks.current}-day streak"
        row.streaks.best > 0 -> "Best ${row.streaks.best} ${if (row.streaks.best == 1) "day" else "days"}"
        row.done -> "Done"
        else -> "Not started yet"
    }
    val hot = metaOverride == null && row.scheduled && row.streaks.current >= 3
    val showFlame = metaOverride == null && row.scheduled && row.streaks.current > 0
    if (editing) {
        Row(
            Modifier.fillMaxWidth().heightIn(min = 68.dp).clickable { actions.edit(habit.id) }.padding(start = 16.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            HabitIcon(habit)
            Spacer(Modifier.width(12.dp))
            Column(Modifier.weight(1f).padding(vertical = 12.dp)) {
                Text(habit.name, style = MinkType.rowTitle, color = colors.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(meta, style = MinkType.rowMeta, color = colors.text3, maxLines = 1)
            }
            if (reorder != null) ReorderHandle(reorder, "habit:${habit.id}", habit.name, Modifier.padding(end = 4.dp))
        }
        return
    }
    SwipeRow(
        enabled = !disabled,
        right = if (!row.done) SwipeAction("Done", R.drawable.ic_check, colors.accent) { actions.setDone(habit.id, day, true) } else null,
        left = if (row.done) SwipeAction("Undo", R.drawable.ic_undo_2, colors.text2) { actions.setDone(habit.id, day, false) } else null,
        onClick = { actions.toggle(habit.id, day) },
        onLongClick = { actions.edit(habit.id) },
        clickLabel = if (row.done) "Mark not done" else "Mark done",
        modifier = Modifier.semantics {
            contentDescription = "${habit.name}. $meta."
            stateDescription = if (row.done) "Done" else "Not done"
        },
    ) {
        Row(
            Modifier.fillMaxWidth().heightIn(min = 68.dp).padding(horizontal = 16.dp, vertical = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            HabitIcon(habit, modifier = Modifier.alpha(if (quiet || disabled) 0.55f else 1f))
            Spacer(Modifier.width(12.dp))
            Column(Modifier.weight(1f).alpha(if (quiet || disabled) 0.55f else 1f)) {
                Text(habit.name, style = MinkType.rowTitle, color = if (row.done) colors.text2 else colors.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
                AnimatedContent(meta to hot, transitionSpec = { fadeIn(tween(180)) togetherWith fadeOut(tween(90)) }, label = "meta") { (text, isHot) ->
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        if (showFlame) MinkIcon(R.drawable.ic_flame, if (isHot) colors.warm else colors.text3, 12.dp)
                        Text(
                            (if (showFlame) " " else "") + text,
                            style = MinkType.rowMeta.copy(fontWeight = if (isHot) FontWeight.Medium else FontWeight.Normal),
                            color = if (isHot) colors.warm else colors.text3,
                            maxLines = 1,
                        )
                    }
                }
            }
            Spacer(Modifier.width(12.dp))
            HabitCheck(row.done, Color(palette.base), Color(palette.on), future = disabled)
        }
    }
}

/** The progress card: ring, "Make today count." and one insight line. */
@Composable
private fun TodaySummary(due: Int, doneDue: Int, insight: String) {
    val colors = Mink.colors
    MinkCard(Modifier.fillMaxWidth().semantics { contentDescription = "Today’s progress: $doneDue of $due done. $insight" }) {
        Row(Modifier.padding(horizontal = 24.dp, vertical = 20.dp), verticalAlignment = Alignment.CenterVertically) {
            ProgressRing(
                if (due > 0) doneDue.toDouble() / due else null,
                size = 88.dp,
                stroke = 9.dp,
                valueStyle = TextStyle(fontSize = 23.sp, fontWeight = FontWeight.SemiBold, letterSpacing = (-0.03).em),
            )
            Spacer(Modifier.width(22.dp))
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text("Make today count.", fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = colors.accentText)
                Row {
                    MinkIcon(R.drawable.ic_sparkles, colors.accent, 13.dp, Modifier.padding(top = 3.dp))
                    Spacer(Modifier.width(6.dp))
                    Text(insight, style = MinkType.caption, color = colors.text2)
                }
            }
        }
    }
}

/** Combined page header: date (opens the calendar) · small ring · Edit. */
@Composable
private fun CompactHeader(today: String, due: Int, doneDue: Int, editing: Boolean, canEdit: Boolean, onToggleEdit: () -> Unit, onOpenCalendar: () -> Unit, onAddHabit: () -> Unit) {
    val colors = Mink.colors
    Row(Modifier.fillMaxWidth().padding(start = 0.dp, end = 4.dp, top = 8.dp, bottom = 4.dp), verticalAlignment = Alignment.CenterVertically) {
        Row(
            Modifier.weight(1f).heightIn(min = 48.dp).clip(RoundedCornerShape(10.dp)).clickable(onClick = onOpenCalendar).padding(horizontal = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            MinkIcon(R.drawable.ic_calendar_days, colors.accent, 20.dp)
            Spacer(Modifier.width(8.dp))
            Column {
                Text(Dates.formatWeekdayLong(today).uppercase(), fontSize = 12.sp, fontWeight = FontWeight.SemiBold, letterSpacing = 0.04.em, color = colors.text2)
                Text(Dates.parse(today).let { "${it.month.name.lowercase().replaceFirstChar(Char::uppercase)} ${it.dayOfMonth}, ${it.year}" }, fontSize = 17.sp, fontWeight = FontWeight.SemiBold, color = colors.text, maxLines = 1)
            }
        }
        ProgressRing(if (due > 0) doneDue.toDouble() / due else null, 44.dp, 4.5.dp, valueStyle = TextStyle(fontSize = 12.sp, fontWeight = FontWeight.SemiBold))
        Box(Modifier.width(84.dp), contentAlignment = Alignment.CenterEnd) {
            if (canEdit) PillButton(if (editing) "Done" else "Edit", onToggleEdit, variant = ButtonVariant.TERTIARY)
        }
        AddHabitButton(onAddHabit)
    }
}
