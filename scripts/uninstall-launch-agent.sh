#!/usr/bin/env bash
set -euo pipefail

LABEL="com.yuanxinsuo.SuperFn"
PLIST_PATH="$HOME/Library/LaunchAgents/${LABEL}.plist"
UID_NUM="$(id -u)"

if [ -f "$PLIST_PATH" ]; then
    launchctl bootout "gui/${UID_NUM}" "$PLIST_PATH" 2>/dev/null || true
    rm -f "$PLIST_PATH"
    echo "[uninstall-launch-agent] Removed $PLIST_PATH"
else
    echo "[uninstall-launch-agent] No LaunchAgent found at $PLIST_PATH"
fi
