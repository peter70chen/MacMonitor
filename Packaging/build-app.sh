#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

PROFILE="verify"
while [[ $# -gt 0 ]]; do
    case "$1" in
        --profile)
            PROFILE="${2:-}"
            shift 2
            ;;
        *)
            echo "Usage: $0 [--profile verify|daily]" >&2
            exit 1
            ;;
    esac
done

if [[ "$PROFILE" != "verify" && "$PROFILE" != "daily" ]]; then
    echo "build-app.sh: --profile must be 'verify' or 'daily'" >&2
    exit 1
fi

./Packaging/check-gates.sh

swift build -c release --arch arm64
BIN_DIR="$(swift build -c release --arch arm64 --show-bin-path)"
BIN="${BIN_DIR}/MBPServerMonitor"
APP="${ROOT}/build/MBPServerMonitor.app"

rm -rf "$APP"
mkdir -p "${APP}/Contents/MacOS" "${APP}/Contents/Resources"

cp "$BIN" "${APP}/Contents/MacOS/MBPServerMonitor"
cp Resources/Info.plist "${APP}/Contents/Info.plist"
cp Config/services.default.json "${APP}/Contents/Resources/services.default.json"
plutil -lint "${APP}/Contents/Info.plist"

if [[ "$PROFILE" == "verify" ]]; then
    codesign --force --sign - --timestamp=none --entitlements Packaging/debug.entitlements "$APP"
else
    codesign --force --sign - --timestamp=none "$APP"
fi

codesign --verify --strict --verbose=2 "$APP"
codesign -dv --verbose=4 "$APP" 2>&1 | grep -E 'Identifier|Signature|Runtime' || true

echo "Built: ${APP} (profile=${PROFILE})"
