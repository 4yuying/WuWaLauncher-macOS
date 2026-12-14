#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $# -gt 1 || ( $# -eq 1 && "$1" != --install ) ]]; then
    echo "Usage: $0 [--install]" >&2
    exit 2
fi

name="鳴潮啟動器.app"
dest="$HOME/Applications/$name"
if [[ ${1:-} == --install && ( -e "$dest" || -L "$dest" ) ]]; then
    echo "已安裝或路徑已存在，保留原檔 $dest" >&2
    exit 1
fi

# Always build in a clean bundle. Never sign leftovers from an older build.
mkdir -p .build
stage=$(mktemp -d "$PWD/.build/wuwa.XXXXXXXX")
app="$stage/$name"
contents="$app/Contents"
mkdir -p "$contents"/{MacOS,Helpers,Resources}
cp Resources/Info.plist "$contents/"
cp Sources/{main,GameObserver}.swift "$contents/Resources/"
plutil -lint "$contents/Info.plist"

flags=(-swift-version 6 -O -target arm64-apple-macos14.0)
xcrun swiftc "${flags[@]}" Sources/GameObserver.swift -o "$contents/Helpers/WuWaAutoStart"
xcrun swiftc "${flags[@]}" Sources/main.swift -o "$contents/MacOS/WuWaLauncher"
codesign --force --sign - --identifier local.wuwa.game-launch "$contents/Helpers/WuWaAutoStart"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
echo "編譯完成 $app"

if [[ ${1:-} == --install ]]; then
    mkdir -p "$HOME/Applications"
    # Reserve the destination exclusively, including if another build just finished.
    mkdir "$dest"
    if ! ditto "$app" "$dest" || ! codesign --verify --deep --strict "$dest"; then
        backup=$(mktemp -d "$HOME/Applications/.wuwa-incomplete.XXXXXXXX")
        mv "$dest" "$backup/"
        echo "安裝未完成，已移至 $backup" >&2
        exit 1
    fi
    echo "安裝完成 $dest"
fi
