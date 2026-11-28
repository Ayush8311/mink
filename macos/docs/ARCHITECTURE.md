# MINK for macOS: audit and architecture (Phase 1)

For the newer workspace, appearance, shortcut, and reminder contracts, see [macOS workspace update](WORKSPACE-UPDATE.md).

Audited 2026-11-09 against branch `mink-2.0` (web `src/`, native Android
`android-native/`, `supabase/`, `docs/`). The macOS app lives entirely in `macos/`
and changes nothing outside it.

## 1. What exists

| Client | Storage | Sync code |
|---|---|---|
| Web (React + Vite) | LocalStorage (`habit.state.v1`) + sync bookkeeping (`mink.sync.v1`) | `src/data/syncModel.js` (pure), `src/data/sync.js` (supabase-js) |
| Android 2.0 (Kotlin, Compose, Room) | Room `mink.db`, one row per record with `updatedAt`, `deleted`, `dirty` | `data/sync/SyncEngine.kt`, minimal `SupabaseApi.kt` (OkHttp, no SDK) |
| Backend | Supabase Postgres, one migration `20261024120000_mink_sync.sql` | triggers `mink_lww_guard`, `mink_lww_tombstone_guard`, RLS |

### Schema (server)

| Table | Key | Columns | Tombstone |
|---|---|---|---|
| `habits` | `(user_id, id)` | name ≤200, icon ≤32, emoji ≤32, color ≤16, created_on `YYYY-MM-DD`, schedule `smallint[]` (0=Sun…6, null = every day), position double | `deleted` |
| `habit_completions` | `(user_id, habit_id, day)` | done bool (false = un-check) | none |
| `task_lists` | `(user_id, id)` | name, created_at ms, position | `deleted` |
| `tasks` | `(user_id, id)` | list_id (null = none), name ≤400, notes ≤4000, due_date, due_time `HH:MM`, priority low/medium/high/null, completed_at ms, created_at ms, position | `deleted` |
| `user_settings` | `(user_id, key)` | value jsonb | none |

All tables: `updated_at bigint` (client epoch ms), `server_updated_at timestamptz`
(server-stamped, the pull cursor). No DELETE grant. Realtime publication on all five.

### Rules verified in the source (not assumed)

- **Timestamps:** epoch milliseconds, client clock. A change is stamped
  `max(now, previous + 1)` (Android `stamp()`, web `stamp()`), so a version never
  goes backwards.
- **Last-writer-wins:** server trigger keeps the stored row when
  `new.updated_at < old.updated_at` (a tie is accepted).
- **Sticky tombstones:** once `deleted`, a row never changes; a deletion always wins
  and is raised to the stored `updated_at`.
- **Undo delete of a task** creates a copy with a new UUID (`restoreTask`).
- **Check-ins** are rows per (habit, day); un-check writes `done=false`. Future days
  can't be checked. Deleting a habit keeps its check-ins (hidden with it).
- **Settings** are one row per key with a JSON value; LWW per key.
- **Push order:** task_lists → tasks → habits → habit_completions → user_settings,
  batches of 200, `on_conflict` = primary key, `Prefer: resolution=merge-duplicates`.
  Mark clean only `WHERE updatedAt = <pushed value>`. A 4xx batch (non-auth) is
  retried row by row; refused rows stay dirty. 401/PGRST301/PGRST303 and 5xx abort.
- **Pull:** per table `server_updated_at >= cursor − 60 s`, ordered asc, 1000/page;
  full pull (no cursor) after sign-in and every 24 h.
- **Merge** (tombstoned tables): no local → take; local deleted → keep; remote
  deleted → take; local dirty and newer → keep; else take when `remote >= local`
  or local is clean. Own echo only clears `dirty`. Completions and settings: keep
  local if strictly newer, else take.
- **Owner check:** device copy remembers `owner.userId`. Other owner → wipe first.
  No owner + "pristine" (only untouched default habits) + account has data → drop
  defaults. Otherwise local data is merged into the account.
