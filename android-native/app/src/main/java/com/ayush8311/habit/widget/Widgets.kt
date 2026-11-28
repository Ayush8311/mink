package com.ayush8311.habit.widget

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.ColorFilter
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.Image
import androidx.glance.ImageProvider
import androidx.glance.LocalContext
import androidx.glance.action.ActionParameters
import androidx.glance.action.actionParametersOf
import androidx.glance.action.clickable
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.GlanceAppWidgetManager
import androidx.glance.appwidget.GlanceAppWidgetReceiver
import androidx.glance.appwidget.LinearProgressIndicator
import androidx.glance.appwidget.SizeMode
import androidx.glance.appwidget.action.ActionCallback
import androidx.glance.appwidget.action.actionRunCallback
import androidx.glance.appwidget.action.actionStartActivity
import androidx.glance.appwidget.cornerRadius
import androidx.glance.appwidget.lazy.LazyColumn
import androidx.glance.appwidget.lazy.items
import androidx.glance.appwidget.provideContent
import androidx.glance.background
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.Column
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.layout.size
import androidx.glance.layout.width
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextDecoration
import androidx.glance.text.TextStyle
import androidx.glance.unit.ColorProvider
import com.ayush8311.habit.MainActivity
import com.ayush8311.habit.MinkApp
import com.ayush8311.habit.R
import com.ayush8311.habit.core.Dates
import com.ayush8311.habit.data.MinkRepository
import com.ayush8311.habit.data.db.WidgetConfigEntity
import com.ayush8311.habit.domain.Habit
import com.ayush8311.habit.domain.HabitOptions
import com.ayush8311.habit.domain.Priority
import com.ayush8311.habit.domain.Stats
import com.ayush8311.habit.domain.TaskItem
import com.ayush8311.habit.domain.TaskRules
import com.ayush8311.habit.domain.Theme
import com.ayush8311.habit.ui.theme.DarkColors
import com.ayush8311.habit.ui.theme.LightColors
import com.ayush8311.habit.ui.theme.MinkColors
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.time.LocalDate
import java.time.ZoneId

/*
 * Home-screen widgets: real Android AppWidgets (Glance renders RemoteViews). They
 * read the same Room tables as the app through the same repository, cached on the
 * phone, so they draw without opening the app and offline.
 *
 * Interactions, within what launchers support for widgets (RemoteViews only
 * deliver taps; swipes and long presses on widget rows reach the launcher, not the
 * app, so they can't be implemented reliably):
 *   task circle tap      → completes the task (the "swipe right" action); the row
 *                          shows it ticked and struck through for a moment, then
 *                          leaves (see FinishingTasks)
 *   task tap             → a small sheet: Edit in mink (the "long press" action),
 *                          Hide from this widget (the "swipe left" action), Done
 *   +                    → quick add, into the widget's list (or due today)
 *   habit tap            → checks it off for today / un-checks it
 *   progress bar / title → opens mink
 */

internal const val EXTRA_WIDGET_ID = "widgetId"
internal const val EXTRA_TASK_ID = "taskId"
internal const val EXTRA_LIST_ID = "listId"
internal const val EXTRA_DUE_TODAY = "dueToday"

private fun container(context: Context) = (context.applicationContext as MinkApp).container

