package com.ayush8311.habit.ui

import android.app.Application
import android.net.Uri
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.viewModelScope
import com.ayush8311.habit.MinkApp
import com.ayush8311.habit.core.Dates
import com.ayush8311.habit.data.legacy.BackupFormat
import com.ayush8311.habit.data.legacy.LegacyImporter
import com.ayush8311.habit.data.sync.ApiException
import com.ayush8311.habit.data.sync.AuthState
import com.ayush8311.habit.data.sync.SupabaseApi
import com.ayush8311.habit.domain.AppSettings
import com.ayush8311.habit.domain.Completions
import com.ayush8311.habit.domain.Habit
import com.ayush8311.habit.domain.HabitFields
import com.ayush8311.habit.domain.PageLayout
import com.ayush8311.habit.domain.Sections
import com.ayush8311.habit.domain.TaskFields
import com.ayush8311.habit.domain.TaskItem
import com.ayush8311.habit.domain.TaskList
import com.ayush8311.habit.domain.TaskRetention
import com.ayush8311.habit.domain.Theme
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.IOException

/** Tab ids, the same as the web app's (they never change with the order). */
object Tabs {
    const val TASKS = "tasks"
    const val HABITS = "today"
    const val CALENDAR = "calendar"
    const val INSIGHTS = "insights"
    const val SETTINGS = "settings"
}

/** What sheet or dialog is open. Kept here so rotation can never lose it. */
sealed interface Overlay {
    data object AddNew : Overlay
    data class HabitForm(val habitId: String?) : Overlay
    data class TaskForm(val taskId: String?, val listId: String? = null, val dueToday: Boolean = false, val newId: String = com.ayush8311.habit.data.MinkRepository.newId()) : Overlay
    data class Postpone(val taskId: String) : Overlay
    data class ListForm(val listId: String?, val openAfterCreate: Boolean = false) : Overlay
    data class Confirm(
        val title: String,
        val message: String,
        val confirmLabel: String,
        val action: ConfirmAction,
        val danger: Boolean = true,
    ) : Overlay
    data object Account : Overlay
}

sealed interface ConfirmAction {
    data class DeleteHabit(val habitId: String) : ConfirmAction
    data class DeleteTask(val taskId: String) : ConfirmAction
    data class DeleteList(val listId: String) : ConfirmAction
    data object ClearCompletedTasks : ConfirmAction
    data object ResetHabits : ConfirmAction
    data object ClearCheckIns : ConfirmAction
    data object DeleteAllHabits : ConfirmAction
    data object SignOut : ConfirmAction
    data object RestoreLegacy : ConfirmAction
    data class ImportBackup(val text: String) : ConfirmAction
}

data class Snack(val message: String, val undoTask: TaskItem? = null, val id: Long = System.nanoTime())

class MinkViewModel(app: Application, private val saved: SavedStateHandle) : AndroidViewModel(app) {
    private val container = (app as MinkApp).container
    private val repository = container.repository

    val habits: StateFlow<List<Habit>> = repository.habits.stateIn(viewModelScope, SharingStarted.Eagerly, emptyList())
    val completions: StateFlow<Completions> = repository.completions.stateIn(viewModelScope, SharingStarted.Eagerly, emptyMap())
    val lists: StateFlow<List<TaskList>> = repository.taskLists.stateIn(viewModelScope, SharingStarted.Eagerly, emptyList())

    /** Tasks whose list no longer exists are shown in no list (like withValidList on the web). */
    val tasks: StateFlow<List<TaskItem>> = combine(repository.tasks, repository.taskLists) { tasks, lists ->
        val ids = lists.mapTo(HashSet()) { it.id }
        tasks.map { if (it.listId != null && it.listId !in ids) it.copy(listId = null) else it }
    }.stateIn(viewModelScope, SharingStarted.Eagerly, emptyList())

    val settings: StateFlow<AppSettings> = repository.settings.stateIn(viewModelScope, SharingStarted.Eagerly, AppSettings())
    val auth: StateFlow<AuthState> = container.auth.state
    val syncStatus = container.syncEngine.status
    val online = container.scheduler.online
    val supabaseConfigured = container.api.isConfigured

    private val _ready = MutableStateFlow(false)
    /** False until the 1.x import has finished, so nothing flashes empty first. */
    val ready: StateFlow<Boolean> = _ready.asStateFlow()

    private val _today = MutableStateFlow(Dates.todayKey())
    val today: StateFlow<String> = _today.asStateFlow()

    // ── Navigation (survives rotation and process death) ──

