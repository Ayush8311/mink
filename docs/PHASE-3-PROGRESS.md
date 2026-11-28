# Phase 3 progress

## Baseline

- Checkout `feature/phase-3` started clean at `4809e91`. Corrected the obsolete checkout path in `AGENTS.md`.
- Swift 6 package targets macOS 14. SwiftUI and AppKit share an observable application model backed by the SQLite store actor. Store changes drive reloads, notifications and the sync outbox. The development bundle uses isolated local-only data.
- Existing task context menus, a transient single-operation Undo toast, task drag payloads, and Carbon shortcut registration provide starting points for 3A.
- Existing sync treats tombstones as permanent across clients. Same-ID undo after a deletion reaches another device requires a backward-compatible design. Do not relax this rule in the macOS client alone.
- Baseline: 66 tests in 10 suites passed using `macos/scripts/test.sh`. The release packaging workflow encountered a denied nested SwiftPM sandbox and an obsolete release module cache containing the pre-move checkout path. Use a fresh scratch directory and pass `--disable-sandbox` to SwiftPM inside the existing outer workspace sandbox.
- No schema changes in this checkpoint.

## 3A in progress

- Added transactional task completion, list movement, priority changes and scheduling with one history entry per successful write. Undo and Redo share a 50-entry session history across both interfaces. Replay checks live task values and destination lists before writing any task in the group. Standard text editing uses the native editor's undo manager. Account changes clear the history and selection.
- Added task card selection and a bulk action menu. Selected task drags can move a group between lists or assign a date in Month view. A timed Week or Day drop uses the dragged task as the anchor and preserves relative wall-clock offsets. Mixed schedules are rejected for timed drops with guidance to use Month view. Added a task duplication action that opens an editable creation form with schedule and reminders copied.
- Verification: `macos/scripts/test.sh --disable-sandbox` passed 69 tests in 10 suites, including ordered Undo and Redo, atomic validation, stale replay rejection and an anchored move across midnight. Packaged and verified the ad-hoc signature of the MINK Dev release bundle on macOS 26.6.2 using a fresh scratch directory.
- Visual verification is pending. The direct isolated snapshot launch aborted, and LaunchServices returned `kLSNoExecutableErr` despite the signed executable being present. To verify in a normal desktop session, open `macos/build/dev/MINK Dev.app`, open Tasks & Calendar, create two disposable tasks, then try Command-click, Shift-click, moving them between lists, dropping them into Month and Week, and replaying with Command-Z and Shift-Command-Z. Verify that task completion controls leave selection unchanged and that Command-Z in a text field affects its text. Repeat in both panel sizes.
- Next: finish 3A. Extend selection beyond task cards, verify keyboard selection and drag previews interactively, add transaction-backed bulk deletion and notification controls, extend Undo and Redo to task creation and editing and list and habit operations, complete duplication and contextual menus, then rerun the Dev build, tests and visual checks.
- Existing task-deletion and list-reordering toast actions still use legacy one-shot history. Stable identity restoration across synchronized tombstones is unresolved. No claim of full 3A acceptance.
- Milestones 3B through 3F are pending.

### Second 3A checkpoint

- Checkpoint `06b1f63` is on `origin/feature/phase-3`.
- Expanded task history to cover creation, editing, deletion and bulk reminder configuration. Local-only restores preserve IDs. Devices with sync configured restore deleted tasks as copies because the existing tombstone contract is permanent, and session task history follows replacements.
- Added habit edits, habit check-ins and task-list ordering to session history. Added selection in Today and calendar grids, confirmed bulk deletion, native task-list context menus and editable habit duplication. Habit duplication requires a unique name before the copy is saved.
- Tests now include reminder history, stable local restoration, and check-in conflict handling. All 72 tests in 10 suites passed. The Dev release bundle built and passed strict signature verification. The snapshot helper now selects the Dev bundle on this branch and reports failed launches.
- Remaining 3A work includes reversible list and habit creation, robust native keyboard scope and context-selection verification, and visual checks.

### 3A interaction checkpoint

- Added local-only Undo and Redo for task-list creation and deletion, including cascading task relationships, and for habit creation. List renaming and colour edits are reversible in both configurations. Synced list creation/deletion and habit creation still follow permanent tombstone semantics.
- Added contextual-click selection, keyboard range navigation, session-scoped Select Tasks, and date-specific habit cell actions. Interaction behavior is compiled and remains pending desktop verification.
- All 74 tests in 10 suites passed. New coverage verifies list-cascade replay and rejection of a conflicting edit received from a second fake-sync device. The Dev release bundle built and passed strict signature verification.
- Remaining acceptance gaps: interactive keyboard and drag verification, mixed-group timed placement previews, and stable synced restoration for list and habit lifetime operations. Group timed drops with mixed schedules are rejected safely. Retest native controls in the signed Dev bundle when the graphical session is available.
- Next milestone after this checkpoint: 3B. Start with a local parser and ranked search tests, then wire the floating command palette and capture composer into Shell and the shortcut registry.

