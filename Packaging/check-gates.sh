#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

SWIFT_DIRS=(Sources/MonitorCore Sources/MBPServerMonitor)

FORBIDDEN_APIS='(^|[^_A-Za-z])(mach_task_self_|vm_kernel_page_size|vm_page_size)([^_A-Za-z]|$)|if_indextoname|mach_host_self\(|NSScreen\.main([^A-Za-z]|$)|\.suspend\(\)|isMovableByWindowBackground *= *true|Process\(|NSTask|posix_spawn|[^.]system\(|popen|NSApp\.activate|activate\(ignoringOtherApps|WebKit|WKWebView|enableSuddenTermination|enableAutomaticTermination'

if grep -RnE "$FORBIDDEN_APIS" "${SWIFT_DIRS[@]}"; then
    echo "check-gates: forbidden API detected in Swift sources (see lines above)" >&2
    exit 1
fi

SUDDEN="$(plutil -extract NSSupportsSuddenTermination raw Resources/Info.plist)"
if [[ "$SUDDEN" != "false" ]]; then
    echo "check-gates: Resources/Info.plist NSSupportsSuddenTermination must be false (got: $SUDDEN)" >&2
    exit 1
fi

UI_ELEM="$(plutil -extract LSUIElement raw Resources/Info.plist)"
if [[ "$UI_ELEM" != "true" ]]; then
    echo "check-gates: Resources/Info.plist LSUIElement must be true (got: $UI_ELEM)" >&2
    exit 1
fi

for script in Packaging/*.sh; do
    bash -n "$script"
done

echo "check-gates: OK"
