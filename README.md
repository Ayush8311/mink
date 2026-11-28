# MINK

MINK is a local-first habit tracker and task planner. Check in on habits, organize tasks into lists, and plan your day. Optional account sync shares supported data across macOS, Android, and the web.

## Download and install

| Platform | Where to start |
| --- | --- |
| macOS | [GitHub Releases](https://github.com/Ayush8311/mink/releases). Phase 2 targets Apple silicon and macOS 14 or later. Public installation requires a Developer ID-signed and notarized package. |
| Android | [GitHub Releases](https://github.com/Ayush8311/mink/releases). Choose the signed APK for direct installation. The native Android source targets Android 7 or later. |
| Web | [Open MINK in your browser](https://ayush8311.github.io/mink/). Local data belongs to the browser profile and origin. |

See [installation and upgrade instructions](https://github.com/Ayush8311/mink/blob/release/phase-2/docs/INSTALLATION.md) and [known Phase 2 limitations](https://github.com/Ayush8311/mink/blob/release/phase-2/docs/PHASE-2.md).

## macOS

The full window and sliding panel share a habit grid and task calendar. Use Compact for quick check-ins and Expanded for the monthly grid or calendar alongside your lists.

![Full-window MINK habit grid with demo data](docs/screenshots/macos-habits.png)

<img src="docs/screenshots/macos-panel.png" alt="Compact MINK panel showing several task lists with demo tasks" width="320">

## Privacy and sync

The apps support local use. With sync configured and an account signed in, data is sent to Supabase using the client publishable key and the account session. Per-user row-level policies govern access. Device-specific settings and notification permissions stay on the device. See [architecture](https://github.com/Ayush8311/mink/blob/release/phase-2/docs/ARCHITECTURE.md) and [Supabase setup](https://github.com/Ayush8311/mink/blob/release/phase-2/docs/SUPABASE.md).

## Development

The stable web and legacy Android sources are on `main`. The current macOS, native Android and web candidate sources are on [release/phase-2](https://github.com/Ayush8311/mink/tree/release/phase-2).

- `macos/` contains SwiftUI, AppKit, SQLite, and the macOS build and test scripts.
- `android-native/` contains Kotlin, Jetpack Compose, Room, and the Android Gradle build.
- `src/` contains the React web app. `android/` is the legacy Capacitor wrapper.
- `shared/` contains cross-platform test fixtures. `supabase/` contains migrations and policy tests.

Run `npm ci && npm test && npm run build && npm run verify` for web. Use [contributing](https://github.com/Ayush8311/mink/blob/release/phase-2/CONTRIBUTING.md) for platform setup and [releasing](https://github.com/Ayush8311/mink/blob/release/phase-2/docs/RELEASING.md) for packaging. Report reproducible problems via [GitHub Issues](https://github.com/Ayush8311/mink/issues), with the platform, version, and steps. Use [private disclosure](https://github.com/Ayush8311/mink/blob/release/phase-2/SECURITY.md) for security issues.
