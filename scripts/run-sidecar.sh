#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="$ROOT_DIR/build/VoiceCommandSidecar.app"

if [ ! -d "$APP_DIR" ]; then
    "$ROOT_DIR/scripts/build.sh"
fi

echo "[run-sidecar] Launching $APP_DIR in background via open -n -g (live m575-voice-helper untouched)..."
if [ "$#" -gt 0 ]; then
    open -n -g "$APP_DIR" --args "$@"
else
    open -n -g "$APP_DIR"
fi

sleep 0.4
LOG_FILE="$HOME/Library/Logs/voice-command-sidecar.log"
if [ -f "$LOG_FILE" ]; then
    echo "[run-sidecar] Recent log ($LOG_FILE):"
    tail -n 5 "$LOG_FILE"
fi
