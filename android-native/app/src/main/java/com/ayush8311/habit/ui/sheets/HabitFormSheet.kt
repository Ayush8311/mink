package com.ayush8311.habit.ui.sheets

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.ayush8311.habit.R
import com.ayush8311.habit.core.Dates
import com.ayush8311.habit.domain.Completions
import com.ayush8311.habit.domain.Habit
import com.ayush8311.habit.domain.HabitFields
import com.ayush8311.habit.domain.HabitOptions
import com.ayush8311.habit.domain.Schedule
import com.ayush8311.habit.domain.Stats
import com.ayush8311.habit.ui.components.ButtonVariant
import com.ayush8311.habit.ui.components.CircleIconButton
import com.ayush8311.habit.ui.components.HabitCheck
import com.ayush8311.habit.ui.components.HabitIcon
import com.ayush8311.habit.ui.components.MinkIcon
import com.ayush8311.habit.ui.components.MinkSheet
import com.ayush8311.habit.ui.components.PillButton
import com.ayush8311.habit.ui.theme.Mink
import com.ayush8311.habit.ui.theme.MinkType
import java.util.Locale

private val EMOJIS = listOf(
    "💧", "🏃", "🧘", "📚", "✍️", "🛌", "🥗", "🍎", "🚶", "🚴", "🏋️", "🧠", "🎸", "🎹", "🎨", "📷",
    "🌱", "🌞", "🌙", "☕", "🍵", "🚭", "📵", "💊", "🦷", "🧹", "🧺", "🍳", "💰", "📈", "💼", "💻",
    "📝", "🗓️", "⏰", "🙏", "❤️", "😊", "🐶", "🐱", "🌿", "🌊", "⛰️", "🏊", "🤸", "🧗", "⚽", "🎯",
    "🎧", "📖", "🧩", "♟️", "🗣️", "👋", "🤝", "📞", "💌", "🛒", "🚰", "🥛", "🍌", "🥕", "🌸", "⭐",
)

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun HabitFormSheet(
    habit: Habit?,
    habits: List<Habit>,
    completions: Completions,
    today: String,
    onSave: (HabitFields) -> Unit,
    onDelete: () -> Unit,
    onDismiss: () -> Unit,
) {
    val colors = Mink.colors
    var name by rememberSaveable { mutableStateOf(habit?.name ?: "") }
    var icon by rememberSaveable { mutableStateOf(habit?.icon ?: HabitOptions.DEFAULT_ICON) }
    var emoji by rememberSaveable { mutableStateOf(habit?.emoji) }
    var color by rememberSaveable { mutableStateOf(habit?.color ?: HabitOptions.DEFAULT_COLOR) }
    var days by rememberSaveable { mutableStateOf(Schedule.days(habit?.schedule)) }
    var error by remember { mutableStateOf<String?>(null) }
    var scheduleError by remember { mutableStateOf(false) }
    var pickingEmoji by remember { mutableStateOf(false) }
    val others = remember(habits, habit) { habits.filter { it.id != habit?.id }.map { it.name.trim().lowercase() }.toSet() }

    MinkSheet(onDismiss, fullHeight = true) { close ->
        // Read inside the sheet: it is its own window, and the activity's keyboard
        // controller can't hide a keyboard that belongs to the sheet.
        val keyboard = LocalSoftwareKeyboardController.current
        fun submit() {
            val trimmed = name.trim()
            error = when {
                trimmed.isEmpty() -> "Give your habit a name."
                trimmed.length > HabitOptions.MAX_NAME -> "Keep it under ${HabitOptions.MAX_NAME} characters."
                trimmed.lowercase() in others -> "You already have a habit with this name."
                else -> null
            }
            if (error != null) return
            if (days.isEmpty()) {
                scheduleError = true
                return
            }
            onSave(HabitFields(trimmed, icon, emoji, color, Schedule.normalize(days)))
            close()
        }
        // Header outside the scroll: Close and Add/Save stay reachable above the keyboard.
        Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp), verticalAlignment = Alignment.CenterVertically) {
            CircleIconButton(R.drawable.ic_x, "Close", close)
            Text(
                if (habit == null) "New habit" else "Edit habit", style = MinkType.sheetTitle, color = colors.text,
                modifier = Modifier.weight(1f), textAlign = androidx.compose.ui.text.style.TextAlign.Center,
            )
            PillButton(if (habit == null) "Add" else "Save", { submit() }, variant = ButtonVariant.TERTIARY)
        }
        Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 20.dp)) {
            if (habit == null) {
                Text(
                    "Something small you want to do most days.", style = MinkType.bodySmall, color = colors.text2,
                    modifier = Modifier.fillMaxWidth().padding(top = 2.dp), textAlign = androidx.compose.ui.text.style.TextAlign.Center,
                )
            }
            Spacer(Modifier.height(16.dp))
            // The name first, right under the header, so it stays above the keyboard.
            // ✓ only closes the keyboard; Add/Save saves.
            MinkTextField(
                name, { name = it; error = null }, "Name", "e.g. Drink water",
                maxLength = HabitOptions.MAX_NAME, error = error, autoFocus = habit == null, onImeAction = { keyboard?.hide() },
            )
            Spacer(Modifier.height(16.dp))

            // Preview, as the row will look on the Habit page.
            val schedule = Schedule.normalize(days)
            val palette = HabitOptions.palette(color)
            Row(
                Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp)).background(colors.surfaceMuted).border(1.dp, colors.border, RoundedCornerShape(16.dp)).padding(14.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                HabitIcon(icon, emoji, color)
                Column(Modifier.weight(1f).padding(horizontal = 12.dp)) {
                    Text(name.trim().ifEmpty { "Habit name" }, style = MinkType.rowTitle, color = if (name.isBlank()) colors.text3 else colors.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Text(Schedule.describe(schedule), style = MinkType.rowMeta, color = colors.text3)
                }
                HabitCheck(true, Color(palette.base), Color(palette.on))
            }

            if (habit != null) {
                val monthKeys = Stats.eligibleKeys(Dates.monthDays(today), today)
                val progress = Stats.habitProgress(habit, completions, monthKeys)
                val streaks = Stats.streaks(habit, completions, today)
                Row(Modifier.fillMaxWidth().padding(top = 12.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    StatBox("Current streak", streaks.current.toString(), if (streaks.current == 1) "day" else "days", Modifier.weight(1f))
                    StatBox("Best streak", streaks.best.toString(), if (streaks.best == 1) "day" else "days", Modifier.weight(1f))
                    StatBox(Dates.formatMonthName(today), Stats.toPercent(progress.rate)?.toString() ?: "—", if (progress.rate == null) "" else "%", Modifier.weight(1f))
                }
            }


            Spacer(Modifier.height(20.dp))
            FieldLabel("Icon")
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                val soft = Color(if (colors.dark) palette.darkSoft else palette.soft)
                val ink = Color(if (colors.dark) palette.darkInk else palette.ink)
                HabitOptions.ICONS.forEach { option ->
                    val selected = emoji == null && icon == option.id
                    Box(
                        Modifier.size(44.dp).clip(RoundedCornerShape(12.dp))
                            .background(if (selected) soft else colors.fill)
                            .then(if (selected) Modifier.border(2.dp, ink, RoundedCornerShape(12.dp)) else Modifier)
                            .clickable(role = Role.RadioButton) { icon = option.id; emoji = null }
                            .semantics { contentDescription = option.label + if (selected) ", selected" else "" },
                        contentAlignment = Alignment.Center,
                    ) { MinkIcon(option.res, if (selected) ink else colors.text2, 18.dp) }
                }
                Row(
                    Modifier.height(44.dp).clip(CircleShape).background(if (emoji != null) soft else colors.fill)
                        .clickable { pickingEmoji = !pickingEmoji }.padding(horizontal = 14.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    if (emoji != null) Text(emoji!!, fontSize = 18.sp) else MinkIcon(R.drawable.ic_smile, colors.text2, 18.dp)
                    Text(if (emoji != null) "  Change emoji" else "  Choose emoji", fontSize = 14.sp, fontWeight = FontWeight.Medium, color = colors.text2)
                }
            }
            AnimatedVisibility(pickingEmoji) {
                EmojiPicker(emoji) {
                    emoji = it
                    pickingEmoji = false
                }
            }

            Spacer(Modifier.height(20.dp))
            FieldLabel(
                "Repeat on",
                trailing = if (scheduleError) null else if (days.isEmpty()) "No days chosen" else "${Schedule.describeFrequency(schedule)} · ${Schedule.describe(schedule)}",
            )
            if (scheduleError) Text("Choose at least one day", fontSize = 13.sp, color = colors.danger, modifier = Modifier.padding(start = 4.dp, bottom = 6.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Schedule.WEEKDAYS.forEach { (day, label) ->
                    val selected = day in days
                    Box(
                        Modifier.weight(1f).aspectRatio(1f).clip(CircleShape)
                            .background(if (selected) colors.accent else colors.fill)
                            .clickable(role = Role.Checkbox) {
                                days = if (selected) days - day else (days + day).sorted()
                                scheduleError = false
                            }
                            .semantics { contentDescription = label + if (selected) ", on" else ", off" },
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(label.take(1), fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = if (selected) colors.onAccent else colors.text2)
                    }
                }
            }

            Spacer(Modifier.height(20.dp))
            ColorPicker(color) { color = it }

            Spacer(Modifier.height(24.dp))
            Row(Modifier.fillMaxWidth().padding(bottom = 16.dp), verticalAlignment = Alignment.CenterVertically) {
                if (habit != null) PillButton("Delete", onDelete, variant = ButtonVariant.DANGER_GHOST, icon = R.drawable.ic_trash_2)
                Spacer(Modifier.weight(1f))
                PillButton("Cancel", close, variant = ButtonVariant.GHOST)
                Spacer(Modifier.width(8.dp))
                PillButton(if (habit == null) "Add habit" else "Save", { submit() })
            }
        }
    }
}