    val tab: StateFlow<String> = saved.getStateFlow(KEY_TAB, "")
    /** The task list open on the Tasks page: a list id, or null for the overview. */
    val openList: StateFlow<String?> = saved.getStateFlow(KEY_LIST, null)

    private val _overlay = MutableStateFlow<Overlay?>(null)
    val overlay: StateFlow<Overlay?> = _overlay.asStateFlow()

    /** A confirmation shows on top of an open sheet; cancelling returns to the sheet. */
    private val _confirm = MutableStateFlow<Overlay.Confirm?>(null)
    val confirmation: StateFlow<Overlay.Confirm?> = _confirm.asStateFlow()

    private val _snack = MutableStateFlow<Snack?>(null)
    val snack: StateFlow<Snack?> = _snack.asStateFlow()

    private val _importOutcome = MutableStateFlow<String?>(null)
    val notice: StateFlow<String?> = _importOutcome.asStateFlow()

    init {
        viewModelScope.launch {
            val outcome = container.ready()
            if (tab.value.isEmpty()) {
                val s = repository.currentSettings()
                saved[KEY_TAB] = launchTab(s)
            }
            _ready.value = true
            if (outcome is LegacyImporter.Outcome.Imported) {
                _importOutcome.value = "Your habits and tasks from the previous version are here."
            } else if (outcome is LegacyImporter.Outcome.Unreadable) {
                _importOutcome.value = outcome.reason
            }
        }
        // "Today" changes at midnight while the app is open.
        viewModelScope.launch {
            while (true) {
                delay(30_000)
                refreshToday()
            }
        }
        // A section that becomes hidden can't stay open.
        viewModelScope.launch {
            settings.collect { s -> if (_ready.value && tab.value !in visibleTabs(s)) saved[KEY_TAB] = visibleTabs(s).first() }
        }
    }

    fun refreshToday() {
        val now = Dates.todayKey()
        if (now != _today.value) _today.value = now
    }

    /** The launch page: the chosen opening page (Separate) or the habits page (Combined). */
    private fun launchTab(s: AppSettings): String {
        val tabs = visibleTabs(s)
        if (s.pageLayout == PageLayout.COMBINED) return tabs.first { it != Tabs.TASKS }
        return s.openingPage.takeIf { it in tabs } ?: tabs.first()
    }

    fun visibleTabs(s: AppSettings): List<String> {
        val pages = when {
            s.sections == Sections.HABITS -> listOf(Tabs.HABITS)
            s.sections == Sections.TASKS -> listOf(Tabs.TASKS)
            s.pageLayout == PageLayout.COMBINED -> listOf(Tabs.HABITS)
            s.pageTasksFirst -> listOf(Tabs.TASKS, Tabs.HABITS)
            else -> listOf(Tabs.HABITS, Tabs.TASKS)
        }
        // Calendar and Insights are about habits: hidden in Tasks-only mode.
        val habitPages = if (s.sections.showsHabits) listOf(Tabs.CALENDAR, Tabs.INSIGHTS) else emptyList()
        return pages + habitPages + Tabs.SETTINGS
    }

    fun selectTab(id: String) {
        saved[KEY_TAB] = id
    }

    fun openList(id: String?) {
        saved[KEY_LIST] = id
    }

    fun show(overlay: Overlay?) {
        if (overlay is Overlay.Confirm) _confirm.value = overlay else _overlay.value = overlay
    }

    fun dismissOverlay() {
        _overlay.value = null
    }

    fun dismissConfirm() {
        _confirm.value = null
    }

    fun clearSnack(id: Long) {
        if (_snack.value?.id == id) _snack.value = null
    }

    fun clearNotice() {
        _importOutcome.value = null
    }

    /** From a widget: open MINK at a task's editor. */
    fun openTaskEditor(taskId: String) {
        viewModelScope.launch {
            container.ready()
            val task = repository.task(taskId) ?: return@launch
            if (settings.value.sections.showsTasks) {
                if (settings.value.pageLayout == PageLayout.SEPARATE || !settings.value.sections.showsHabits) saved[KEY_TAB] = Tabs.TASKS else saved[KEY_TAB] = Tabs.HABITS
            }
            saved[KEY_LIST] = task.listId
            _overlay.value = Overlay.TaskForm(taskId)
        }
    }

    fun openTasksTab(listId: String?) {
        viewModelScope.launch {
            container.ready()
            val tabs = visibleTabs(settings.value)
            saved[KEY_TAB] = if (Tabs.TASKS in tabs) Tabs.TASKS else tabs.first()
            if (listId != null && lists.value.any { it.id == listId }) saved[KEY_LIST] = listId
        }
    }

    fun openHabitsTab() {
        val tabs = visibleTabs(settings.value)
        saved[KEY_TAB] = if (Tabs.HABITS in tabs) Tabs.HABITS else tabs.first()
    }

