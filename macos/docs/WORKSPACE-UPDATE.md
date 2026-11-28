# macOS workspace update

## Run locally

From the repository root, run:

```sh
cd macos
./scripts/test.sh
./scripts/build-app.sh
open build/MINK.app
```

SwiftPM can run the tests with `./scripts/test.sh --disable-sandbox` when an outer sandbox blocks SwiftPM from creating its own. The app still supports macOS 14. Native panel glass uses macOS 26 when available and AppKit popover material on macOS 14 and 15.

The panel and the full window share SQLite snapshots, calendar selection, list expansion, application preferences, and the shortcut registry. Each retains its page independently. `mink://open/calendar` routes to Tasks & Calendar, and `mink://open/insights` routes to Habits. Use **Show Calendar** when you want the calendar next to the lists. A calendar requires 490 points for its seven-day grid and 240 points for lists, plus spacing. A narrow workspace shows the lists by themselves.

## Default shortcuts

| Scope | Action | Shortcut |
| --- | --- | --- |
| Global | Toggle panel | ⌥Space |
| Navigation | Today | ⌘1 |
| Navigation | Tasks & Calendar | ⌘2 |
| Navigation | Habits | ⌘3 |
| Navigation | Settings | ⌘, |
| Navigation | Account | ⌘5 |
| Settings | General | ⌥⌘1 |
| Settings | Appearance | ⌥⌘2 |
| Settings | Notifications | ⌥⌘3 |
| Settings | Layout | ⌥⌘4 |
| Settings | Keyboard Shortcuts | ⌥⌘5 |
| Settings | Sync & Account | ⌥⌘6 |
| Settings | About | ⌥⌘7 |
| Tasks | New task | ⌘T |
| Tasks | Quick Add Task | ⌘N |
| Habits | New habit | ⇧⌘N |
| Calendar | Jump to today | ⇧⌘T |
| Sync | Sync now | ⌘R |

The panel continues to support Escape and ⌘W to dismiss, ⌘Q to quit, and ⌘Z to undo a task deletion when the text editor does not have focus. The full window keeps standard AppKit actions for editing, closing, minimizing, quitting, hiding, full screen, and sidebar visibility.

## Persistence and sync

- SQLite and Room version 2 add nullable `task_lists.color`. Existing rows retain all data and display a neutral color until edited. Android and web preserve incoming list colors in their data models.
- Apply `20261125120000_task_list_color.sql` before syncing colors to a deployment. The migration adds a nullable hex color to the existing account-scoped table.
- Apply `20261125120100_reminder_settings.sql` before syncing per-item reminders. It extends the key constraint on the existing RLS-protected `user_settings` table. Defaults use `notifyNewTasks` and `notifyNewHabits`. Per-item keys use `reminder.task.<sha256>` or `reminder.habit.<sha256>`, hashing the UTF-8 item ID. Values contain an enabled flag, an array of stable reminder IDs and timing rules, and an optional local habit time.
- Relative task reminders use local event time. Minute and hour offsets are elapsed time. One day before uses the prior local calendar day. Absolute reminders represent an epoch instant. Habits use local recurring clock times and skip completed occurrences. macOS reconciles pending notifications when data changes, on launch, on wake, on time-zone changes, and when MINK becomes active.
- The native scheduler prioritizes the earliest 60 pending requests and plans up to 14 days of habit occurrences. The app needs to run periodically to refill that window. Android uses a single inexact alarm and rechecks the database before posting. Web delivers reminders while MINK is open and the browser supports notifications. Each device has its own permission. Reminder configuration and defaults can be edited on macOS.
- The task model supports one-off due dates. Recurring task records are outside the current shared task contract.

## Manual verification

Exercise panel rendering against different wallpapers and displays in light and dark modes, including 0%, 40%, and 100% glass. Try live resize around the calendar threshold and drag timed tasks among days and lists. Verify VoiceOver focus, system accent changes, Reduce Motion, Reduce Transparency, permission denial and restoration, and native notification delivery while MINK is in the foreground and background. Use a test account and a migrated test deployment for end-to-end platform sync.

The workspace update was checked with 65 macOS tests, 58 Android JVM tests, and 113 web tests. The ad-hoc-signed macOS release and the web production build succeeded. The macOS app launched through Launch Services with sync disabled and an isolated fixture containing 80 tasks and 12 habits. Window captures in `build/screenshots/` cover expanded lists, the month calendar, Habits, Appearance, a preselected composer date, and panel states in light and dark at 0%, 40%, and 100% glass.

The fixture did not exercise live hosted Supabase, permission changes, physical drag gestures, VoiceOver, or display and wallpaper changes. Those remain manual checks. Neither Supabase migration was applied to a deployment.

In the existing synthetic 800-task performance fixture, the baseline SQLite snapshot took 4.78 ms and the updated snapshot took 4.62 ms. The fake-server no-change sync changed from 21.0 ms to 21.5 ms. These are individual local measurements. Interactive frame pacing still needs profiling.

Both new SQL migrations passed in a temporary PostgreSQL 14 fixture with stubbed Supabase auth. The fixture adapted the pre-existing task foreign-key syntax for PostgreSQL 14. The original migration remains unchanged. The check preserved a legacy list, exercised a legacy-shaped upsert, wrote reminder settings, and verified a second account could read neither record.
