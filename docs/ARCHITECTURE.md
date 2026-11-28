# Architecture

MINK is a habit tracker and task list with two clients that share one cloud
backend:

| Client | Code | Storage on the device | Ships as |
|---|---|---|---|
| Web app (desktop and mobile browsers, installable PWA) | `src/` (React + Vite) | LocalStorage | static site (`dist/`) |
| Android app (MINK 2.0) | `android-native/` (Kotlin, Jetpack Compose, Room, Glance) | Room (SQLite) | APK `com.ayush8311.habit` |
| macOS app | `macos/` (Swift, SwiftUI in AppKit) | SQLite | `MINK.app` / DMG |
| Windows app | `windows/` (C#, WinUI 3; see [DESKTOP.md](DESKTOP.md)) | SQLite | MSIX |
| Linux app | `linux/` (Rust, GTK 4 + libadwaita; see [DESKTOP.md](DESKTOP.md)) | SQLite | .deb, Flatpak |
| Legacy Android app (MINK 1.x) | `android/` + `capacitor.config.json` (the web app in a WebView) | WebView LocalStorage + SharedPreferences mirror | APK `com.ayush8311.habit` (1.0.1 and earlier) |

Both current clients are **local-first**: every change is saved on the device at
once and works offline; signing in adds two-way sync through Supabase (Postgres +
Row Level Security). Neither client needs the network to open or to save.

```
┌──────────── Android (android-native/) ─────────────┐        ┌──────── Web (src/) ─────────┐
│ Compose UI ─┐                       Glance widgets │        │ React UI                     │
│             ▼                              │       │        │   │ appReducer               │
│      MinkViewModel ──► MinkRepository ◄────┘       │        │   ▼                          │
│                           │  Room (mink.db)        │        │ LocalStorage ◄── syncModel   │
│                           │  dirty rows = outbox   │        │                   (pending)  │
│ SyncScheduler ─► SyncEngine ─► SupabaseApi (OkHttp)│        │ sync.js (supabase-js)        │
│ RealtimeClient (hint only)                         │        │                              │
└───────────────────────────┬────────────────────────┘        └──────────────┬───────────────┘
                            │ HTTPS: GoTrue auth, PostgREST upsert / select  │
                            ▼                                                ▼
                 ┌─────────────────────── Supabase ─────────────────────────┐
                 │ habits · habit_completions · task_lists · tasks ·        │
                 │ user_settings — RLS: user_id = auth.uid(); write guards: │
                 │ last-writer-wins + sticky tombstones (triggers)          │
                 └──────────────────────────────────────────────────────────┘
```

## Android app (`android-native/app/src/main/java/com/ayush8311/habit/`)

| Package | Role |
|---|---|
| `MinkApp.kt` | `AppContainer`: one database, repository, API client, auth, sync engine, scheduler, importer and widget refresher per process. Runs the 1.x import before anything is shown (`ready()`). |
| `data/db/` | Room entities and DAOs. Every synced row has `updatedAt` (client ms), `deleted` (tombstone) and `dirty` (not yet confirmed by the server). Schema exported to `app/schemas/`. |
| `data/MinkRepository.kt` | The only writer. Each change is one Room write marked dirty; UI and widgets observe the same tables through Flows. Also task retention and the device-copy bookkeeping (`meta` table). |
| `data/sync/` | `SyncEngine` (push/pull/merge, see [SYNC.md](SYNC.md)), `SupabaseApi` (minimal GoTrue + PostgREST client), `AuthManager` (session storage and refresh), `SyncScheduler` (WorkManager + foreground triggers), `RealtimeClient` (change hints). |
| `data/legacy/` | `LegacyImporter` (1.x → Room, see [MIGRATION.md](MIGRATION.md)) and `BackupFormat` (the web app's backup JSON, used for import/export too). |
| `domain/` | Pure logic ported from the web app: models, task rules, ordering, schedules, statistics, insights, settings. |
| `ui/` | Compose screens, sheets and components; `MinkViewModel` exposes state and actions. |
| `widget/` | Home-screen widgets (Glance), their actions and configuration activities, `WidgetRules` (what a widget shows). See [WIDGETS.md](WIDGETS.md). |

Build variants: `debug` (`.debug` suffix, debuggable), `staging` (minified like
release, debug-signed, `.staging` suffix; for performance and R8 checks) and
`release` (requires the MINK release key). See [ANDROID.md](ANDROID.md).

## Web app (`src/`)

`src/data/appReducer.js` holds every state change; `src/lib/storage.js` validates
and saves the state to LocalStorage. `src/data/syncModel.js` records which rows a
change touched (the web outbox) and merges remote rows with the same rules as the
server; `src/data/sync.js` talks to Supabase with `supabase-js`. Without
`VITE_SUPABASE_URL` / `VITE_SUPABASE_PUBLISHABLE_KEY` at build time the web app runs
local-only and shows sign-in as "Not available".

## Shared rules

The two clients are independent implementations of the same rules, kept in step by
tests on both sides:

- Ids are created on the device (UUIDs) and never reused, so records made offline on
  different devices can't collide.
- `updated_at` is the client's clock in epoch ms; a newer write wins per row.
- Deleting writes a tombstone (`deleted = true`); a deleted row never comes back.
  Undo of a task deletion creates a copy with a new id.
- Check-ins are rows per (habit, day) with `done`; un-checking writes `done = false`.
- Settings are one row per key with a JSON value, so different settings changed on
  two devices never overwrite each other.

Tests: `npm test` (web, `tests/`), `./gradlew testDebugUnitTest` in
`android-native/` (native, `app/src/test/`), and `supabase/tests/rls_and_sync_test.sql`
against a database.
