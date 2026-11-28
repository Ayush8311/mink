# Windows and Linux: what was tested

Run on 2026-11-09 on an Apple Silicon Mac (macOS 26.6) with Docker (colima, Linux arm64). This
records what actually ran, what it showed, and what didn't run. Nothing here was tested by
hand on a real Windows PC or a real Linux desktop.

## Automated tests

| Suite | Command | Result |
|---|---|---|
| Web, shared fixtures against `src/lib` | `node --test tests/sharedFixtures.test.js` | 4/4 groups pass |
| Web, whole suite (unchanged files) | `npm test` | 111/111 pass |
| macOS core incl. shared fixtures | `macos/scripts/test.sh` | 60/60 pass (5 new shared-fixture tests) |
| Windows core (C#) | `dotnet test windows/tests/Mink.Core.Tests` | 48/48 pass (macOS host, .NET 10) |
| Linux core (Rust) | `cargo test -p mink-core` | 40/40 pass (macOS host, and again in Ubuntu 24.04) |

Covered by the Windows and Linux suites (same scenarios in both, ported from macOS):
task creation (idempotent by editor id), editing every field, clearing fields through sync,
completion and reopen, delete + Undo as a new copy, priorities, due dates and times
(normalisation, overdue, labels), list create/rename/delete (keep tasks or delete them),
list-task assignment (including to a missing list), reordering, habit schedules, check-ins
(future days refused, un-check as a row), streaks and progress, insights lines, calendar grid,
day order and summary, retention, monotonic timestamps with a clock turned back, offline
queueing, refused rows, LWW conflicts, sticky deletions (also from a slow clock), un-check
propagation, per-key settings, account switching, sign-out wipe, pristine defaults, merging
local data into an empty account, coalesced concurrent syncs, paging (1,234 tasks), the
incremental cursor, an expired refresh token, privileged-key refusal, and (C#) HTTP error
mapping and upsert headers.

## Windows app (`windows/src/Mink.App`)

| Check | Result |
|---|---|
| Compiles against WinUI 3 / Windows App SDK 1.8 (C# type-check on macOS, `EnableWindowsTargeting`) | Pass, no warnings |
| Launch, layout, Mica/Acrylic, dialogs, Ctrl+T, panel, Ctrl+Space, tray, DPI, Narrator | **Not run** (needs Windows) |
| MSIX build, signing, install, upgrade, uninstall | **Not run** (`windows/scripts/package.ps1`, `Desktop (Windows)` workflow) |
| Performance | **Not measured** |

## Linux app (`linux/crates/mink-gtk`)

| Check | Result |
|---|---|
| Build on Debian 13 (GTK 4.18, libadwaita 1.7) | Pass, no warnings |
| Build on Ubuntu 24.04 (GTK 4.14, libadwaita 1.5): the minimum versions | Pass |
| Runs under Xvfb (X11, no window manager), light and dark | Pass; screenshots in `linux/docs/screenshots/` |
| Pages: Today, Tasks (inbox, general tasks, square list tiles), Habits (overview, grid, legend, insights), Calendar (month, week), Settings | Rendered with synthetic data; reviewed visually |
| Panel (`--panel`, `--toggle-panel`) and Add Task popup (`--new-task`) | Open and render |
| Second launch forwards to the running instance | Pass (all screenshot commands use it) |
| Secret Service via gnome-keyring in the container | Starts and answers |
| `.deb`: fresh install, launch, upgrade (data kept), remove (no files left) | Pass on clean Ubuntu 24.04 and Debian 13 |
| Performance (release, Xvfb, software rendering) | See `linux/README.md` |
| Wayland, real GNOME / KDE sessions, HiDPI, touch | **Not run** |
| GlobalShortcuts portal binding and activation | **Not run** (no portal backend in the container; Settings showed the fallback text) |
| Flatpak build | **Not run** (no flatpak-builder here); the `Desktop (Linux)` workflow builds it |
| Keyboard-only use, Orca screen reader | **Not run**; widgets have accessible labels and focus but weren't tried with assistive tech |
| Drag and drop (reorder, reschedule) | **Not run** (code paths only) |

## Not done anywhere

- Live sync against the real Supabase project (needs a dedicated test account; see
  `macos/scripts/sync-check.sh` for the existing tool). The fakes mirror the migration's triggers.
- Android: the shared fixtures were not added to the Kotlin suite (it needs a JDK/Gradle run).

## Manual test list (for a person on each OS)

1. Fresh install; first launch shows the 7 default habits; add a task with Ctrl+T (title focused,
   Enter adds, Esc closes).
2. Tasks: create a list (tile appears), rename it, add tasks to it, delete it and choose "keep tasks"
   (they appear under General Tasks), then delete another and choose "delete tasks".
3. Calendar: Month/Week/Day, Today, previous/next; drag a task to another day, and in Week to
   another hour; double-click a day to add a task there; check the four insight figures.
4. Habits: check today and a past day; future days are disabled; streak and % update; edit a
   habit (schedule, colour, icon, emoji).
5. Panel: open with the shortcut (Windows: Ctrl+Space; Linux: the portal prompt, or the
   custom shortcut), switch pages, close with Esc and by clicking elsewhere.
6. Sign in with a test account; make changes on the web app and on this computer; both show
   the other's changes. Go offline, change things, come back online: they sync.
7. Light, dark and system appearance; resize to narrow widths.
8. Upgrade install keeps data; uninstall removes the app.
