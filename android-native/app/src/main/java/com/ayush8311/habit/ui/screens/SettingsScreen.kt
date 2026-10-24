package com.ayush8311.habit.ui.screens

import androidx.annotation.DrawableRes
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.tween
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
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
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.ayush8311.habit.BuildConfig
import com.ayush8311.habit.R
import com.ayush8311.habit.data.sync.AuthState
import com.ayush8311.habit.data.sync.SyncStatus
import com.ayush8311.habit.domain.AppSettings
import com.ayush8311.habit.domain.PageLayout
import com.ayush8311.habit.domain.Sections
import com.ayush8311.habit.domain.TaskRetention
import com.ayush8311.habit.domain.Theme
import com.ayush8311.habit.ui.components.MinkIcon
import com.ayush8311.habit.ui.components.RowIcon
import com.ayush8311.habit.ui.components.ScreenHeader
import com.ayush8311.habit.ui.components.SectionTitle
import com.ayush8311.habit.ui.components.SegmentedControl
import com.ayush8311.habit.ui.components.minkCard
import com.ayush8311.habit.ui.theme.Mink
import com.ayush8311.habit.ui.theme.MinkType
import java.text.DateFormat
import java.util.Date

@Immutable
data class SettingsActions(
    val setTheme: (Theme) -> Unit,
    val setSections: (Sections) -> Unit,
    val setRetention: (TaskRetention) -> Unit,
    val clearCompleted: () -> Unit,
    val setPageLayout: (PageLayout) -> Unit,
    val setPageTasksFirst: (Boolean) -> Unit,
    val setOpeningPage: (String) -> Unit,
    val setCombinedTasksFirst: (Boolean) -> Unit,
    val setAddBarTasksFirst: (Boolean) -> Unit,
    val setSplitLandscape: (Boolean) -> Unit,
    val setSplitTasksLeft: (Boolean) -> Unit,
    val openAccount: () -> Unit,
    val signOut: () -> Unit,
    val syncNow: () -> Unit,
    val addWidget: (habits: Boolean) -> Unit,
    val exportBackup: () -> Unit,
    val importBackup: () -> Unit,
    val restoreLegacy: () -> Unit,
    val resetHabits: () -> Unit,
    val clearCheckIns: () -> Unit,
    val deleteAllHabits: () -> Unit,
)

