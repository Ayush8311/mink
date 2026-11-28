package com.ayush8311.habit.ui.sheets

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.ayush8311.habit.R
import com.ayush8311.habit.core.Dates
import com.ayush8311.habit.domain.Priority
import com.ayush8311.habit.domain.TaskFields
import com.ayush8311.habit.domain.TaskItem
import com.ayush8311.habit.domain.TaskList
import com.ayush8311.habit.domain.TaskRules
import com.ayush8311.habit.ui.components.ButtonVariant
import com.ayush8311.habit.ui.components.CircleIconButton
import com.ayush8311.habit.ui.components.MinkIcon
import com.ayush8311.habit.ui.components.MinkSheet
import com.ayush8311.habit.ui.components.PillButton
import com.ayush8311.habit.ui.components.WheelColumn
import com.ayush8311.habit.ui.components.WheelGroup
import com.ayush8311.habit.ui.theme.Mink
import com.ayush8311.habit.ui.theme.MinkType
import kotlinx.coroutines.delay
import java.time.YearMonth

private val MONTHS = listOf("Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec")

/**
 * New or edit task, laid out like the earlier MINK form: Close, the title and
 * Create in a compact header; then priority, list, time and due date, notes; and
 * the task name last, at the bottom of the sheet, right above the keyboard. The id
 * of a new task is fixed when the sheet opens, so a double tap on Create can never
 * add two copies.
 */
