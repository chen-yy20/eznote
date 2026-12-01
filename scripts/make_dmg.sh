#!/bin/bash
# Build EzNote.app and package it as build/EzNote-<version>.dmg with a styled
# drag-to-Applications window and first-launch instructions.
set -euo pipefail
cd "$(dirname "$0")/.."

export VERSION="${VERSION:-0.2.0}"
./scripts/build_app.sh

VOL="EzNote ${VERSION}"
DMG="build/EzNote-${VERSION}.dmg"
README_NAME="安装说明.txt"
WORK="$(mktemp -d)"
STAGE="$WORK/stage"
RW="$WORK/rw.dmg"
trap 'hdiutil detach "/Volumes/$VOL" -quiet 2>/dev/null || true; rm -rf "$WORK"' EXIT

mkdir -p "$STAGE/.background"
cp -R build/EzNote.app "$STAGE/"
ln -s /Applications "$STAGE/Applications"
cp scripts/dmg_readme.txt "$STAGE/$README_NAME"
swift scripts/make_dmg_background.swift "$WORK/bg.png" 1
swift scripts/make_dmg_background.swift "$WORK/bg@2x.png" 2
tiffutil -cathidpicheck "$WORK/bg.png" "$WORK/bg@2x.png" -out "$STAGE/.background/background.tiff" 2>/dev/null

hdiutil detach "/Volumes/$VOL" -quiet 2>/dev/null || true
hdiutil create -volname "$VOL" -srcfolder "$STAGE" -fs HFS+ -format UDRW -ov "$RW" >/dev/null
hdiutil attach "$RW" -noautoopen -quiet

osascript <<APPLESCRIPT
tell application "Finder"
    tell disk "$VOL"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        -- Background is 660x440; Finder shows scrollbars unless the window is ~16pt larger.
        set bounds of container window to {200, 120, 876, 604}
        set opts to icon view options of container window
        set arrangement of opts to not arranged
        set icon size of opts to 100
        set text size of opts to 13
        set background picture of opts to file ".background:background.tiff"
        set position of item "EzNote.app" of container window to {170, 150}
        set position of item "Applications" of container window to {490, 150}
        set position of item "$README_NAME" of container window to {570, 318}
        update without registering applications
        delay 1
        close
    end tell
end tell
APPLESCRIPT

sync
hdiutil detach "/Volumes/$VOL" -quiet
rm -f "$DMG"
hdiutil convert "$RW" -format UDZO -imagekey zlib-level=9 -o "$DMG" >/dev/null
echo "Created $DMG"
