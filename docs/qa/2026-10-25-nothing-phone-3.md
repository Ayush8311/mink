# MINK 2.0 staging: real-device QA on a Nothing Phone 3 (2026-10-25)

Labels: PASS = directly verified · FAIL = reproducible defect · BLOCKED = could not verify
(missing permission, credentials or safe data) · NOT TESTED · NEEDS MANUAL CONFIRMATION.

## 1. Device and build identity

| | Value |
|---|---|
| Phone | Nothing Phone 3, model `A024` (`Metroid`) (an emulator `emulator-5554` was also attached and was never used) |
| OS | Android 17 (SDK 37), Nothing OS build `C5.0-260924-2115` |
| Display | 1260×2800, 480 dpi; modes 60 / 90 / 120 Hz, `peak_refresh_rate=120.1`; GPU Adreno 825 |
| Phone settings seen | System dark mode on · font scale **1.3** · auto-rotate off · keyboard Gboard · locale en-GB |
| Installed staging app | `com.ayush8311.habit.staging`, versionName `2.0.0-staging`, versionCode 20000, installed 2026-10-24 23:10 |
| Matches source? | **Yes.** The APK pulled from the phone is byte-identical (SHA-256 `e8c4860a…1842a`) to `android-native/app/build/outputs/apk/staging/app-staging.apk`, built at `mink-2.0` HEAD `51dfccb` with a clean tree |
| Signing | Android Debug key (verified in the earlier session); not debuggable |
| Separate from production? | Yes. Production `com.ayush8311.habit` 1.0.1 (10001) and `com.ayush8311.habit.debug` 1.0.1-debug are installed separately and were not opened, changed or reinstalled |
| Permissions | INTERNET, ACCESS_NETWORK_STATE, RECEIVE_BOOT_COMPLETED, WAKE_LOCK, FOREGROUND_SERVICE (WorkManager) all granted. Widgets need no runtime permission |
| App state | **Signed out** (local only), theme setting Light, sections Both, retention 2 days. Data: 7 habits, 13 check-ins, 3 tasks, 1 list ("Useh"). App standby bucket 40 (rare) |
| Git | branch `mink-2.0`, HEAD `51dfccb`, clean tree; nothing pushed, merged or tagged |

## 2. What was done on the physical phone

All interaction went through `adb -s 000173571000041`, `uiautomator dump`, `input`, `screencap`,
`dumpsys` and `logcat`.

**Data changes:** one test habit, "QA 01", was created and then deleted through the app. The
staging app is signed out, so nothing reached the cloud. A local tombstone for that habit
remains; it would upload harmlessly on a future sign-in. Further test-data creation was
**denied by the session's permission system**, so every other data-changing test is BLOCKED.
The 7 habits, 13 check-ins and 3 tasks were never touched.

**Phone changes:**
- rotated temporarily with `settings put system user_rotation 1`, then restored to `0`;
- opened the launcher's "Add widget" dialog and **cancelled** it (no widget placed);
- ran `am force-stop` on the staging app 10 times for cold-start timing.