    // ── Habits ──

    fun toggleHabit(habitId: String, day: String = today.value) = launch { repository.toggleCompletion(habitId, day) }
    fun setHabitDone(habitId: String, day: String, done: Boolean) = launch { repository.setCompletion(habitId, day, done) }
    fun saveHabit(habitId: String?, fields: HabitFields) = launch {
        if (habitId == null) repository.addHabit(fields) else repository.updateHabit(habitId, fields)
    }
    fun reorderHabits(ids: List<String>) = launch { repository.reorderHabits(ids) }

    // ── Tasks ──

    fun saveTask(taskId: String?, newId: String, fields: TaskFields) = launch {
        if (taskId == null) repository.addTask(newId, fields) else repository.updateTask(taskId, fields)
    }
    fun setTaskDone(taskId: String, done: Boolean) = launch { repository.setTaskCompleted(taskId, done) }
    fun postpone(taskId: String, day: String) = launch { repository.postponeTask(taskId, day) }
    fun reorderTasks(ids: List<String>) = launch { repository.reorderTasks(ids) }
    fun reorderLists(ids: List<String>) = launch { repository.reorderTaskLists(ids) }

    /** Deletes one task, with Undo. */
    fun deleteTaskWithUndo(taskId: String) = launch {
        val removed = repository.deleteTask(taskId) ?: return@launch
        _snack.value = Snack("Task deleted", undoTask = removed)
    }

    fun undoDelete(snack: Snack) = launch {
        snack.undoTask?.let { repository.restoreTask(it) }
        clearSnack(snack.id)
    }

    fun saveList(listId: String?, name: String, openAfterCreate: Boolean) = launch {
        if (listId == null) {
            val id = repository.addTaskList(name)
            if (openAfterCreate && id != null) openList(id)
        } else {
            repository.renameTaskList(listId, name)
        }
    }

    // ── Settings ──

    fun setTheme(theme: Theme) = setting(AppSettings.THEME, AppSettings.json(theme.id))
    fun setSections(sections: Sections) = setting(AppSettings.SECTIONS, AppSettings.json(sections.id))
    fun setRetention(retention: TaskRetention) = setting(AppSettings.TASK_RETENTION, AppSettings.json(retention.id))
    fun setPageLayout(layout: PageLayout) = setting(AppSettings.PAGE_LAYOUT, AppSettings.json(layout.id))
    fun setPageTasksFirst(first: Boolean) = setting(AppSettings.PAGE_ORDER, AppSettings.json(if (first) "tasks-first" else "habits-first"))
    fun setOpeningPage(page: String) = setting(AppSettings.OPENING_PAGE, AppSettings.json(page))
    fun setCombinedTasksFirst(first: Boolean) = setting(AppSettings.COMBINED_ORDER, AppSettings.json(if (first) "tasks-first" else "habits-first"))
    fun setAddBarTasksFirst(first: Boolean) = setting(AppSettings.ADD_BAR_ORDER, AppSettings.json(if (first) "tasks-first" else "habits-first"))
    fun setSplitLandscape(on: Boolean) = setting(AppSettings.SPLIT_LANDSCAPE, on.toString())
    fun setSplitTasksLeft(left: Boolean) = setting(AppSettings.SPLIT_ORDER, AppSettings.json(if (left) "tasks-habits" else "habits-tasks"))

    private fun setting(key: String, json: String) = launch { repository.setSetting(key, json) }

    fun syncNow() = launch { container.syncEngine.sync(full = true) }

    // ── Confirmations ──

    fun confirm(action: ConfirmAction) {
        _confirm.value = null
        // Deleting what an open sheet is editing closes that sheet too.
        if (action is ConfirmAction.DeleteHabit || action is ConfirmAction.DeleteTask || action is ConfirmAction.DeleteList) _overlay.value = null
        launch {
            when (action) {
                is ConfirmAction.DeleteHabit -> repository.deleteHabit(action.habitId)
                is ConfirmAction.DeleteTask -> {
                    val removed = repository.deleteTask(action.taskId)
                    if (removed != null) _snack.value = Snack("Task deleted", undoTask = removed)
                }
                is ConfirmAction.DeleteList -> {
                    repository.deleteTaskList(action.listId)
                    if (openList.value == action.listId) openList(null)
                }
                ConfirmAction.ClearCompletedTasks -> {
                    val count = repository.clearCompletedTasks()
                    _snack.value = Snack(if (count == 1) "1 completed task deleted" else "$count completed tasks deleted")
                }
                ConfirmAction.ResetHabits -> repository.resetToDefaultHabits()
                ConfirmAction.ClearCheckIns -> repository.clearCompletions()
                ConfirmAction.DeleteAllHabits -> repository.deleteAllHabits()
                ConfirmAction.SignOut -> container.signOut()
                ConfirmAction.RestoreLegacy -> {
                    val outcome = container.importer.reimport()
                    _snack.value = Snack(
                        when (outcome) {
                            is LegacyImporter.Outcome.Imported ->
                                if (outcome.habits + outcome.tasks + outcome.lists + outcome.checkIns == 0) "Everything from the previous version is already here." else "Restored from the previous version."
                            LegacyImporter.Outcome.NoLegacyData -> "No data from the previous version on this phone."
                            is LegacyImporter.Outcome.Unreadable -> outcome.reason
                            LegacyImporter.Outcome.AlreadyDone -> "Already up to date."
                        },
                    )
                }
                is ConfirmAction.ImportBackup -> importBackup(action.text)
            }
        }
    }

