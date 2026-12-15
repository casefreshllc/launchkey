#!/bin/bash
# Builds LaunchKey.app (Apple Silicon + Intel) into ./build
# Needs only the Xcode Command Line Tools:  xcode-select --install
set -euo pipefail
cd "$(dirname "$0")"

APP="build/LaunchKey.app"
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "Compiling…"
swiftc -O -target arm64-apple-macos13.0  -o build/LaunchKey-arm64  Sources/main.swift
swiftc -O -target x86_64-apple-macos13.0 -o build/LaunchKey-x86_64 Sources/main.swift
lipo -create build/LaunchKey-arm64 build/LaunchKey-x86_64 -output "$APP/Contents/MacOS/LaunchKey"
rm build/LaunchKey-arm64 build/LaunchKey-x86_64

cp Resources/Info.plist "$APP/Contents/Info.plist"

echo "Making icon…"
ICONSET="build/AppIcon.iconset"
mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
  sips -z $s $s           Resources/icon-1024.png --out "$ICONSET/icon_${s}x${s}.png"    >/dev/null
  sips -z $((s*2)) $((s*2)) Resources/icon-1024.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET"

codesign --force --deep --sign - "$APP"
echo "Done: $APP"