## 3B quick capture checkpoint

- Added deterministic local parsing with UTF-16 recognition ranges. Invalid or ambiguous text stays in the original draft. Parsed dates, lists, priority, reminders, calendar duration and estimated effort feed editable composer controls. Manual edits take precedence.
- Added independent task timing metadata stored through the existing account-scoped per-key settings transport. Its keys fit the existing server constraint. Older task writes preserve the metadata. No hosted schema change is required.
- The floating command palette and capture windows are wired to Shell and the Carbon shortcut registry. Task, habit, navigation, settings and calendar commands are included. Focus actions and Apple Calendar event search depend on later milestones.
- Automated checks passed: 81 Swift tests in 12 suites, 113 web tests, the web build and distribution verification, and 58 Android debug unit tests, lint and assembly. The Swift suite covers result rankings and timing synchronization with an older-style task write. The signed MINK Dev release bundle built after restarting a compile invalidated by an in-flight source edit.
- Shortcut mapping: Command-K opens the local palette. Command-T opens contextual capture. Global defaults are Control-Option-Command-K and Control-Option-Command-T, with Shift added in MINK Dev to avoid competing with the stable profile. Both global bindings can be recorded, cleared or reset in Settings. They work while the app is running.
- Desktop verification pending: in MINK Dev test Command-K, Up/Down, Return, Escape, Command-T with a selected calendar date, and the global bindings from another app with both MINK interfaces closed. Confirm focus returns on dismissal. Try `Study SQL tomorrow at 6pm !high` and change the date manually before saving. Verify registration errors by assigning an occupied binding.
- Next: begin 3C with parent-scoped checklist persistence and opt-in EventKit integration.

## 3C task and calendar checkpoint

- Added one-level subtasks to the shared composer, task progress labels and native task menus. Checklists use a parent-scoped settings key with stable child IDs, order and timestamps. A parent deletion hides the checklist and Undo restores it. Older task writes preserve the checklist. A concurrent edit to the same checklist uses per-parent last-writer-wins reconciliation.
- Added opt-in EventKit access and device-local event projections for Month, Week, Day, Today and palette search. Added explicit export with one-time and linked modes. Linked events update only on confirmation, and unlinking leaves the Apple Calendar event in place.
- Calendar settings now cover authorization, visible calendars, export defaults, weekday start, time display, snapping and the live marker. Habit weeks remain Monday-first.
- The Dev release bundle built and passed strict signature verification. Verified the Calendar entitlement and full-access usage description in the packaged app.

- C verification: 88 Swift tests in 14 suites, 113 web tests and the Android unit/lint/debug assembly workflow passed. Calendar fixtures cover DST bounds, multi-day and recurring occurrence identity, overlaps, snapping and week independence. Checklist fixtures cover offline writes, parent state, history, deletion/restoration and fake account sync.
- No schema changes were needed. Calendar projections are memory-only. Calendar selections and link identifiers are stored in the Dev bundle’s local preferences. EventKit access follows the macOS 14 full-access API and the bundle carries the Calendar usage description and entitlement.
- Desktop checks still pending. In MINK Dev, enable Calendar from Settings using a disposable calendar containing a timed event, all-day event and recurring event. Compare Month, Week, Day and Today. Hide its source, revoke access in System Settings, and confirm events are cleared. Export a scheduled disposable MINK task once, then link a different task. Update its date, confirm an explicit linked update, delete that exported event externally, then verify Update reports it missing. Unlink and verify the calendar retains any existing event. No automated run requested Calendar permission or read personal events.
- Next: 3D focus lifecycle, session history, menu bar, mini-timer and panel preferences. The configurable Today Up Next and timeline modules remain part of 3E.

## 3D focus and native integration checkpoint

