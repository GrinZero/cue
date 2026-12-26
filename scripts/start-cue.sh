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
terminate_pid_if_cue() {
    local target_pid="$1"
    [ -n "$target_pid" ] || return 0
    kill -0 "$target_pid" 2>/dev/null || return 0
    local proc_cmd
    proc_cmd="$(ps -p "$target_pid" -o args= 2>/dev/null || true)"
    # IRON RULE: NEVER touch m575-voice-helper or VoiceMouse!
    if [[ "$proc_cmd" == *"m575-voice-helper"* ]] || [[ "$proc_cmd" == *"VoiceMouse"* ]]; then
        return 0
    fi
    kill -TERM "$target_pid" 2>/dev/null || true
}

if [ "$REPLACE" -eq 0 ] && [ -f "$LOCK_PATH" ]; then
    EXISTING_PID="$(cat "$LOCK_PATH" 2>/dev/null || true)"
    if [ -n "$EXISTING_PID" ] && kill -0 "$EXISTING_PID" 2>/dev/null; then
        echo "[start-cue] Cue is already running (PID $EXISTING_PID, lock=$LOCK_PATH). Pass --replace to restart."
        exit 0
    fi
fi

if [ "$REPLACE" -eq 1 ]; then
    if [ -f "$LOCK_PATH" ]; then
        EXISTING_PID="$(cat "$LOCK_PATH" 2>/dev/null || true)"
        terminate_pid_if_cue "$EXISTING_PID"
    fi
    # Also clean up any stray/duplicate Cue.app processes while strictly sparing m575-voice-helper & VoiceMouse
    while IFS= read -r stray_pid; do
        terminate_pid_if_cue "$stray_pid"
    done < <(pgrep -f 'Cue\.app/Contents/MacOS/Cue' 2>/dev/null || true)
    sleep 0.5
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
