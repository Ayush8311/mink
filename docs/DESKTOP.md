# MINK on Windows and Linux: architecture

Two native desktop apps join the existing clients. Both follow the macOS app (the reference for
layout and interaction) and port its rules, which are themselves ports of the web app's
`src/lib`. Neither uses a web view, Electron, Tauri or any embedded browser.

| Client | Code | UI | Storage | Ships as |
|---|---|---|---|---|
| Web | `src/` | React | LocalStorage | static site |
| Android | `android-native/` | Jetpack Compose | Room (SQLite) | APK |
| macOS | `macos/` | SwiftUI in AppKit | SQLite | `MINK.app` / DMG |
| **Windows** | `windows/` | **WinUI 3** (Windows App SDK 1.8), C# / .NET 10 | SQLite (Microsoft.Data.Sqlite) | **MSIX** + portable zip |
| **Linux** | `linux/` | **GTK 4 + libadwaita**, Rust | SQLite (rusqlite) | **.deb** + Flatpak manifest |

All five talk to the same Supabase project with the same tables, guards and merge rules
([SUPABASE.md](SUPABASE.md), [SYNC.md](SYNC.md)). No schema, migration or production data was
changed for the desktop apps.

## How the desktop apps fit in

```
 Windows (windows/)                           Linux (linux/)
 ┌───────────────────────────────┐            ┌───────────────────────────────┐
 │ WinUI 3: MainWindow, Panel,   │            │ GTK/libadwaita: MainWindow,   │
 │ pages, dialogs (C#, no XAML)  │            │ Panel, pages, dialogs         │
 │ Platform: RegisterHotKey,     │            │ Platform: XDG portals          │
 │ Shell_NotifyIcon, StartupTask │            │ (GlobalShortcuts, Background),│
 │ DPAPI session file            │            │ libsecret (Secret Service)    │
 ├───────────────────────────────┤            ├───────────────────────────────┤
 │ AppModel: one snapshot, one   │            │ Model: one snapshot, one      │
 │ store, one sync engine        │            │ store, one sync engine        │
 ├───────────────────────────────┤            ├───────────────────────────────┤
 │ Mink.Core (net10.0, no UI)    │            │ mink-core (Rust crate, no UI) │
 │ Domain · Store · Sync         │            │ domain · store · sync         │
 └──────────────┬────────────────┘            └──────────────┬────────────────┘
                │   shared/fixtures/rules.json (same cases)  │
                │   shared/icons/habit-icons.json (lucide)   │
                ▼                                            ▼
       ┌─────────────────────────── Supabase ───────────────────────────┐
       │ habits · habit_completions · task_lists · tasks · user_settings│
       │ RLS user_id = auth.uid(); LWW + sticky tombstones (triggers)   │
       └────────────────────────────────────────────────────────────────┘
```

Each platform has its own **core** (rules, local database, sync), with no UI and fully
unit-tested, plus its own **native UI** on top. There is deliberately no shared UI abstraction
and no shared native library. The two cores are independent ports of the same rules, like
Android and macOS already are, and are kept in step by **shared test fixtures**:

- `shared/fixtures/rules.json`: dates, task rules, schedules, streaks, progress, insights,
  the task calendar, colours, emoji, settings parsing and the merge decision table. It runs in
  the web suite (`tests/sharedFixtures.test.js`, against the web's own functions), macOS
  (`SharedFixtureTests.swift`), Windows (`RuleFixtureTests.cs`) and Linux (`tests/fixtures.rs`).
  Because the web suite passes it, the file encodes the original rules rather than a port's.
- Sync scenarios are the macOS `StoreAndSyncTests` ported to each language, run against an
  in-process fake of PostgREST that copies the migration's triggers (last-writer-wins,
  sticky tombstones, per-user isolation).
- `shared/icons/habit-icons.json`: the web app's lucide habit icons as SVG path data
  (`shared/icons/build-icons.mjs`), drawn natively by both apps (WinUI `Path`, GTK `GskPath`).

## Rules carried over unchanged

Identical to macOS (and Android, where they differ the macOS choice is kept; see
`macos/docs/ARCHITECTURE.md`):

- Lower-case UUIDs made on the device; `updated_at` = `max(now, previous + 1)` in client ms.
- Every change is one SQLite write marked `dirty` (the outbox), so everything works offline.
- Push in dependency order, 200 per batch, `on_conflict` upserts (idempotent), a refused batch
  retried row by row, refused rows stay queued; mark clean only `WHERE updatedAt = pushed`.
- Pull by `server_updated_at` with a one-minute overlap, 1000 per page, full pull after sign-in
  and daily; merge rules as the server's guards; our own echo only clears `dirty`.
- Deletion is a tombstone that always wins; Undo restores a copy with a new id.
- Deleting a list keeps its tasks (moved to General Tasks) unless the user explicitly chooses
  "Delete list and N tasks". Nothing is ever deleted silently.
