#!/bin/bash
# Builds "WhatsApp CLI (unofficial).app" into build/.
set -euo pipefail
cd "$(dirname "$0")"
app="build/WhatsApp CLI (unofficial).app"
rm -rf build && mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
swiftc -O -parse-as-library -target "$(uname -m)-apple-macosx14.0" app/WhatsAppCLI.swift -o "$app/Contents/MacOS/WhatsAppCLI"
swift app/icon.swift build/AppIcon.iconset
iconutil -c icns build/AppIcon.iconset -o "$app/Contents/Resources/AppIcon.icns"
cp build/AppIcon.iconset/icon_256x256.png docs/icon.png
cp app/Info.plist "$app/Contents/Info.plist"
cp -R wa skill "$app/Contents/Resources/"
codesign --force --sign - "$app"
echo "Built: $app"
