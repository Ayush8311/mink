package com.ayush8311.habit

import android.Manifest
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.provider.Settings
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.viewModels
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.core.splashscreen.SplashScreen.Companion.installSplashScreen
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.ayush8311.habit.core.Dates
import com.ayush8311.habit.ui.MainScreen
import com.ayush8311.habit.ui.MinkViewModel
import com.ayush8311.habit.ui.PlatformActions
import com.ayush8311.habit.ui.theme.MinkTheme
import com.ayush8311.habit.ui.theme.resolveDark
import com.ayush8311.habit.widget.EXTRA_LIST_ID
import com.ayush8311.habit.widget.EXTRA_TASK_ID
import com.ayush8311.habit.widget.HabitWidgetReceiver
import com.ayush8311.habit.widget.TaskWidgetReceiver

/**
 * The only screen Activity. It handles rotation and resizing itself (see the
 * manifest), so nothing is recreated and the current page, open list, sheet and
 * scroll positions simply stay; the UI adapts to the new size in place.
 */
class MainActivity : ComponentActivity() {
    private val vm: MinkViewModel by viewModels()

    private val notificationPermission = registerForActivityResult(ActivityResultContracts.RequestPermission()) {
        (application as MinkApp).container.onForeground()
    }

    private val exportBackup = registerForActivityResult(ActivityResultContracts.CreateDocument("application/json")) { uri ->
        if (uri != null) vm.exportBackup(uri)
    }
    private val importBackup = registerForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) vm.readBackup(uri)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        val splash = installSplashScreen()
        super.onCreate(savedInstanceState)
        // Until the previous version's data is in place, keep the splash: nothing flashes empty.
        splash.setKeepOnScreenCondition { !vm.ready.value }
        enableEdgeToEdge()
        handle(intent)

        val widgets = AppWidgetManager.getInstance(this)
        val canPin = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && widgets.isRequestPinAppWidgetSupported
        val platform = PlatformActions(
            exportBackup = { exportBackup.launch("mink-backup-${Dates.todayKey()}.json") },
            importBackup = { importBackup.launch(arrayOf("application/json", "text/plain", "*/*")) },
            addWidget = { habits ->
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    val provider = ComponentName(this, if (habits) HabitWidgetReceiver::class.java else TaskWidgetReceiver::class.java)
                    widgets.requestPinAppWidget(provider, null, null)
                }
            },
            canPinWidgets = canPin,
            notificationSettings = {
                if (Build.VERSION.SDK_INT >= 33 &&
                    checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
                ) {
                    notificationPermission.launch(Manifest.permission.POST_NOTIFICATIONS)
                } else if (Build.VERSION.SDK_INT >= 26) {
                    startActivity(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, packageName))
                } else {
                    startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, android.net.Uri.parse("package:$packageName")))
                }
            },
        )

        setContent {
            val settings by vm.settings.collectAsStateWithLifecycle()
            val dark = resolveDark(settings.theme)
            LaunchedEffect(dark) {
                // Status and navigation bar icons follow the app's own theme.
                val style = if (dark) SystemBarStyle.dark(android.graphics.Color.TRANSPARENT) else SystemBarStyle.light(android.graphics.Color.TRANSPARENT, android.graphics.Color.TRANSPARENT)
                enableEdgeToEdge(style, style)
                window.decorView.setBackgroundColor(if (dark) 0xFF161816.toInt() else 0xFFF6F5F1.toInt())
            }
            MinkTheme(dark) { MainScreen(vm, platform) }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handle(intent)
    }

    override fun onResume() {
        super.onResume()
        vm.refreshToday()
    }

    /** Links from widgets: a task's editor, a list, or the habits page. */
    private fun handle(intent: Intent?) {
        when (intent?.action) {
            ACTION_EDIT_TASK -> intent.getStringExtra(EXTRA_TASK_ID)?.let(vm::openTaskEditor)
            ACTION_OPEN_TASKS -> vm.openTasksTab(intent.getStringExtra(EXTRA_LIST_ID))
            ACTION_OPEN_HABITS -> vm.openHabitsTab()
        }
    }

    companion object {
        const val ACTION_EDIT_TASK = "com.ayush8311.habit.EDIT_TASK"
        const val ACTION_OPEN_TASKS = "com.ayush8311.habit.OPEN_TASKS"
        const val ACTION_OPEN_HABITS = "com.ayush8311.habit.OPEN_HABITS"
    }
}
