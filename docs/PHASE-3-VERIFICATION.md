# Phase 3 implementation and verification

Phase 3 builds from the existing macOS 14+ SwiftUI and AppKit application. The isolated development bundle is **MINK Dev**. It uses the `mink-dev` URL scheme, an independent preference domain, and the **MINK Dev** Application Support directory. Use disposable fixtures for the desktop checks below.

## Milestones

| Milestone | Changes in the phase branch | Main implementation |
| --- | --- | --- |
| 3A | Shared Undo and Redo, contextual menus, selection, transactional bulk actions and dragging, task and habit duplication | [AppModel](../macos/Sources/MINK/App/AppModel.swift), [MinkStore](../macos/Sources/MINKCore/Store/MinkStore.swift), [TaskSelectionRegion](../macos/Sources/MINK/Features/Tasks/TaskSelectionRegion.swift), [BulkCalendarDropView](../macos/Sources/MINK/Features/Tasks/BulkCalendarDropView.swift) |
| 3B | Floating palette and contextual capture, local ranked search, deterministic input recognition, editable attributes and separate timing values | [CommandPalette](../macos/Sources/MINK/Features/Commands/CommandPalette.swift), [CommandWindows](../macos/Sources/MINK/Features/Commands/CommandWindows.swift), [TaskCapture](../macos/Sources/MINKCore/Domain/TaskCapture.swift) |
| 3C | One-level checklists, EventKit displays, reviewable export and linking, calendar preferences and current-time marker | [Subtask](../macos/Sources/MINKCore/Domain/Subtask.swift), [AppleCalendar](../macos/Sources/MINK/Platform/Calendar/AppleCalendar.swift), [CalendarExportView](../macos/Sources/MINK/Features/Calendar/CalendarExportView.swift) |
| 3D | Pomodoro and stopwatch, shared focus history, mini-timer, menu bar and configurable fixed-width panel | [FocusManager](../macos/Sources/MINK/Features/Focus/FocusManager.swift), [Focus](../macos/Sources/MINKCore/Domain/Focus.swift), [PanelController](../macos/Sources/MINK/Platform/Panel/PanelController.swift), [StatusItemController](../macos/Sources/MINK/Platform/MenuBar/StatusItemController.swift) |
| 3E | Neutral habit exceptions, yearly heatmap, independently configurable Today layouts and three daily priorities | [HabitOccurrences](../macos/Sources/MINKCore/Domain/HabitOccurrences.swift), [HabitHeatmap](../macos/Sources/MINKCore/Domain/HabitHeatmap.swift), [TodayDashboardView](../macos/Sources/MINK/Features/Today/TodayDashboardView.swift) |
| 3F | Searchable Settings, creation and presentation defaults, onboarding, native notification actions and snooze, upgrade and regression coverage | [SettingsView](../macos/Sources/MINK/Features/Settings/SettingsView.swift), [SettingsIndex](../macos/Sources/MINK/Features/Settings/SettingsIndex.swift), [NotificationScheduler](../macos/Sources/MINK/Platform/Notifications/NotificationScheduler.swift), [Phase3RegressionTests](../macos/Tests/MINKCoreTests/Phase3RegressionTests.swift) |

### Interaction and capture

The panel and full window share a bounded, 50-entry session history. Mutation commands use the SQLite store actor. Group changes validate all rows and write in one transaction. Replay compares expected domain and reminder state against the store before stamping new writes for synchronization. Undo banners expire independently of the history. Account switches clear selection and history. Text editors retain AppKit’s native undo manager.

Task restoration retains identity in local-only profiles. When sync is configured, restoring a permanent task tombstone creates a replacement ID and remaps session history and the device-local Calendar link. List lifetime operations and habit creation preserve IDs in local-only profiles. Redo of synchronized habit creation uses a replacement ID and retains reminders. The existing permanent tombstone contract governs synchronized list lifetime operations.

Command-click toggles items, Shift-click extends from an anchor, Command-A selects the active visible scope and Escape clears. Completion controls act independently. List moves preserve schedules and reminder configuration. Month assigns the target date while preserving clock times. A timed Week or Day group uses the dragged task as its anchor. Mixed groups and all-day group drops show the exact destinations and require confirmation. A preview becomes invalid when a source schedule changes before confirmation.

The palette ranks exact title matches ahead of prefixes, substrings, metadata and fuzzy word matches. Its session recents clear with the account. Search works from current local snapshots. Settings search and palette entries share one index.