@Composable
fun TaskFormSheet(
    task: TaskItem?,
    lists: List<TaskList>,
    today: String,
    defaultListId: String?,
    dueToday: Boolean,
    onSave: (TaskFields) -> Unit,
    onDelete: () -> Unit,
    onDismiss: () -> Unit,
) {
    val colors = Mink.colors
    var name by rememberSaveable { mutableStateOf(task?.name ?: "") }
    var notes by rememberSaveable { mutableStateOf(task?.notes ?: "") }
    var priority by rememberSaveable { mutableStateOf(task?.priority) }
    var dueDate by rememberSaveable { mutableStateOf(task?.dueDate ?: if (dueToday) today else null) }
    var dueTime by rememberSaveable { mutableStateOf(task?.dueTime) }
    var listId by rememberSaveable { mutableStateOf((task?.listId ?: defaultListId)?.takeIf { id -> lists.any { it.id == id } }) }
    var timeMode by rememberSaveable { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var submitted by remember { mutableStateOf(false) }

    MinkSheet(onDismiss, fullHeight = true) { close ->
        // Read inside the sheet: it is its own window, and the activity's keyboard
        // controller can't hide a keyboard that belongs to the sheet.
        val keyboard = LocalSoftwareKeyboardController.current
        fun submit() {
            if (submitted) return
            error = TaskRules.validateTaskName(name)
            if (error != null) return
            submitted = true
            onSave(TaskFields(name, notes, dueDate, if (dueDate != null) dueTime else null, priority, listId))
            close()
        }
        // The whole height below the status bar: the header stays at the top, the
        // other fields scroll in the middle, and the name sits at the bottom, so with
        // the keyboard open it is directly above it (the sheet is padded for the
        // keyboard, which only shrinks the middle). When the room left is too short for
        // that (landscape with the keyboard open), the whole form scrolls as one
        // column instead, name still last. Only modifiers change between the two, so
        // the focused name field and its keyboard are kept.
        BoxWithConstraints(Modifier.fillMaxSize()) {
            val compact = maxHeight < 300.dp
            val outerScroll = rememberScrollState()
            // In the one-column form the name is at the very end: keep it in view while
            // it is being typed in.
            val nameInView = remember { BringIntoViewRequester() }
            var nameFocused by remember { mutableStateOf(false) }
            var nameBlock by remember { mutableStateOf(IntSize.Zero) }
            val density = LocalDensity.current
            // Keyed on the height too: once the keyboard has finished opening (the height
            // stops changing), the name is brought up above it.
            val height = maxHeight
            LaunchedEffect(compact, nameFocused, height) {
                if (compact && nameFocused) {
                    delay(80)
                    // The box being typed in (the bottom of the block), not its label: with
                    // the keyboard up in landscape there may be room for little more.
                    val box = with(density) { (48.dp + 16.dp).toPx() }
                    val h = nameBlock.height.toFloat()
                    nameInView.bringIntoView(Rect(0f, (h - box).coerceAtLeast(0f), nameBlock.width.toFloat(), h))
                }
            }
            Column(if (compact) Modifier.fillMaxWidth().verticalScroll(outerScroll) else Modifier.fillMaxSize()) {
                Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                    CircleIconButton(R.drawable.ic_x, "Close", close)
                    Text(if (task == null) "New Task" else "Edit Task", style = MinkType.sheetTitle, color = colors.text, modifier = Modifier.weight(1f), textAlign = androidx.compose.ui.text.style.TextAlign.Center)
                    PillButton(if (task == null) "Create" else "Save", { submit() }, variant = ButtonVariant.TERTIARY)
                }
                val scroll = rememberScrollState()
                Column((if (compact) Modifier else Modifier.weight(1f).verticalScroll(scroll)).fillMaxWidth().padding(horizontal = 20.dp)) {
                    Spacer(Modifier.height(8.dp))
                    FieldLabel("Priority", optional = true)
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Priority.entries.forEach { option ->
                            val (bg, fg) = when (option) {
                                Priority.LOW -> colors.priorityLowSoft to colors.priorityLow
                                Priority.MEDIUM -> colors.priorityMediumSoft to colors.priorityMedium
                                Priority.HIGH -> colors.priorityHighSoft to colors.priorityHigh
                            }
                            Chip(option.label, priority == option, { priority = if (priority == option) null else option }, Modifier.weight(1f), bg, fg)
                        }
                    }
                    if (lists.isNotEmpty()) {
                        Spacer(Modifier.height(18.dp))
                        FieldLabel("List")
                        Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            Chip("Inbox", listId == null, { listId = null })
                            lists.forEach { list -> Chip(list.name, listId == list.id, { listId = list.id }) }
                        }
                    }
                    Spacer(Modifier.height(14.dp))
                    Row(
                        Modifier.clip(CircleShape).clickable {
                            if (dueTime != null) {
                                dueTime = null
                                timeMode = false
                            } else {
                                val date = dueDate ?: today
                                dueDate = date
                                dueTime = TaskRules.suggestedTime(date, today)
                                timeMode = true
                            }
                        }.padding(horizontal = 10.dp, vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        MinkIcon(R.drawable.ic_clock, colors.accentText, 16.dp)
                        Text(if (dueTime != null) "  Remove time" else "  Add time", fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = colors.accentText)
                    }

                    Spacer(Modifier.height(8.dp))
                    val date = dueDate
                    if (date == null) {
                        Row(
                            Modifier.fillMaxWidth().heightIn(min = 52.dp).clip(RoundedCornerShape(14.dp)).background(colors.fill)
                                .clickable { dueDate = today; timeMode = false }.padding(horizontal = 14.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            MinkIcon(R.drawable.ic_calendar_days, colors.accent, 18.dp)
                            Text("  Add due date", fontSize = 15.sp, fontWeight = FontWeight.Medium, color = colors.text, modifier = Modifier.weight(1f))
                            Text("Optional", fontSize = 12.sp, color = colors.text3)
                        }
                    } else {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text("Due", fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = colors.text2, modifier = Modifier.padding(start = 4.dp, end = 10.dp))
                            Row(Modifier.weight(1f).horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                Chip(Dates.formatSummary(date), !timeMode || dueTime == null, { timeMode = false })
                                dueTime?.let { Chip(TaskRules.formatTime(it), timeMode, { timeMode = true }) }
                            }
                            PillButton("Clear", { dueDate = null; dueTime = null; timeMode = false }, variant = ButtonVariant.GHOST, small = true)
                        }
                        Spacer(Modifier.height(10.dp))
                        AnimatedContent(timeMode && dueTime != null, transitionSpec = { fadeIn(tween(160)) togetherWith fadeOut(tween(100)) }, label = "due") { showTime ->
                            if (showTime) TimeWheel(dueTime!!) { dueTime = it } else DateWheel(date, today) { dueDate = it }
                        }
                    }

                    Spacer(Modifier.height(18.dp))
                    MinkTextField(notes, { notes = it }, "Notes", "Add details", maxLength = TaskRules.MAX_TASK_NOTES, singleLine = false, minLines = 2, optional = true, imeAction = ImeAction.Default)

                    if (task != null) {
                        Spacer(Modifier.height(20.dp))
                        PillButton("Delete task", onDelete, Modifier.fillMaxWidth(), variant = ButtonVariant.DANGER_GHOST, icon = R.drawable.ic_trash_2)
                    }
                    Spacer(Modifier.height(16.dp))
                }
                // The name, last, outside the scroll. ✓ on the keyboard only closes it; the
                // task is created with Create in the header.
                // A hairline over it while more fields are below, so they don't end abruptly.
                Box(Modifier.fillMaxWidth().height(1.dp).background(if (!compact && scroll.canScrollForward) colors.border else colors.surface))
                Column(
                    Modifier.fillMaxWidth().bringIntoViewRequester(nameInView).onFocusChanged { nameFocused = it.hasFocus }
                        .onSizeChanged { nameBlock = it }
                        .padding(start = 20.dp, end = 20.dp, top = 10.dp, bottom = 12.dp),
                ) {
                    MinkTextField(
                        name, { name = it; error = null }, "Task name", "e.g. Call the dentist",
                        maxLength = TaskRules.MAX_TASK_NAME, error = error, autoFocus = task == null, onImeAction = { keyboard?.hide() },
                    )
                }
            }
        }
    }
}