- Owner check on sign-in: another account's device copy is wiped first; a pristine install's
  default habits are dropped when the account already has data; otherwise local data merges in.
- Retention of completed tasks after each pull; `retentionSince` written once.
- Only `taskRetention`, `retentionSince` and `sections` are written; other setting keys
  (theme, layouts) are the phone's and web's and are never rewritten. Appearance is per device.
- Sign-out pushes what it can, ends the session and wipes the device copy.

## Credentials

Only the project URL and the **publishable** key are built in, read from the repository's
`.env` (`VITE_SUPABASE_URL`, `VITE_SUPABASE_PUBLISHABLE_KEY`) or `MINK_SUPABASE_URL` /
`MINK_SUPABASE_KEY` (CI). Both builds refuse `sb_secret_…` and service-role JWTs (MSBuild target
on Windows, `build.rs` on Linux), and both apps check again at runtime. The session is stored:

| | Where | Notes |
|---|---|---|
| Windows | `%LOCALAPPDATA%\MINK\session.bin`, encrypted with **DPAPI** (current user) | Credential Manager's 2.5 KB blob limit is too small for two Supabase tokens, so DPAPI-protected storage is used, as the brief allows. Inside MSIX the folder is the package's private data and is removed on uninstall. |
| Linux | **Secret Service** through libsecret (GNOME Keyring, KWallet 5.97+, KeePassXC; inside Flatpak the Secret portal) | Fallback when no Secret Service exists: `~/.local/share/mink/session.json` with mode 0600. Weaker; Settings says which one is in use. |

## Platform integration

| Feature | Windows | Linux |
|---|---|---|
| Main window | WinUI 3 `Window`, Mica, `NavigationView` (Today, Tasks, Habits, Calendar; Settings and Account in the footer) | `AdwApplicationWindow`, `AdwNavigationSplitView` (same items), collapses below 640 sp |
| Add Task | `ContentDialog`; **Ctrl+T** from any page, the panel or the tray menu | `AdwDialog`; **Ctrl+T** app-wide (window or panel) |
| Panel | Borderless, always-on-top `AppWindow` with DesktopAcrylic, 380 px, full height of the work area on the **left edge** of the display under the pointer; content slides in (composition `Translation` transition) | Compact 380 px `AdwApplicationWindow`; content slides in (`GtkRevealer`). **Placement is the compositor's**: Wayland doesn't let ordinary apps position windows and GNOME has no layer-shell |
| Close panel | Esc, shortcut again, click elsewhere (deactivation) | Esc, shortcut again, click elsewhere (focus loss) |
| Global shortcut | `RegisterHotKey`, default **Ctrl+Space**, configurable in Settings (no keyboard hook) | **XDG GlobalShortcuts portal** (KDE Plasma 5.27+, GNOME 48+), preferred Ctrl+Space, confirmed and owned by the desktop. Fallback: a custom shortcut in the desktop's settings running `mink --toggle-panel` |
| Background | Notification-area icon (`Shell_NotifyIcon`): panel, window, New task, Quit | GApplication hold; Background portal in Flatpak |
| Start at log-in | MSIX `StartupTask` (off by default) | XDG autostart entry, or the Background portal in Flatpak |
| Single instance / links | `AppInstance` redirection; `mink://toggle`, `mink://window/tasks`, … | GApplication D-Bus; `mink --toggle-panel`, `--panel=PAGE`, `--new-task`, `--window=PAGE` |
| Hidden = idle | Minute timer and Realtime stop when no window or panel is visible | Same |

## Performance design

- All disk and network work runs off the UI thread (`Task.Run` / `gio::spawn_blocking`); the UI
  thread only renders snapshots.
- Store change events are coalesced into one snapshot reload; only the visible page renders.
- No polling: sync after changes (1.5 s debounce), on focus, on network return, on Realtime
  hints while visible, and every 6 hours.
- The panel is built on first use; hidden surfaces stop their timers and the Realtime socket.
- Measured Linux numbers are in [../linux/README.md](../linux/README.md#performance). Windows
  can't be measured from this machine (see Limitations).

## Limitations (summary)

Details and what was and wasn't tested are in [DESKTOP-TESTING.md](DESKTOP-TESTING.md).

- **Windows was not run.** The WinUI app compiles against the real WinUI API (the C# compiler
  type-checks it on macOS), and its core passes 48 tests, but it has never been launched, and the
  MSIX has never been built. The `Desktop (Windows)` workflow does both on a Windows runner.
- **Linux panel position** is decided by the compositor, not MINK (see above).
- **Linux global shortcut** needs a desktop whose portal implements GlobalShortcuts; elsewhere
  the user adds a custom shortcut (Settings shows the exact command).
- **No tray icon on Linux**: GNOME has no tray without extensions; the panel shortcut, the
  desktop entry's "Quick Panel" action and the window cover the same needs.
- Real Supabase sync wasn't exercised against the live project (no test account here); the
  fake server mirrors the migration's triggers.
- Notifications/reminders: MINK has no reminder feature on any platform, so none was added.