| Shortcut | Default |
| --- | --- |
| Undo / Redo | Command-Z / Shift-Command-Z |
| Local command palette | Command-K |
| Contextual task creation | Command-T |
| Global palette / capture | Control-Option-Command-K / Control-Option-Command-T |
| Global palette / capture in MINK Dev | Add Shift to each global binding |
| Panel pin | Shift-Command-P |
| Active task selection | Command-A |

The Carbon bindings require a running MINK process. Settings records conflicts and registration errors, and supports clearing or restoring bindings. The capture composer accepts local calendar dates, today/tomorrow, English weekdays, localized named months, explicit 12-hour and 24-hour times, ranges, effort, quoted list names, priority and supported reminder offsets. It previews the cleaned title and recognized tokens. Manual fields take precedence. Ambiguous or unfamiliar text stays in the draft. A relative reminder needs a scheduled time. Calendar duration and estimated effort remain independent.

### Tasks, Apple Calendar and focus

A checklist is a parent-scoped collection of stable child IDs, titles, order and timestamps. Parent completion remains explicit. Duplication creates new child IDs and starts each copy incomplete. A tombstoned parent hides its checklist until restoration.

The Apple Calendar switch requests full EventKit access when the user enables it. The bundle includes the macOS Calendar entitlement and usage description. Selected events are held in memory for bounded date ranges. They are read-only in MINK, and have source labels and their own visual treatment. Calendar selections and event identifiers are device-local. MINK exports a task through a review form. Linked updates require explicit confirmation. A missing external event prompts the user to unlink, and unlinking keeps any existing event in Calendar. Opening an event uses the system Calendar URL with an app-opening fallback. [Apple EventKit authorization](https://developer.apple.com/documentation/eventkit/accessing-the-event-store)

Focus uses a monotonic anchor while the process is alive. The active timer and pending history writes persist by account on this device. A restarted countdown is capped at its configured length. A stopwatch gap over two hours or a backward wall-clock movement requires review. A saved session uses a stable ID and records active intervals with task and original list attribution. Breaks and pauses contribute zero. Aggregate totals count the union of overlapping intervals. Transitions are manual. Today, the palette, the menu bar and the mini-timer share one manager.

### Habits, Today and native preferences

A skip applies to one eligible civil day. A pause starts inclusively and resumes at the beginning of its resume date. Existing check-ins take precedence. Skips and paused occurrences leave rates and streaks unchanged. Yearly activity uses Monday-first week columns and real calendar days, including February 29. The rolling mode covers today and its preceding 364 civil days. Individual cells expose skipped and paused states, and daily details can reopen tracking on the selected date.

Today starts with Daily Progress, Up Next, Top Priorities, Today’s Tasks, Today’s Habits, Focus, Overdue Tasks and Apple Calendar. Daily Timeline starts hidden. Compact uses a single column. Expanded and the full window can display adjacent task and habit modules side by side. Module order and visibility are independent per layout. The maximum three priorities belong to the selected civil date. Layout resets apply to the selected layout.

Fresh panel preferences use the left edge, pinning, the last page and the active app’s display. Display lookup falls back to the pointer and then the primary display. The fixed sizes and per-page choices remain in use. Hover activation starts off. An adjacent display can use a fade at the configured edge. System Reduce Motion takes precedence. When the optional menu bar item is visible, the default appearance is icon-only and an active timer takes over unless disabled.

Settings includes General, Appearance, Panel & Window, Today Dashboard, Tasks, Calendar, Habits, Focus, Notifications, Menu Bar, Keyboard Shortcuts, Account & Sync, Layout, Advanced and About. Compact uses a category list and detail navigation. Wider layouts use a sidebar. Search results can jump to and highlight a control. Advanced has contextual guide replay. The separate Account page remains available.

### Persistence and compatibility

The existing SQLite schema and account-owned `user_settings` transport hold Phase 3 records as narrowly scoped keys for task timing, checklists, focus sessions, habit exceptions and daily priorities. These keys fit the existing hosted key constraint. Checklists and habit exceptions reconcile per parent or habit. Focus sessions reconcile by immutable individual session ID. Old-style task writes leave the sidecars intact. Web storage preserves the recognized sidecars, and Android and web reminder scheduling use synced habit exceptions. The new checklist, dashboard, focus and habit-exception interfaces are macOS features.

The active timer, snooze queue, Calendar access and links, window and dashboard preferences, shortcuts and presentation settings are device-local. Notification actions revalidate the current account. Snoozing creates a separate 5-, 15-, 30- or 60-minute delivery, with a 15-minute default. Completing, deleting, skipping or pausing an item invalidates pending snoozes for it. The per-item reminder configuration and default-off behavior stay in place.

## Verification workflow

From the Phase 3 checkout, build and open the isolated bundle in a regular macOS desktop session.

```sh
cd macos
./scripts/test.sh
MINK_PROFILE=dev MINK_SCRATCH_DIR="$(mktemp -d)" ./scripts/build-app.sh
open "build/dev/MINK Dev.app"
```

From the repository root, the web checks are `npm ci`, `npm test`, `npm run build` and `npm run verify`. In `android-native/`, use JDK 21 and Android SDK 36 for `./gradlew testDebugUnitTest lintDebug assembleDebug`. Tests use SQLite fixtures and the fake sync server. The hosted database remains outside the verification workflow.

The nested SwiftPM sandbox was unavailable in the tool shell. Tests used `./scripts/test.sh --disable-sandbox`; release packaging used a temporary Swift wrapper that passed the same flag to `swift build`, inside the existing workspace sandbox. A fresh SwiftPM scratch directory removed a release module cache from the old checkout path.

### Automated results and synthetic performance

The final signed arm64 MINK Dev release build and strict signature verification passed on macOS 26.6.2. Swift ran 104 tests in 17 suites. The web ran 115 tests and passed build and distribution verification. Android ran 58 debug unit tests and passed lint and debug assembly. The Swift suite includes a version-1-shaped SQLite fixture and fake-server synchronization, account isolation, conflicts and repeat notification actions.

The baseline 10× fixture measured a 4.71 ms snapshot and 23.37 ms for week and streak statistics. The final run measured 4.88 ms and 23.69 ms on 120 habits, 8,100 check-ins and 800 tasks. The new yearly-heatmap fixture took 109.50 ms across 120 habits and exceptions, and the 800-item core ranking fixture took 8.64 ms. These single-run timings cover model work. Panel animation, hotkey latency and on-screen rendering still need desktop profiling.

### Desktop acceptance checklist

1. Open the Dev app, use Compact and Expanded on each main page and open the full window at its minimum size. Exercise both panel edges, close chevrons, pinning, outside clicks, colour and date pickers, display disconnection, Spaces, dwell, and Reduce Motion.
2. In a disposable task list and the calendar, select across cards and dates, drag groups, inspect a mixed preview, cancel it, and replay several changes with Undo and Redo. Use Command-Z and Command-A inside a text field. Verify task and subtask completion independently.
3. Close both MINK surfaces while keeping the process running. From another app use the Dev global bindings. Verify palette navigation with arrows, Return and Escape, then confirm previous focus returns. Capture an ambiguous date and a recognized time, manually change the chosen date, and verify the persisted task.
4. Use a disposable Apple calendar to exercise opt-in, denial, revocation, calendar visibility, read-only event details and Calendar opens. Verify all-day, overlapping, recurring and multi-day events in each calendar mode, Today and the palette. Export one task, link a second, update it explicitly and then remove its event externally to verify the missing-event path.
5. Start a one-minute Pomodoro with both main surfaces closed. Compare the menu bar and mini-timer. Exercise pause, sleep and wake with each sleep preference, countdown completion after restart, stopwatch save and one completed history record. Verify a break needs an explicit start.
6. Skip a habit with a note, pause it through tomorrow, undo both, and inspect individual and overall heatmaps. Reorder Today in Compact and verify Expanded and the full window retain their own layouts. Select three priorities and check the next day starts with its own set.
7. Use notifications in Dev with one disposable timed task and habit. Test all snooze durations, completion, repeated delivery, task deletion, habit skip/pause, opening the target and permissions. Check the due times and original reminder choices remain intact.
8. Inspect Settings navigation, search and resets with VoiceOver, Reduce Motion and Reduce Transparency. Test light and dark appearances and glass at 0%, 40%, 100% and an intermediate value. Capture only the Dev app window.

The direct snapshot launch aborted in AppKit application registration before MINK’s delegate ran, and LaunchServices returned `kLSNoExecutableErr` for the signed bundle. Interactive, screenshot, multi-display, hardware sleep and actual system notification delivery checks remain open. The progress log records automated results and checkpoints. [Phase 3 progress](PHASE-3-PROGRESS.md)
