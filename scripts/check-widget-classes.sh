#!/usr/bin/env bash
# Checks a minified build's R8 mapping: each Glance widget class must survive as its
# own class under its own name. If R8 merges them (it once folded TaskWidget into
# HabitWidget), Glance maps both widget types to one provider and Tasks widgets get
# redrawn as Habits widgets.
#
#   scripts/check-widget-classes.sh android-native/app/build/outputs/mapping/staging/mapping.txt
set -euo pipefail
mapping="${1:?usage: $0 <mapping.txt>}"
[ -f "$mapping" ] || { echo "No mapping file at $mapping" >&2; exit 1; }

status=0
for cls in TaskWidget HabitWidget TaskWidgetReceiver HabitWidgetReceiver; do
  name="com.ayush8311.habit.widget.$cls"
  if ! grep -qxF "$name -> $name:" "$mapping"; then
    echo "FAIL: $name is renamed or missing in $mapping" >&2
    status=1
  fi
done
# A merged class carries R8's synthetic class-id field.
if awk '/^com\.ayush8311\.habit\.widget\.(Task|Habit)Widget -> /{inside=1; next} /^[^ #]/{inside=0} inside && /\$r8\$classId/{found=1} END{exit !found}' "$mapping"; then
  echo "FAIL: a widget class was merged with another by R8 (\$r8\$classId present)" >&2
  status=1
fi
[ "$status" -eq 0 ] && echo "Widget classes intact: TaskWidget and HabitWidget are separate, unrenamed classes."
exit "$status"
