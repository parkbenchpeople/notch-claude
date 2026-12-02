#!/bin/sh
# Builds build/Notch Claude.app (needs Swift 6: the Xcode Command Line Tools are enough).
set -e
cd "$(dirname "$0")"
APP="build/Notch Claude.app"
VERSION="1.0.0"

swift build -c release
BIN="$(swift build -c release --show-bin-path)/NotchClaude"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/NotchClaude"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Notch Claude</string>
  <key>CFBundleDisplayName</key><string>Notch Claude</string>
  <key>CFBundleIdentifier</key><string>com.parkbenchpeople.notchclaude</string>
  <key>CFBundleExecutable</key><string>NotchClaude</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSUIElement</key><true/>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHumanReadableCopyright</key><string>Parkbench People (github.com/parkbenchpeople). Based on Touchbar Claude by Janelle Tan. MIT licence.</string>
</dict></plist>
PLIST
codesign --force --sign - "$APP" >/dev/null 2>&1 || true
echo "Built $APP"
