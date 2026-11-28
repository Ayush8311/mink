#!/bin/bash
# Notarizes and staples the DMG. Needs a Developer ID–signed build (SIGN_IDENTITY) and a
# notarytool keychain profile, created once with:
#   xcrun notarytool store-credentials MINK --apple-id <id> --team-id <TEAMID>
set -euo pipefail
cd "$(dirname "$0")/.."
DMG=${1:?Pass the Developer ID-signed DMG path.}
PROFILE=${NOTARY_PROFILE:-MINK}
xcrun notarytool submit "$DMG" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$DMG"
spctl --assess --type open --context context:primary-signature -v "$DMG"
echo "Notarized $DMG"
