# Shared between MINK clients

| Path | What | Used by |
|---|---|---|
| `fixtures/rules.json` | Rule cases (dates, tasks, schedules, streaks, progress, insights, calendar, colours, emoji, settings, merge decisions) | `tests/sharedFixtures.test.js` (web, against `src/lib`), `macos/.../SharedFixtureTests.swift`, `windows/tests/.../RuleFixtureTests.cs`, `linux/crates/mink-core/tests/fixtures.rs` |
| `icons/habit-icons.json` | The web app's lucide habit icons as SVG path data | Windows and Linux apps (drawn natively) |
| `icons/build-icons.mjs` | Regenerates `habit-icons.json` from `node_modules/lucide-react` | `node shared/icons/build-icons.mjs` |
| `icons/make-app-icons.mjs` | Windows MSIX logos/.ico and Linux hicolor icons from `public/pwa-512x512.png` | `node shared/icons/make-app-icons.mjs` |

When a rule changes, change it in the web app first, add or update its case here, and the
other suites tell you which ports need the same change. Values must be platform-neutral (day
keys, epoch ms, wire strings).
