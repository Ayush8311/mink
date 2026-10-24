package com.ayush8311.habit.data.sync

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import androidx.work.BackoffPolicy
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import com.ayush8311.habit.MinkApp
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import java.util.concurrent.TimeUnit

/**
 * When to sync. Never a timer that must stay alive:
 *  - after a local change: a short debounce while the app runs, plus a WorkManager
 *    job with a network constraint, so an offline change goes up as soon as the
 *    phone is online again, even if the app was closed meanwhile;
 *  - when the app comes to the foreground and when connectivity returns;
 *  - a realtime change notification (foreground only);
 *  - a periodic background job (every 6 hours, also applies task retention).
 */
class SyncScheduler(
    private val context: Context,
    private val engine: SyncEngine,
    private val scope: CoroutineScope,
) {
    private var debounce: Job? = null
    private val _online = MutableStateFlow(true)
    val online: StateFlow<Boolean> = _online

    fun start() {
        val connectivity = context.getSystemService(ConnectivityManager::class.java)
        _online.value = connectivity?.activeNetwork?.let { connectivity.getNetworkCapabilities(it) }
            ?.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) == true
        connectivity?.registerNetworkCallback(
            NetworkRequest.Builder().addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET).build(),
            object : ConnectivityManager.NetworkCallback() {
                override fun onAvailable(network: Network) {
                    val wasOffline = !_online.value
                    _online.value = true
                    if (wasOffline) requestSync(delayMs = 500)
                }

                override fun onLost(network: Network) {
                    _online.value = connectivity.activeNetwork != null
                }
            },
        )
        schedulePeriodic()
    }

    /** Soon, in-process (coalesces bursts of changes into one sync). */
    fun requestSync(delayMs: Long = 1_500, full: Boolean = false) {
        debounce?.cancel()
        debounce = scope.launch {
            delay(delayMs)
            engine.sync(full)
        }
    }

    /** After a local change: in-process soon, and durably via WorkManager when online. */
    fun onLocalChange() {
        requestSync()
        val request = OneTimeWorkRequestBuilder<SyncWorker>()
            .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
            .setInitialDelay(20, TimeUnit.SECONDS)
            .setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 30, TimeUnit.SECONDS)
            .build()
        WorkManager.getInstance(context).enqueueUniqueWork(PUSH_WORK, ExistingWorkPolicy.REPLACE, request)
    }

    private fun schedulePeriodic() {
        val request = PeriodicWorkRequestBuilder<SyncWorker>(6, TimeUnit.HOURS)
            .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
            .build()
        WorkManager.getInstance(context).enqueueUniquePeriodicWork(PERIODIC_WORK, ExistingPeriodicWorkPolicy.KEEP, request)
    }

    companion object {
        const val PUSH_WORK = "mink-push"
        const val PERIODIC_WORK = "mink-periodic-sync"
    }
}

/** Background sync and task-retention cleanup. Lightweight: one pass, then done. */
class SyncWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
        val app = applicationContext as MinkApp
        val container = app.container
        container.ready()
        // Retention also runs signed out (local-only users).
        container.repository.applyRetention()
        return when (container.syncEngine.sync()) {
            SyncEngine.Result.DONE, SyncEngine.Result.SIGNED_OUT -> Result.success()
            SyncEngine.Result.OFFLINE, SyncEngine.Result.FAILED -> if (runAttemptCount < 5) Result.retry() else Result.failure()
        }.also { container.widgets.refreshAll() }
    }
}