/** Widget colours follow the app's Appearance setting (System follows the phone). */
private fun widgetColors(context: Context, theme: Theme): MinkColors {
    val night = (context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES
    return when (theme) {
        Theme.DARK -> DarkColors
        Theme.LIGHT -> LightColors
        Theme.SYSTEM -> if (night) DarkColors else LightColors
    }
}

private fun cp(color: Color) = ColorProvider(color)

// ── Task widget ─────────────────────────────────────────────────────────────

data class TaskWidgetData(
    val title: String,
    val tasks: List<TaskItem>,
    /** Ids among [tasks] just ticked off here: drawn done until they leave. */
    val finishing: Set<String>,
    val listId: String?,
    val dueToday: Boolean,
    val todayKey: String,
    val colors: MinkColors,
)

class TaskWidget : GlanceAppWidget() {
    override val sizeMode = SizeMode.Exact

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        val widgetId = GlanceAppWidgetManager(context).getAppWidgetId(id)
        val initial = load(context, widgetId)
        val updates = observe(context, widgetId)
        // The widget session stays alive between updates, so it follows the data
        // (Room flows) instead of a snapshot taken when it started.
        provideContent {
            val data by updates.collectAsState(initial)
            TaskWidgetContent(data, widgetId)
        }
    }

    companion object {
        private data class Inputs(
            val config: WidgetConfigEntity?,
            val lists: List<com.ayush8311.habit.domain.TaskList>,
            val tasks: List<TaskItem>,
            val hidden: Set<String>,
            val theme: Theme,
        )

        private fun build(
            context: Context, widgetId: Int, config: WidgetConfigEntity?, lists: List<com.ayush8311.habit.domain.TaskList>, all: List<TaskItem>,
            hidden: Set<String>, theme: Theme, finishing: Map<String, WidgetRules.Finishing>,
        ): TaskWidgetData {
            val today = Dates.todayKey()
            val selection = WidgetRules.selectTasks(widgetId, config, lists, all, hidden, today, finishing)
            return TaskWidgetData(
                title = selection.title,
                tasks = selection.tasks,
                finishing = selection.finishing,
                listId = selection.listId,
                dueToday = selection.dueToday,
                todayKey = today,
                colors = widgetColors(context, theme),
            )
        }

        suspend fun load(context: Context, widgetId: Int): TaskWidgetData {
            val c = container(context)
            c.ready()
            return build(
                context, widgetId, c.db.widgets().config(widgetId), c.repository.currentLists(), c.repository.currentTasks(),
                c.db.widgets().exclusions(widgetId).toSet(), c.repository.currentSettings().theme, FinishingTasks.entries.value,
            )
        }

        fun observe(context: Context, widgetId: Int): Flow<TaskWidgetData> {
            val c = container(context)
            return combine(
                c.db.widgets().observeConfig(widgetId),
                c.repository.taskLists,
                c.repository.tasks,
                c.db.widgets().observeExclusions(widgetId),
                c.repository.settings,
            ) { config, lists, tasks, hidden, settings -> Inputs(config, lists, tasks, hidden.toSet(), settings.theme) }
                .combine(FinishingTasks.entries) { i, finishing -> build(context, widgetId, i.config, i.lists, i.tasks, i.hidden, i.theme, finishing) }
                .distinctUntilChanged()
        }
    }
}

@Composable
private fun TaskWidgetContent(data: TaskWidgetData, widgetId: Int) {
    val context = LocalContext.current
    val c = data.colors
    val openApp = Intent(context, MainActivity::class.java).setAction(MainActivity.ACTION_OPEN_TASKS)
        .putExtra(EXTRA_LIST_ID, data.listId).setFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
    val add = Intent(context, QuickAddActivity::class.java)
        .putExtra(EXTRA_WIDGET_ID, widgetId).putExtra(EXTRA_LIST_ID, data.listId).putExtra(EXTRA_DUE_TODAY, data.dueToday)
        .setFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_MULTIPLE_TASK)
    Column(
        GlanceModifier.fillMaxSize().background(cp(c.surface)).cornerRadius(20.dp).padding(start = 14.dp, end = 6.dp, top = 6.dp, bottom = 6.dp),
    ) {
        Row(GlanceModifier.fillMaxWidth().height(44.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(
                data.title,
                style = TextStyle(color = cp(c.text), fontSize = 16.sp, fontWeight = FontWeight.Medium),
                maxLines = 1,
                modifier = GlanceModifier.defaultWeight().clickable(actionStartActivity(openApp)),
            )
            Box(
                GlanceModifier.size(40.dp).cornerRadius(20.dp).clickable(actionStartActivity(add)),
                contentAlignment = Alignment.Center,
            ) {
                Image(ImageProvider(R.drawable.ic_plus), "Add a task", GlanceModifier.size(22.dp), colorFilter = ColorFilter.tint(cp(c.accent)))
            }
        }
        if (data.tasks.isEmpty()) {
            Box(GlanceModifier.fillMaxSize().padding(end = 8.dp, bottom = 8.dp), contentAlignment = Alignment.CenterStart) {
                Text(
                    if (data.dueToday) "Nothing left for today." else "Nothing left in this list.",
                    style = TextStyle(color = cp(c.text2), fontSize = 13.sp),
                )
            }
        } else {
            LazyColumn(GlanceModifier.fillMaxSize()) {
                items(data.tasks, itemId = { it.id.hashCode().toLong() }) { task -> TaskWidgetRow(task, task.id in data.finishing, data, widgetId) }
            }
        }
    }
}