| Area | Test | Result |
|---|---|---|
| Build identity | Installed APK = HEAD build, separate package | PASS |
| Logs | Crash buffer: 0 MINK entries (crashes listed are Huawei HMS and ColorOS weather). App log during the session: no E/W/F lines | PASS |
| Habit | Renders; 7 habits; scrolls to the end (last row 96 px = 32 dp above the Add bar) | PASS |
| Habit | Bottom still reachable after: opening and dismissing the new-habit sheet with the keyboard; edit mode on and off; 8 rapid tab switches; Home → reopen; rotation ×4 | PASS (not reproduced; see 4.6) |
| Habit | Tapping the current tab scrolls to the top | PASS |
| Habit form | Keyboard opens and closes; ✓ on the keyboard saves; Back dismisses | PASS, with caveats 4.7 and 4.8 |
| Habit form | Colour picker: selection outline | **FAIL** (4.2) |
| Habit | Create and delete a habit (QA 01); count back to 7 | PASS |
| Tasks | Renders (Inbox, Today empty state, General Tasks, list card, Completed) | PASS |
| Calendar | Month view renders; selected day has a black outline; today has a green outline | PASS |
| Insights | Renders, scrolls | PASS |
| Settings | Renders, scrolls to the version line, sign-in offered (Supabase configured) | PASS |
| Status bar | Content scrolls under a 97 % opaque scrim; clock always readable | PASS |
| Offline banner | Shown while the phone was online | **FAIL** (4.1) |
| Banner layout | Banner covers the page's date line and content under it | **FAIL** (4.4) |
| Rotation | Landscape layout with nav rail; tab and scroll kept (4 of 5 runs) | PASS / not reproduced once (4.9) |
| Rotation | Nav rail labels cut off ("Calen", "Insig", "Setti") | **FAIL** (4.5) |
| Background / restart | Home → reopen keeps tab and scroll; data identical after 10 force-stop restarts | PASS |
| Widgets | Both providers registered (`TaskWidgetReceiver`, `HabitWidgetReceiver`, not zombie); in-app "Add a habits widget" opens the launcher's pin dialog ("mink staging", "mink habits 3 × 2") | PASS |
| Widgets | Picker / pin-dialog preview | **FAIL** (cosmetic, 4.10) |
| Widgets | Placing, rendering, updates, taps, configuration | NEEDS MANUAL CONFIRMATION |
| Performance | See section 6 | Measured |

## 3. Automated tests and builds (on the Mac)

| Command | Exit | Result |
|---|---|---|
| `npm test` | 0 | 106 tests, 106 pass, 0 fail |
| `npm run build` | 0 | built, PWA precache 30 entries |
| `npm run verify` | 0 | "Build check passed (base path /)" |
| `./gradlew cleanTestDebugUnitTest testDebugUnitTest --no-build-cache` | 0 | 50 tests, 0 failures, actually executed (not cached): SyncEngineTest 20, RepositoryTest 13, LegacyImporterTest 10, WidgetRulesTest 7 |
| `./gradlew lintDebug --rerun` | 0 | 0 errors, 57 warnings: GradleDependency 13, UnusedResources 12, NewerVersionAvailable 9, UnusedAttribute 8, ModifierParameter 5, UseKtx 5, AndroidGradlePluginVersion 2, ConfigurationScreenWidthHeight 1, UnsafeProtectedBroadcastReceiver 1, UseOfNonLambdaOffsetOverload 1 |

No staging rebuild was needed: the installed APK already equals HEAD.

## 4. Findings, with reproduction and root cause

### 4.1 "Offline" banner while online (HIGH)
**Repro (observed):**
1. Leave the staging app in the background for hours. Android blocked its network:
   `dumpsys connectivity` shows `BLOCKED 10468 on netId 236: 40`, then `UNBLOCKED … 11:57:39`
   when I opened it.
2. Open the app. The banner says "Offline. Everything still saves on this phone." on every
   tab, and Settings shows offline wording.

At the same time the phone was online: Wi-Fi was VALIDATED, `ping 8.8.8.8` worked, and TCP 443
was reachable. The banner stayed until the process was restarted. After a restart it was gone.

**Cause:** `data/sync/SyncScheduler.kt`, `SyncScheduler.start()`. The online flag is derived
from callbacks:
- `onLost` sets `online = connectivity.activeNetwork != null`.
- `ConnectivityManager.getActiveNetwork()` returns null while the app's network access is
  blocked (background restrictions; reason 40 = restricted mode plus low-power standby).
- When access is unblocked, no `onAvailable` arrives, because the networks were already
  available, and `onBlockedStatusChanged` / `onCapabilitiesChanged` aren't handled.

So one `onLost` while blocked (a mobile data network was replaced at 05:29, netId 242) leaves
the flag false until another network appears or the process restarts.

**Effect:** a false banner that covers content (4.4) and wrong sync wording in Settings. If
any sync path gates on `online`, it could also hold back syncing; `requestSync` itself
doesn't check the flag. Not verified signed in (BLOCKED, section 7).

**Fix direction (not implemented):** track the set of networks with INTERNET and VALIDATED
(or use `registerDefaultNetworkCallback` plus `onBlockedStatusChanged`), and re-read the state
in `onForeground()`.

