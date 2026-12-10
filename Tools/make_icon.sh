#!/bin/zsh
# Regenerates FloaTimer/Resources/AppIcon.icns from Tools/make_icon.swift.
set -euo pipefail
cd "$(dirname "$0")/.."
WORK=$(mktemp -d)
ICONSET="$WORK/AppIcon.iconset"
mkdir -p "$ICONSET"
swift Tools/make_icon.swift "$WORK/icon_1024.png"
for s in 16 32 128 256 512; do
  sips -z $s $s "$WORK/icon_1024.png" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s * 2)) $((s * 2)) "$WORK/icon_1024.png" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o FloaTimer/Resources/AppIcon.icns
cp "$WORK/icon_1024.png" FloaTimer/Resources/AppIcon-1024.png
rm -rf "$WORK"
echo "Wrote FloaTimer/Resources/AppIcon.icns"
