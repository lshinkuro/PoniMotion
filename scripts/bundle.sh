#!/bin/sh
# Wraps the release binary into "PoniMotion.app" (as Poni's scripts/bundle.sh does).
set -e
cd "$(dirname "$0")/.."
APP=".build/PoniMotion.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/PoniMotion "$APP/Contents/MacOS/PoniMotion"
# Indonesian is the source language; macOS picks en.lproj when the system language is English.
cp -R Resources/*.lproj "$APP/Contents/Resources/"
cp Resources/AppIcon.icns Resources/three.min.js Resources/three.LICENSE "$APP/Contents/Resources/"
sed "s/__VERSION__/${1:-dev}/" Resources/Info.plist > "$APP/Contents/Info.plist"
codesign --force --sign - "$APP" # ad-hoc; no Developer ID yet
echo "$APP"
