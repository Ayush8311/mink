package com.ayush8311.habit.ui

import android.content.res.Configuration
import androidx.annotation.DrawableRes
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.ayush8311.habit.R
import com.ayush8311.habit.data.sync.AuthState
import com.ayush8311.habit.data.sync.SyncStatus
import com.ayush8311.habit.domain.PageLayout
import com.ayush8311.habit.domain.Sections
import com.ayush8311.habit.domain.TaskRules
import com.ayush8311.habit.ui.components.AddActionBar
import com.ayush8311.habit.ui.components.AddKind
import com.ayush8311.habit.ui.components.Banner
import com.ayush8311.habit.ui.components.ConfirmDialog
import com.ayush8311.habit.ui.components.MinkIcon
import com.ayush8311.habit.ui.components.rememberReorderList
import com.ayush8311.habit.ui.screens.CalendarScreen
import com.ayush8311.habit.ui.screens.HabitActions
import com.ayush8311.habit.ui.screens.HabitsScreen
import com.ayush8311.habit.ui.screens.InsightsScreen
import com.ayush8311.habit.ui.screens.SettingsActions
import com.ayush8311.habit.ui.screens.SettingsScreen
import com.ayush8311.habit.ui.screens.TaskActions
import com.ayush8311.habit.ui.screens.TasksScreen
import com.ayush8311.habit.ui.screens.completedSection
import com.ayush8311.habit.ui.screens.orderedFrom
import com.ayush8311.habit.ui.screens.pendingSection
import com.ayush8311.habit.ui.screens.rememberLingeringTasks
import com.ayush8311.habit.ui.sheets.AccountSheet
import com.ayush8311.habit.ui.sheets.HabitFormSheet
import com.ayush8311.habit.ui.sheets.ListFormSheet
import com.ayush8311.habit.ui.sheets.PostponeSheet
import com.ayush8311.habit.ui.sheets.TaskFormSheet
import com.ayush8311.habit.ui.theme.Mink
import com.ayush8311.habit.ui.components.NoteCard
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

private data class TabItem(val id: String, val label: String, @DrawableRes val icon: Int)

private fun tabItem(id: String, combined: Boolean) = when (id) {
    Tabs.TASKS -> TabItem(id, "Tasks", R.drawable.ic_list_todo)
    Tabs.HABITS -> TabItem(id, if (combined) "Duel" else "Habit", R.drawable.ic_circle_check_big)
    Tabs.CALENDAR -> TabItem(id, "Calendar", R.drawable.ic_calendar_days)
    Tabs.INSIGHTS -> TabItem(id, "Insights", R.drawable.ic_chart_no_axes_column)
    else -> TabItem(id, "Settings", R.drawable.ic_settings)
}

/** Platform hooks the shell needs from the Activity (files, widgets). */
data class PlatformActions(
    val exportBackup: () -> Unit,
    val importBackup: () -> Unit,
    val addWidget: (habits: Boolean) -> Unit,
    val canPinWidgets: Boolean,
    val notificationSettings: () -> Unit,
)

