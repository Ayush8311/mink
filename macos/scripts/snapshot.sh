#!/bin/bash
# Captures MINK's own window in given states without bringing it forward or recording
# anything else on screen. Usage: scripts/snapshot.sh <out-dir> "tasks,calendar:week,composer"
# Uses a separate test database when MINK_DATA_DIR is set.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=$1; SPECS=$2; mkdir -p "$OUT"
branch=$(git branch --show-current)
profile=${MINK_PROFILE:-stable}
if [ "$branch" = feature/phase-3 ]; then
  profile=${MINK_PROFILE:-dev}
  if [ "$profile" != dev ]; then
    echo "The Phase 3 branch may only capture MINK Dev." >&2
    exit 1
  fi
fi
case "$profile" in
  stable) APP="${MINK_OUTPUT_DIR:-build}/MINK.app" ;;
  dev) APP="${MINK_OUTPUT_DIR:-build/dev}/MINK Dev.app" ;;
  *) echo "Expected MINK_PROFILE=stable or dev" >&2; exit 1 ;;
esac
LOG=$(mktemp)
MINK_SNAPSHOT="$SPECS" "$APP/Contents/MacOS/MINK" 2>"$LOG" &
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
if ! wait "$PID"; then
  cat "$LOG" >&2
  rm -f "$LOG"
  exit 1
fi
rm -f "$LOG"