@Composable
fun SettingsScreen(
    settings: AppSettings,
    auth: AuthState,
    sync: SyncStatus,
    online: Boolean,
    supabaseConfigured: Boolean,
    counts: Triple<Int, Int, Int>,
    completedCount: Int,
    canPinWidgets: Boolean,
    listState: LazyListState,
    contentPadding: PaddingValues,
    actions: SettingsActions,
) {
    val colors = Mink.colors
    LazyColumn(state = listState, contentPadding = contentPadding, modifier = Modifier.fillMaxSize()) {
        item { ScreenHeader("Settings") }

        // ── Account and sync ──
        item {
            Group("Account and sync", footer = when {
                !supabaseConfigured -> "Cloud sync isn’t set up in this build."
                auth is AuthState.SignedIn -> "Your habits, tasks and settings sync with the web app and your other devices."
                auth is AuthState.Expired -> "Your session ended. Sign in again to keep syncing; your data stays on this phone meanwhile."
                else -> "Everything is saved on this phone. Sign in to sync with the web app on your computer and other devices."
            }) {
                when (auth) {
                    is AuthState.SignedIn -> {
                        SettingsRow(R.drawable.ic_user_round, auth.email, detail = syncDetail(sync, online), accent = true)
                        Divider()
                        SettingsRow(R.drawable.ic_refresh_cw, "Sync now", onClick = actions.syncNow)
                        Divider()
                        SettingsRow(R.drawable.ic_log_out, "Sign out", onClick = actions.signOut)
                    }
                    is AuthState.Expired -> {
                        SettingsRow(R.drawable.ic_triangle_alert, auth.email, detail = "Signed out: session expired", tone = Tone.WARNING)
                        Divider()
                        SettingsRow(R.drawable.ic_user_round, "Sign in again", onClick = actions.openAccount, chevron = true)
                        Divider()
                        SettingsRow(R.drawable.ic_log_out, "Sign out", onClick = actions.signOut)
                    }
                    AuthState.SignedOut -> SettingsRow(
                        R.drawable.ic_cloud, "Sign in or create an account", detail = if (supabaseConfigured) "Sync across devices" else "Not available",
                        onClick = if (supabaseConfigured) actions.openAccount else null, chevron = supabaseConfigured, accent = true,
                    )
                }
            }
        }

        // ── Sections ──
        item {
            CardSection("Sections") {
                SegmentedControl(Sections.entries.map { it to it.label }, settings.sections, actions.setSections)
                Hint(
                    when (settings.sections) {
                        Sections.BOTH -> "Habits and tasks are both shown."
                        Sections.HABITS -> "Tasks are hidden, never deleted. Switch back any time."
                        Sections.TASKS -> "Habits, the calendar and insights are hidden, never deleted."
                    },
                )
            }
        }

        // ── Tasks ──
        if (settings.sections.showsTasks) {
            item {
                CardSection("Tasks") {
                    Text("Delete completed tasks", style = MinkType.bodySmall.copy(fontWeight = FontWeight.SemiBold), color = colors.text, modifier = Modifier.padding(start = 4.dp, bottom = 8.dp))
                    Column(Modifier.clip(RoundedCornerShape(14.dp)).background(colors.surfaceMuted)) {
                        TaskRetention.entries.forEachIndexed { i, option ->
                            if (i > 0) Box(Modifier.fillMaxWidth().padding(start = 44.dp).height(0.5.dp).background(colors.borderStrong))
                            val selected = option == settings.taskRetention
                            Row(
                                Modifier.fillMaxWidth().heightIn(min = 48.dp).clickable(role = Role.RadioButton) { actions.setRetention(option) }.padding(horizontal = 12.dp)
                                    .semantics { contentDescription = option.label + if (option == TaskRetention.TWO_DAYS) ", default" else "" + if (selected) ", selected" else "" },
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Box(Modifier.size(20.dp).clip(CircleShape).border(if (selected) 6.dp else 1.75.dp, if (selected) colors.accent else colors.borderStrong, CircleShape))
                                Text(
                                    if (option == TaskRetention.NEVER) "Never automatically" else option.label + if (option == TaskRetention.TWO_DAYS) " (default)" else "",
                                    style = MinkType.bodySmall, color = colors.text, modifier = Modifier.padding(start = 12.dp),
                                )
                            }
                        }
                    }
                    Hint(
                        if (settings.taskRetention == TaskRetention.NEVER) {
                            "Completed tasks stay until you delete them."
                        } else {
                            "Counted from when each task was completed. Reopened and unfinished tasks are never deleted."
                        },
                    )
                    Spacer(Modifier.height(8.dp))
                    Row(
                        Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).clickable(enabled = completedCount > 0, onClick = actions.clearCompleted).padding(horizontal = 4.dp, vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        RowIcon(R.drawable.ic_trash_2, if (completedCount > 0) colors.danger else colors.text3, if (completedCount > 0) colors.dangerSoft else colors.fill)
                        Column(Modifier.padding(start = 12.dp)) {
                            Text("Clear completed tasks", style = MinkType.rowTitle.copy(fontWeight = FontWeight.Normal), color = if (completedCount > 0) colors.danger else colors.text3)
                            Text(if (completedCount > 0) "Only completed tasks are deleted" else "No completed tasks", style = MinkType.rowMeta, color = colors.text2)
                        }
                    }
                }
            }
        }

        // ── Appearance and layout ──
        item {
            CardSection("Appearance") {
                SegmentedControl(listOf(Theme.LIGHT to "Light", Theme.DARK to "Dark", Theme.SYSTEM to "System"), settings.theme, actions.setTheme)
                Hint(if (settings.theme == Theme.SYSTEM) "Follows your phone’s light or dark setting." else "Always ${settings.theme.id}.")
            }
        }
        item {
            CardSection("Layout") {
                if (settings.sections == Sections.BOTH) {
                    SegmentedControl(listOf(PageLayout.SEPARATE to "Separate pages", PageLayout.COMBINED to "Combined page"), settings.pageLayout, actions.setPageLayout)
                    Hint(if (settings.pageLayout == PageLayout.SEPARATE) "Tasks and habits on their own pages." else "Tasks and habits together on one page.")
                    if (settings.pageLayout == PageLayout.COMBINED) {
                        SubSetting("Combined page order") {
                            SegmentedControl(listOf(true to "Tasks first", false to "Habits first"), settings.combinedTasksFirst, actions.setCombinedTasksFirst)
                        }
                    } else {
                        SubSetting("Page order") {
                            SegmentedControl(listOf(true to "Tasks first", false to "Habit first"), settings.pageTasksFirst, actions.setPageTasksFirst)
                        }
                        SubSetting("Opening page") {
                            SegmentedControl(listOf("tasks" to "Tasks", "today" to "Habit"), settings.openingPage, actions.setOpeningPage)
                        }
                    }
                    SubSetting("Add New - Order") {
                        SegmentedControl(listOf(false to "habits-tasks", true to "tasks-habits"), settings.addBarTasksFirst, actions.setAddBarTasksFirst)
                    }
                }
                SubSetting("Landscape", divider = settings.sections == Sections.BOTH) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Text("Split view", style = MinkType.bodySmall, color = colors.text)
                            Text(
                                if (settings.sections == Sections.BOTH) "Tasks and Habits side by side when the phone is sideways."
                                else "Needs both sections enabled.",
                                style = MinkType.caption, color = colors.text2,
                            )
                        }
                        Switch(
                            checked = settings.splitLandscape,
                            onCheckedChange = actions.setSplitLandscape,
                            colors = SwitchDefaults.colors(checkedTrackColor = colors.accent, checkedThumbColor = colors.onAccent, uncheckedTrackColor = colors.fill, uncheckedBorderColor = colors.borderStrong, uncheckedThumbColor = colors.text3),
                        )
                    }
                    AnimatedVisibility(settings.splitLandscape, enter = expandVertically(tween(220)) + fadeIn(), exit = shrinkVertically(tween(200)) + fadeOut()) {
                        SplitDiagram(settings.splitTasksLeft, onSwap = { actions.setSplitTasksLeft(!settings.splitTasksLeft) })
                    }
                }
            }
        }

        // ── Widgets ──
        item {
            Group(
                "Widgets",
                footer = "Long-press an empty spot on your home screen, choose Widgets and find mink. " +
                    "Tap a task’s circle to complete it; tap the task to edit it or hide it from that widget only. " +
                    "Long-press a task widget and choose its settings to switch between Today and a list or to show hidden tasks again.",
            ) {
                if (canPinWidgets) {
                    SettingsRow(R.drawable.ic_list_todo, "Add a tasks widget", onClick = { actions.addWidget(false) }, chevron = true)
                    Divider()
                    SettingsRow(R.drawable.ic_circle_check_big, "Add a habits widget", onClick = { actions.addWidget(true) }, chevron = true)
                } else {
                    SettingsRow(R.drawable.ic_layout_grid, "Add from your home screen", detail = "Your launcher adds widgets itself")
                }
            }
        }

        // ── Data ──
        item {
            Group("Data", footer = "A backup is a file in the same format as the web app’s backups.") {
                SettingsRow(R.drawable.ic_hard_drive, "On this phone", detail = "${counts.first} habits · ${counts.second} check-ins · ${counts.third} tasks")
                Divider()
                SettingsRow(R.drawable.ic_download, "Export backup", detail = "Save a copy as a file", onClick = actions.exportBackup)
                Divider()
                SettingsRow(R.drawable.ic_upload, "Import backup", detail = "Replace data from a backup file", onClick = actions.importBackup)
                Divider()
                SettingsRow(R.drawable.ic_archive_restore, "Restore from previous version", detail = "Adds back anything missing from mink 1.x", onClick = actions.restoreLegacy)
            }
        }

        // ── Reset ──
        if (settings.sections.showsHabits) {
            item {
                Group("Reset") {
                    SettingsRow(R.drawable.ic_rotate_ccw, "Reset to default habits", onClick = actions.resetHabits)
                    Divider()
                    SettingsRow(R.drawable.ic_eraser, "Clear all check-ins", tone = Tone.DANGER, onClick = actions.clearCheckIns)
                    Divider()
                    SettingsRow(R.drawable.ic_trash_2, "Delete all habits", tone = Tone.DANGER, onClick = actions.deleteAllHabits)
                }
            }
        }
        item {
            Text(
                "mink · version ${BuildConfig.VERSION_NAME}",
                fontSize = 12.sp, color = colors.text3, textAlign = TextAlign.Center,
                modifier = Modifier.fillMaxWidth().padding(top = 32.dp),
            )
        }
    }
}

