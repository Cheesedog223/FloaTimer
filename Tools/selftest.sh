#!/bin/zsh
# End-to-end self-test: builds FloaTimer with -D SELFTEST, runs the scripted
# scenario in Tools/SelfTest, and captures ONLY FloaTimer's own windows
# (screencapture -l <windowID>) to /tmp/FloaTimer-build/selftest/*.png.
# Quit any running FloaTimer first: its global hotkeys would collide.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=/tmp/FloaTimer-build/selftest
APP="$OUT/FloaTimer.app"
rm -rf "$OUT"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -swift-version 6 -target arm64-apple-macos13.0 -D SELFTEST \
  FloaTimer/App/*.swift FloaTimer/Core/*.swift FloaTimer/Windows/*.swift FloaTimer/Views/*.swift \
  Tools/SelfTest/*.swift -o "$APP/Contents/MacOS/FloaTimer"
cp FloaTimer/Info.plist "$APP/Contents/Info.plist"
cp FloaTimer/Resources/*.wav "$APP/Contents/Resources/"
xattr -cr "$APP"; codesign --force --sign - "$APP" 2>/dev/null
defaults delete FloaTimer.selftest 2>/dev/null || true

run() {
typeset -A wins
"$APP/Contents/MacOS/FloaTimer" | while IFS= read -r line; do
  echo "$line"
  case "$line" in
    "WINDOW "*) id=${${line#WINDOW }%% *}
      # Real windows only; status-bar replicas report synthetic huge IDs.
      (( id < 2147483648 )) && wins[$id]=1 ;;
    "SNAP "*) name=${line#SNAP }
      for id in ${(k)wins}; do screencapture -x -o -l "$id" "$OUT/$name-$id.png" 2>/dev/null || true; done ;;
    DONE) pkill -f "$APP/Contents/MacOS/FloaTimer"; break ;;
  esac
done
}
run
# Second launch checks that settings and frame were restored from the first.
SELFTEST_PHASE=relaunch run
defaults delete FloaTimer.selftest 2>/dev/null || true
ls "$OUT"/*.png
