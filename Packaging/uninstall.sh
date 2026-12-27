#!/bin/bash
# Uninstaller for MBP Server Monitor LaunchAgent.
# By default unloads and removes the LaunchAgent plist and app bundle;
# pass --purge to also delete logs, Application Support config, and UserDefaults.
set -euo pipefail

LABEL="${LABEL:-com.peter.mbp-server-monitor}"
APP_NAME="${APP_NAME:-MBPServerMonitor}"
PURGE=0

while [[ $# -gt 0 ]]; do
    case "$1" in
        --purge)
            PURGE=1
            shift
            ;;
        *)
            echo "Usage: $0 [--purge]" >&2
            exit 1
            ;;
    esac
done

UID_NUM="$(id -u)"
TARGET="gui/${UID_NUM}/${LABEL}"
PLIST_DST="${HOME}/Library/LaunchAgents/${LABEL}.plist"
DST_APP="${HOME}/Applications/${APP_NAME}.app"
LOG_DIR="${HOME}/Library/Logs/${APP_NAME}"
SUPPORT_DIR="${HOME}/Library/Application Support/${APP_NAME}"
EXEC_PATH="${DST_APP}/Contents/MacOS/${APP_NAME}"

is_loaded() {
    launchctl print "$TARGET" >/dev/null 2>&1
}

is_running() {
    pgrep -f -- "$EXEC_PATH" >/dev/null 2>&1
}

wait_until_gone() {
    local _
    for _ in $(seq 1 50); do
        if ! is_loaded && ! is_running; then
            return 0
        fi
        sleep 0.1
    done
    return 1
}

if is_loaded; then
    launchctl bootout "$TARGET" 2>/dev/null || true
fi
wait_until_gone || echo "uninstall.sh: 警告：舊實例未於 5 秒內完全退出" >&2

rm -f "$PLIST_DST"
rm -rf "$DST_APP"

if [[ "$PURGE" -eq 1 ]]; then
    rm -rf "$LOG_DIR" "$SUPPORT_DIR"
    defaults delete "$LABEL" 2>/dev/null || true
    echo "已完整移除（含設定、日誌與偏好設定）"
else
    echo "已移除 LaunchAgent 與 App（設定與日誌保留，若需全部清除請加 --purge）"
fi
