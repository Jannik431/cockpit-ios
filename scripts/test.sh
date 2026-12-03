#!/usr/bin/env bash
# Generates the Xcode project and runs the unit tests in the simulator.
# Usage: scripts/test.sh [simulator name]   (default: first available iPhone simulator)
set -euo pipefail
cd "$(dirname "$0")/.."

SIMULATOR="${1:-$(xcrun simctl list devices available | grep -m1 -oE 'iPhone[^()]*' | sed 's/ *$//')}"
if [[ -z "$SIMULATOR" ]]; then
  echo "Kein iPhone-Simulator installiert: xcodebuild -downloadPlatform iOS" >&2
  exit 1
fi

xcodegen generate --quiet
xcodebuild test \
  -project Cockpit.xcodeproj \
  -scheme Cockpit \
  -destination "platform=iOS Simulator,name=${SIMULATOR}" \
  | xcbeautify
