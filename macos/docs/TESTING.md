# Testing (round 1 and 2, run 2026-11-09, MacBook Pro M3 Pro, macOS 26.6.2, Command Line Tools only)

Legend: **Run** = executed here with the result shown. **Manual** = needs a person at the
keyboard/trackpad (macOS blocks scripted keystrokes and gestures without granting
Accessibility to the terminal, which wasn't done). **Not run** = couldn't be done in
this environment.

## Automated: `./scripts/test.sh` (Swift Testing)

**Run — 48 tests in 7 suites, all passing** (debug and `-c release`).

| Area | Tests |
|---|---|
| Dates | weekday parity with JS `getDay`, Monday week start, month shifts, leap years, key validation, due-date labels ("Today", "Thu, Nov 12", "Jan 4, 2027"), server timestamp parsing (µs, `+05:30`, `+02`) |
| Task rules | normalising (trim, 100/1000 limits, time dropped without date), overdue (past day, past time today, done never overdue), Today/General views, time format, list-name validation, retention expiry incl. `retentionSince` |
| Ordering | reorder a subset keeps other slots; equal positions are spread; unknown/repeated ids ignored |
| Stats/insights | current streak skips unscheduled days and an unchecked today, best streak, applicable-day progress, calendar shade counts off-schedule check-ins, tracking start fallback, half-up percent, insight lines |
| Options/settings | colour normalising, emoji incl. ZWJ and flags, settings parsing (unknown values → defaults), JSON numbers stay integers |
| Store | task add idempotent per editor id; `updatedAt` moves forward with the clock set back; delete + undo makes a copy with a new id; deleting a list keeps its tasks; future check-ins rejected, un-check writes `done=false`; retention deletes only expired completed tasks; `retentionSince` written once; new DB has default habits and is pristine; reorder moves only named tasks |
| Sync (against `FakeSupabase`, an in-process PostgREST with the migration's triggers and per-user isolation) | changes travel between two devices with all fields; nothing re-pushed after a clean sync; retried push never duplicates; later edit wins; deletion sticky against a later edit; deletion from a slow clock still wins; un-check propagates; different settings on two devices both kept; refused row stays queued while others go through; offline keeps changes queued and recovers; edit during push stays dirty; switching accounts never mixes data; pristine defaults dropped when the account has data; local data merged into an empty account; concurrent sync calls coalesce; incremental pull with cursor |
| Performance | snapshot/write/statistics timings at 1× and 10× data, sync client throughput: see [PERFORMANCE.md](PERFORMANCE.md) |

## macOS integration

| Check | Status | Result |
|---|---|---|
| App launches as accessory (no Dock icon), panel on first launch | Run | OK |
| Packaging: `.app` with icon, Info.plist, Hardened Runtime signature; DMG mounts, app signature intact inside | Run | OK. Ad-hoc signed (no Developer ID on this Mac), so `spctl` rejects it, as expected; notarization not run |
| Soak: 250 open/close and page-switch cycles | Run | Memory levels off (see PERFORMANCE.md); `leaks` 14 KB |
| Panel slides in from the left edge, full usable height, Liquid Glass on macOS 26 | Run (screenshots) | OK |
| `mink://toggle`, `mink://show`, `mink://hide`, `mink://open/<page>` | Run (`open mink://…`) | OK after `lsregister` of the build |
| Global shortcut registration (⌥Space) | Run | Registered without conflict (logged) |
| Pressing ⌥Space in another app | Manual | Not verified here: `osascript` was refused "not allowed to send keystrokes" |
| Custom shortcut recorder, conflict message | Manual | Code path: `RegisterEventHotKey` → `eventHotKeyExistsErr` → message, previous shortcut restored |
| Escape / ⌘W close, outside click closes, Space change closes | Manual | — |
| Menu bar item on/off, left click toggles, right-click menu | Manual | — |
| Appearance System / Light / Dark | Run (screenshots in Dark system + forced Light) | OK |
| Vertical swipe page change | Partly run | Verified that SwiftUI `List`/`ScrollView` are `NSScrollView`s (`ListCoreScrollView`, `HostingScrollView`), which the edge check needs. The gesture itself: Manual |
| BetterTouchTool detection and instructions | Run | BTT not installed here: "Needs BetterTouchTool" state shown. Gesture via BTT: Manual |
| Multiple displays | Not run | One display attached. Code picks the screen under the pointer and re-lays out on display changes |
| VoiceOver walkthrough | Manual | Labels, values, selected traits and hints are set on rail, rows, checks, calendar days |

## Cross-platform sync

| Check | Status |
|---|---|
| Sync rules vs the migration's triggers | Run, against the fake server (above) |
| Real Supabase project: sign in, push, pull | **Not run.** This environment has no network access, and signing in to a real account needs your credentials. Nothing was sent to the production project. |
| Web ↔ Mac and Android ↔ Mac with real devices | **Not run** (same reason). Suggested check: sign in on the Mac with a test account, add a task and tick a habit; confirm on web and phone; delete on the phone; confirm it disappears on the Mac and doesn't come back after a restart. |

## Performance

Measured; see [PERFORMANCE.md](PERFORMANCE.md).

## Round 2 (full window)

| Check | Status | Result |
|---|---|---|
| 48 unit tests after the round-2 changes | Run | All pass |
| Window opens via `mink://window/<page>`; all seven pages render | Run (screenshots, Dark + Light) | OK |
| Habits page against the website (overview, grid, legend, form) | Run (visual) | See COMPLETION.md checklist |
| Panel unchanged | Run | Same rendering; open/close 117–120 fps |
| Real-server sync check (`scripts/sync-check.sh`) | **Not run** | Builds and runs up to sign-in; this environment can't resolve the Supabase host. Run it per MANUAL-TESTS.md §1 |
| Everything needing hands or hardware | **Not run** | Step-by-step plan in MANUAL-TESTS.md |

## Round 3 (Tasks redesign, ⌘T, task calendar, sidebar)

Visual checks used `scripts/snapshot.sh`, which renders MINK's own window off screen and
captures only that window (`screencapture -l`), so nothing else on screen is recorded
and no app loses focus. Data: the synthetic test database, never the real one.

| # | Check | Status | Result |
|---|---|---|---|
| 1 | Window Tasks page has no Today section; Today page unchanged | Run (capture) | OK. The panel's own Tasks page still has its Today section (panel navigation intentionally unchanged) |
| 2 | General Tasks (tasks in no list) with quick add, reorder, swipe, inline edit | Run (capture) | Renders; same shared row/rules as before |
| 3 | Lists as 148 pt square tiles below General Tasks, colour per list, counts and progress, New list tile | Run (capture) | OK |
| 4 | Create / rename / delete a list | Unit test + manual | Store: delete keeps tasks (General) or deletes them in one transaction (test). The dialog's two choices: manual |
| 5 | List membership survives restart and sync | Run (unit test) | Reopened database and a second device keep list, time, priority |
| 6 | ⌘T from every page | Manual | Window: File → New Task ⌘T (menu key equivalent, any page). Panel: ⌘T in its key handler. Not pressed here (scripted keystrokes are blocked) |
| 7 | Popup focuses the title and saves | Run (capture) + manual | Opens with the title field focused (capture); saving uses `AppModel.addTask`, the same path as quick add |
| 8 | Dates, times, priorities, lists in the popup | Manual | |
| 9 | Month, Week, Day views | Run (captures, Light + Dark) | OK after fixing three layout bugs found in the captures |
| 10 | Overdue / completed / pending / upcoming | Run (unit test + capture) | `TaskCalendar.summary` tested; overdue red, done struck through |
| 11 | Navigation and rescheduling | Unit test + manual | Postpone keeps time/list/priority (test). Drag to a day / hour and the "Move to" menu: manual |
| 12 | Calendar and Insights combined; Insights removed from the sidebar | Run (capture) | Habit insights are a collapsible section on Calendar |
| 13 | Settings and Account at the bottom of the sidebar | Run (capture) | OK |
| 14 | Light / Dark / System | Run (captures in Light and Dark) | OK |
| 15 | Panel still works | Run | Panel code paths unchanged except ⌘T and the popup sheet |
| 16 | Automated tests | Run | 55 pass (7 new) |
| 17 | Persistence / offline / sync regressions | Run | All 48 earlier sync and store tests still pass |
| — | CPU while idle on Month, Week, Tasks | Run | 0.0 % settled; 70 MB with Month open |
