#!/bin/bash
# Builds Paper Buddy as an iOS Simulator app bundle (no Xcode project needed).
# Usage: scripts/build-ios-sim.sh   → prints the path of the built .app
set -euo pipefail
cd "$(dirname "$0")/.."

APP=.build/ios-sim/PaperBuddy.app
SDK=$(xcrun --sdk iphonesimulator --show-sdk-path)
mkdir -p "$APP"

xcrun -sdk iphonesimulator swiftc \
  -target arm64-apple-ios17.0-simulator -sdk "$SDK" \
  -parse-as-library -module-name PaperBuddy -Onone -g \
  Sources/PaperBuddy/*.swift \
  -o "$APP/PaperBuddy"

cp Support/iOS-Info.plist "$APP/Info.plist"
codesign --force --sign - "$APP" >/dev/null
echo "$(pwd)/$APP"