/** Day, Month and Year columns; days follow the month's length (leap years included). */
@Composable
fun DateWheel(dateKey: String, today: String, onChange: (String) -> Unit) {
    val date = Dates.parse(dateKey)
    val todayYear = today.substring(0, 4).toInt()
    val first = minOf(todayYear - 1, date.year)
    val last = maxOf(todayYear + 10, date.year)
    val years = (first..last).toList()
    val daysInMonth = YearMonth.of(date.year, date.monthValue).lengthOfMonth()
    fun set(year: Int, month: Int, day: Int) {
        val bounded = minOf(day, YearMonth.of(year, month).lengthOfMonth())
        onChange(Dates.toKey(java.time.LocalDate.of(year, month, bounded)))
    }
    WheelGroup {
        WheelColumn((1..daysInMonth).map { it.toString() }, date.dayOfMonth - 1, { set(date.year, date.monthValue, it + 1) }, "day", Modifier.width(72.dp))
        WheelColumn(MONTHS, date.monthValue - 1, { set(date.year, it + 1, date.dayOfMonth) }, "month", Modifier.width(88.dp))
        WheelColumn(years.map { it.toString() }, years.indexOf(date.year), { set(years[it], date.monthValue, date.dayOfMonth) }, "year", Modifier.width(88.dp))
    }
}

/** Hour, Minute and AM/PM columns on a 12-hour clock. */
@Composable
private fun TimeWheel(time: String, onChange: (String) -> Unit) {
    val (h, m) = time.split(":").map { it.toInt() }
    val hour12 = if (h % 12 == 0) 12 else h % 12
    val pm = h >= 12
    fun set(hour: Int, minute: Int, isPm: Boolean) {
        val hours = (hour % 12) + if (isPm) 12 else 0
        onChange("%02d:%02d".format(hours, minute))
    }
    WheelGroup {
        WheelColumn((1..12).map { it.toString() }, hour12 - 1, { set(it + 1, m, pm) }, "hour", Modifier.width(72.dp))
        WheelColumn((0..59).map { it.toString().padStart(2, '0') }, m, { set(hour12, it, pm) }, "minute", Modifier.width(72.dp))
        WheelColumn(listOf("AM", "PM"), if (pm) 1 else 0, { set(hour12, m, it == 1) }, "AM or PM", Modifier.width(72.dp))
    }
}