private fun syncDetail(sync: SyncStatus, online: Boolean): String = when {
    !online -> "Offline · changes sync when you’re back online"
    sync.phase == SyncStatus.Phase.SYNCING -> "Syncing…"
    sync.phase == SyncStatus.Phase.ERROR -> sync.message ?: "Sync problem. Will retry."
    sync.phase == SyncStatus.Phase.OFFLINE -> "Offline · changes sync later"
    sync.lastSyncedAt != null -> "Synced ${DateFormat.getTimeInstance(DateFormat.SHORT).format(Date(sync.lastSyncedAt))}"
    else -> "Signed in"
}

/** [ Tasks | Habits ] — the landscape split arrangement, with a swap control. */
@Composable
private fun SplitDiagram(tasksLeft: Boolean, onSwap: () -> Unit) {
    val colors = Mink.colors
    val left = if (tasksLeft) "Tasks" else "Habits"
    val right = if (tasksLeft) "Habits" else "Tasks"
    Column(Modifier.padding(top = 12.dp)) {
        Row(
            Modifier
                .fillMaxWidth()
                .height(76.dp)
                .clip(RoundedCornerShape(14.dp))
                .border(1.dp, colors.borderStrong, RoundedCornerShape(14.dp))
                .padding(6.dp)
                .animateContentSize(tween(220, easing = FastOutSlowInEasing))
                .semantics { contentDescription = "Landscape: $left on the left, $right on the right" },
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            DiagramPane(left, if (left == "Tasks") R.drawable.ic_list_todo else R.drawable.ic_circle_check_big, Modifier.weight(1f))
            DiagramPane(right, if (right == "Tasks") R.drawable.ic_list_todo else R.drawable.ic_circle_check_big, Modifier.weight(1f))
        }
        Row(
            Modifier.padding(top = 8.dp).clip(CircleShape).clickable(onClick = onSwap, onClickLabel = "Swap sides").padding(horizontal = 12.dp, vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            MinkIcon(R.drawable.ic_arrow_left_right, colors.accentText, 18.dp)
            Text("  Swap sides", style = MinkType.button, color = colors.accentText)
        }
    }
}

@Composable
private fun DiagramPane(label: String, @DrawableRes icon: Int, modifier: Modifier) {
    val colors = Mink.colors
    Row(
        modifier.fillMaxSize().clip(RoundedCornerShape(10.dp)).background(colors.accentSoft),
        horizontalArrangement = Arrangement.Center,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        MinkIcon(icon, colors.accentText, 18.dp)
        Text(" $label", fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = colors.accentText)
    }
}

enum class Tone { NORMAL, DANGER, WARNING }

@Composable
private fun Group(title: String, footer: String? = null, content: @Composable ColumnScope.() -> Unit) {
    val colors = Mink.colors
    Column(Modifier.padding(top = 24.dp)) {
        SectionTitle(title)
        Column(Modifier.fillMaxWidth().minkCard(colors), content = content)
        if (footer != null) Text(footer, style = MinkType.caption, color = colors.text2, modifier = Modifier.padding(start = 16.dp, end = 16.dp, top = 8.dp))
    }
}

@Composable
private fun CardSection(title: String, content: @Composable ColumnScope.() -> Unit) {
    val colors = Mink.colors
    Column(Modifier.padding(top = 24.dp)) {
        SectionTitle(title)
        Column(Modifier.fillMaxWidth().minkCard(colors).padding(12.dp), content = content)
    }
}

@Composable
private fun SubSetting(label: String, divider: Boolean = true, content: @Composable ColumnScope.() -> Unit) {
    val colors = Mink.colors
    Column(Modifier.padding(top = 16.dp)) {
        if (divider) Box(Modifier.fillMaxWidth().height(0.5.dp).background(colors.borderStrong))
        Text(label, style = MinkType.bodySmall.copy(fontWeight = FontWeight.SemiBold, fontSize = 13.sp), color = colors.text, modifier = Modifier.padding(start = 4.dp, top = 12.dp, bottom = 8.dp))
        content()
    }
}

@Composable
private fun Hint(text: String) {
    Text(text, style = MinkType.caption, color = Mink.colors.text2, modifier = Modifier.padding(start = 4.dp, end = 4.dp, top = 8.dp))
}

@Composable
private fun Divider() {
    Box(Modifier.fillMaxWidth().padding(start = 16.dp + 32.dp + 12.dp).height(0.5.dp).background(Mink.colors.borderStrong))
}

@Composable
private fun SettingsRow(
    @DrawableRes icon: Int,
    label: String,
    detail: String? = null,
    tone: Tone = Tone.NORMAL,
    accent: Boolean = false,
    chevron: Boolean = false,
    onClick: (() -> Unit)? = null,
) {
    val colors = Mink.colors
    val (tint, bg) = when {
        tone == Tone.DANGER -> colors.danger to colors.dangerSoft
        tone == Tone.WARNING -> colors.warningText to colors.warningBg
        accent -> colors.accent to colors.accentSoft
        else -> colors.text2 to colors.fill
    }
    Row(
        Modifier
            .fillMaxWidth()
            .heightIn(min = 52.dp)
            .then(if (onClick != null) Modifier.clickable(onClick = onClick) else Modifier)
            .padding(horizontal = 16.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        RowIcon(icon, tint, bg)
        Column(Modifier.weight(1f).padding(start = 12.dp)) {
            Text(label, style = MinkType.rowTitle.copy(fontWeight = FontWeight.Normal), color = if (tone == Tone.DANGER) colors.danger else colors.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
            if (detail != null) Text(detail, style = MinkType.rowMeta, color = colors.text2)
        }
        if (chevron) MinkIcon(R.drawable.ic_chevron_right, colors.text3, 18.dp)
    }
}
