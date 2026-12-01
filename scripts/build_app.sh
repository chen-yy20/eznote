#!/bin/bash
# Build a universal (Apple silicon + Intel) EzNote.app into ./build.
# Pass --install to copy it into /Applications. Set VERSION to override the version string.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${VERSION:-0.4.0}"
ARCHS=(--arch arm64 --arch x86_64)

swift build -c release "${ARCHS[@]}"
BIN="$(swift build -c release "${ARCHS[@]}" --show-bin-path)/EzNote"

APP=build/EzNote.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/EzNote"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>EzNote</string>
    <key>CFBundleDisplayName</key><string>EzNote</string>
    <key>CFBundleIdentifier</key><string>com.roy.eznote</string>
    <key>CFBundleExecutable</key><string>EzNote</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>${VERSION}</string>
    <key>CFBundleVersion</key><string>${VERSION}</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP"
echo "Built $APP ($VERSION)"

if [[ "${1:-}" == "--install" ]]; then
    rm -rf /Applications/EzNote.app
    cp -R "$APP" /Applications/
    echo "Installed to /Applications/EzNote.app"
fi