@Composable
private fun TaskWidgetRow(task: TaskItem, finishing: Boolean, data: TaskWidgetData, widgetId: Int) {
    val context = LocalContext.current
    val c = data.colors
    val tint = when (task.priority) {
        Priority.HIGH -> c.priorityHighSoft
        Priority.MEDIUM -> c.priorityMediumSoft
        Priority.LOW -> c.priorityLowSoft
        null -> c.surface
    }
    val actions = Intent(context, TaskActionActivity::class.java)
        .putExtra(EXTRA_WIDGET_ID, widgetId).putExtra(EXTRA_TASK_ID, task.id)
        .setFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_MULTIPLE_TASK)
        .setData(android.net.Uri.parse("mink://widget/task/${task.id}"))
    val due = TaskRules.formatDue(task, data.todayKey)?.takeIf { !data.dueToday || task.dueTime != null }
    // Just ticked off: the paler tint, a filled tick and a struck-through name, like a
    // completed row in the app, and no second completion from a repeated tap.
    Column(GlanceModifier.fillMaxWidth().padding(end = 8.dp, bottom = 4.dp)) {
        Row(
            GlanceModifier.fillMaxWidth().background(cp(if (finishing) androidx.compose.ui.graphics.lerp(c.surface, tint, 0.45f) else tint))
                .cornerRadius(12.dp).padding(vertical = 2.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            if (finishing) {
                Box(GlanceModifier.size(44.dp), contentAlignment = Alignment.Center) {
                    Image(ImageProvider(R.drawable.widget_task_done), "${task.name}, done", GlanceModifier.size(22.dp), colorFilter = ColorFilter.tint(cp(c.accent)))
                    Image(ImageProvider(R.drawable.widget_tick), null, GlanceModifier.size(15.dp), colorFilter = ColorFilter.tint(cp(c.onAccent)))
                }
            } else {
                Box(
                    GlanceModifier.size(44.dp).clickable(actionRunCallback<CompleteTaskAction>(actionParametersOf(TaskIdKey to task.id))),
                    contentAlignment = Alignment.Center,
                ) {
                    Image(ImageProvider(R.drawable.widget_task_check), "Mark ${task.name} done", GlanceModifier.size(22.dp), colorFilter = ColorFilter.tint(cp(c.text3)))
                }
            }
            Column(GlanceModifier.defaultWeight().padding(end = 8.dp, top = 6.dp, bottom = 6.dp).clickable(actionStartActivity(actions))) {
                Text(
                    task.name,
                    style = TextStyle(
                        color = cp(if (finishing) c.text3 else c.text), fontSize = 14.sp, fontWeight = FontWeight.Medium,
                        textDecoration = if (finishing) TextDecoration.LineThrough else null,
                    ),
                    maxLines = 2,
                )
                if (due != null) {
                    val overdue = !finishing && TaskRules.isOverdue(task, data.todayKey)
                    Text(due, style = TextStyle(color = cp(if (overdue) c.danger else if (finishing) c.text3 else c.text2), fontSize = 12.sp), maxLines = 1)
                }
            }
        }
    }
}

val TaskIdKey = ActionParameters.Key<String>("taskId")
val HabitIdKey = ActionParameters.Key<String>("habitId")

