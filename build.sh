#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

NAME="CPUTemp"
APP="$NAME.app"

# Единственный источник версии — тег. VERSION в окружении перебивает его (так
# делает workflow релиза), а вне git-клона остаётся заглушка.
VERSION="${VERSION:-$(git describe --tags --abbrev=0 2>/dev/null | sed 's/^v//' || true)}"
VERSION="${VERSION:-0.0.0-dev}"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# Universal binary. An arm64-only build simply will not launch on an Intel Mac —
# Rosetta translates the other direction only — and the release is meant for
# people who just download it.
#
# The deployment target must be pinned: these Command Line Tools default to a
# macOS newer than the one running, and LaunchServices then refuses the bundle
# with -10825.
slices=()
for arch in arm64 x86_64; do
    swiftc -O -target "$arch-apple-macos13.0" \
        -o "$APP/Contents/MacOS/$NAME-$arch" Sources/*.swift \
        -framework AppKit -framework IOKit
    slices+=("$APP/Contents/MacOS/$NAME-$arch")
done
lipo -create -output "$APP/Contents/MacOS/$NAME" "${slices[@]}"
rm -f "${slices[@]}"

cp packaging/AppIcon.icns "$APP/Contents/Resources/"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>        <string>$NAME</string>
    <key>CFBundleIdentifier</key>        <string>local.$NAME</string>
    <key>CFBundleName</key>              <string>$NAME</string>
    <key>CFBundleIconFile</key>          <string>AppIcon</string>
    <key>CFBundlePackageType</key>       <string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key>           <string>$VERSION</string>
    <key>LSMinimumSystemVersion</key>    <string>13.0</string>
    <!-- menu bar only: no Dock icon, no app switcher entry -->
    <key>LSUIElement</key>               <true/>
</dict>
</plist>
PLIST

# Ad-hoc signature. It is not a Developer ID, so a downloaded copy still trips
# Gatekeeper — see «Первый запуск» in the README — but the app needs a stable
# signature for the login item registration to survive.
codesign --force --sign - "$APP" >/dev/null 2>&1 || true

echo "Собрано: ./$APP  ($VERSION, $(lipo -archs "$APP/Contents/MacOS/$NAME"))"
