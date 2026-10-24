package com.ayush8311.habit.ui.sheets

import androidx.annotation.DrawableRes
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.ayush8311.habit.R
import com.ayush8311.habit.core.Dates
import com.ayush8311.habit.data.sync.AuthState
import com.ayush8311.habit.domain.TaskItem
import com.ayush8311.habit.domain.TaskList
import com.ayush8311.habit.domain.TaskRules
import com.ayush8311.habit.ui.MinkViewModel
import com.ayush8311.habit.ui.components.ButtonVariant
import com.ayush8311.habit.ui.components.MinkIcon
import com.ayush8311.habit.ui.components.MinkSheet
import com.ayush8311.habit.ui.components.PillButton
import com.ayush8311.habit.ui.theme.Mink
import com.ayush8311.habit.ui.theme.MinkType
import kotlinx.coroutines.launch

/** A large choice row (AddNewSheet / PostponeSheet). */
@Composable
private fun ChoiceRow(@DrawableRes icon: Int, title: String, subtitle: String, onClick: () -> Unit, chevronRotation: Float = 0f) {
    val colors = Mink.colors
    Row(
        Modifier.fillMaxWidth().heightIn(min = 64.dp).clip(RoundedCornerShape(16.dp)).background(colors.surfaceMuted).clickable(onClick = onClick).padding(horizontal = 14.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.size(40.dp).clip(RoundedCornerShape(12.dp)).background(colors.accentSoft), contentAlignment = Alignment.Center) {
            MinkIcon(icon, colors.accentText, 20.dp)
        }
        Column(Modifier.weight(1f).padding(start = 12.dp)) {
            Text(title, fontSize = 16.sp, fontWeight = FontWeight.SemiBold, color = colors.text)
            Text(subtitle, fontSize = 13.sp, color = colors.text2)
        }
        MinkIcon(R.drawable.ic_chevron_right, colors.text3, 18.dp, Modifier.rotate(chevronRotation))
    }
}