    // ── Account ──

    sealed interface AuthResult {
        data object SignedIn : AuthResult
        data class ConfirmEmail(val email: String) : AuthResult
        data class Error(val message: String) : AuthResult
    }

    suspend fun signIn(email: String, password: String): AuthResult = authCall { container.auth.signIn(email, password); AuthResult.SignedIn }

    suspend fun signUp(email: String, password: String): AuthResult = authCall {
        when (val r = container.auth.signUp(email, password)) {
            is SupabaseApi.SignUpResult.SignedIn -> AuthResult.SignedIn
            is SupabaseApi.SignUpResult.ConfirmEmail -> AuthResult.ConfirmEmail(r.email)
        }
    }

    private suspend fun authCall(block: suspend () -> AuthResult): AuthResult = try {
        // Signing in as a different account than the expired one: that account's
        // local copy (and any unsynced changes) is replaced; the UI warned first.
        block()
    } catch (e: ApiException) {
        AuthResult.Error(friendlyAuthError(e))
    } catch (e: IOException) {
        AuthResult.Error("No connection. Check your internet and try again.")
    }

    private fun friendlyAuthError(e: ApiException): String = when {
        e.code == "invalid_credentials" || e.message.contains("Invalid login", true) -> "Wrong email or password."
        e.code == "email_not_confirmed" || e.message.contains("not confirmed", true) -> "Confirm your email first: open the link we sent you, then sign in."
        e.code == "user_already_exists" || e.message.contains("already registered", true) -> "An account with this email already exists. Sign in instead."
        e.code == "weak_password" || e.message.contains("password", true) && e.message.contains("characters", true) -> e.message
        e.status == 429 -> "Too many attempts. Wait a minute and try again."
        else -> e.message
    }

    suspend fun pendingChanges(): Int = repository.pendingChanges()

    // ── Backup ──

    fun exportBackup(uri: Uri) = launch {
        val json = BackupFormat.serialize(
            habits.value, completions.value, tasks.value, lists.value,
            container.db.settings().all().associate { it.key to it.value },
        )
        withContext(Dispatchers.IO) {
            getApplication<Application>().contentResolver.openOutputStream(uri, "wt")?.use { it.write(json.toByteArray()) }
        }
        _snack.value = Snack("Backup saved")
    }

    fun readBackup(uri: Uri) = launch {
        val text = withContext(Dispatchers.IO) {
            getApplication<Application>().contentResolver.openInputStream(uri)?.use { stream ->
                stream.readBytes().takeIf { it.size <= 5 * 1024 * 1024 }?.decodeToString()
            }
        }
        val state = text?.let { BackupFormat.parse(it) }
        if (text == null || state == null) {
            _snack.value = Snack("That file isn’t a mink backup.")
            return@launch
        }
        _confirm.value = Overlay.Confirm(
            "Replace data from this backup?",
            "Your habits and check-ins will be replaced with the ${state.habits.size} habits in the backup." +
                (if (state.hasTasks) " Tasks and lists are replaced too." else " Your tasks stay."),
            "Import",
            ConfirmAction.ImportBackup(text),
        )
    }

    private suspend fun importBackup(text: String) {
        val state = BackupFormat.parse(text) ?: return
        BackupRestore(container.db, repository).restore(state)
        _snack.value = Snack("Backup imported")
    }

    private fun launch(block: suspend () -> Unit) {
        viewModelScope.launch { block() }
    }

    /** For UI work that must read something first (e.g. pending changes before sign-out). */
    fun viewModelScopeLaunch(block: suspend () -> Unit) = launch(block)

    companion object {
        private const val KEY_TAB = "tab"
        private const val KEY_LIST = "openList"
    }
}
