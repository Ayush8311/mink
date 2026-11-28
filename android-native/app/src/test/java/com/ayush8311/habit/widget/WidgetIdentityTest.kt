package com.ayush8311.habit.widget

import android.app.Application
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProviderInfo
import android.content.ComponentName
import com.ayush8311.habit.testing.appContext
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import java.io.File

/**
 * A widget's type is fixed by the receiver it was placed with. Regression for Tasks
 * widgets turning into Habits widgets: refreshes must target each type's own ids.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class WidgetIdentityTest {
    private val context = appContext()

    private fun place(id: Int, receiver: Class<*>) {
        val info = AppWidgetProviderInfo().apply { provider = ComponentName(context, receiver) }
        shadowOf(AppWidgetManager.getInstance(context)).addBoundWidget(id, info)
    }

    @Test
    fun `each widget type is refreshed only through its own ids`() {
        assertFalse(WidgetRefresher.hasWidgets(context))
        place(11, TaskWidgetReceiver::class.java)
        place(12, HabitWidgetReceiver::class.java)
        place(13, TaskWidgetReceiver::class.java)
        place(14, HabitWidgetReceiver::class.java)

        assertArrayEquals(intArrayOf(11, 13), WidgetRefresher.widgetIds(context, TaskWidgetReceiver::class.java).sortedArray())
        assertArrayEquals(intArrayOf(12, 14), WidgetRefresher.widgetIds(context, HabitWidgetReceiver::class.java).sortedArray())
        assertTrue(WidgetRefresher.hasWidgets(context))
    }

    @Test
    fun `the two widget types stay distinct classes, also after R8`() {
        // Glance keys widget types by class name; merged classes would share one.
        assertNotEquals(TaskWidget::class.java.name, HabitWidget::class.java.name)
        assertNotEquals(TaskWidgetReceiver().glanceAppWidget.javaClass, HabitWidgetReceiver().glanceAppWidget.javaClass)
        // The release/staging builds are minified: the keep rule must stay.
        val rules = File("proguard-rules.pro").readText()
        assertTrue(rules.contains("-keep class * extends androidx.glance.appwidget.GlanceAppWidget "))
    }
}
