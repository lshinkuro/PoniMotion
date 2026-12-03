#!/bin/sh
# Regenerates Resources/AppIcon.icns from scripts/icon.swift.
set -e
cd "$(dirname "$0")/.."
TMP=$(mktemp -d)
swift scripts/icon.swift "$TMP/icon.png" >/dev/null
SET="$TMP/AppIcon.iconset"
mkdir "$SET"
for s in 16 32 128 256 512; do
  sips -z $s $s "$TMP/icon.png" --out "$SET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s * 2)) $((s * 2)) "$TMP/icon.png" --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$SET" -o Resources/AppIcon.icns
cp "$TMP/icon.png" docs/logo.png
rm -rf "$TMP"
echo Resources/AppIcon.icns