/** "Add new": exactly two choices, in the order chosen in Settings. */
@Composable
fun AddNewSheet(tasksFirst: Boolean, onHabit: () -> Unit, onTask: () -> Unit, onDismiss: () -> Unit) {
    MinkSheet(onDismiss) { close ->
        Column(Modifier.padding(horizontal = 20.dp).padding(bottom = 20.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Text("Add new", style = MinkType.sheetTitle, color = Mink.colors.text, modifier = Modifier.padding(bottom = 4.dp))
            val habit: @Composable () -> Unit = { ChoiceRow(R.drawable.ic_repeat, "Habit", "Build a routine", { close(); onHabit() }) }
            val task: @Composable () -> Unit = { ChoiceRow(R.drawable.ic_list_todo, "Task", "Get something done", { close(); onTask() }) }
            if (tasksFirst) { task(); habit() } else { habit(); task() }
        }
    }
}

/** Postpone (left swipe): Tomorrow, or a later day from the wheel. Only the day changes. */
@Composable
fun PostponeSheet(task: TaskItem, today: String, onPostpone: (String) -> Unit, onDismiss: () -> Unit) {
    val tomorrow = Dates.addDays(today, 1)
    var picking by rememberSaveable { mutableStateOf(false) }
    var day by rememberSaveable { mutableStateOf(if (task.dueDate != null && task.dueDate >= tomorrow) Dates.addDays(task.dueDate, 1) else tomorrow) }
    val valid = day > today
    MinkSheet(onDismiss) { close ->
        Column(Modifier.padding(horizontal = 20.dp).padding(bottom = 20.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Text("Postpone task", style = MinkType.sheetTitle, color = Mink.colors.text)
            Text(task.name, style = MinkType.bodySmall, color = Mink.colors.text2, modifier = Modifier.padding(bottom = 4.dp))
            ChoiceRow(R.drawable.ic_calendar_arrow_up, "Tomorrow", Dates.formatPostpone(tomorrow), { onPostpone(tomorrow); close() })
            ChoiceRow(R.drawable.ic_calendar_days, "Pick a date", "Choose any later day", { picking = !picking }, if (picking) 90f else 0f)
            AnimatedVisibility(picking) {
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                    DateWheel(day, today) { day = it }
                    Text(
                        if (valid) Dates.formatPostpone(day) else "Choose a day after today.",
                        fontSize = 13.sp, color = if (valid) Mink.colors.text2 else Mink.colors.danger, modifier = Modifier.padding(vertical = 10.dp),
                    )
                    PillButton("Postpone", { onPostpone(day); close() }, Modifier.fillMaxWidth(), enabled = valid)
                }
            }
        }
    }
}

/** New list (keyboard up) or rename (keyboard down until the field is tapped). */
@Composable
fun ListFormSheet(list: TaskList?, existing: List<TaskList>, onSave: (String) -> Unit, onDelete: () -> Unit, onDismiss: () -> Unit) {
    var name by rememberSaveable { mutableStateOf(list?.name ?: "") }
    var error by remember { mutableStateOf<String?>(null) }
    val others = remember(existing, list) { existing.filter { it.id != list?.id }.map { it.name.lowercase() }.toSet() }
    MinkSheet(onDismiss) { close ->
        fun submit() {
            error = TaskRules.validateListName(name, others)
            if (error != null) return
            onSave(name.trim())
            close()
        }
        Column(Modifier.padding(horizontal = 20.dp).padding(bottom = 20.dp)) {
            Text(if (list == null) "New list" else "Rename list", style = MinkType.sheetTitle, color = Mink.colors.text)
            if (list == null) Text("Group related tasks, like Errands or Work.", style = MinkType.bodySmall, color = Mink.colors.text2)
            Spacer(Modifier.height(16.dp))
            MinkTextField(name, { name = it; error = null }, "Name", "e.g. Errands", maxLength = TaskRules.MAX_LIST_NAME, error = error, autoFocus = list == null, onImeAction = { submit() })
            Spacer(Modifier.height(20.dp))
            Row(verticalAlignment = Alignment.CenterVertically) {
                if (list != null) PillButton("Delete", onDelete, variant = ButtonVariant.DANGER_GHOST, icon = R.drawable.ic_trash_2)
                Spacer(Modifier.weight(1f))
                PillButton("Cancel", close, variant = ButtonVariant.GHOST)
                Spacer(Modifier.width(8.dp))
                PillButton(if (list == null) "Create list" else "Save", { submit() })
            }
        }
    }
}

/**
 * Sign in or create an account. Data already on the phone is kept and merged into
 * the account the first time (an upgrade from 1.x included); signing in as a
 * different account than this phone's data belongs to replaces that copy.
 */
@Composable
fun AccountSheet(vm: MinkViewModel, auth: AuthState, onDismiss: () -> Unit) {
    val colors = Mink.colors
    val scope = rememberCoroutineScope()
    var creating by rememberSaveable { mutableStateOf(false) }
    var email by rememberSaveable { mutableStateOf((auth as? AuthState.Expired)?.email ?: "") }
    var password by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var message by remember { mutableStateOf<String?>(null) }
    var info by remember { mutableStateOf<String?>(null) }
    val expired = auth as? AuthState.Expired
    MinkSheet(onDismiss) { close ->
        fun submit() {
            if (busy) return
            message = when {
                !email.contains("@") -> "Enter your email address."
                password.length < 6 -> "Use at least 6 characters for the password."
                else -> null
            }
            if (message != null) return
            busy = true
            scope.launch {
                val result = if (creating) vm.signUp(email, password) else vm.signIn(email, password)
                busy = false
                when (result) {
                    MinkViewModel.AuthResult.SignedIn -> close()
                    is MinkViewModel.AuthResult.ConfirmEmail -> {
                        info = "Almost there: open the link we sent to ${result.email}, then sign in here."
                        creating = false
                    }
                    is MinkViewModel.AuthResult.Error -> message = result.message
                }
            }
        }
        Column(Modifier.padding(horizontal = 20.dp).padding(bottom = 20.dp)) {
            Text(if (creating) "Create an account" else "Sign in", style = MinkType.sheetTitle, color = colors.text)
            Text(
                "Sync your habits and tasks between this phone and the web app. What’s on this phone now is kept and added to your account.",
                style = MinkType.bodySmall, color = colors.text2, modifier = Modifier.padding(top = 2.dp),
            )
            if (expired != null) {
                Text(
                    "Signing in as a different account than ${expired.email} replaces this phone’s copy with that account’s data.",
                    style = MinkType.caption, color = colors.warningText,
                    modifier = Modifier.padding(top = 10.dp).clip(RoundedCornerShape(12.dp)).background(colors.warningBg).padding(10.dp),
                )
            }
            Spacer(Modifier.height(16.dp))
            MinkTextField(email, { email = it.trim(); message = null }, "Email", "you@example.com", keyboardType = KeyboardType.Email, imeAction = ImeAction.Next, autoFocus = email.isEmpty())
            Spacer(Modifier.height(12.dp))
            MinkTextField(password, { password = it; message = null }, "Password", if (creating) "At least 6 characters" else "Your password", password = true, onImeAction = { submit() })
            message?.let { Text(it, fontSize = 13.sp, color = colors.danger, modifier = Modifier.padding(top = 10.dp, start = 4.dp)) }
            info?.let { Text(it, fontSize = 13.sp, color = colors.accentText, modifier = Modifier.padding(top = 10.dp, start = 4.dp)) }
            Spacer(Modifier.height(20.dp))
            Box(contentAlignment = Alignment.Center) {
                PillButton(if (busy) "" else if (creating) "Create account" else "Sign in", { submit() }, Modifier.fillMaxWidth(), enabled = !busy)
                if (busy) CircularProgressIndicator(Modifier.size(20.dp), color = colors.onAccent, strokeWidth = 2.dp)
            }
            Spacer(Modifier.height(8.dp))
            PillButton(
                if (creating) "I already have an account" else "Create an account",
                { creating = !creating; message = null; info = null },
                Modifier.fillMaxWidth(), variant = ButtonVariant.TERTIARY,
            )
        }
    }
}