### 4.2 Colour picker: the selected swatch loses its dark outline (MEDIUM, always)
**Repro:** Habit → Add new → Habit → scroll to Colour → tap swatches (Forest green, Amber, Plum,
Sage, Forest green). The accessibility state follows correctly ("Forest green, selected"),
but the selected swatch shows a 3 dp ring in the sheet's surface colour (white) with only a
hairline of the dark ring at its edge. Screenshot crops: `crop1.png`, `crop4.png` (scratchpad).
It isn't intermittent; it happens on every selection.

**Cause:** `ui/sheets/HabitFormSheet.kt`, `ColorPicker()`:
`.border(3.dp, colors.surface, CircleShape).border(2.dp, colors.text, CircleShape)`.
A Compose border draws after its content, so the outer modifier (the 3 dp surface ring) is
painted over the inner 2 dp `colors.text` ring. The custom-colour swatch uses the same chain,
so it has the same defect. Theme colours aren't the cause, and neither are stale state,
recomposition or clipping: the stored value and the "selected" flag are correct.

Taps change only the form's preview until **Add habit / Save**: the `color` state in
`HabitFormSheet` goes to `onSave`. In dark mode the same layering hides the light ring; this
follows from the code, but dark mode was not run on the phone, to avoid changing settings.

**Fix direction:** swap the order, or draw one ring with a gap: a 2 dp text-colour border,
then padding, then the fill.

### 4.3 Widgets can show the wrong "today" after a force-stop (MEDIUM, from code)
`widget/Widgets.kt`: `DayChangeReceiver.schedule()` runs only
- from `onEnabled` (when the first widget is added),
- after each midnight run,
- and on BOOT_COMPLETED / TIME_SET / TIMEZONE_CHANGED.

App start (`AppContainer.start()`) never re-arms it. A force-stop cancels the app's alarms,
whether from Settings → Force stop or a battery manager.

As a result, widgets keep yesterday's "today" until something else redraws them: a data
change, a sync, or opening the app (`widgets.refreshAll()`). That matches "widgets not
working" reports on OEM phones. Not reproduced on the phone, because it needs placed widgets
and a midnight. Glance sessions also end after inactivity, and live updates then depend on
`WidgetRefresher`, which runs only inside the app process.

No other widget defect was found in the code: manifest receivers, provider XML,
configuration activity, PendingIntents and the repository paths are consistent.

