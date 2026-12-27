#!/usr/bin/env bash
set -euo pipefail

UID_NUM="$(id -u)"
REMOVED=0

for LABEL in "io.pocketlake.cue" "io.grinzero.cue" "com.yuanxinsuo.SuperFn"; do
    PLIST_PATH="$HOME/Library/LaunchAgents/${LABEL}.plist"
    if [ -f "$PLIST_PATH" ]; then
        launchctl bootout "gui/${UID_NUM}" "$PLIST_PATH" 2>/dev/null || true
        rm -f "$PLIST_PATH"
        echo "[uninstall-launch-agent] Removed $PLIST_PATH"
        REMOVED=1
    fi
done

if [ "$REMOVED" -eq 0 ]; then
    echo "[uninstall-launch-agent] No Cue LaunchAgent found in $HOME/Library/LaunchAgents"
fi