@Composable
fun MainScreen(vm: MinkViewModel, platform: PlatformActions) {
    val colors = Mink.colors
    val habits by vm.habits.collectAsStateWithLifecycle()
    val completions by vm.completions.collectAsStateWithLifecycle()
    val tasks by vm.tasks.collectAsStateWithLifecycle()
    val lists by vm.lists.collectAsStateWithLifecycle()
    val settings by vm.settings.collectAsStateWithLifecycle()
    val today by vm.today.collectAsStateWithLifecycle()
    val tab by vm.tab.collectAsStateWithLifecycle()
    val openList by vm.openList.collectAsStateWithLifecycle()
    val overlay by vm.overlay.collectAsStateWithLifecycle()
    val confirmation by vm.confirmation.collectAsStateWithLifecycle()
    val auth by vm.auth.collectAsStateWithLifecycle()
    val sync by vm.syncStatus.collectAsStateWithLifecycle()
    val online by vm.online.collectAsStateWithLifecycle()
    val snack by vm.snack.collectAsStateWithLifecycle()
    val notice by vm.notice.collectAsStateWithLifecycle()

    val configuration = LocalConfiguration.current
    val landscape = configuration.orientation == Configuration.ORIENTATION_LANDSCAPE
    // Short landscape screens use a side rail so the content keeps its height.
    val rail = landscape && configuration.screenHeightDp < 600
    val combined = settings.pageLayout == PageLayout.COMBINED && settings.sections == Sections.BOTH
    val visibleTabs = vm.visibleTabs(settings)
    val currentTab = tab.takeIf { it in visibleTabs } ?: visibleTabs.first()
    val listOpen = openList != null && lists.any { it.id == openList }
    // The Add bar adds tasks only, on the pages that show tasks. Habits are added with
    // the Habit page's own + button, so no page offers two ways to add a habit.
    val showAddBar = settings.sections.showsTasks && (currentTab == Tabs.TASKS || (combined && currentTab == Tabs.HABITS))

    // One scroll position per page: kept across tab switches, rotation and process death.
    val states = mapOf(
        Tabs.TASKS to rememberSaveable(saver = LazyListState.Saver) { LazyListState() },
        Tabs.HABITS to rememberSaveable(saver = LazyListState.Saver) { LazyListState() },
        Tabs.CALENDAR to rememberSaveable(saver = LazyListState.Saver) { LazyListState() },
        Tabs.INSIGHTS to rememberSaveable(saver = LazyListState.Saver) { LazyListState() },
        Tabs.SETTINGS to rememberSaveable(saver = LazyListState.Saver) { LazyListState() },
    )
    var calendarCursor by rememberSaveable { mutableStateOf(today) }
    var calendarWeek by rememberSaveable { mutableStateOf(false) }
    val scope = rememberCoroutineScope()

    val habitActions = remember(vm) {
        HabitActions(
            toggle = { id, day -> vm.toggleHabit(id, day) },
            setDone = { id, day, done -> vm.setHabitDone(id, day, done) },
            edit = { vm.show(Overlay.HabitForm(it)) },
            add = { vm.show(Overlay.HabitForm(null)) },
            reorder = vm::reorderHabits,
            openCalendar = { vm.selectTab(Tabs.CALENDAR) },
        )
    }
    val taskActions = remember(vm) {
        TaskActions(
            toggle = vm::setTaskDone,
            edit = { vm.show(Overlay.TaskForm(it)) },
            postpone = { vm.show(Overlay.Postpone(it)) },
            delete = vm::deleteTaskWithUndo,
            reorder = vm::reorderTasks,
            reorderLists = vm::reorderLists,
            openList = vm::openList,
            newList = { vm.show(Overlay.ListForm(null, openAfterCreate = true)) },
            editList = { vm.show(Overlay.ListForm(it)) },
            addTask = { vm.show(Overlay.TaskForm(null, listId = it)) },
            clearCompleted = { ids ->
                vm.show(Overlay.Confirm("Delete completed tasks?", "${ids.size} completed ${if (ids.size == 1) "task" else "tasks"} will be deleted. Active tasks stay.", "Delete", ConfirmAction.ClearCompletedTasks))
            },
        )
    }

    fun addNew(kind: AddKind) {
        when (kind) {
            AddKind.HABIT -> vm.show(Overlay.HabitForm(null))
            AddKind.TASK -> {
                if (!combined && Tabs.TASKS in visibleTabs) vm.selectTab(Tabs.TASKS)
                // A new task from inside an open list goes into that list.
                vm.show(Overlay.TaskForm(null, listId = if (listOpen) openList else null))
            }
        }
    }

    val layoutDirection = LocalLayoutDirection.current
    // The bottom bar's own height (without the system inset), as measured; it grows
    // with the font scale instead of clipping its labels.
    var measuredNav by remember { mutableStateOf(NavBarMinHeight) }
    val navHeight = if (rail) 0.dp else measuredNav
    val addBarSpace = if (showAddBar) 62.dp + 12.dp else 0.dp
    val systemInsets = WindowInsets.statusBars.union(WindowInsets.navigationBars).union(WindowInsets.displayCutout).asPaddingValues()
    val contentPadding = PaddingValues(
        start = 16.dp,
        end = 16.dp,
        top = systemInsets.calculateTopPadding() + 8.dp,
        bottom = systemInsets.calculateBottomPadding() + navHeight + addBarSpace + 32.dp,
    )
    val bannerText = when {
        !online -> "Offline. Everything still saves on this phone."
        auth is AuthState.Expired -> "Signed out of sync. Sign in again in Settings."
        sync.phase == SyncStatus.Phase.ERROR && sync.message != null -> sync.message
        else -> null
    }

    Box(Modifier.fillMaxSize().background(colors.bg)) {
        Row(Modifier.fillMaxSize()) {
            if (rail) {
                NavRail(visibleTabs.map { tabItem(it, combined) }, currentTab) { id -> selectOrTop(vm, id, currentTab, states, scope) }
            }
            Box(
                Modifier
                    .weight(1f)
                    .fillMaxHeight()
                    .windowInsetsPadding(WindowInsets.displayCutout.only(if (rail) WindowInsetsSides.End else WindowInsetsSides.Horizontal)),
            ) {
                val page: @Composable (String, Modifier) -> Unit = { id, modifier ->
                    Box(modifier.fillMaxHeight(), contentAlignment = Alignment.TopCenter) {
                        Box(Modifier.widthIn(max = 680.dp).fillMaxSize()) {
                            when (id) {
                                Tabs.TASKS -> TasksScreen(tasks, lists, today, openList, states.getValue(Tabs.TASKS), contentPadding, taskActions)
                                Tabs.HABITS -> HabitsPage(vm, combined, settings.combinedTasksFirst, habits, completions, tasks, lists, today, states.getValue(Tabs.HABITS), contentPadding, habitActions, taskActions)
                                Tabs.CALENDAR -> CalendarScreen(habits, completions, today, calendarCursor, calendarWeek, { calendarCursor = it }, { calendarWeek = it }, states.getValue(Tabs.CALENDAR), contentPadding, habitActions)
                                Tabs.INSIGHTS -> InsightsScreen(habits, completions, today, states.getValue(Tabs.INSIGHTS), contentPadding)
                                else -> SettingsScreen(
                                    settings, auth, sync, online, vm.supabaseConfigured,
                                    Triple(habits.size, completions.values.sumOf { it.size }, tasks.size),
                                    tasks.count { it.isDone }, platform.canPinWidgets, states.getValue(Tabs.SETTINGS), contentPadding,
                                    settingsActions(vm, platform, tasks.count { it.isDone }),
                                )
                            }
                        }
                    }
                }
                page(currentTab, Modifier.fillMaxWidth())

                androidx.compose.animation.AnimatedVisibility(
                    showAddBar,
                    enter = fadeIn(tween(180)) + slideInVertically(tween(220)) { it / 3 },
                    exit = fadeOut(tween(120)),
                    modifier = Modifier.align(Alignment.BottomCenter).padding(bottom = systemInsets.calculateBottomPadding() + navHeight + 12.dp),
                ) {
                    AddActionBar(
                        tasksFirst = settings.addBarTasksFirst,
                        single = AddKind.TASK,
                        onTap = { addNew(AddKind.TASK) },
                        onAdd = ::addNew,
                        modifier = Modifier.widthIn(max = 680.dp),
                    )
                }
            }
        }
        if (!rail) {
            val density = LocalDensity.current
            BottomNav(
                visibleTabs.map { tabItem(it, combined) }, currentTab,
                Modifier.align(Alignment.BottomCenter),
                onBarHeight = { px -> with(density) { px.toDp() }.let { if (it != measuredNav) measuredNav = it } },
            ) { id -> selectOrTop(vm, id, currentTab, states, scope) }
        }
        // Content scrolls under a near-opaque status-bar scrim, never behind the clock.
        Box(
            Modifier
                .align(Alignment.TopCenter)
                .fillMaxWidth()
                .height(systemInsets.calculateTopPadding())
                .background(colors.bg.copy(alpha = 0.97f)),
        )
        // Quiet status line (offline, sync problems) under the status bar.
        AnimatedVisibility(
            bannerText != null,
            enter = fadeIn(), exit = fadeOut(),
            modifier = Modifier.align(Alignment.TopCenter).statusBarsPadding().padding(horizontal = 16.dp, vertical = 4.dp),
        ) { Banner(bannerText ?: "", warning = online && bannerText != null) }

        SnackHost(
            snack = snack,
            notice = notice,
            bottom = systemInsets.calculateBottomPadding() + navHeight + addBarSpace + 16.dp,
            onUndo = { vm.undoDelete(it) },
            onDone = { vm.clearSnack(it) },
            onNoticeDone = vm::clearNotice,
        )
    }

    Overlays(vm, overlay, confirmation, habits, completions, tasks, lists, today, auth)
}

