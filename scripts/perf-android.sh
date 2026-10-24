#!/bin/zsh
# Measures cold start and frame times of an installed MINK build on the connected
# device or emulator. Usage: scripts/perf-android.sh com.ayush8311.habit.staging
# Tab coordinates assume a 1080x2400 screen. See docs/PERFORMANCE.md.
adb=${ANDROID_HOME:-$HOME/Library/Android/sdk}/platform-tools/adb
PKG=$1; ACT=com.ayush8311.habit.MainActivity
echo "device: $($adb shell getprop ro.product.model) API $($adb shell getprop ro.build.version.sdk)"
$adb shell dumpsys display | grep -o 'renderFrameRate [0-9.]*' | head -1
echo "== cold start (am start -W TotalTime, ms)"
times=()
for i in {1..10}; do
  $adb shell am force-stop $PKG; sleep 1
  t=$($adb shell am start -W -n $PKG/$ACT | grep TotalTime | tr -dc 0-9); times+=$t; sleep 2
done
echo "runs: ${times[*]}"
echo ${times[*]} | tr ' ' '\n' | sort -n | awk '{a[NR]=$1} END{print "median:", (a[5]+a[6])/2, " min:", a[1], " max:", a[NR]}'
frames() {
  $adb shell dumpsys gfxinfo $PKG | grep -E 'Total frames rendered|Janky frames:|50th percentile|90th percentile|95th percentile|99th percentile|Number Slow UI|Number Frozen'
}
tab() { $adb shell input tap $1 2292; sleep 0.8; }
scenario() { echo "== $1"; $adb shell dumpsys gfxinfo $PKG reset >/dev/null; }
sleep 2
tab 108
scenario "Tasks: 10 flings"
for i in {1..5}; do $adb shell input swipe 540 1800 540 500 150; sleep 0.7; $adb shell input swipe 540 500 540 1800 150; sleep 0.7; done; frames
tab 324
scenario "Habit: 10 flings"
for i in {1..5}; do $adb shell input swipe 540 1700 540 500 150; sleep 0.7; $adb shell input swipe 540 500 540 1700 150; sleep 0.7; done; frames
tab 540
scenario "Calendar: 10 flings"
for i in {1..5}; do $adb shell input swipe 540 1700 540 500 150; sleep 0.7; $adb shell input swipe 540 500 540 1700 150; sleep 0.7; done; frames
tab 756
scenario "Insights: 10 flings"
for i in {1..5}; do $adb shell input swipe 540 1700 540 500 150; sleep 0.7; $adb shell input swipe 540 500 540 1700 150; sleep 0.7; done; frames
scenario "Tab switching: 4 rounds of 5 tabs"
for r in {1..4}; do for x in 108 324 540 756 972; do tab $x; done; done; frames
