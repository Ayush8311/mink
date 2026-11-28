#!/bin/bash
# Builds MINK.app into macos/build/.
#
#   ./scripts/build-app.sh                 release build, ad-hoc signed (local use)
#   SIGN_IDENTITY="Developer ID Application: Name (TEAMID)" ./scripts/build-app.sh
#                                          signed for distribution (then notarize.sh)
#   CONFIG=debug ./scripts/build-app.sh    debug build
#
# Supabase values come from the repository's .env (VITE_SUPABASE_URL and
# VITE_SUPABASE_PUBLISHABLE_KEY, the same public values the web and Android apps use)
# or from MINK_SUPABASE_URL / MINK_SUPABASE_KEY. Secret or service-role keys are refused.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT=$(pwd)
CONFIG=${CONFIG:-release}
VERSION=$(cat VERSION)
BUILD_NUMBER=${BUILD_NUMBER:-$(git -C "$ROOT/.." rev-list --count HEAD 2>/dev/null || echo 1)}
branch=$(git -C "$ROOT/.." branch --show-current 2>/dev/null || true)
profile=${MINK_PROFILE:-stable}
if [ "$branch" = feature/phase-3 ]; then
  if [ "${MINK_PROFILE:-dev}" != dev ]; then
    echo "The Phase 3 branch may only build MINK Dev." >&2; exit 1
  fi
  profile=dev
fi
case "$profile" in
  stable) BUNDLE_ID=com.ayush8311.mink; NAME=MINK; SCHEME=mink; DEV=false; OUTPUT="$ROOT/build" ;;
  dev) BUNDLE_ID=com.ayush8311.mink.dev; NAME="MINK Dev"; SCHEME=mink-dev; DEV=true; OUTPUT="$ROOT/build/dev" ;;
  *) echo "Expected MINK_PROFILE=stable or dev" >&2; exit 1 ;;
esac
OUTPUT=${MINK_OUTPUT_DIR:-$OUTPUT}
APP="$OUTPUT/$NAME.app"

# ── Supabase configuration (public values only) ─────────────────────────────
env_value() { [ -f "$ROOT/../.env" ] && grep -E "^$1=" "$ROOT/../.env" | tail -1 | cut -d= -f2- | tr -d '"' || true; }
URL= KEY=
if [ "$DEV" = false ]; then
  URL=${MINK_SUPABASE_URL:-$(env_value VITE_SUPABASE_URL)}
  KEY=${MINK_SUPABASE_KEY:-$(env_value VITE_SUPABASE_PUBLISHABLE_KEY)}
fi
if [[ -n "$URL" && ! "$URL" =~ ^https://[a-zA-Z0-9.-]+/?$ ]]; then
  echo "Expected an HTTPS Supabase project URL." >&2; exit 1
fi
if [[ -n "$KEY" && ! "$KEY" =~ ^[A-Za-z0-9_.-]+$ ]]; then
  echo "Invalid Supabase client key format." >&2; exit 1
fi
if [[ "$KEY" == sb_secret_* ]]; then echo "Refusing a secret Supabase key. Use the publishable key." >&2; exit 1; fi
if [[ "$KEY" == eyJ* ]]; then
  PAYLOAD=$(echo "$KEY" | cut -d. -f2 | tr '_-' '/+'); while [ $(( ${#PAYLOAD} % 4 )) -ne 0 ]; do PAYLOAD="$PAYLOAD="; done
  if echo "$PAYLOAD" | base64 -d 2>/dev/null | grep -q '"role":"service_role"'; then echo "Refusing a service-role key." >&2; exit 1; fi
fi
[ -z "$URL" ] && echo "note: no Supabase URL found; this build runs local-only (sign-in unavailable)."

# ── Compile ─────────────────────────────────────────────────────────────────
ARCHS=${ARCHS:-arm64}
ARGS=(-c "$CONFIG" --product MINK --scratch-path "${MINK_SCRATCH_DIR:-$ROOT/.build}")
for a in $ARCHS; do ARGS+=(--arch "$a"); done
swift build "${ARGS[@]}"
BIN=$(swift build "${ARGS[@]}" --show-bin-path)/MINK

# ── Bundle ──────────────────────────────────────────────────────────────────
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/MINK"

ICONSET="$OUTPUT/AppIcon.iconset"
if [ ! -f "$OUTPUT/AppIcon.icns" ] || [ "$ROOT/scripts/make-icon.swift" -nt "$OUTPUT/AppIcon.icns" ]; then
  rm -rf "$ICONSET"; mkdir -p "$ICONSET"
  swift "$ROOT/scripts/make-icon.swift" "$ROOT/../public/pwa-512x512.png" "$OUTPUT/icon-1024.png"
  for s in 16 32 128 256 512; do
    sips -z $s $s "$OUTPUT/icon-1024.png" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
    sips -z $((s*2)) $((s*2)) "$OUTPUT/icon-1024.png" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o "$OUTPUT/AppIcon.icns"
fi
cp "$OUTPUT/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>$NAME</string>
  <key>CFBundleDisplayName</key><string>$NAME</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleExecutable</key><string>MINK</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSCalendarsFullAccessUsageDescription</key><string>MINK displays events from calendars you select and creates or updates events only when you confirm an export.</string>
  <key>NSSupportsAutomaticTermination</key><false/>
  <key>NSHumanReadableCopyright</key><string>© MINK</string>
  <key>UTExportedTypeDeclarations</key>
  <array><dict>
    <key>UTTypeIdentifier</key><string>com.ayush8311.mink.task</string>
    <key>UTTypeDescription</key><string>MINK Task Reference</string>
    <key>UTTypeConformsTo</key><array><string>public.data</string></array>
  </dict><dict>
    <key>UTTypeIdentifier</key><string>com.ayush8311.mink.task-list</string>
    <key>UTTypeDescription</key><string>MINK Task List Reference</string>
    <key>UTTypeConformsTo</key><array><string>public.data</string></array>
  </dict><dict>
    <key>UTTypeIdentifier</key><string>com.ayush8311.mink.dashboard-module</string>
    <key>UTTypeDescription</key><string>MINK Dashboard Module</string>
    <key>UTTypeConformsTo</key><array><string>public.data</string></array>
  </dict></array>
  <key>CFBundleURLTypes</key>
  <array>
    <dict>
      <key>CFBundleURLName</key><string>$BUNDLE_ID.url</string>
      <key>CFBundleURLSchemes</key><array><string>$SCHEME</string></array>
    </dict>
  </array>
  <key>MINKDevelopment</key><$DEV/>
  <key>MINKSupabaseURL</key><string>$URL</string>
  <key>MINKSupabaseKey</key><string>$KEY</string>
</dict>
</plist>
PLIST
plutil -lint "$APP/Contents/Info.plist" >/dev/null

# ── Sign (Hardened Runtime) ─────────────────────────────────────────────────
IDENTITY=${SIGN_IDENTITY:--}
TIMESTAMP=--timestamp=none; [ -n "${SIGN_IDENTITY:-}" ] && TIMESTAMP=--timestamp
codesign --force --options runtime $TIMESTAMP \
  --entitlements "$ROOT/Resources/MINK.entitlements" -s "$IDENTITY" "$APP"
codesign --verify --strict "$APP"
echo "Built $APP ($VERSION build $BUILD_NUMBER, signed: ${SIGN_IDENTITY:-ad-hoc})"
