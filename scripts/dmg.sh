#!/bin/sh
# Packs .build/PoniMotion.app into a drag-to-Applications disk image named after the version (argument 1).
set -e
cd "$(dirname "$0")/.."
STAGE=.build/dmg
DMG=.build/PoniMotion-${1:-dev}.dmg
rm -rf "$STAGE" "$DMG"
mkdir -p "$STAGE"
cp -R .build/PoniMotion.app "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "PoniMotion ${1:-dev}" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
rm -rf "$STAGE"
echo "$DMG"