- The shared FocusManager uses a monotonic anchor while running. It persists active state and pending history writes per device and account. Countdown recovery caps elapsed time at the configured interval. A stopwatch wall-clock gap over two hours or one that runs backward requires review. Completed sessions use immutable IDs, and overlapping work intervals count once in aggregate totals.
- Today, task menus, the palette, menu bar and mini-timer share the timer. Break transitions remain manual. Task list attribution is captured when a session starts. Focus history synchronizes through the account-scoped settings transport while the active timer stays on this Mac.
- Added panel pinning, left/right edge, configurable dismissal, displays, Spaces, dwell activation, page restoration and animation controls. Compact and Expanded remain fixed. A neighboring display at the chosen edge uses a fade to avoid sliding onto it. Menu bar defaults remain icon-only when enabled, with timer takeover enabled.
- All 93 Swift tests in 15 suites passed, including restart, overlap, idempotent sync and screen geometry. The signed Dev release bundle built. All 113 web tests and the Android unit/lint/debug assembly workflow passed.
- Native checks pending. In Dev, start a one-minute Pomodoro, close both MINK surfaces and check the menu and mini timer. Pause, sleep/wake with both sleep options, then restart after expiry and confirm one saved session and a manual break. Verify both edges, pinning versus outside clicks, dwell from two displays, display disconnection, Spaces and Reduce Motion.
- Next: 3E habit exceptions, heatmap and Today modules.

## 3E habits and Today checkpoint

- Skip and pause periods are stored separately from check-ins. Pause begins on the selected habit’s current civil day and ends at the start of its resume date. Both exception states are neutral in rates and streaks. Historical check-ins take precedence, and unavailable days never enter the denominator.
- Habit cells, Today, the habit editor and the palette expose occurrence actions. The yearly heatmap reads the shared statistics, supports leap years and rolling 365 days, and offers per-habit filters, daily details and a jump back to tracking.
- Today uses independent Compact, Expanded and full-window layouts. All eight default modules are enabled and Daily Timeline is hidden. Layouts can be reordered with dragging or keyboard-accessible controls. Up to three priorities are stored per civil date and synchronized through existing settings. Reset applies only to the selected layout.
- Android and web reminder scheduling now honor synced exceptions. Web storage retains the approved Phase 3 sidecars. The macOS-specific feature interfaces stay on macOS.
- All 98 Swift tests in 16 suites passed, including neutral streaks, year boundaries, leap years, reminder cancellation, priority limits and fake sync. The signed Dev release bundle built. All 115 web tests, web package verification and the Android unit/lint/debug assembly workflow passed.
- Native visual checks remain pending. In Dev, skip a disposable habit with a note, pause it through tomorrow, inspect the heatmap and verify Undo. In Today, reorder and hide modules in Compact, switch to Expanded to check independence, set and reorder three priorities, and confirm a fourth cannot be saved.
- Next: 3F Settings navigation/search, native notification actions and snooze, onboarding and final regression verification.

## 3F Settings and verification checkpoint

- Added shared Settings search, category navigation, control deep links, presentation and task defaults, independent habit periods, startup preferences and locally dismissible feature guides.
- Native reminders surface account-scoped Complete, Open and Snooze actions. Completion uses the existing transaction and Undo pipelines. Snooze has a durable device-local queue, validates live targets and preserves the task or habit’s original schedule.
- Added preview and confirmation for mixed/all-day task group drops, plus a regression fixture for older SQLite data.
- Final verification passed for 103 Swift tests in 17 suites, 115 web tests, web build and distribution checks, and the Android unit/lint/debug assembly workflow. The arm64 Dev bundle passed strict ad-hoc signature and Info.plist validation. The upgrade fixture preserved database IDs, check-ins, task status and reminders.
- Final synthetic profile with 120 habits, 8,100 check-ins and 800 tasks measured a 4.76 ms snapshot and 23.20 ms for week and streak calculations. A fixture with 120 habits and exceptions took 106.50 ms to calculate a year off the UI actor. The core 800-item ranking fixture took 19.02 ms.
- The latest snapshot run aborted and LaunchServices returned `kLSNoExecutableErr` with the signed executable present. Screenshots, VoiceOver, live permission and notification delivery, global keys from another app, sleep/wake, Spaces and multi-display acceptance remain unverified. Use the [verification report](PHASE-3-VERIFICATION.md) for exact desktop steps. No second setup audit is needed.
- Remaining functional constraints include the permanent synchronized tombstone identity policy for lists, English relative capture vocabulary, and existing clients treating the new macOS feature records as opaque data.

### Final history compatibility follow-up

- Enabled undo and redo of habit creation when sync is configured. Redo uses a replacement ID consistent with permanent tombstones and retains reminders. Later session entries follow the replacement.
- Crash diagnostics confirm the snapshot failure happens inside AppKit’s application registration before MINK’s delegate runs. The failure occurred at multiple checkpoints.
- The follow-up passed 104 Swift tests in 17 suites. The final Dev bundle uses the same isolated build and signing workflow.
