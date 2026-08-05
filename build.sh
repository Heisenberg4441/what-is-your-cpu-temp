#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

NAME="CPUTemp"
APP="$NAME.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"

# The deployment target must be pinned: these Command Line Tools default to a macOS
# newer than the one running, and LaunchServices then refuses the bundle with -10825.
swiftc -O -target "$(uname -m)-apple-macos13.0" \
    -o "$APP/Contents/MacOS/$NAME" Sources/*.swift \
    -framework AppKit -framework IOKit

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>       <string>$NAME</string>
    <key>CFBundleIdentifier</key>       <string>local.$NAME</string>
    <key>CFBundleName</key>             <string>$NAME</string>
    <key>CFBundlePackageType</key>      <string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    <key>LSMinimumSystemVersion</key>   <string>13.0</string>
    <!-- menu bar only: no Dock icon, no app switcher entry -->
    <key>LSUIElement</key>              <true/>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP" >/dev/null 2>&1 || true

echo "Built ./$APP  —  open it with:  open ./$APP"
