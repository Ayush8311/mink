#!/bin/bash
# Runs the real-server sync check (Sources/mink-sync-check) with a DEDICATED TEST ACCOUNT.
# Never use your personal account. The check only creates/changes records named
# "[mink-sync-check] …" and tombstones them at the end.
#
#   MINK_TEST_EMAIL=test@example.com ./scripts/sync-check.sh      # asks for the password
#   Optional second test account for the account-switch check:
#   MINK_TEST_EMAIL_B=… MINK_TEST_PASSWORD_B=… ./scripts/sync-check.sh
set -euo pipefail
cd "$(dirname "$0")/.."
env_value() { [ -f ../.env ] && grep -E "^$1=" ../.env | tail -1 | cut -d= -f2- | tr -d '"' || true; }
export MINK_SUPABASE_URL=${MINK_SUPABASE_URL:-$(env_value VITE_SUPABASE_URL)}
export MINK_SUPABASE_KEY=${MINK_SUPABASE_KEY:-$(env_value VITE_SUPABASE_PUBLISHABLE_KEY)}
[ -n "$MINK_SUPABASE_URL" ] || { echo "No Supabase URL (.env VITE_SUPABASE_URL)." >&2; exit 2; }
if [ -z "${MINK_TEST_EMAIL:-}" ]; then read -r -p "Test account email: " MINK_TEST_EMAIL; fi
if [ -z "${MINK_TEST_PASSWORD:-}" ]; then read -r -s -p "Test account password: " MINK_TEST_PASSWORD; echo; fi
export MINK_TEST_EMAIL MINK_TEST_PASSWORD
swift build -c release --product mink-sync-check >/dev/null
exec "$(swift build -c release --product mink-sync-check --show-bin-path)/mink-sync-check"
