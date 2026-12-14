#!/bin/bash
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
mkdir -p .build
out="$(mktemp -d "$PWD/.build/package.XXXXXXXX")"
app="$out/鳴潮效能模式.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$out/PlayMode.iconset"
/usr/bin/plutil -lint Resources/Info.plist >&2
/bin/cp Resources/Info.plist "$app/Contents/Info.plist"
xcrun swiftc -swift-version 6 -O -warnings-as-errors -target arm64-apple-macos14.2 \
  Sources/*.swift -o "$app/Contents/MacOS/WuWaPlayMode"
xcrun swift Resources/Icon.swift "$out/PlayMode.iconset"
/usr/bin/iconutil -c icns "$out/PlayMode.iconset" -o "$app/Contents/Resources/PlayMode.icns"
/usr/bin/codesign --force --sign - "$app" >&2
/usr/bin/codesign --verify --deep --strict --verbose=2 "$app" >&2
printf "%s\n" "$app"
