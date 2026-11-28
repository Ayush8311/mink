# Performance (macOS)

Measured 2026-11-09 on a MacBook Pro, **Apple M3 Pro, macOS 26.6.2, 120 Hz ProMotion
display**, release build (`./scripts/build-app.sh`), Liquid Glass panel.

Data: a separate database (`MINK_DATA_DIR`) filled by `scripts/seed-demo.py`: 12
habits, 770 check-ins over 120 days, 4 lists, 80 tasks (same scale as the Android
measurements in `docs/PERFORMANCE.md`).

Instruments isn't available (Command Line Tools only, no Xcode), so the tools were:
`footprint` and `vmmap` (memory), `top` (CPU), `leaks`, the app's own display-link frame
probe (`MINK_FRAME_PROBE=1`, see `Platform/Panel/FrameProbe.swift`), and its launch
timer (`MINK_LAUNCH_METRICS=1`, from the kernel's process start time). The panel was
driven with `open mink://…` URLs. The Mac also had other work running (load average
2–3; `swcd` and Siri indexing using ~40 % of a core during the later runs), so treat
frame numbers as a floor, not a lab result.

## Results

| What | Result |
|---|---|
| Launch, exec → ready | **73–84 ms** (5 runs). The first run of a freshly built binary: 503 ms (signature check of new code). Work in `applicationDidFinishLaunching`: 24–27 ms; 108 ms on the very first launch, which also builds and shows the panel. |
| Memory, hidden after launch | **31 MB** physical footprint |
| Memory, Today open | 32 MB (empty account: 44 MB with first-frame buffers) |
| Memory, after visiting every page | 76 MB |
| Memory, after 150 open/close + page-switch cycles | **82 MB open, 83 MB hidden**; a further 100 cycles didn't grow it. `leaks`: 14 KB total (framework-level). Open/close alone: 47 → 48 MB over 60 toggles. |
| CPU, hidden | **0.0 %** (`top`, 5 samples) |
| CPU, open and idle | 0.1 % |
| Panel open animation (warm) | **113–120 fps mean, 0–1 late frames** over ~300 ms (36 frames at 120 Hz) |
| Panel close animation | 114–120 fps, 0 late frames |
| First open after launch | 115–117 fps, 1–2 late frames (panel is pre-rendered 1.5 s after launch) |
| Page switch between the two kept-alive pages (Today ↔ Tasks) | 90–116 fps mean, worst frame 17–34 ms |
| Page switch to a page that must be built | 67–114 fps mean |
| Database: read everything (snapshot) | 0.26 ms (2.4 ms at 10× data) |
| Database: one write (complete a task) | 0.07 ms |
| Week + streak statistics | 2.2 ms (19 ms at 10× data: 120 habits, 8,100 check-ins) |
| Sync client cost (fake in-process server) | first push of 906 rows 40 ms; full pull into an empty device 11 ms; sync with no changes 11 ms |

Not measured: scrolling frame pacing and trackpad gestures (no way to synthesise
trackpad input here), real network sync latency (no network in this environment),
Intel Macs, 60 Hz external displays.

## Round 2: with the full window

| What | Result |
|---|---|
| Hidden (panel only, after launch) | 31 MB, unchanged |
| Window open on Habits (12 habits × 30-day grid) | 104 MB |
| Window after visiting all seven pages | 104 MB (only the visible page exists) |
| CPU, window open and idle | 0.0 % |
| Panel open / close after the round-2 changes | 117–120 fps, 0–1 late frames |

The window costs ~70 MB while it's open, mostly the grid's ~400 SwiftUI controls and the
window's backing store. Closing it releases the view hierarchy (the window object is
kept for a fast reopen).

## What was changed because of these measurements

| Finding | Change |
|---|---|
| Sliding pages vertically (`offset`) dropped switches to 57–76 fps: AppKit repositioned the lists' `NSScrollView`s every frame (~14 ms). A render-time `visualEffect` offset was no better. | Pages crossfade (measured 116–120 fps on an idle system); the rail's sliding highlight shows direction. |
| Keeping all five pages alive settled at ~120 MB. Rebuilding every page on each switch kept memory lower but hitched (worst frames 30–70 ms) and churned the heap. | Keep the current and previous page alive: 76–83 MB settled, instant Today ↔ Tasks. |
| First open after launch built the SwiftUI hierarchy during the animation (2 late frames, worst 25 ms). | The panel is rendered once off screen 1.5 s after launch (not part of launch time). |

## Design rules that keep it light

- One material view (glass) for the whole panel; no nested blurs, no SwiftUI shadows
  on rows; the window shadow is the window server's.
- Nothing runs while hidden: the minute timer (for "overdue" labels), the Realtime
  socket and its heartbeat, and the outside-click monitor exist only while the panel is
  visible. Background sync is scheduled by macOS (`NSBackgroundActivityScheduler`,
  6 h) and connectivity changes come from `NWPathMonitor`; there is no polling.
- All disk work runs on the `MinkStore` actor, all network work on the sync actors;
  the UI holds plain value snapshots and only reassigns the parts that changed, so
  views that don't read them aren't re-rendered.
- Insights are computed off the main thread, only while that page is visible.
- No third-party dependencies; system SQLite; no charting framework (the chart is
  seven shapes).

## Repeating the measurements

```bash
cd macos && ./scripts/build-app.sh
D=$(mktemp -d); MINK_DATA_DIR=$D ./build/MINK.app/Contents/MacOS/MINK & sleep 2; kill %1
python3 scripts/seed-demo.py $D/mink.sqlite
MINK_DATA_DIR=$D MINK_FRAME_PROBE=1 MINK_LAUNCH_METRICS=1 ./build/MINK.app/Contents/MacOS/MINK &
open mink://toggle                      # frame lines appear on stderr
footprint -p $(pgrep -x MINK) | grep phys_footprint
./scripts/test.sh -c release            # prints the [perf …] lines
```
