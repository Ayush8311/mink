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
