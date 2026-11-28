# MINK documentation

| Document | Covers |
|---|---|
| [ARCHITECTURE.md](ARCHITECTURE.md) | The web app, the native Android app and the legacy Capacitor app; modules and data flow |
| [SUPABASE.md](SUPABASE.md) | Tables, write guards, Row Level Security, project setup, schema changes, safe data handling |
| [SYNC.md](SYNC.md) | Offline behaviour, the outbox, push/pull/merge rules, conflicts, sign-out, recovery |
| [MIGRATION.md](MIGRATION.md) | Upgrading from MINK 1.x (Capacitor) to 2.0 in place, safety properties, recovery |
| [WIDGETS.md](WIDGETS.md) | Home-screen widgets: setup, behaviour, live updates, troubleshooting |
| [ANDROID.md](ANDROID.md) | App identity, versioning, local builds, signing, CI and the release procedure |
| [PERFORMANCE.md](PERFORMANCE.md) | Measured start-up and frame times, and how to repeat them |
| [DESKTOP.md](DESKTOP.md) | The Windows (WinUI 3) and Linux (GTK 4) apps: architecture, shared rules and fixtures, platform integration, limitations |
| [DESKTOP-TESTING.md](DESKTOP-TESTING.md) | What was tested on Windows and Linux, what wasn't, and the manual test list |

No document contains passwords, keys or other secrets, and none should: signing
material lives in GitHub secrets and a password manager, Supabase admin credentials
in the Supabase dashboard.