- **Retention:** completed tasks are tombstoned `max(completedAt, retentionSince) +
  period <= now`, default `2d`; runs at launch, after every pull, and periodically.
  `retentionSince` is written once (housekeeping, doesn't clear "pristine" on web).
- **Sign-out:** push what can be pushed, end session, wipe the device copy.

### Web vs Android differences found

| Area | Web | Android | macOS choice |
|---|---|---|---|
| Pristine check on first sign-in | habits, tasks | habits, tasks, task_lists | Android (superset) |
| Unknown setting keys from server | dropped (`sanitizePreferences`) | stored as raw rows | Android: stored, never rewritten |
| Tasks in a deleted list | list dropped at sanitize | moved to no list explicitly on delete | Android + display fallback |
| Retention after pull | in reducer, on load | inside `SyncEngine.sync` | Android |
| Transient error test | by Postgres code class | HTTP status | Android |
| Default `theme` | `light` (synced key) | `light` (synced key) | **not used**: Mac appearance is device-local, default System |

Settings keys in use: `theme, pageLayout, combinedOrder, openingPage, addBarOrder,
pageOrder, sections, taskRetention, retentionSince`. The Mac app reads
`taskRetention`, `retentionSince`, `sections`, writes only `taskRetention` and
`retentionSince` (and `sections` from its Settings), and keeps every other row
untouched so phone/web layout choices are never overwritten.

### Product behavior to port

- **Tasks:** name ≤100, notes ≤1000, optional date, time only with a date, priority
  none/low/medium/high (none is never shown as a default). Inbox = **Today** (due
  today, any list) + **General Tasks** (no list, not due today); user lists; completed
  tasks collapsed. Manual order only (positions), never auto-sorted. Complete (stamps
  `completedAt`), reopen, postpone (Tomorrow / pick a later day; only the date
  changes), delete (+ Undo as new copy), clear completed, reorder. Lists: create,
  rename, delete (tasks move to no list), reorder; names ≤40, unique case-insensitively.
  Overdue = past day, or today past its time. **No recurring tasks exist** — none added.
- **Habits:** name ≤40, 16 icon ids, optional emoji, 7 preset colors or hex, weekday
  schedule (1–6 days; all/none = every day), `created_on` = start day. Check/un-check
  any past day (calendar) or today. Streaks and rates per `Stats.kt`/`stats.js`.
- **Calendar:** Monday-first month heatmap (`calendarDay`), per-day record that can be
  corrected; week view.
- **Insights:** today %, week % with delta, current/longest streak leaders, month
  consistency per habit, best week (8), best day (30), perfect days, 7-day chart,
  summary lines (`Insights.kt`).

## 2. macOS architecture

```
 AppKit shell                       SwiftUI content                   MINKCore (no UI)
 ┌──────────────────────────┐       ┌───────────────────────┐        ┌──────────────────────────┐
 │ AppDelegate (accessory)  │       │ RootView              │        │ Domain: Dates, TaskRules, │
 │ PanelController ─ NSPanel├──────►│  NavRail · pages      │◄──────►│  Stats, Insights, Options │
 │  slide/escape/outside    │ hosts │ AppStore (@Observable,│ async  │ Store: SQLite (actor)     │
 │ HotKey (Carbon)          │       │  MainActor snapshots) │        │ Repository (only writer)  │
 │ StatusItem (optional)    │       └───────────────────────┘        │ Sync: SupabaseClient,     │
 │ PageSwipe (scroll phases)│                                        │  Auth, SyncEngine,        │
 │ URL scheme mink://       │                                        │  Realtime (hint only)     │
 └──────────────────────────┘                                        └──────────────────────────┘
```

- **SwiftPM package**, two targets: `MINKCore` (domain, storage, sync; unit-tested)
  and `MINK` (AppKit + SwiftUI). `scripts/build-app.sh` builds and assembles
  `MINK.app`. Xcode is not installed on this machine, so there is no `.xcodeproj`;
  Xcode opens `Package.swift` directly when available.
- **Swift 6 language mode**, strict concurrency. The database is an `actor`; UI state
  is `@MainActor`. No disk or network I/O on the main thread.
- **Deployment target macOS 14** (Observation framework). Liquid Glass
  (`NSGlassEffectView`) on macOS 26, `NSVisualEffectView` otherwise.

### Storage: SQLite (chosen) vs SwiftData

| Need | SQLite (system `libsqlite3`) | SwiftData |
|---|---|---|
| Conditional mark-clean `UPDATE … WHERE updatedAt = ?` | one statement | fetch + compare + save |
| Transactions around a pull page | `BEGIN IMMEDIATE … COMMIT` | implicit, coarse |
| Same schema as Android Room (easy to reason about parity) | identical tables | model macros |
| Dependencies / memory | none, part of macOS | Core Data stack |
| Background actor safety | explicit | `ModelActor`, easy to get wrong |

SQLite mirrors Room column for column, WAL mode, `PRAGMA user_version` migrations.

### Supabase client: deliberate deviation

The brief asks for the Supabase Swift SDK. The Android app intentionally uses a
~200-line client (GoTrue password auth, PostgREST upsert/select, Realtime hints),
and the SDK would add six packages (crypto, HTTP types, concurrency extras, …),
extra launch work and memory for features MINK does not use. The macOS app follows
Android: `SupabaseClient.swift` over `URLSession` and `URLSessionWebSocketTask`,
behind a protocol, so swapping in the SDK later touches one file. This is the only
place the brief is not followed literally, and it is to satisfy its own "no
unnecessary dependencies / minimal memory" rules.

Credentials: only the project URL and publishable key, copied from the repo `.env`
into `Info.plist` at build time; the build refuses secret/service-role keys. The
session lives in the login Keychain. Tokens and passwords are never logged.

### Native API choices and uncertainties

| Feature | API | Notes / risk |
|---|---|---|
| Panel | `NSPanel` `.nonactivatingPanel`, level `.statusBar`, `canJoinAllSpaces`, `fullScreenAuxiliary` | Becomes key without activating MINK, so the frontmost app keeps its menu bar. |
| Slide | `NSAnimationContext` frame + alpha animation (window server) | Reduce Motion → fade only. |
| Material | `NSGlassEffectView` (macOS 26) / `NSVisualEffectView .popover` | Real blur by the window server, no static fake. |
| Outside click | `NSEvent.addGlobalMonitorForEvents(.leftMouseDown)` while shown | Mouse monitors need **no** Accessibility permission. |
| Global shortcut | Carbon `RegisterEventHotKey` | Public, no permission, works while hidden. Returns `eventHotKeyExistsErr` on a Carbon conflict; system shortcuts (e.g. Spotlight) can't be detected in advance. |
| Shortcut recorder | local key monitor while recording | Only inside MINK, so no permission. |
| Menu bar | `NSStatusItem`, created/removed on demand | Off by default. |
| Vertical page swipe | `scrollWheel` phases in the panel, only when the scroll view under the pointer is at its edge (or pointer on the rail); one change per gesture, momentum ignored | Never steals list scrolling. |
| Left-edge trackpad swipe | **BetterTouchTool** → `mink://toggle` | macOS has no public API for system-wide trackpad edge gestures. MINK detects BTT (`com.hegenberg.BetterTouchTool`) and gives exact setup steps; it never installs BTT or edits its config. |
| URL scheme | `CFBundleURLTypes` `mink`, `application(_:open:)` | `mink://toggle`, `mink://open/today`, `mink://open/tasks`. |
| Appearance | `NSPanel.appearance` (nil / aqua / darkAqua) | Device-local, default System, follows live changes. |
| Accent | `NSColor.controlAccentColor`; MINK green when the user's accent is "Multicolor" | This is how native apps with their own accent behave. |
| Background sync | `NSBackgroundActivityScheduler` (6 h) + `NWPathMonitor` | System-scheduled, no timers. Realtime only while the panel is visible. |

## 3. Performance risks and mitigations

| Risk | Mitigation |
|---|---|
| SwiftUI re-rendering whole pages | Pages are separate views over narrow inputs; heavy Insights computed off-main, only when opened. |
| Blur cost | One material view for the whole panel; no nested blurs or animated blur radius. |
| Shadows | Window shadow only (window server); no SwiftUI shadows on rows. |
| Hidden work | Panel ordered out → SwiftUI stops rendering; minute timer, realtime and global monitors stop. |
| Launch | Panel and hosting view built once, lazily on first show; DB opened off-main. |
| Frame rate | Can't use Instruments without Xcode; a debug display-link probe (`MINK_FRAME_PROBE=1`) logs frame intervals during animations. |

## 4. Testing strategy

- `scripts/test.sh` runs Swift Testing (works with Command Line Tools) on
  `MINKCore`: dates, task rules, ordering, stats/streaks, insights, settings parsing,
  repository writes (dirty, stamps, undo copy, retention), and **SyncEngine against
  an in-process fake PostgREST with the same triggers** (LWW, sticky tombstones,
  echo, refused rows, account switch, pristine adoption, retries).
- Integration items that need a GUI session (shortcut, panel, swipe, menu bar, URL)
  are checked by hand and listed with results in `TESTING.md`; anything not run is
  marked as not run.
- Live cross-platform sync needs a real account and is run only with the user's
  consent; the fake server mirrors the migration's triggers.

## 5. Decisions made during implementation

| Decision | Why |
|---|---|
| SwiftPM package, `.app` assembled by `scripts/build-app.sh` | Xcode isn't installed here; the package opens in Xcode as is. |
| Mac appearance is device-local (UserDefaults), default System; the synced `theme` key is never read or written | The brief asks for System by default; phone/web default to `light` through the synced key, and writing it from the Mac would change the phone. |
| Mac writes only `taskRetention`, `retentionSince`, `sections` | Other synced keys are phone/web layout choices; the Mac keeps their rows untouched. |
| Bundle id `com.ayush8311.mink` | Distinct from the Android package `com.ayush8311.habit`. |
| Pages crossfade; current + previous page kept alive | Measured (see PERFORMANCE.md): movement made AppKit move list scroll views every frame; all pages alive cost ~40 MB more. |
| Context-menu "Postpone" offers Tomorrow, "A day later" (when already due tomorrow or later) and "Choose a date…" | Android's postpone sheet: Tomorrow, or a later day from a picker (whose default is one day after the current due date). |
| No recurring tasks, no task "descriptions" beyond notes | Neither exists in the web or Android data model. |
| Tasks in a deleted list are shown in no list | Matches the web (`withValidList`); Android moves them explicitly when it deletes the list, which the Mac also does. |