private fun selectOrTop(vm: MinkViewModel, id: String, current: String, states: Map<String, LazyListState>, scope: kotlinx.coroutines.CoroutineScope) {
    if (id == current) {
        // Tapping the current tab scrolls it to the top (and closes an open list).
        if (id == Tabs.TASKS && vm.openList.value != null) vm.openList(null)
        scope.launch { states[id]?.animateScrollToItem(0) }
    } else {
        vm.selectTab(id)
    }
}

/** The Habit page; on the Combined layout it also carries all tasks. */
@Composable
private fun HabitsPage(
    vm: MinkViewModel,
    combined: Boolean,
    tasksFirst: Boolean,
    habits: List<com.ayush8311.habit.domain.Habit>,
    completions: com.ayush8311.habit.domain.Completions,
    tasks: List<com.ayush8311.habit.domain.TaskItem>,
    lists: List<com.ayush8311.habit.domain.TaskList>,
    today: String,
    state: LazyListState,
    padding: PaddingValues,
    habitActions: HabitActions,
    taskActions: TaskActions,
) {
    if (!combined) {
        HabitsScreen(habits, completions, today, state, padding, habitActions)
        return
    }
    val lingering = rememberLingeringTasks()
    val rowActions = remember(taskActions, lingering) { lingering.wrap(taskActions) }
    val pending = lingering.pending(tasks)
    val done = lingering.completed(tasks)
    val order = rememberReorderList(pending.map { it.id }, "ctask:", vm::reorderTasks)
    var showCompleted by rememberSaveable { mutableStateOf(false) }
    val listNames = remember(lists) { lists.associate { it.id to it.name } }
    HabitsScreen(
        habits, completions, today, state, padding, habitActions,
        combined = true, tasksFirst = tasksFirst, hasTasks = tasks.isNotEmpty(), extraReorder = listOf(order),
        tasksContent = { editing, reorder ->
            pendingSection(
                "ctask:", "Tasks", order.orderedFrom(pending), today, editing, reorder, listNames, rowActions,
                empty = { NoteCard(R.drawable.ic_list_todo, if (tasks.isEmpty()) "No tasks yet. Use the bar below to add one." else "All caught up.") },
                topPadding = 32.dp,
            )
            completedSection("cdone:", done, showCompleted, { showCompleted = !showCompleted }, today, listNames, rowActions)
        },
    )
}

