#!/usr/bin/env bash
# Renders the daily card, load and trends screens with synthetic data (light + dark) into docs/screenshots.
# Usage: scripts/screenshots.sh [simulator name]   (default: first available iPhone simulator)
set -euo pipefail
cd "$(dirname "$0")/.."

SIMULATOR="${1:-$(xcrun simctl list devices available | grep -m1 -oE 'iPhone[^()]*' | sed 's/ *$//')}"
if [[ -z "$SIMULATOR" ]]; then
  echo "Kein iPhone-Simulator installiert: xcodebuild -downloadPlatform iOS" >&2
  exit 1
fi
OUT="$(pwd)/docs/screenshots"
mkdir -p "$OUT"

xcodegen generate --quiet
TEST_RUNNER_SCREENSHOT_DIR="$OUT" xcodebuild test \
  -project Cockpit.xcodeproj \
  -scheme Cockpit \
  -destination "platform=iOS Simulator,name=${SIMULATOR}" \
  -only-testing:CockpitTests/ScreenshotTests \
  | xcbeautify

echo "Screenshots in $OUT"