@Composable
private fun StatBox(label: String, value: String, unit: String, modifier: Modifier) {
    val colors = Mink.colors
    Column(modifier.clip(RoundedCornerShape(12.dp)).background(colors.fill).padding(10.dp)) {
        Text(label, fontSize = 11.sp, color = colors.text2, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Row(verticalAlignment = Alignment.Bottom) {
            Text(value, fontSize = 18.sp, fontWeight = FontWeight.SemiBold, color = colors.text)
            if (unit.isNotEmpty()) Text(" $unit", fontSize = 12.sp, color = colors.text2, modifier = Modifier.padding(bottom = 2.dp))
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun EmojiPicker(current: String?, onPick: (String?) -> Unit) {
    val colors = Mink.colors
    var typed by remember { mutableStateOf("") }
    Column(Modifier.padding(top = 12.dp).clip(RoundedCornerShape(16.dp)).background(colors.surfaceMuted).padding(12.dp)) {
        MinkTextField(
            typed,
            { text ->
                typed = text
                HabitOptions.firstEmoji(text)?.let { onPick(it) }
            },
            null, "Type or paste any emoji", imeAction = androidx.compose.ui.text.input.ImeAction.Done,
        )
        Spacer(Modifier.height(10.dp))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            EMOJIS.forEach { e ->
                Box(
                    Modifier.size(40.dp).clip(RoundedCornerShape(10.dp)).background(if (e == current) colors.accentSoft else Color.Transparent).clickable { onPick(e) },
                    contentAlignment = Alignment.Center,
                ) { Text(e, fontSize = 22.sp) }
            }
        }
        if (current != null) {
            PillButton("Use the icon instead", { onPick(null) }, variant = ButtonVariant.TERTIARY, small = true, modifier = Modifier.padding(top = 8.dp))
        }
    }
}

/**
 * Swatches (saved as preset ids or '#rrggbb', like the web app) plus a custom hue.
 * Selection ring: a 2 dp text-colour ring with a 1 dp surface gap. Border modifiers
 * draw over their content, so the dark ring is the outer modifier and paints last.
 */
@Composable
private fun ColorPicker(value: String, onChange: (String) -> Unit) {
    val colors = Mink.colors
    var custom by remember { mutableStateOf(!HabitOptions.isPreset(value) && HabitOptions.SWATCHES.none { it.first == value }) }
    var hue by remember { mutableFloatStateOf(hueOf(HabitOptions.baseHex(value))) }
    FieldLabel("Colour")
    Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        HabitOptions.SWATCHES.forEach { (swatch, label) ->
            val selected = !custom && swatch == value
            Box(
                Modifier.size(40.dp).clip(CircleShape).background(Color(HabitOptions.palette(swatch).base))
                    .then(if (selected) Modifier.border(2.dp, colors.text, CircleShape).border(3.dp, colors.surface, CircleShape) else Modifier)
                    .clickable(role = Role.RadioButton) { custom = false; onChange(swatch) }
                    .semantics { contentDescription = label + if (selected) ", selected" else "" },
            )
        }
        Box(
            Modifier.size(40.dp).clip(CircleShape)
                .background(Brush.sweepGradient(listOf(Color.Red, Color.Yellow, Color.Green, Color.Cyan, Color.Blue, Color.Magenta, Color.Red)))
                .then(if (custom) Modifier.border(2.dp, colors.text, CircleShape).border(3.dp, colors.surface, CircleShape) else Modifier)
                .clickable(role = Role.RadioButton) { custom = true; onChange(hsvHex(hue)) }
                .semantics { contentDescription = "Custom colour" },
        )
    }
    AnimatedVisibility(custom) {
        Column(Modifier.padding(top = 8.dp)) {
            Slider(
                value = hue, onValueChange = { hue = it; onChange(hsvHex(it)) }, valueRange = 0f..359f,
                colors = SliderDefaults.colors(thumbColor = Color(HabitOptions.palette(hsvHex(hue)).base), activeTrackColor = Color(HabitOptions.palette(hsvHex(hue)).base), inactiveTrackColor = colors.fill),
                modifier = Modifier.heightIn(min = 44.dp).semantics { contentDescription = "Hue" },
            )
        }
    }
}

/** A muted colour of the given hue, in the same family as the presets. */
private fun hsvHex(hue: Float): String {
    val c = android.graphics.Color.HSVToColor(floatArrayOf(hue, 0.48f, 0.66f))
    return String.format(Locale.US, "#%06x", c and 0xFFFFFF)
}

private fun hueOf(hex: String): Float {
    val hsv = FloatArray(3)
    android.graphics.Color.colorToHSV(android.graphics.Color.parseColor(hex), hsv)
    return hsv[0]
}
