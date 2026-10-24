package com.ayush8311.habit.widget

import android.appwidget.AppWidgetManager
import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.appwidget.GlanceAppWidgetManager
import androidx.lifecycle.lifecycleScope
import com.ayush8311.habit.MainActivity
import com.ayush8311.habit.MinkApp
import com.ayush8311.habit.R
import com.ayush8311.habit.core.Dates
import com.ayush8311.habit.data.MinkRepository
import com.ayush8311.habit.data.db.WidgetConfigEntity
import com.ayush8311.habit.data.db.WidgetExclusionEntity
import com.ayush8311.habit.domain.TaskFields
import com.ayush8311.habit.domain.TaskItem
import com.ayush8311.habit.domain.TaskList
import com.ayush8311.habit.domain.TaskRules
import com.ayush8311.habit.domain.Theme
import com.ayush8311.habit.ui.components.ButtonVariant
import com.ayush8311.habit.ui.components.MinkIcon
import com.ayush8311.habit.ui.components.PillButton
import com.ayush8311.habit.ui.components.minkCard
import com.ayush8311.habit.ui.sheets.MinkTextField
import com.ayush8311.habit.ui.theme.Mink
import com.ayush8311.habit.ui.theme.MinkTheme
import com.ayush8311.habit.ui.theme.MinkType
import com.ayush8311.habit.ui.theme.resolveDark
import kotlinx.coroutines.launch

private fun ComponentActivity.container() = (application as MinkApp).container

@Composable
private fun WidgetTheme(content: @Composable () -> Unit) {
    var theme by remember { mutableStateOf(Theme.SYSTEM) }
    val context = androidx.compose.ui.platform.LocalContext.current
    LaunchedEffect(Unit) { theme = (context.applicationContext as MinkApp).container.repository.currentSettings().theme }
    MinkTheme(resolveDark(theme), content)
}

/** A small card floating over the home screen. */
@Composable
private fun FloatingCard(onDismiss: () -> Unit, content: @Composable () -> Unit) {
    Box(
        Modifier.fillMaxSize().clickable(indication = null, interactionSource = remember { androidx.compose.foundation.interaction.MutableInteractionSource() }, onClick = onDismiss)
            .safeDrawingPadding().imePadding().padding(16.dp),
        contentAlignment = Alignment.Center,
    ) {
        Box(Modifier.widthIn(max = 420.dp).fillMaxWidth().minkCard(Mink.colors).clickable(enabled = false) {}.padding(20.dp)) { content() }
    }
}

/**
 * Lightweight task creation from the task widget's +. The task is a normal MINK
 * task: in the widget's list, or (for a Today widget) due today.
 */
class QuickAddActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        val listId = intent.getStringExtra(EXTRA_LIST_ID)
        val dueToday = intent.getBooleanExtra(EXTRA_DUE_TODAY, listId == null)
        val newId = savedInstanceState?.getString("id") ?: MinkRepository.newId()
        intent.putExtra("id", newId)
        setContent {
            WidgetTheme {
                var name by remember { mutableStateOf("") }
                var error by remember { mutableStateOf<String?>(null) }
                var listName by remember { mutableStateOf<String?>(null) }
                LaunchedEffect(listId) { listName = listId?.let { id -> container().repository.currentLists().firstOrNull { it.id == id }?.name } }
                fun save() {
                    error = TaskRules.validateTaskName(name)
                    if (error != null) return
                    lifecycleScope.launch {
                        val c = container()
                        c.ready()
                        c.repository.addTask(newId, TaskFields(name, "", if (dueToday) Dates.todayKey() else null, null, null, listId))
                        finish()
                    }
                }
                FloatingCard(::finish) {
                    Column {
                        Text("New task", style = MinkType.sheetTitle, color = Mink.colors.text)
                        Text(listName?.let { "In $it" } ?: "Due today", style = MinkType.caption, color = Mink.colors.text2)
                        Spacer(Modifier.height(14.dp))
                        MinkTextField(name, { name = it; error = null }, null, "e.g. Call the dentist", maxLength = TaskRules.MAX_TASK_NAME, error = error, autoFocus = true, onImeAction = ::save)
                        Spacer(Modifier.height(16.dp))
                        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
                            PillButton("Cancel", ::finish, variant = ButtonVariant.GHOST)
                            Spacer(Modifier.size(8.dp))
                            PillButton("Add", ::save)
                        }
                    }
                }
            }
        }
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        outState.putString("id", intent.getStringExtra("id"))
    }
}

