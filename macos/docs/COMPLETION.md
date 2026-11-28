# Completion audit and checklist (round 2, 2026-11-09)

Audit of `macos/` against the original brief and the round-2 brief, before changes.
✅ done and verified here · 🟡 partial · ❌ missing · 🧪 needs manual/real-world test.

## State found at the start of round 2

| Area | Status | Notes |
|---|---|---|
| Floating panel (NSPanel, Liquid Glass, slide, Esc/outside click, displays) | ✅ | Preserved unchanged. |
| Panel pages: Today, Tasks, Habits, Calendar, Insights, Settings, Account | ✅ | Compact designs, not the website's. |
| Full application window | ❌ | Only the panel existed; MINK had no window, Dock icon or main menu. |
| Website-parity Habits (overview card, habit × day grid, form) | ❌ | Panel has a compact list with a week strip. |
| Habit form parity: duplicate-name check, name counter, emoji picker, custom colour, stats, preview | 🟡 | Panel editor lacked the duplicate check, picker, custom colour, preview, stats. |
| Tasks: create/edit/delete/complete/undo/notes/date/time/priority/lists/reorder/postpone/overdue | ✅ | Matches Android; no recurring tasks exist in any client (none added). |
| Website task card look (priority tint over the card) | ❌ | Panel uses Reminders-style "!!" marks. |
| Insights parity with the website's section (4 tiles, 7-day chart, summary) | 🟡 | Panel has a compact variant. |
| Shared state between interfaces | n/a | Only one interface existed. |
| Local DB, offline, outbox, sync engine | ✅ | 48 tests against a fake server. |
| Real Supabase sync | 🧪 | Never run: no network here, no test account. |
| Global ⌥Space, recorder, menu bar | ✅ code / 🧪 | Registration verified; pressing it needs a person. |
| Vertical swipe, BTT edge gesture, multi-display, VoiceOver | 🧪 | |
| Packaging (app, DMG, hardened runtime, notarize script) | ✅ | No Developer ID, so not distributable. |

## Plan (what round 2 changes)

1. Full window: `NSWindow` + `NavigationSplitView` sidebar, same `AppModel`; Dock icon
   and main menu only while the window is open; opened from the panel, menu bar,
   `mink://window`, ⌘0, or launching MINK again.
2. Habits page in the window rebuilt from the website's components (see the visual
   checklist below).
3. Window versions of Today, Tasks (website task cards), Calendar, Insights
   (website section), Settings, Account; panel components reused where they fit.
4. Shared state: one `AppModel`, one database, one sync engine; each interface keeps
   only its own navigation.
5. Real sync: a runnable check (`scripts/sync-check.sh`) for a dedicated test account,
   since this environment has no network.
6. Re-measure memory, CPU and frame pacing; rerun all tests.

## Habits visual checklist (website source → native)

| Website element (source) | Native | Status |
|---|---|---|
| Page background `--color-bg` #f6f5f1 / #161816, content max 1240, 24 px gaps | `WebTheme` tokens, `WebPage` | ✅ |
| `.card`: surface, 1 px border, radius 20, card shadow | `webCard()` | ✅ |
| MonthlyOverview: eyebrow (This month / Past month / Upcoming, accent text, uppercase 12), title 28/650, arrows + Today (disabled on today) | `MonthlyOverviewCard` | ✅ |
| Overview stats: Habits · Done today x/y · Check-ins in <Month>, dividers, rounded 22 numbers, animated | same | ✅ |
| ProgressRing 84/8: accent-soft track, accent arc, rounded %, fades at 0, "—" when no data; "Completion" + caption | `WebProgressRing` | ✅ |
| Narrow layout (< 960): heading row above metrics | `ViewThatFits` | ✅ |
| HabitCalendar card: "Habits" 17/600, "N tracked · Month YYYY" / "Week of …", Week/Month segmented, week arrows + range | `HabitCalendarCard` | ✅ |
| Grid: 208 px sticky habit column, day columns ≥ 29 px (week ≥ 52), horizontal scroll starting at today | `HabitGrid` | ✅ |
| Day header: weekday (narrow / short in week view), number in 24 px circle, today filled accent, weekend muted | same | ✅ |
| Column tints: weekend `--color-weekend`, today `--color-accent-tint` | same | ✅ |
| HabitLabel: 32 px icon chip (habit soft/ink), name 14/500, meta "78% · 7/9 🔥3" (streak warm), hover fill + pencil, click edits | `HabitLabelView` | ✅ |
| CompletionButton: 26 px (week 32) rounded square r 8; fill / done accent with drawn tick / today ring / future outline; hover, press scale 0.9 | `CompletionSquare` | ✅ |
| Footer "Daily" row with meters (6×20, accent 45 %, today 100 %) | `DayMeter` | ✅ |
| Legend (Completed, Not completed, Today, Upcoming) + ghost "Add habit" | `LegendView` | ✅ |
| Empty state: 48 px accent-soft icon, "Start with one habit", primary "Add a habit" | `WebEmptyState` | ✅ |
| Habit palette: soft = 86 % white mix, ink darkened to 3:1, on = white/ink; dark: 24 % / 55 % re-derivation | `HabitPalette` (exact port) | ✅ |
| HabitFormModal: title, description, preview row, stats (editing), Name with n/40 counter and errors incl. duplicate name, 8-column icon grid + Choose emoji tile, Repeat on M T W T F S S + "7 days per week · Every day", Color swatches + Custom, Delete / Cancel / Save | `HabitFormSheet` | ✅ |
| Emoji picker | macOS Character Viewer (the native emoji picker) | ✅ native equivalent |
| Custom colour picker sheet | macOS colour panel (`ColorPicker`) | ✅ native equivalent |
| Month title slide on navigation, checkmark draw, ring transition | SwiftUI transitions | ✅ |
| Keyboard: arrows move between cells | Tab/Shift-Tab between checks (native focus) | 🟡 arrows not ported |
| Theme: light/dark tokens, system | Device appearance setting applies to both windows | ✅ |

## Result of round 2

| Area | Status | Evidence |
|---|---|---|
| Full application window (sidebar: Today, Tasks, Habits, Calendar, Insights, Settings, Account; main menu; Dock icon while open) | ✅ | Screenshots in Dark and Light; builds clean |
| Habits parity with the website | ✅ | Checklist above; side-by-side screenshots against the website's structure and tokens |
| Tasks in the window (website priority-tinted cards, lists, editor, New Task sheet) | ✅ | Same TasksView/rules as the panel; 48 tests unchanged and passing |
| Today, Calendar, Insights (website section + task figures) in the window | ✅ | Screenshots |
| Shared state | ✅ by construction | One `AppModel` instance feeds both; every write goes through `MinkStore`, whose change callback reloads the single snapshot both interfaces render. Manual check: MANUAL-TESTS.md §4 |
| Panel preserved | ✅ | Same look (screenshot); open/close 117–120 fps after the changes |
| Real Supabase sync | 🧪 tool ready, not run | `scripts/sync-check.sh`; this environment can't resolve the Supabase host (DNS blocked) |
| ⌥Space pressed, trackpad, displays, VoiceOver, BTT | 🧪 | MANUAL-TESTS.md §2–5 |
| Public distribution | ❌ | Needs a Developer ID certificate, then notarize.sh |
