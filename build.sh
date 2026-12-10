#!/bin/zsh
# Direct-compile fallback for machines without full Xcode (Command Line Tools only).
# With Xcode installed, prefer:  xcodegen generate && xcodebuild ... (see FLOATIMER_SPEC.md §5)
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME=FloaTimer
# Build outside iCloud Drive: the file provider stamps extended attributes
# (com.apple.fileprovider, FinderInfo) onto files faster than they can be
# stripped, and codesign refuses to sign a bundle carrying them.
BUILD_DIR="/tmp/FloaTimer-build"
APP="$BUILD_DIR/$APP_NAME.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
ln -sfn "$BUILD_DIR" build

swiftc \
  -swift-version 6 \
  -target arm64-apple-macos13.0 \
  -O \
  FloaTimer/App/*.swift \
  FloaTimer/Core/*.swift \
  FloaTimer/Windows/*.swift \
  FloaTimer/Views/*.swift \
  -o "$APP/Contents/MacOS/$APP_NAME"

cp FloaTimer/Info.plist "$APP/Contents/Info.plist"
mkdir -p "$APP/Contents/Resources"
cp FloaTimer/Resources/*.wav FloaTimer/Resources/AppIcon.icns "$APP/Contents/Resources/"
# iCloud stamps xattrs on the copies too; codesign rejects a bundle carrying them.
xattr -cr "$APP"

# Ad-hoc signature; no sandbox entitlements in the dev build (sandbox is applied
# by the Xcode build via FloaTimer.entitlements).
codesign --force --sign - "$APP"

echo "Built $APP — run with: open $APP"
