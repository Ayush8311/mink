#!/bin/bash
# Package a production bundle. Ad-hoc builds are explicitly labelled Test.
set -euo pipefail
cd "$(dirname "$0")/.."
OUTPUT=${MINK_OUTPUT_DIR:-"$PWD/build"}
APP="$OUTPUT/MINK.app"
[ -d "$APP" ] || { echo "Run scripts/build-app.sh first." >&2; exit 1; }
VERSION=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist")
ARCH=$(lipo -archs "$APP/Contents/MacOS/MINK" | tr ' ' '-')
LABEL=
if [ -z "${SIGN_IDENTITY:-}" ]; then LABEL=-Test; fi
DMG="$OUTPUT/MINK-macOS-$ARCH-v$VERSION$LABEL.dmg"
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
ditto "$APP" "$STAGE/MINK.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "MINK $VERSION${LABEL:+ Test}" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null
if [ -n "${SIGN_IDENTITY:-}" ]; then codesign --force --timestamp -s "$SIGN_IDENTITY" "$DMG"; fi
hdiutil verify "$DMG" >/dev/null
echo "$DMG"
