# MINK for macOS

A native macOS companion for MINK with two interfaces on the same data: a translucent
panel that slides in from the left edge, like Notification Center, and a full
application window that follows the website's design (sidebar: Today, Tasks, Habits,
Calendar with task insights; Settings and Account at the bottom). It
shares data with the web and Android apps through the same Supabase backend and works
fully offline.

Swift 6, SwiftUI inside an AppKit `NSPanel`, SQLite (system library), no third-party
dependencies, no web views.

| Doc | What's in it |
|---|---|
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | Phase 1 audit: the existing schema and sync rules, web vs Android differences, the macOS design and why each API was chosen |
| [docs/TESTING.md](docs/TESTING.md) | What was tested, how, and the results, including what could not be run |
| [docs/PERFORMANCE.md](docs/PERFORMANCE.md) | Measured launch, memory, CPU and frame pacing |
| [docs/COMPLETION.md](docs/COMPLETION.md) | Round-2 audit checklist, Habits visual-parity checklist, results |
| [docs/MANUAL-TESTS.md](docs/MANUAL-TESTS.md) | Step-by-step tests for real sync, shortcut, trackpad, displays, VoiceOver |

## Using it

| Action | How |
|---|---|
| Full window | Open MINK.app again, the window button on the panel's rail, the menu bar item, or `mink://window` |
| Open / close panel | ⌥Space (changeable in Settings), `mink://toggle`, the optional menu bar icon, or opening MINK.app again |
| Close | Esc, ⌘W, click anywhere outside, or switch Spaces |
| Change page | Click the rail, ⌘1 – ⌘5, or swipe up/down with two fingers (lists scroll first) |
| New task | ⌘T (popup, any page, panel or window), or type in the field at the top of Today or Tasks |
| Edit a task | Click it. Right-click for postpone, priority, list, delete |
| Complete | Click the circle, or swipe right on a task in Tasks (swipe left: Tomorrow or Delete) |
| Undo a delete | Undo in the toast, or ⌘Z |
| Settings | ⌘, or the gear |

Real-server sync check (dedicated test account only): `MINK_TEST_EMAIL=… ./scripts/sync-check.sh`.

URLs: `mink://window/<page>`, `mink://toggle`, `mink://show`, `mink://hide`, `mink://open/today` (also `tasks`,
`habits`, `calendar`, `insights`, `settings`).

## Building

Requires macOS 14+ and Swift 6 (Xcode 16+ or the Command Line Tools).

```bash
cd macos
./scripts/test.sh            # unit tests (Swift Testing)
./scripts/build-app.sh       # build/MINK.app, ad-hoc signed, for this Mac
open build/MINK.app
```

The build reads the Supabase project URL and publishable key from the repository's
`.env` (the same public values as the web app) and writes them into `Info.plist`. It
refuses secret or service-role keys. Without them the app runs local-only.

Xcode: open `macos/Package.swift` (File → Open). There is no `.xcodeproj`; the package
is the project.

### Releasing

1. Bump `VERSION` (marketing version). The build number is the git commit count.
2. Build signed with a Developer ID certificate (Hardened Runtime is always on):
   ```bash
   SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" ./scripts/build-app.sh
   SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" ./scripts/make-dmg.sh
   ```
3. Notarize and staple (one-time setup:
   `xcrun notarytool store-credentials MINK --apple-id … --team-id …`):
   ```bash
   ./scripts/notarize.sh
   ```
4. Ship `build/MINK-<version>.dmg`.

Bundle id `com.ayush8311.mink`. Universal build: `ARCHS="arm64 x86_64"` (needs full
Xcode). Without a Developer ID the app is ad-hoc signed: it runs on the Mac that built
it; on other Macs Gatekeeper blocks it until it is signed and notarized.

## Data and privacy

- Local database: `~/Library/Application Support/MINK/mink.sqlite` (WAL). The session
  is in the login Keychain. Device preferences (appearance, shortcut, menu bar) are in
  `UserDefaults` and never synced.
- Sign-in is optional. The first sign-in merges this Mac's data into the account (or
  drops the untouched default habits if the account already has data); a different
  account's data is never mixed in. Sign-out keeps the cloud copy and removes this
  Mac's.
- No permissions are requested: no Accessibility, no Input Monitoring, no Screen
  Recording. The global shortcut uses Carbon hot keys, and outside clicks are seen with
  a mouse-only event monitor, neither of which needs a permission.
- For tests and profiling, `MINK_DATA_DIR=/some/dir` points the app at a separate
  database; `scripts/seed-demo.py` fills one with synthetic data.

## Layout

```
macos/
├── Package.swift
├── Sources/
│   ├── MINKCore/           no UI, unit-tested
│   │   ├── Domain/         Dates, TaskRules, Stats, Insights, HabitOptions, Settings (ports of the shared rules)
│   │   ├── Store/          SQLite wrapper, entities, MinkStore (the only writer)
│   │   └── Sync/           SupabaseClient, AuthManager, SyncEngine, StoreSync (merge rules), RealtimeClient
│   ├── mink-sync-check/    real-server sync scenarios (scripts/sync-check.sh)
│   └── MINK/
│       ├── App/            main, AppDelegate + Shell (shortcut, menu bar, URLs), AppModel, Preferences
│       ├── Platform/       Panel (NSPanel, animation, frame probe), Shortcuts (Carbon), MenuBar, Gestures (swipe, BetterTouchTool)
│       ├── Design/         colours, cards, check circle; WebTheme (website tokens, habit palette)
│       ├── Window/         full window: MainWindow (sidebar, menu), HabitsPage, HabitForm, WindowPages
│       └── Features/       Root (rail, page host), Today, Tasks, Habits, Calendar, Insights, Settings
├── Tests/MINKCoreTests/    domain, store, sync (fake PostgREST with the real triggers), performance
├── Resources/              entitlements
└── scripts/                build-app, make-dmg, notarize, test, seed-demo, make-icon
```
