#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="$ROOT_DIR/build/Cue.app"
APP_BIN="$APP_DIR/Contents/MacOS/Cue"
LOG_FILE="${CUE_LOG:-$HOME/Library/Logs/cue.log}"

REBUILD=0
REPLACE=0
FOREGROUND=0

while [ "$#" -gt 0 ]; do
    case "$1" in
        --rebuild)
            REBUILD=1
            shift
            ;;
        --replace)
            REPLACE=1
            shift
            ;;
        --foreground)
            FOREGROUND=1
            shift
            ;;
        *)
            echo "[start-cue] WARN: Ignoring legacy/unknown option: $1" >&2
            shift
            ;;
    esac
done

# 1. Build single-process NSH Cue.app if needed (NEVER touches live m575-voice-helper!)
if [ "$REBUILD" -eq 1 ] || [ ! -x "$APP_BIN" ]; then
    "$ROOT_DIR/scripts/build-cue.sh"
fi

# 2. Respect existing Cue instance unless --replace was explicitly requested
LOCK_PATH="${CUE_LOCK_PATH:-/tmp/cue-app.lock}"
if [ "$REPLACE" -eq 0 ] && [ -f "$LOCK_PATH" ]; then
    EXISTING_PID="$(cat "$LOCK_PATH" 2>/dev/null || true)"
    if [ -n "$EXISTING_PID" ] && kill -0 "$EXISTING_PID" 2>/dev/null; then
        echo "[start-cue] Cue is already running (PID $EXISTING_PID, lock=$LOCK_PATH). Pass --replace to restart."
        exit 0
    fi
fi

if [ "$REPLACE" -eq 1 ] && [ -f "$LOCK_PATH" ]; then
    EXISTING_PID="$(cat "$LOCK_PATH" 2>/dev/null || true)"
    if [ -n "$EXISTING_PID" ] && kill -0 "$EXISTING_PID" 2>/dev/null; then
        PROC_PATH="$(ps -p "$EXISTING_PID" -o comm= 2>/dev/null || true)"
        if [[ "$PROC_PATH" != *"m575-voice-helper"* ]]; then
            kill -TERM "$EXISTING_PID" 2>/dev/null || true
            sleep 0.4
        fi
    fi
fi

mkdir -p "$(dirname "$LOG_FILE")"

if [ "$FOREGROUND" -eq 1 ]; then
    echo "[start-cue] Launching single-process NSH Cue in foreground (zero TCP ports; live m575-voice-helper untouched)..."
    exec "$APP_BIN"
fi

echo "[start-cue] Launching single-process NSH Cue (zero TCP ports; live m575-voice-helper untouched)..."
nohup "$APP_BIN" >>"$LOG_FILE" 2>&1 &
NEW_PID=$!
sleep 0.5
if kill -0 "$NEW_PID" 2>/dev/null; then
    echo "[start-cue] Cue running (PID $NEW_PID, log: $LOG_FILE)"
else
    echo "[start-cue] WARN: Cue exited early; check $LOG_FILE" >&2
    exit 1
fi