/**
 * Tasks ticked off on a widget a moment ago, drawn done before they leave the list.
 * This is only how the rows look: the completion itself is saved at once. It is
 * kept in memory on purpose. If the process dies (force-stop, reboot) the entries
 * go with it and the tasks, already saved as done, simply aren't shown, so a
 * finished task can never stay on a widget or flash back to pending.
 */
object FinishingTasks {
    /** How long a ticked-off task stays visible, drawn done. */
    const val SHOW_MS = 1_400L

    private val state = MutableStateFlow<Map<String, WidgetRules.Finishing>>(emptyMap())
    val entries: StateFlow<Map<String, WidgetRules.Finishing>> = state

    /** Starts one; null if the task is already finishing (a repeated tap). */
    fun begin(id: String, now: Long): WidgetRules.Finishing? {
        val entry = WidgetRules.Finishing(now)
        var started = false
        state.update { current ->
            started = id !in current
            if (started) current + (id to entry) else current
        }
        return entry.takeIf { started }
    }

    fun saved(id: String, entry: WidgetRules.Finishing) = state.update { current ->
        if (current[id] == entry) current + (id to entry.copy(saved = true)) else current
    }

    /** Ends this entry only: a newer one for the same id (tapped again after an undo) stays. */
    fun end(id: String, entry: WidgetRules.Finishing) = state.update { current ->
        if (current[id]?.startedAt == entry.startedAt) current - id else current
    }
}

/** Completes a task straight from the widget, through the same repository as the app. */
class CompleteTaskAction : ActionCallback {
    override suspend fun onAction(context: Context, glanceId: GlanceId, parameters: ActionParameters) {
        val id = parameters[TaskIdKey] ?: return
        val entry = FinishingTasks.begin(id, System.currentTimeMillis()) ?: return
        val c = container(context)
        val saved = runCatching {
            c.ready()
            c.repository.setTaskCompleted(id, true)
        }.isSuccess
        if (!saved) {
            // Not stored: show it as it is again.
            FinishingTasks.end(id, entry)
            TaskWidget().update(context, glanceId)
            return
        }
        FinishingTasks.saved(id, entry)
        TaskWidget().update(context, glanceId)
        // In the app's scope, not this callback's: it outlives the broadcast.
        c.scope.launch {
            delay(FinishingTasks.SHOW_MS)
            FinishingTasks.end(id, entry)
            // Live widget sessions follow the entries already; this also redraws a
            // widget whose session ended meanwhile, so the row never stays.
            WidgetRefresher.updateTaskWidgets(context)
        }
    }
}

class TaskWidgetReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = TaskWidget()

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        super.onDeleted(context, appWidgetIds)
        val c = container(context)
        c.scope.launch {
            appWidgetIds.forEach {
                c.db.widgets().deleteConfig(it)
                c.db.widgets().clearExclusions(it)
            }
        }
    }

    override fun onEnabled(context: Context) {
        super.onEnabled(context)
        DayChangeReceiver.schedule(context)
    }
}

// ── Habit widget ────────────────────────────────────────────────────────────

data class HabitWidgetData(
    val habits: List<Habit>,
    val doneToday: Set<String>,
    val due: Int,
    val doneDue: Int,
    val colors: MinkColors,
)

class HabitWidget : GlanceAppWidget() {
    override val sizeMode = SizeMode.Exact

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        val initial = load(context)
        val updates = observe(context)
        provideContent {
            val data by updates.collectAsState(initial)
            HabitWidgetContent(data)
        }
    }

    companion object {
        private fun build(context: Context, habits: List<Habit>, completions: com.ayush8311.habit.domain.Completions, theme: Theme): HabitWidgetData {
            val summary = WidgetRules.habitSummary(habits, completions, Dates.todayKey())
            return HabitWidgetData(
                habits = habits,
                doneToday = summary.doneToday,
                due = summary.due,
                doneDue = summary.doneDue,
                colors = widgetColors(context, theme),
            )
        }

        suspend fun load(context: Context): HabitWidgetData {
            val c = container(context)
            c.ready()
            return build(context, c.repository.currentHabits(), c.repository.currentCompletions(), c.repository.currentSettings().theme)
        }

        fun observe(context: Context): Flow<HabitWidgetData> {
            val c = container(context)
            return combine(c.repository.habits, c.repository.completions, c.repository.settings) { habits, completions, settings ->
                build(context, habits, completions, settings.theme)
            }.distinctUntilChanged()
        }
    }
}

