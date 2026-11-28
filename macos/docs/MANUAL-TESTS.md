# Manual test plan

Things that need a person, real hardware or the real server. Each step says what to do
and what should happen. Build first: `cd macos && ./scripts/build-app.sh && open build/MINK.app`.
Record results in TESTING.md (date, macOS version, pass/fail, notes).

## 1. Real Supabase sync (highest priority)

Use a **dedicated test account**, never your personal one. Create it in the web app
(or Supabase → Authentication → Users). Optionally a second test account B.

**A. Automated scenarios against the real server** (two to three simulated devices,
throwaway databases, only touches records named `[mink-sync-check] …`):

```bash
cd macos
MINK_TEST_EMAIL=you+minktest@example.com ./scripts/sync-check.sh         # asks for the password
# with the account-switch check:
MINK_TEST_EMAIL=… MINK_TEST_EMAIL_B=… MINK_TEST_PASSWORD_B=… ./scripts/sync-check.sh
```

Expect `ALL CHECKS PASSED`. It covers: sign-in, ownership, create → other device,
field formats the web and Android read, last-writer-wins, un-check, offline outbox,
retry without duplicates, sticky deletion (also on a fresh full pull), account switch,
cleanup. From Claude Code you can run it with `! ./scripts/sync-check.sh`.

**B. Across the three real apps** (same test account signed in on all three):

| # | Do | Expect |
|---|---|---|
| 1 | Mac: add task "Sync A" for today, priority High, in a new list "Sync list" | Web (refresh or wait for realtime) and Android show it, red-tinted, in the list |
| 2 | Android: tick "Sync A" | Mac panel and window show it completed within seconds while open (Realtime), or on next open |
| 3 | Web: un-tick it; Mac: reopen the panel | Pending again on the Mac |
| 4 | Mac (Wi-Fi off): edit "Sync A" → "Sync A offline"; quit MINK; Wi-Fi on; open MINK | Edit reaches web and Android; Account page shows "Synced" |
| 5 | Phone offline: edit the task; Mac: delete it; phone online | Deleted everywhere; it never comes back (restart each app) |
| 6 | Mac window: new habit "Sync H", Mon/Wed/Fri, emoji, custom colour; tick today | Web Habits grid shows it with the same icon, colour, schedule and today's check |
| 7 | Web: tick yesterday for "Sync H" | Mac window grid shows yesterday checked; streak updates |
| 8 | Phone: Settings → completed tasks "After 7 days" | Mac Settings shows "After 7 days" |
| 9 | Mac: sign out (Account) | Mac shows no data; web and phone still have everything |
| 10 | Mac: sign in as account B | Only B's data; none of A's appears at any point |

## 2. Global shortcut and menu bar

| # | Do | Expect |
|---|---|---|
| 1 | Click into Safari or another app, press ⌥Space | Panel slides in; Safari stays the active app (its menu bar stays) |
| 2 | Press ⌥Space again | Panel slides out |
| 3 | Settings → Keyboard shortcut → click the shortcut, press ⌃⌥M | Shows ⌃⌥M; ⌥Space no longer does anything; ⌃⌥M toggles |
| 4 | Record ⌘Space (Spotlight's) | Either it's refused with "Another app is already using this shortcut" and the old one stays, or Spotlight keeps priority (system shortcuts can't always be detected); note which |
| 5 | Turn "Open MINK from anywhere" off | No shortcut works; turn on again restores it |
| 6 | Restart MINK | The custom shortcut is kept |
| 7 | Settings → Show MINK in menu bar on | Icon appears; click toggles the panel; right-click shows Today, Tasks, Open MINK Window, Settings, Quit |
| 8 | Turn it off | Icon disappears completely; shortcut still works |

## 3. Trackpad

| # | Do | Expect |
|---|---|---|
| 1 | Panel on Today; two-finger swipe up (natural scrolling on) | Next page (Tasks); one page per swipe, a light haptic |
| 2 | On Tasks with a long list: swipe up | The list scrolls; only once at its bottom does a further swipe go to Habits |
| 3 | Swipe down at the top of a list | Previous page |
| 4 | Swipe left/right on a task | Done / Tomorrow / Delete actions, no page change |
| 5 | Settings → Navigation off | Swipes only scroll |
| 6 | Window: scroll the Habits grid sideways on a narrow window | Grid scrolls horizontally, habit column stays |

**BetterTouchTool** (only if installed): Settings → Trackpad edge gesture on → follow
the four steps shown. Swipe two fingers in from the left edge: panel toggles. MINK
never changes BTT's settings itself.

## 4. Window ↔ panel shared state

| # | Do | Expect |
|---|---|---|
| 1 | Open the window (panel's window button, menu bar, `open mink://window`, or open MINK.app again) | Dock icon and menu bar appear; closing the window removes the Dock icon |
| 2 | Window on Habits; ⌥Space; tick a habit in the panel | The grid cell in the window fills immediately |
| 3 | Complete a task in the window's Today | Panel's Today/Tasks show it completed |
| 4 | Change Appearance to Dark in either Settings | Both window and panel switch |
| 5 | ⌘N / ⇧⌘N in the window | New task / New habit sheets |

## 5. Displays, appearance, accessibility

| # | Do | Expect |
|---|---|---|
| 1 | Second display: put the pointer on it, ⌥Space | Panel opens on that display, full height, left edge |
| 2 | Unplug the display while the panel is open | Panel moves to the remaining display |
| 3 | System Settings → Appearance Light/Dark/Auto with MINK Appearance = System | Panel and window follow live |
| 4 | System Settings → Accent colour (e.g. Purple), then Multicolor | MINK uses purple; Multicolor returns to MINK green |
| 5 | Accessibility → Display → Reduce motion | Panel fades instead of sliding; page/month transitions shorter |
| 6 | VoiceOver (⌘F5): navigate the rail, a task, a habit grid cell | Each reads a name and state (e.g. "Read, Monday November 9, not done") |

## 6. Tasks, ⌘T and the task calendar (round 3)

| # | Do | Expect |
|---|---|---|
| 1 | Window → Tasks | Inbox: Add a task, General Tasks, Lists tiles; no Today section |
| 2 | Click "New list", type "Groceries", Return | A new tile appears; the tile opens the list; "‹ Inbox" (⌘[) goes back |
| 3 | Right-click a tile → Rename; then → Delete List… | Rename in place. Delete asks "Delete List, Keep Tasks" (tasks move to General Tasks) or "Delete List and N Tasks" |
| 4 | Quit MINK (⌘Q) and reopen | Lists and their tasks unchanged |
| 5 | On each page (Today, Tasks, Habits, Calendar, Settings) press ⌘T | The New Task popup appears over the page, title focused; Esc closes, Return creates, Tab moves between fields |
| 6 | In the popup: name, High, list "Groceries", Tomorrow, Add time 9:30, notes | Task appears in the list and on the calendar tomorrow at 9:30 |
| 7 | Panel open (⌥Space), press ⌘T | Same popup over the panel |
| 8 | Settings → turn off "⌘T opens New Task" | ⌘T does nothing; File → New Task has no shortcut |
| 9 | Calendar: Month / Week / Day, arrows, Today (⇧⌘T) | Views switch; dates move; Today returns |
| 10 | Drag a task chip to another day (Month) or hour (Week/Day) | It moves; time kept in Month, set to the hour in Week/Day |
| 11 | Right-click a chip → Move to → Tomorrow | Rescheduled without dragging |
| 12 | Double-click an empty day / hour | Popup with that date (and time) filled in |
| 13 | Expand "Habit insights" | The former Insights page content |
