#!/bin/bash
# Builds "WhatsApp CLI (unofficial).app" into build/. With "release" also for Intel Macs, packed as a zip.
set -euo pipefail
cd "$(dirname "$0")"
app="build/WhatsApp CLI (unofficial).app"
rm -rf build && mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
touch build/.metadata_never_index  # keeps this copy out of Spotlight

archs=("$(uname -m)")
[ "${1:-}" = release ] && archs=(arm64 x86_64)
jobs=()
for arch in "${archs[@]}"; do
  swiftc -O -parse-as-library -target "$arch-apple-macosx14.0" app/WhatsAppCLI.swift -o "build/app-$arch" & jobs+=($!)
  swiftc -O -target "$arch-apple-macosx14.0" app/frames.swift -o "build/frames-$arch" & jobs+=($!)
done
swift app/icon.swift build/AppIcon.iconset & jobs+=($!)
for job in "${jobs[@]}"; do wait "$job"; done

lipo -create "${archs[@]/#/build/app-}" -output "$app/Contents/MacOS/WhatsAppCLI"
lipo -create "${archs[@]/#/build/frames-}" -output "$app/Contents/Resources/frames"
iconutil -c icns build/AppIcon.iconset -o "$app/Contents/Resources/AppIcon.icns"
cp app/Info.plist "$app/Contents/Info.plist"
cp -R wa skill LICENSE "$app/Contents/Resources/"
codesign --force --sign - "$app/Contents/Resources/frames" "$app"
[ "${1:-}" = release ] && ditto -c -k --keepParent "$app" build/WhatsApp-CLI-unofficial.zip
echo "Built: $app"
