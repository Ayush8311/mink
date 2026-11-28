# Home-screen widgets (Android)

Two widgets, real Android AppWidgets rendered with Jetpack Glance
(`android-native/.../widget/`). They read the same Room tables as the app, through
the same repository, so they work offline, draw without opening the app, and can
never disagree with it.

| Widget | Shows | Taps |
|---|---|---|
| **Tasks** | Pending tasks due today from every list (default), or the pending tasks of one list | circle → complete the task · task → small sheet: *Edit in mink*, *Hide from this widget*, *Done* · **+** → quick add (into that list, or due today) · title → open the Tasks page |
| **Habits** | Today's progress bar (the same figures as the Habit page ring: only habits scheduled and started today count) and every habit with today's check-in | habit → check off / un-check for today · progress bar → open the Habit page |

Launchers only deliver taps to widgets (swipes and long presses go to the launcher),
so the app's swipe actions are taps here.

## Adding one

Long-press an empty spot on the home screen → **Widgets** → **mink** → drag *Tasks*
or *Habits* onto the screen. Settings → Widgets in the app also offers "Add a tasks
widget" / "Add a habits widget" (Android 8+ launchers that support pinning).

The Tasks widget shows Today unless set otherwise. Its settings may open when it is
added; on Android 12+ the launcher may skip them, since they are optional.
To change it later, long-press the widget → its settings (pencil / "Reconfigure",
depending on the launcher): pick **Today** or a list, and **Show N hidden tasks
again** to undo "Hide from this widget". Both widgets resize freely (min. 180×110 dp).

## How they stay current

- While a widget session is alive it **follows Room Flows** (configuration, lists,
  tasks, per-widget hidden tasks, settings; habits, check-ins, settings), so a change
  made in the app, by a sync or from another widget appears within a moment.
- Every repository change also asks the `WidgetRefresher` to redraw (debounced
  250 ms), which restarts a session the system ended. It redraws each type through
  its own receiver's ids (`AppWidgetManager.getAppWidgetIds` for `TaskWidgetReceiver`
  or `HabitWidgetReceiver`), so a widget's type is fixed by the receiver it was placed
  with and never by the page open in the app.
- After a sync that changed data, on sign-in/sign-out, and once a day just after
  midnight (`DayChangeReceiver`, an inexact alarm; also on time-zone or clock changes
  and after boot), because "today" changes. The midnight alarm is re-armed on every
  app start, so a force-stop (which cancels alarms) can't leave widgets on yesterday.
- Colours follow Settings → Appearance (System follows the phone's dark mode).

What each widget shows is computed by `WidgetRules` (unit-tested in
`WidgetRulesTest`, including live updates through Room).

## Notes

- **Picker previews.** The widget picker shows a static sample of each widget
  (`res/layout/widget_tasks_preview.xml`, `widget_habits_preview.xml`, in the app's light
  and dark colours), drawn by the launcher without starting the app. Android 11 and
  older use the vector images `widget_preview_tasks` / `widget_preview_habits` instead.
- **Completing from the widget.** Tapping a task's circle saves the completion at once;
  the row then shows ticked and struck through for about 1.4 s before it leaves
  (`FinishingTasks` in `Widgets.kt`). That state lives in memory only, so after a
  force-stop or reboot a completed task is simply gone, never stuck or back to pending.
  A second tap on the same row does nothing.

- Hiding a task from a widget hides it from that widget instance only; the task is
  untouched. Removing a widget deletes its configuration and hidden list.
- A Tasks widget set to a list that was deleted (or belongs to an account that
  signed out) falls back to Today.
- Widget configuration is device-local and never synced: launcher widget ids mean
  nothing on another device.
- Signing out removes the device copy, so widgets show an empty state until data
  exists again.

## Troubleshooting

| Symptom | Cause / fix |
|---|---|
| Widget not in the picker | The app was never opened since install (some launchers), or it's the `debug` / `staging` build (each has its own widgets, labelled with that build's name). |
| Widget shows old data after an app update | The launcher keeps the last drawing until the first redraw; any change in the app, or the midnight refresh, redraws it. Opening the app triggers a sync and a refresh. |
| A task is due today but not in the widget | It's hidden from that widget (its settings → Show hidden tasks again), or the widget is set to a list. |
| A Tasks widget turned into a Habits widget after opening the app (2.0 pre-release) | R8 had merged `TaskWidget` and `HabitWidget` into one class, and Glance tells widget types apart by class name. Fixed by keep rules in `proguard-rules.pro` and per-receiver refreshes; `scripts/check-widget-classes.sh <mapping.txt>` (run by CI on release builds) fails if the classes are ever merged or renamed again. |