@Composable
private fun HabitWidgetContent(data: HabitWidgetData) {
    val context = LocalContext.current
    val c = data.colors
    val open = Intent(context, MainActivity::class.java).setAction(MainActivity.ACTION_OPEN_HABITS)
        .setFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
    val progress = if (data.due > 0) data.doneDue.toFloat() / data.due else 0f
    Column(GlanceModifier.fillMaxSize().background(cp(c.surface)).cornerRadius(20.dp).padding(horizontal = 14.dp, vertical = 12.dp)) {
        Box(GlanceModifier.fillMaxWidth().height(20.dp).clickable(actionStartActivity(open)), contentAlignment = Alignment.Center) {
            LinearProgressIndicator(
                progress = progress,
                modifier = GlanceModifier.fillMaxWidth().height(8.dp).cornerRadius(4.dp),
                color = cp(c.accent),
                backgroundColor = cp(c.accentSoft),
            )
        }
        Spacer(GlanceModifier.height(6.dp))
        if (data.habits.isEmpty()) {
            Text("No habits yet.", style = TextStyle(color = cp(c.text2), fontSize = 13.sp), modifier = GlanceModifier.clickable(actionStartActivity(open)))
        } else {
            LazyColumn(GlanceModifier.fillMaxSize()) {
                items(data.habits, itemId = { it.id.hashCode().toLong() }) { habit -> HabitWidgetRow(habit, habit.id in data.doneToday, c) }
            }
        }
    }
}

@Composable
private fun HabitWidgetRow(habit: Habit, done: Boolean, c: MinkColors) {
    val palette = HabitOptions.palette(habit.color)
    val soft = Color(if (c.dark) palette.darkSoft else palette.soft)
    val ink = Color(if (c.dark) palette.darkInk else palette.ink)
    Row(
        GlanceModifier.fillMaxWidth().height(44.dp).clickable(actionRunCallback<ToggleHabitAction>(actionParametersOf(HabitIdKey to habit.id))),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(GlanceModifier.size(30.dp).background(cp(soft)).cornerRadius(9.dp), contentAlignment = Alignment.Center) {
            if (habit.emoji != null) {
                Text(habit.emoji, style = TextStyle(fontSize = 15.sp))
            } else {
                Image(ImageProvider(HabitOptions.iconRes(habit.icon)), null, GlanceModifier.size(16.dp), colorFilter = ColorFilter.tint(cp(ink)))
            }
        }
        Spacer(GlanceModifier.width(10.dp))
        Text(
            habit.name,
            style = TextStyle(color = cp(if (done) c.text2 else c.text), fontSize = 14.sp, fontWeight = FontWeight.Medium),
            maxLines = 1,
            modifier = GlanceModifier.defaultWeight(),
        )
        Box(GlanceModifier.size(28.dp), contentAlignment = Alignment.Center) {
            Image(
                ImageProvider(R.drawable.widget_habit_box),
                if (done) "${habit.name}, done" else "${habit.name}, not done",
                GlanceModifier.size(26.dp),
                colorFilter = ColorFilter.tint(cp(if (done) Color(palette.base) else c.fill)),
            )
            if (done) Image(ImageProvider(R.drawable.widget_tick), null, GlanceModifier.size(17.dp), colorFilter = ColorFilter.tint(cp(Color(palette.on))))
        }
    }
}

/** Checks a habit off for today (or un-checks it), through the same repository as the app. */
class ToggleHabitAction : ActionCallback {
    override suspend fun onAction(context: Context, glanceId: GlanceId, parameters: ActionParameters) {
        val id = parameters[HabitIdKey] ?: return
        val c = container(context)
        c.ready()
        c.repository.toggleCompletion(id, Dates.todayKey())
        HabitWidget().update(context, glanceId)
    }
}

class HabitWidgetReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = HabitWidget()

    override fun onEnabled(context: Context) {
        super.onEnabled(context)
        DayChangeReceiver.schedule(context)
    }
}

// ── Refresh ─────────────────────────────────────────────────────────────────

/**
 * Re-draws widgets when their data changes (coalesced), after syncs, on account
 * changes and once a day. Never polls.
 */
class WidgetRefresher(private val context: Context, private val scope: CoroutineScope) {
    private var pendingTasks: Job? = null
    private var pendingHabits: Job? = null

    fun onDataChanged(kind: MinkRepository.Kind) {
        when (kind) {
            MinkRepository.Kind.TASKS -> pendingTasks = debounce(pendingTasks) { updateTaskWidgets(context) }
            MinkRepository.Kind.HABITS -> pendingHabits = debounce(pendingHabits) { updateHabitWidgets(context) }
            MinkRepository.Kind.SETTINGS -> refreshAll()
        }
    }

    fun refreshAll() {
        pendingTasks = debounce(pendingTasks) { updateTaskWidgets(context) }
        pendingHabits = debounce(pendingHabits) { updateHabitWidgets(context) }
    }

    private fun debounce(previous: Job?, block: suspend () -> Unit): Job {
        previous?.cancel()
        return scope.launch {
            delay(250)
            block()
        }
    }

    companion object {
        /**
         * The launcher's ids of one widget type, asked from Android by the receiver
         * that the widget was placed with. A widget's type is fixed by that receiver
         * for as long as it exists, so this never depends on Glance's class-name
         * mapping, on the page open in the app, or on what an earlier version stored.
         */
        fun widgetIds(context: Context, receiver: Class<out GlanceAppWidgetReceiver>): IntArray =
            AppWidgetManager.getInstance(context).getAppWidgetIds(ComponentName(context, receiver)) ?: IntArray(0)

        /** Redraws every Tasks widget, and only those, with tasks content. */
        suspend fun updateTaskWidgets(context: Context) =
            updateEach(context, widgetIds(context, TaskWidgetReceiver::class.java)) { TaskWidget().update(context, it) }

        /** Redraws every Habits widget, and only those, with habits content. */
        suspend fun updateHabitWidgets(context: Context) =
            updateEach(context, widgetIds(context, HabitWidgetReceiver::class.java)) { HabitWidget().update(context, it) }

        private suspend fun updateEach(context: Context, ids: IntArray, update: suspend (GlanceId) -> Unit) {
            if (ids.isEmpty()) return
            val glance = GlanceAppWidgetManager(context)
            ids.forEach { id -> runCatching { update(glance.getGlanceIdBy(id)) } }
        }

        fun hasWidgets(context: Context): Boolean =
            widgetIds(context, TaskWidgetReceiver::class.java).isNotEmpty() || widgetIds(context, HabitWidgetReceiver::class.java).isNotEmpty()
    }
}

/** Once a day just after midnight (inexact alarm, no wakeups otherwise): "today" changes. */
class DayChangeReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val pending = goAsync()
        val c = container(context)
        c.scope.launch {
            try {
                c.ready()
                c.repository.applyRetention()
                WidgetRefresher.updateTaskWidgets(context)
                WidgetRefresher.updateHabitWidgets(context)
            } finally {
                schedule(context)
                pending.finish()
            }
        }
    }

    companion object {
        fun schedule(context: Context) {
            val alarm = context.getSystemService(AlarmManager::class.java) ?: return
            val next = LocalDate.now().plusDays(1).atStartOfDay(ZoneId.systemDefault()).toInstant().toEpochMilli() + 60_000
            val intent = PendingIntent.getBroadcast(
                context, 0, Intent(context, DayChangeReceiver::class.java).setAction(ACTION_DAY),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            alarm.set(AlarmManager.RTC, next, intent)
        }

        const val ACTION_DAY = "com.ayush8311.habit.DAY_CHANGED"
    }
}
