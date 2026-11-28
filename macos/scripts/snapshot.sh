#!/bin/bash
# Captures MINK's own window in given states without bringing it forward or recording
# anything else on screen. Usage: scripts/snapshot.sh <out-dir> "tasks,calendar:week,composer"
# Uses a separate test database when MINK_DATA_DIR is set.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=$1; SPECS=$2; mkdir -p "$OUT"
LOG=$(mktemp)
MINK_SNAPSHOT="$SPECS" ./build/MINK.app/Contents/MacOS/MINK 2>"$LOG" &
PID=$!
seen=0
while kill -0 $PID 2>/dev/null; do
  lines=$(grep -c '^\[snapshot\]' "$LOG" || true)
  if [ "$lines" -gt "$seen" ]; then
    line=$(grep '^\[snapshot\]' "$LOG" | sed -n "${lines}p"); spec=$(echo "$line" | awk '{print $2}'); win=$(echo "$line" | awk '{print $3}')
    sleep 0.4; screencapture -x -o -l "$win" "$OUT/${spec//:/-}.png" && echo "captured $spec"
    seen=$lines
  fi
  sleep 0.2
done
rm -f "$LOG"