private fun settingsActions(vm: MinkViewModel, platform: PlatformActions, completedCount: Int) = SettingsActions(
    setTheme = vm::setTheme,
    setSections = vm::setSections,
    setRetention = vm::setRetention,
    clearCompleted = {
        vm.show(Overlay.Confirm("Delete all completed tasks?", "$completedCount completed ${if (completedCount == 1) "task" else "tasks"} will be deleted on all your devices. Active tasks stay.", "Delete", ConfirmAction.ClearCompletedTasks))
    },
    setPageLayout = vm::setPageLayout,
    setPageTasksFirst = vm::setPageTasksFirst,
    setOpeningPage = vm::setOpeningPage,
    setCombinedTasksFirst = vm::setCombinedTasksFirst,
    setAddBarTasksFirst = vm::setAddBarTasksFirst,
    openAccount = { vm.show(Overlay.Account) },
    signOut = {
        vm.viewModelScopeLaunch {
            val pending = vm.pendingChanges()
            vm.show(
                Overlay.Confirm(
                    "Sign out?",
                    (if (pending > 0) "$pending changes haven’t synced yet and will be lost. " else "") +
                        "Your data stays in your account; this phone’s copy is removed until you sign in again.",
                    "Sign out",
                    ConfirmAction.SignOut,
                ),
            )
        }
    },
    syncNow = vm::syncNow,
    notificationSettings = platform.notificationSettings,
    addWidget = platform.addWidget,
    exportBackup = platform.exportBackup,
    importBackup = platform.importBackup,
    restoreLegacy = {
        vm.show(Overlay.Confirm("Restore from the previous version?", "Habits, check-ins, tasks and lists saved by mink 1.x on this phone are added back if they’re missing. Nothing is removed.", "Restore", ConfirmAction.RestoreLegacy, danger = false))
    },
    resetHabits = {
        vm.show(Overlay.Confirm("Reset to default habits?", "Your habits and check-ins will be replaced with the default habits, with no check-ins. Your tasks stay.", "Reset", ConfirmAction.ResetHabits))
    },
    clearCheckIns = {
        vm.show(Overlay.Confirm("Clear all check-ins?", "Your habits stay, but all check-ins will be removed. This can’t be undone.", "Clear check-ins", ConfirmAction.ClearCheckIns))
    },
    deleteAllHabits = {
        vm.show(Overlay.Confirm("Delete all habits?", "All habits and check-ins will be removed so you can start fresh. Your tasks stay. This can’t be undone.", "Delete everything", ConfirmAction.DeleteAllHabits))
    },
)

