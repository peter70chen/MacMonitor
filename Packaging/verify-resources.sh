#!/bin/bash
set -euo pipefail

DURATION="${DURATION:-600}"
PID="$(pgrep -x MBPServerMonitor | head -n1 || true)"
if [[ -z "$PID" ]]; then
    echo "verify-resources.sh: MBPServerMonitor 未執行" >&2
    exit 1
fi

echo "PID=${PID} (sampling for ${DURATION}s)"

# 1) No child processes
if pgrep -P "$PID" >/dev/null 2>&1; then
    echo "FAIL: child process detected" >&2
    exit 1
fi
echo "OK: no child processes"

# 2) No WebKit linkage
APP_BIN="${HOME}/Applications/MBPServerMonitor.app/Contents/MacOS/MBPServerMonitor"
if [[ -x "$APP_BIN" ]] && otool -L "$APP_BIN" | grep -qi webkit; then
    echo "FAIL: WebKit linkage detected" >&2
    exit 1
fi
echo "OK: no WebKit linkage"

# 3) Footprint & leaks snapshot (verify profile)
footprint "$PID" || true
leaks "$PID" || true

# 4) Cumulative CPU delta & RSS check
to_sec() {
    awk -F'[:.]' '{ if (NF==3) print $1*60+$2+$3/100; else print $1*3600+$2*60+$3+$4/100 }'
}

T0="$(ps -o time= -p "$PID" | tr -d ' ' | to_sec)"
sleep "$DURATION"
T1="$(ps -o time= -p "$PID" | tr -d ' ' | to_sec)"
RSS_MB="$(( $(ps -o rss= -p "$PID" | tr -d ' ') / 1024 ))"
CPU_PCT="$(awk -v a="$T0" -v b="$T1" -v d="$DURATION" 'BEGIN{printf "%.3f", (b-a)/d*100}')"

echo "avg CPU: ${CPU_PCT}%  RSS: ${RSS_MB} MB"
awk -v c="$CPU_PCT" 'BEGIN{exit !(c < 1.0)}' && [[ "$RSS_MB" -le 50 ]]
echo "PASS: within resource budget (< 1% CPU, <= 50 MB RSS)"
