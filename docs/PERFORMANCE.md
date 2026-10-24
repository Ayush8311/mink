# Performance (Android)

Measured 2026-10-24 on the **`staging`** build (minified and shrunk like release, not
debuggable; see [ANDROID.md](ANDROID.md)) with `scripts/perf-android.sh`. Raw output:
`docs/perf/`.

## Setup

- Emulator `sdk_gphone64_arm64`, Android 14 (API 34), 1080×2400, 60 Hz, on an Apple
  M3 Pro host, **host GPU** (`-gpu host`, Metal). Not a physical phone: treat the
  numbers as relative, and confirm on a real low-end device before relying on them.
- Data: a synthetic backup imported through Settings → Import backup:
  12 habits, 1,022 check-ins over 120 days, 4 lists, 80 tasks.
- Method: cold start = `am start -W` TotalTime after `am force-stop`, 10 runs.
  Frames = `dumpsys gfxinfo` after a reset, per scenario: 10 flings (5 up, 5 down),
  or 4 rounds of switching through all 5 tabs. At 60 Hz a frame has 16.7 ms.
- Baseline on the same emulator: the system Settings app, 10 flings: median 19 ms,
  p99 21 ms, 0.2 % janky frames.

## Results

`verify` = as installed from an APK (not yet compiled ahead of time);
`speed-profile` = after Android's background optimisation
(`cmd package compile -m speed-profile -f`), what users get after the phone has been
idle once.

| Scenario | verify: median / p90 / p99, janky | speed-profile: median / p90 / p99, janky |
|---|---|---|
| Cold start (TotalTime) | 258 ms median (233–420) | 236 ms median (206–295) |
| Tasks, 10 flings | 20 / 22 / 27 ms, 0.4 % | 20 / 21 / 22 ms, 0.2 % |
| Habit, 10 flings | 17 / 17 / 20 ms, 3.7 % | 17 / 17 / 19 ms, 2.9 % |
| Calendar, 10 flings | 17 / 17 / 18 ms, 4.6 % | 17 / 17 / 18 ms, 4.8 % |
| Insights, 10 flings | 16 / 17 / 21 ms, 2.1 % | 17 / 17 / 18 ms, 1.7 % |
| Tab switching, 20 switches | 19 / 26 / 34 ms, 14.4 % | 18 / 20 / 32 ms, 11.9 % |

Scrolling is on par with the system Settings app. **Tab switching** is the weakest
case: about 1.5 janky frames per switch (first frame of the newly composed page),
also when warm (14.7 % after a warm-up round, `verify`). A candidate improvement is
keeping recently used pages composed, or lighter first frames for Calendar and
Insights.

The same measurements with the emulator's software renderer (SwiftShader, the
default for headless emulators) are in `docs/perf/2026-10-24-swiftshader.txt`. They
are dominated by CPU rendering (the system Settings app itself shows a 31 ms median
there) and say nothing about phones.

## Repeating the measurement

```bash
cd android-native && ./gradlew assembleStaging
adb install -r app/build/outputs/apk/staging/app-staging.apk
# import a realistic backup in the staging app (Settings → Data → Import backup)
../scripts/perf-android.sh com.ayush8311.habit.staging
```

Check the GPU first: `adb shell dumpsys SurfaceFlinger | grep GLES` must not say
SwiftShader. The script's tab coordinates assume a 1080×2400 screen.