### 4.4 Status banner covers page content (MEDIUM)
`ui/MainScreen.kt`: the banner is an overlay at `statusBarsPadding()`, but `contentPadding.top`
is only `systemInsets.top + 8.dp`. On every page the eyebrow line (for example "SUNDAY,
OCTOBER 25, 2026", present in the UI tree at y=255) sits under the banner. Combined with 4.1,
this is visible all the time.

### 4.5 Landscape nav rail labels clipped (LOW)
**Repro:** rotate to landscape. The labels show as "Tasks", "Habit", "Calen", "Insig", "Setti".

**Cause:** `ui/MainScreen.kt`, `NavRail()`. `.width(88.dp)` is applied before
`.windowInsetsPadding(displayCutout ∪ navigationBars ∪ statusBars, Start + Vertical)`, so the
cutout inset is subtracted from the 88 dp, leaving less than the 80 dp label column. The
phone's 1.3 font scale makes the labels wider.

### 4.6 Habit page "can't scroll to the bottom": not reproduced; cause unconfirmed
With 7 habits, the bottom was reachable in every state tried (section 2). The code has no
fixed heights. A single `LazyColumn` with insets as content padding is used in
`HabitsScreen()`; the bottom padding is nav 56 + Add bar 74 + 32 dp + insets. The only
nested scroller is inside the sheets.

The report could not be traced, because a long list (20+ habits) is needed and creating test
habits was blocked. **The cause is not confirmed and no fix is recommended yet.** Candidates
to test with a long list:
- `animateItem()` while the list changes size;
- `ReorderState` after a drag in edit mode;
- the IME / `adjustResize` insets after the habit sheet closes with the keyboard up.

### 4.7 Back discards a half-filled form without asking (LOW)
I typed "QA test" in a new habit, pressed Back, and the sheet closed and the text was lost
(nothing saved). This may be intended; noted for the redesign.

### 4.8 Habit form: Save button below the keyboard (LOW)
With the keyboard up, **Add habit** is off-screen; the keyboard's ✓ key saves. Users who don't
know that must close the keyboard or scroll.

### 4.9 Tab changed from Habit to Tasks on the first rotation (seen once, NOT reproduced)
Seen in 1 of 5 rotations. The code (`selectTab` callers) has no rotation path that changes the
tab, and 4 repeats from various states kept the tab. Treat as unconfirmed.

### 4.10 Widget picker / pin preview is a blank "loading" card (LOW, cosmetic)
`res/xml/widget_*_info.xml`: `previewLayout="@layout/glance_default_loading_layout"`. The pin
dialog shows an empty light card with a dot (`s12-pin-dialog.png`). Users may think the
widget is broken before placing it.

### 4.11 Calendar and Insights count days before a habit's start differently (INFO)
On Oct 23 the Calendar says "7 of 7 done" and shades the day full ("Completed · before this
habit"). Insights says "Perfect days in October 0" and best day "6 of 7, Oct 24", because
`Stats.calendarDay` counts every checked or scheduled habit while Insights uses
`applicableHabits` (on or after the start). The file says this is a direct port of the web
rules, so it's probably intended, but it reads as inconsistent.

### 4.12 Nothing OS limits MINK to 90 Hz (PLATFORM)
While MINK is in front, `dumpsys display` shows `mAppRequestBaseModeRefreshRate=90.0`, and
SurfaceFlinger reports `vsyncRate=90.00 Hz` (sampled 3× mid-swipe). The system Settings app
gets 120 Hz on the same phone. MINK's code sets no frame rate (`grep` for
`preferredRefreshRate|setFrameRate`: none), so this is an OS per-app policy (probably for
sideloaded or unlisted apps). Check the phone's per-app refresh settings (section 9).

## 5. Add bar
- Code (`ui/components/AddBar.kt`): layout depends only on state (`single`, `tasksFirst`).
  Inside a task list or with one section hidden, it animates to a single-kind bar.
- On the phone: correct "‹ Habit · + Add new · Task ›" on Habit and Tasks after tab bursts,
  rotation, sheet open and dismiss, and Home → reopen. In landscape it is centred over the
  content.
- Inside a list (single "New task" mode): NOT TESTED, because opening the user's list wasn't
  needed and data creation was blocked. It is low risk to try by hand.
- Left- and right-handed layouts: **not supported** as a hand preference.
  - Settings has an "Add New – Order" choice (habits-tasks / tasks-habits) that only swaps
    which kind sits on which side.
  - The knob is always centred, and there is no left or right alignment of the bar.

## 6. Performance (physical phone)

Method: `am start -W` TotalTime; `dumpsys gfxinfo <pkg> reset`, then scripted `input swipe`
flings (5 up, 5 down at 90 ms) or taps, then the `gfxinfo` summary. Display ran at **90 Hz**
for MINK (budget 11.1 ms; 4.12). The APK is compiled as `verify`, not yet `speed-profile`,
which is what a fresh install gets.

| Scenario | Samples | Result |
|---|---|---|
| Cold start (force-stop → launch) | 9 valid runs (1 lost to a USB drop) | 141–186 ms, median 149 ms |
| Hot start (Home → launch) | 10 | 30–51 ms, median 39 ms |
| Habit, 10 flings | 6 runs | 444–445 frames each; janky 1.8–2.25 %; p50 7 ms; p90 8–14; p95 9–14; p99 21–23 ms |
| Calendar, 10 flings | 1 | 447 frames, 2.0 % janky, p50 7 / p90 8 / p95 9 / p99 21 ms |
| Insights, 10 flings | 1 | 487 frames, 1.85 %, p50 6 / p90 13 / p95 14 / p99 17 ms |
| Settings, 10 flings | 1 | 504 frames, 1.98 %, p50 6 / p90 7 / p95 9 / p99 18 ms |
| Tasks | n/a | page too short to scroll with 1 task (0 frames) |
| Tab switching, 20 switches (4 rounds × 5 tabs) | 2 runs | ~300 frames, **6.7–7.0 % janky**, p50 7–8 / p90 29–38 / p95 38–48 / p99 57–73 ms; exactly one "slow UI thread" frame per switch |
| Reference: system Settings app (120 Hz), 10 flings | 1 | 427 frames, 1.64 %, p50 7 / p90 9 / p95 9 / p99 18 ms |

**Reading:**
- Scrolling is on par with the system Settings app: about one late frame per fling, which is
  the fling's first frame.
- **Tab switching** is the clear weak spot: the first frame of each newly composed page takes
  30–70 ms on the UI thread. This is the same pattern as on the emulator, but worse here.

**Not measured:**
- opening and closing task lists, opening forms, completing a task or check-in, the colour
  picker (all need data changes or would be dominated by the sheet animation);
- widget update latency (no widget placed).

## 7. Sync, offline, migration
- Supabase is configured in the staging build ("Sign in or create an account" is offered).
  The staging app is signed out.
- **BLOCKED:**
  - phone ↔ web sync, duplicate and conflict handling, offline-edit-then-reconnect,
    deletion propagation and sign-in/out on the device;
  - why: there was no approved staging account session on the phone, and test-data creation
    was denied.
  - Needed: your approval to sign the staging app in to the throwaway account
    a dedicated test account (all its rows are known test data) and to create "QA" records there.
- **Automated evidence (PASS):** 20 `SyncEngineTest` cases cover:
  - push order, cursor pull with overlap, and last-writer-wins;
  - sticky tombstones, including edits and deletes in the middle of a pull;
  - owner switch wipe, the pristine default-habit drop, and no empty-cloud overwrite.
  The web sync model passes 106 tests.
- **Migration:**
  - 10 `LegacyImporterTest` cases pass on the JVM: the 1.0.1-shaped state, run-once with no
    duplicates, the old mirror never modified, unreadable data retried, newer schema refused,
    and a plain string accepted.
  - The emulator upgrade (1.0.1-debug → native debug, data preserved, mirror unchanged)
    passed **in the earlier session, on the emulator only**.
  - **Nothing migration-related was run on this phone**, because the staging package can't
    read production data by design. An in-place 1.0.1 → 2.0.0 upgrade on the phone needs a
    release-key-signed 2.0.0 build, which is still blocked on the signing password.

## 8. Severity-ranked list
1. HIGH: stuck "Offline" banner while online (4.1)
2. MEDIUM: colour-picker selection outline hidden (4.2)
3. MEDIUM: midnight widget refresh not re-armed after a force-stop (4.3, code)
4. MEDIUM: banner covers page content (4.4)
5. LOW: landscape rail labels clipped (4.5)
6. LOW: blank widget preview (4.10)
7. LOW: Back discards form text; Save hidden under the keyboard (4.7, 4.8)
8. UNCONFIRMED: Habit scroll-to-bottom (4.6); tab change on rotation (4.9)
9. INFO / PLATFORM: Calendar vs Insights counting (4.11); 90 Hz cap (4.12); tab-switch jank (section 6)

## 9. Needs your interaction
See the checklist in the chat summary. In short:
- place both widgets, then test taps and updates;
- try the long-list scroll case;
- try Add inside a list;
- check dark mode for the colour picker;
- check the per-app refresh-rate setting;
- approve a test-account sign-in for the sync tests.

## 10. Recommended next steps (by risk)
1. Fix the online detection (4.1) before release: it affects every user whose phone restricts
   background apps, and its banner hides content.
2. Re-arm `DayChangeReceiver` on every app start, and consider a widget `updatePeriodMillis`
   or WorkManager fallback (4.3). Then verify by hand with widgets placed.
3. Run the signed-in sync tests on the phone with the throwaway account.
4. Reproduce the Habit scroll report with 20+ habits before changing any layout code (4.6).
5. Quick UI fixes (no redesign needed):
   - the colour-ring order (4.2);
   - banner-aware top padding (4.4);
   - rail width outside the insets (4.5);
   - a real widget `previewLayout` or `previewImage` (4.10).
6. Tab-switch first-frame cost: keep recently used pages composed or lighten the first frame.
   Measure again on the phone after any change.
