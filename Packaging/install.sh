#!/bin/bash
# Idempotent installer/updater for MBP Server Monitor LaunchAgent.
set -euo pipefail

LABEL="${LABEL:-com.peter.mbp-server-monitor}"
APP_NAME="${APP_NAME:-MBPServerMonitor}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC_APP="${SRC_APP:-${ROOT}/build/${APP_NAME}.app}"
DST_APP="${DST_APP:-${HOME}/Applications/${APP_NAME}.app}"
PLIST_TEMPLATE="${PLIST_TEMPLATE:-${ROOT}/Packaging/${LABEL}.plist.template}"

UID_NUM="$(id -u)"
DOMAIN="gui/${UID_NUM}"
TARGET="${DOMAIN}/${LABEL}"
AGENTS_DIR="${HOME}/Library/LaunchAgents"
PLIST_DST="${AGENTS_DIR}/${LABEL}.plist"
LOG_DIR="${HOME}/Library/Logs/${APP_NAME}"
SUPPORT_DIR="${HOME}/Library/Application Support/${APP_NAME}"
EXEC_PATH="${DST_APP}/Contents/MacOS/${APP_NAME}"

die() {
    echo "install.sh: $*" >&2
    exit 1
}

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

[[ "$UID_NUM" -ne 0 ]] || die "請用一般使用者身分執行（不要加 sudo），否則會裝到 gui/0"
[[ -d "$SRC_APP" ]] || die "找不到 ${SRC_APP}，請先執行 Packaging/build-app.sh"
[[ -f "$PLIST_TEMPLATE" ]] || die "找不到 plist 範本：${PLIST_TEMPLATE}"

mkdir -p "$AGENTS_DIR" "$LOG_DIR" "$SUPPORT_DIR" "$(dirname "$DST_APP")"

TMP_PLIST="$(mktemp)"
trap 'rm -f "$TMP_PLIST"' EXIT
ESCAPED_HOME="$(printf '%s\n' "$HOME" | sed 's/[&|#]/\\&/g')"
sed "s#__HOME__#${ESCAPED_HOME}#g" "$PLIST_TEMPLATE" > "$TMP_PLIST"
plutil -lint "$TMP_PLIST" >/dev/null || die "產生的 plist 格式錯誤"

# 1) Unload previous instance and wait until launchd finishes asynchronous bootout
if is_loaded; then
    launchctl bootout "$TARGET" 2>/dev/null || true
fi
wait_until_gone || die "舊實例 5 秒內沒有卸載（請檢查 launchctl print ${TARGET}）"

# 2) Atomically replace .app bundle once old process is gone
rm -rf "${DST_APP}.new"
ditto "$SRC_APP" "${DST_APP}.new"
rm -rf "$DST_APP"
mv "${DST_APP}.new" "$DST_APP"

# 3) Install LaunchAgent plist
install -m 0644 "$TMP_PLIST" "$PLIST_DST"

# 4) Enable label and bootstrap with retries against transient launchd errors
launchctl enable "$TARGET"
for attempt in 1 2 3; do
    if launchctl bootstrap "$DOMAIN" "$PLIST_DST" 2>/dev/null; then
        break
    fi
    if is_loaded; then
        break
    fi
    [[ "$attempt" -lt 3 ]] || die "launchctl bootstrap 失敗（已重試 3 次）"
    echo "bootstrap 失敗（第 ${attempt} 次），1 秒後重試…" >&2
    sleep 1
done

# 5) Wait up to 5s for running state
for _ in $(seq 1 50); do
    if launchctl print "$TARGET" 2>/dev/null | grep -q 'state = running'; then
        PID_LINE="$(launchctl print "$TARGET" | grep -m1 'pid = ' | tr -d '\t' || true)"
        echo "已啟動：${PID_LINE}"
        exit 0
    fi
    sleep 0.1
done

die "服務沒有進入 running 狀態，請檢查 ${LOG_DIR}/stderr.log"