@Composable
private fun Overlays(
    vm: MinkViewModel,
    overlay: Overlay?,
    confirmation: Overlay.Confirm?,
    habits: List<com.ayush8311.habit.domain.Habit>,
    completions: com.ayush8311.habit.domain.Completions,
    tasks: List<com.ayush8311.habit.domain.TaskItem>,
    lists: List<com.ayush8311.habit.domain.TaskList>,
    today: String,
    auth: AuthState,
) {
    when (overlay) {
        null -> Unit
        is Overlay.HabitForm -> {
            val habit = overlay.habitId?.let { id -> habits.firstOrNull { it.id == id } }
            if (overlay.habitId == null || habit != null) {
                androidx.compose.runtime.key(overlay) {
                    HabitFormSheet(
                        habit, habits, completions, today,
                        onSave = { vm.saveHabit(habit?.id, it) },
                        onDelete = {
                            val count = completions[habit!!.id]?.size ?: 0
                            vm.show(Overlay.Confirm("Delete “${habit.name}”?", "This removes the habit and $count ${if (count == 1) "check-in" else "check-ins"}. This can’t be undone.", "Delete habit", ConfirmAction.DeleteHabit(habit.id)))
                        },
                        onDismiss = vm::dismissOverlay,
                    )
                }
            } else {
                LaunchedEffect(Unit) { vm.dismissOverlay() }
            }
        }
        is Overlay.TaskForm -> {
            val task = overlay.taskId?.let { id -> tasks.firstOrNull { it.id == id } }
            if (overlay.taskId == null || task != null) {
                androidx.compose.runtime.key(overlay) {
                    TaskFormSheet(
                        task, lists, today, overlay.listId, overlay.dueToday,
                        onSave = { vm.saveTask(task?.id, overlay.newId, it) },
                        onDelete = { vm.show(Overlay.Confirm("Delete “${task!!.name}”?", "This task will be removed.", "Delete task", ConfirmAction.DeleteTask(task.id))) },
                        onDismiss = vm::dismissOverlay,
                    )
                }
            } else {
                LaunchedEffect(Unit) { vm.dismissOverlay() }
            }
        }
        is Overlay.Postpone -> {
            val task = tasks.firstOrNull { it.id == overlay.taskId }
            if (task != null) PostponeSheet(task, today, { vm.postpone(task.id, it) }, vm::dismissOverlay) else LaunchedEffect(Unit) { vm.dismissOverlay() }
        }
        is Overlay.ListForm -> {
            val list = overlay.listId?.let { id -> lists.firstOrNull { it.id == id } }
            if (overlay.listId == null || list != null) {
                ListFormSheet(
                    list, lists,
                    onSave = { vm.saveList(list?.id, it, overlay.openAfterCreate) },
                    onDelete = {
                        val count = TaskRules.inList(tasks, list!!.id).size
                        vm.show(Overlay.Confirm("Delete “${list.name}”?", if (count > 0) "The list goes, but its $count ${if (count == 1) "task" else "tasks"} stay: they move to General Tasks." else "This empty list will be removed.", "Delete list", ConfirmAction.DeleteList(list.id)))
                    },
                    onDismiss = vm::dismissOverlay,
                )
            } else {
                LaunchedEffect(Unit) { vm.dismissOverlay() }
            }
        }
        Overlay.Account -> AccountSheet(vm, auth, vm::dismissOverlay)
        is Overlay.Confirm -> Unit
    }
    confirmation?.let { c ->
        ConfirmDialog(c.title, c.message, c.confirmLabel, c.danger, onConfirm = { vm.confirm(c.action) }, onDismiss = vm::dismissConfirm)
    }
}

