package com.ayush8311.habit

import android.app.Application
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.ProcessLifecycleOwner
import com.ayush8311.habit.data.MinkRepository
import com.ayush8311.habit.data.db.MinkDatabase
import com.ayush8311.habit.data.legacy.LegacyImporter
import com.ayush8311.habit.data.sync.AuthManager
import com.ayush8311.habit.data.sync.AuthState
import com.ayush8311.habit.data.sync.RealtimeClient
import com.ayush8311.habit.data.sync.SupabaseApi
import com.ayush8311.habit.data.sync.SyncEngine
import com.ayush8311.habit.data.sync.SyncScheduler
import com.ayush8311.habit.notifications.ReminderDelivery
import com.ayush8311.habit.widget.DayChangeReceiver
import com.ayush8311.habit.widget.WidgetRefresher
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.launch

class MinkApp : Application() {
    lateinit var container: AppContainer
        private set

    override fun onCreate() {
        super.onCreate()
        container = AppContainer(this)
        container.start()
        ProcessLifecycleOwner.get().lifecycle.addObserver(object : DefaultLifecycleObserver {
            override fun onStart(owner: LifecycleOwner) = container.onForeground()
            override fun onStop(owner: LifecycleOwner) = container.onBackground()
        })
    }
}

/** Every long-lived object, created once per process. */
class AppContainer(private val app: Application) {
    val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    val db: MinkDatabase = MinkDatabase.build(app)
    val repository = MinkRepository(db)
    val reminders = ReminderDelivery(app, db)
    val api = SupabaseApi(BuildConfig.SUPABASE_URL, BuildConfig.SUPABASE_PUBLISHABLE_KEY)
    val auth = AuthManager(app, api)
    val syncEngine = SyncEngine(db, repository, api, auth)
    val scheduler = SyncScheduler(app, syncEngine, scope)
    val importer = LegacyImporter(app, db, repository)
    val widgets = WidgetRefresher(app, scope)
    private val realtime = RealtimeClient(api, auth, scope) { scheduler.requestSync(delayMs = 400) }
    private val readySignal = CompletableDeferred<LegacyImporter.Outcome>()

    /** Completes once the 1.x import (or first-run setup) has finished. */
    suspend fun ready(): LegacyImporter.Outcome = readySignal.await()

    fun start() {
        repository.onLocalChange = { kind ->
            widgets.onDataChanged(kind)
            scope.launch { reminders.reconcile() }
            if (auth.userId != null) scheduler.onLocalChange()
        }
        syncEngine.onRemoteChanges = {
            widgets.refreshAll()
            scope.launch { reminders.reconcile() }
        }
        scope.launch {
            val outcome = try {
                importer.runAtLaunch()
            } catch (e: Exception) {
                LegacyImporter.Outcome.Unreadable(e.message ?: "Import failed")
            }
            readySignal.complete(outcome)
            repository.applyRetention()
            reminders.reconcile()
            syncEngine.restoreStatus()
            scheduler.start()
            scheduler.requestSync(delayMs = 0)
            widgets.refreshAll()
            // A force-stop cancels alarms: re-arm the midnight widget refresh on every start.
            if (WidgetRefresher.hasWidgets(app)) DayChangeReceiver.schedule(app)
        }
        // Signing in (or out) changes whose data is shown: sync at once, refresh widgets.
        scope.launch {
            auth.state.distinctUntilChanged { a, b -> a::class == b::class && a == b }.drop(1).collect { state ->
                // Realtime needs the new session (or must stop without one).
                realtime.stop()
                when (state) {
                    is AuthState.SignedIn -> {
                        scheduler.requestSync(delayMs = 0, full = true)
                        if (foreground) realtime.start()
                    }
                    else -> syncEngine.markSignedOut()
                }
                widgets.refreshAll()
            }
        }
    }

    @Volatile
    private var foreground = false

    fun onForeground() {
        foreground = true
        realtime.start()
        scheduler.requestSync(delayMs = 0)
        scope.launch {
            if (repository.applyRetention() > 0) widgets.refreshAll()
            reminders.reconcile()
        }
    }

    fun onBackground() {
        foreground = false
        realtime.stop()
    }

    // ── Account ─────────────────────────────────────────────────────────────

    /**
     * Signs out. The cloud keeps the data; this device's copy is removed so the
     * next account (or a signed-out session) never sees it. Pending changes are
     * pushed first when possible.
     */
    suspend fun signOut() {
        syncEngine.sync()
        auth.signOut()
        repository.wipeLocalData()
        reminders.reconcile()
        syncEngine.markSignedOut()
        widgets.refreshAll()
    }
}