/**
 * Tapping a task in the widget. Widgets can't receive swipes or long presses (the
 * launcher owns those gestures), so their actions are offered here:
 *   Edit in mink        (the long-press action) opens MINK at this task's editor
 *   Hide from widget    (the left-swipe action) hides it from this widget only
 *   Mark done           (the right-swipe action, also the circle in the widget)
 */
class TaskActionActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        val taskId = intent.getStringExtra(EXTRA_TASK_ID) ?: return finish()
        val widgetId = intent.getIntExtra(EXTRA_WIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID)
        setContent {
            WidgetTheme {
                var task by remember { mutableStateOf<TaskItem?>(null) }
                LaunchedEffect(taskId) {
                    container().ready()
                    task = container().repository.task(taskId)
                    if (task == null) finish()
                }
                val t = task ?: return@WidgetTheme
                FloatingCard(::finish) {
                    Column {
                        Text(t.name, style = MinkType.sheetTitle, color = Mink.colors.text, maxLines = 3, overflow = TextOverflow.Ellipsis)
                        TaskRules.formatDue(t, Dates.todayKey())?.let { Text(it, style = MinkType.caption, color = Mink.colors.text2) }
                        Spacer(Modifier.height(16.dp))
                        ActionRow(R.drawable.ic_check, "Mark done") {
                            lifecycleScope.launch { container().repository.setTaskCompleted(t.id, true); finish() }
                        }
                        ActionRow(R.drawable.ic_pencil, "Edit in mink") {
                            startActivity(
                                Intent(this@TaskActionActivity, MainActivity::class.java)
                                    .setAction(MainActivity.ACTION_EDIT_TASK).putExtra(EXTRA_TASK_ID, t.id)
                                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP),
                            )
                            finish()
                        }
                        if (widgetId != AppWidgetManager.INVALID_APPWIDGET_ID) {
                            ActionRow(R.drawable.ic_eye_off, "Hide from this widget", "The task stays in mink") {
                                lifecycleScope.launch {
                                    val c = container()
                                    c.db.widgets().exclude(WidgetExclusionEntity(widgetId, t.id))
                                    val glanceId = GlanceAppWidgetManager(this@TaskActionActivity).getGlanceIdBy(widgetId)
                                    TaskWidget().update(this@TaskActionActivity, glanceId)
                                    finish()
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun ActionRow(icon: Int, label: String, detail: String? = null, onClick: () -> Unit) {
    val colors = Mink.colors
    Row(
        Modifier.fillMaxWidth().heightIn(min = 52.dp).clip(RoundedCornerShape(14.dp)).clickable(onClick = onClick).padding(horizontal = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.size(36.dp).clip(RoundedCornerShape(10.dp)).background(colors.accentSoft), contentAlignment = Alignment.Center) {
            MinkIcon(icon, colors.accentText, 18.dp)
        }
        Column(Modifier.padding(start = 12.dp)) {
            Text(label, fontSize = 16.sp, fontWeight = FontWeight.Medium, color = colors.text)
            if (detail != null) Text(detail, fontSize = 12.sp, color = colors.text2)
        }
    }
}

/**
 * Task widget settings: Today's tasks or one list, and showing hidden tasks again.
 * Opens when the widget is added and from the launcher's widget settings.
 */
class TaskWidgetConfigActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        val widgetId = intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID)
        if (widgetId == AppWidgetManager.INVALID_APPWIDGET_ID) return finish()
        // Leaving without choosing keeps the widget on Today (configuration is optional).
        setResult(RESULT_OK, Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId))
        setContent {
            WidgetTheme {
                var lists by remember { mutableStateOf<List<TaskList>>(emptyList()) }
                var config by remember { mutableStateOf(WidgetConfigEntity(widgetId, "tasks", "today", null)) }
                var hidden by remember { mutableIntStateOf(0) }
                val scope = rememberCoroutineScope()
                LaunchedEffect(Unit) {
                    val c = container()
                    c.ready()
                    lists = c.repository.currentLists()
                    config = c.db.widgets().config(widgetId) ?: config
                    hidden = c.db.widgets().exclusionCount(widgetId)
                }
                fun save(newConfig: WidgetConfigEntity) {
                    config = newConfig
                    scope.launch {
                        val c = container()
                        c.db.widgets().saveConfig(newConfig)
                        val glanceId = GlanceAppWidgetManager(this@TaskWidgetConfigActivity).getGlanceIdBy(widgetId)
                        TaskWidget().update(this@TaskWidgetConfigActivity, glanceId)
                    }
                }
                val colors = Mink.colors
                Box(Modifier.fillMaxSize().background(colors.bg).safeDrawingPadding()) {
                    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(20.dp)) {
                        Text("Tasks widget", fontSize = 28.sp, fontWeight = FontWeight.Bold, color = colors.text)
                        Text("Choose what this widget shows.", style = MinkType.bodySmall, color = colors.text2, modifier = Modifier.padding(top = 4.dp, bottom = 20.dp))
                        Column(Modifier.fillMaxWidth().minkCard(colors)) {
                            SourceRow("Today", "Tasks due today, from every list", config.source == "today" || lists.none { it.id == config.listId }) {
                                save(config.copy(source = "today", listId = null))
                            }
                            lists.forEach { list ->
                                SourceRow(list.name, null, config.source == "list" && config.listId == list.id) {
                                    save(config.copy(source = "list", listId = list.id))
                                }
                            }
                        }
                        if (hidden > 0) {
                            Spacer(Modifier.height(20.dp))
                            PillButton("Show $hidden hidden ${if (hidden == 1) "task" else "tasks"} again", {
                                scope.launch {
                                    container().db.widgets().clearExclusions(widgetId)
                                    hidden = 0
                                    val glanceId = GlanceAppWidgetManager(this@TaskWidgetConfigActivity).getGlanceIdBy(widgetId)
                                    TaskWidget().update(this@TaskWidgetConfigActivity, glanceId)
                                }
                            }, variant = ButtonVariant.SECONDARY, icon = R.drawable.ic_eye)
                        }
                        Spacer(Modifier.height(24.dp))
                        PillButton("Done", {
                            scope.launch {
                                container().db.widgets().saveConfig(config)
                                val glanceId = GlanceAppWidgetManager(this@TaskWidgetConfigActivity).getGlanceIdBy(widgetId)
                                TaskWidget().update(this@TaskWidgetConfigActivity, glanceId)
                                finish()
                            }
                        }, Modifier.fillMaxWidth())
                    }
                }
            }
        }
    }
}

@Composable
private fun SourceRow(title: String, detail: String?, selected: Boolean, onClick: () -> Unit) {
    val colors = Mink.colors
    Row(
        Modifier.fillMaxWidth().heightIn(min = 56.dp).clickable(onClick = onClick).padding(horizontal = 16.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.size(22.dp).clip(CircleShape).border(if (selected) 7.dp else 1.75.dp, if (selected) colors.accent else colors.borderStrong, CircleShape))
        Column(Modifier.padding(start = 14.dp)) {
            Text(title, style = MinkType.rowTitle, color = colors.text)
            if (detail != null) Text(detail, style = MinkType.rowMeta, color = colors.text2)
        }
    }
}