@Composable
private fun BottomNav(items: List<TabItem>, selected: String, modifier: Modifier, onBarHeight: (Int) -> Unit, onSelect: (String) -> Unit) {
    val colors = Mink.colors
    val haptics = LocalHapticFeedback.current
    Column(
        modifier
            .fillMaxWidth()
            .background(colors.bg.copy(alpha = 0.97f))
            .drawBehind { drawLine(colors.borderStrong, Offset(0f, 0f), Offset(size.width, 0f), 0.5.dp.toPx()) }
            .windowInsetsPadding(WindowInsets.navigationBars.union(WindowInsets.displayCutout).only(WindowInsetsSides.Bottom + WindowInsetsSides.Horizontal)),
    ) {
        // No fixed height: equal room above the icons and below the labels, and the
        // bar grows with large font sizes instead of clipping them.
        Row(
            Modifier
                .fillMaxWidth()
                .widthIn(max = 640.dp)
                .heightIn(min = NavBarMinHeight)
                .height(IntrinsicSize.Min)
                .align(Alignment.CenterHorizontally)
                .onSizeChanged { onBarHeight(it.height) },
        ) {
            items.forEach { item ->
                val active = item.id == selected
                Column(
                    Modifier
                        .weight(1f)
                        .fillMaxHeight()
                        .clickable(interactionSource = remember { MutableInteractionSource() }, indication = null, role = Role.Tab) {
                            if (!active) haptics.performHapticFeedback(HapticFeedbackType.ContextClick)
                            onSelect(item.id)
                        }
                        .semantics {
                            this.selected = active
                            contentDescription = item.label
                        }
                        .padding(top = 10.dp, bottom = 8.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(4.dp, Alignment.CenterVertically),
                ) {
                    MinkIcon(item.icon, if (active) colors.accent else colors.text3, 22.dp)
                    Text(item.label, style = NavLabel, color = if (active) colors.accent else colors.text3, maxLines = 1, softWrap = false)
                }
            }
        }
    }
}

private val NavBarMinHeight = 64.dp
private val NavLabel = androidx.compose.ui.text.TextStyle(fontSize = 10.5.sp, lineHeight = 13.sp, fontWeight = FontWeight.Medium)

@Composable
private fun NavRail(items: List<TabItem>, selected: String, onSelect: (String) -> Unit) {
    val colors = Mink.colors
    Column(
        Modifier
            .fillMaxHeight()
            .background(colors.bg)
            .drawBehind { drawLine(colors.borderStrong, Offset(size.width, 0f), Offset(size.width, size.height), 0.5.dp.toPx()) }
            // Insets first, then the width: a camera cutout on the left side adds to the
            // rail instead of squeezing its labels.
            .windowInsetsPadding(WindowInsets.displayCutout.union(WindowInsets.navigationBars).union(WindowInsets.statusBars).only(WindowInsetsSides.Start + WindowInsetsSides.Vertical))
            .width(88.dp),
        verticalArrangement = Arrangement.spacedBy(4.dp, Alignment.CenterVertically),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        items.forEach { item ->
            val active = item.id == selected
            Column(
                Modifier
                    .width(80.dp)
                    .clip(androidx.compose.foundation.shape.RoundedCornerShape(16.dp))
                    .clickable(role = Role.Tab) { onSelect(item.id) }
                    .padding(vertical = 8.dp)
                    .semantics { this.selected = active },
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                MinkIcon(item.icon, if (active) colors.accent else colors.text3, 22.dp)
                Text(item.label, style = NavLabel, color = if (active) colors.accent else colors.text3, maxLines = 1, softWrap = false, modifier = Modifier.padding(top = 4.dp))
            }
        }
    }
}

@Composable
private fun SnackHost(snack: Snack?, notice: String?, bottom: Dp, onUndo: (Snack) -> Unit, onDone: (Long) -> Unit, onNoticeDone: () -> Unit) {
    val colors = Mink.colors
    val text = snack?.message ?: notice
    LaunchedEffect(snack?.id, notice) {
        if (snack != null) {
            delay(if (snack.undoTask != null) 5000 else 3000)
            onDone(snack.id)
        } else if (notice != null) {
            delay(4000)
            onNoticeDone()
        }
    }
    Box(Modifier.fillMaxSize().padding(bottom = bottom, start = 16.dp, end = 16.dp), contentAlignment = Alignment.BottomCenter) {
        AnimatedVisibility(text != null, enter = fadeIn() + slideInVertically { it / 2 }, exit = fadeOut() + slideOutVertically { it / 2 }) {
            Row(
                Modifier.widthIn(max = 560.dp).clip(CircleShape).background(if (colors.dark) colors.fillStrong else colors.text).padding(start = 18.dp, end = 6.dp).height(48.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(text ?: "", fontSize = 14.sp, color = if (colors.dark) colors.text else colors.bg, modifier = Modifier.weight(1f, fill = false).padding(end = 12.dp), maxLines = 2)
                if (snack?.undoTask != null) {
                    Text(
                        "Undo", fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = if (colors.dark) colors.accentText else colors.accentSoft,
                        modifier = Modifier.clip(CircleShape).clickable { onUndo(snack) }.padding(horizontal = 14.dp, vertical = 12.dp),
                    )
                } else {
                    Box(Modifier.width(12.dp))
                }
            }
        }
    }
}
