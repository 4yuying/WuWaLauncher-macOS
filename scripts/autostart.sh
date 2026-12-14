#!/bin/bash
set -euo pipefail
umask 077

label=local.wuwa.game-launch
domain="gui/$(id -u)"
agents="$HOME/Library/LaunchAgents"
plist="$agents/$label.plist"
app="$HOME/Applications/鳴潮啟動器.app"
helper="$app/Contents/Helpers/WuWaAutoStart"

loaded() { launchctl print "$domain/$label" >/dev/null 2>&1; }
fail() { echo "$1" >&2; exit 1; }

archive() {
    local dir="$HOME/Library/Application Support/WuWaLauncher"
    mkdir -p "$dir"
    local backup
    backup=$(mktemp -d "$dir/disabled.XXXXXXXX")
    mv "$plist" "$backup/"
    echo "已備份 $backup/$label.plist"
}

# Escape the full path via plutil and compare the complete launch configuration.
expected_plist() {
    plutil -insert ProgramArguments.0 -string "$helper" -o - - <<JSON | plutil -convert xml1 -o - -
{
    "Label": "$label",
    "ProgramArguments": [],
    "RunAtLoad": true,
    "ProcessType": "Interactive",
    "LimitLoadToSessionType": "Aqua",
    "AssociatedBundleIdentifiers": ["local.wuwa.TemporaryDisplayLauncher"]
}
JSON
}

check_plist() {
    local expected actual
    expected=$(expected_plist)
    [[ -f "$plist" && ! -L "$plist" ]] &&
        actual=$(plutil -convert xml1 -o - "$plist") &&
        [[ -n "$expected" && "$actual" == "$expected" ]] ||
        fail "現有登入設定不符合本專案，未變更。"
}

case "${1:-}" in
    enable)
        [[ -x "$helper" ]] || fail "請先執行 ./scripts/build.sh --install"
        codesign --verify --deep --strict "$app"
        if [[ -e "$plist" || -L "$plist" ]]; then
            check_plist
        else
            if loaded; then fail "已有同名服務，未變更。"; fi
            mkdir -p "$agents"
            tmp=$(mktemp "$agents/.$label.XXXXXXXX")
            expected_plist > "$tmp"
            plutil -lint "$tmp"
            mv -n "$tmp" "$plist"
            check_plist
        fi
        if ! loaded; then
            if ! launchctl bootstrap "$domain" "$plist"; then
                fail "未能載入。可用 ./scripts/autostart.sh disable 移出登入設定。"
            fi
        fi
        loaded || fail "無法確認載入狀態。"
        echo "已載入自動模式。"
        ;;
    disable)
        if [[ -e "$plist" || -L "$plist" ]]; then
            check_plist
            if loaded; then launchctl bootout "$domain" "$plist"; fi
            archive
        elif loaded; then
            fail "找不到對應的登入設定，保留現有服務。"
        fi
        echo "已停用自動模式。"
        ;;
    status)
        if loaded; then echo "登入服務已載入"; else echo "登入服務未載入"; fi
        if [[ -f "$plist" ]]; then echo "登入設定存在"; else echo "無登入設定"; fi
        ;;
    *)
        echo "Usage: $0 enable|disable|status" >&2
        exit 2
        ;;
esac
