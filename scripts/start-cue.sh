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
    OLD_PIDS=()
    if [ -f "$LOCK_PATH" ]; then
        EXISTING_PID="$(cat "$LOCK_PATH" 2>/dev/null || true)"
        if [ -n "$EXISTING_PID" ]; then
            terminate_pid_if_cue "$EXISTING_PID"
            OLD_PIDS+=("$EXISTING_PID")
        fi
    fi
    # Also clean up any stray/duplicate Cue.app processes while strictly sparing m575-voice-helper & VoiceMouse
    while IFS= read -r stray_pid; do
        [ -n "$stray_pid" ] || continue
        terminate_pid_if_cue "$stray_pid"
        OLD_PIDS+=("$stray_pid")
    done < <(pgrep -f 'Cue\.app/Contents/MacOS/Cue' 2>/dev/null || true)

    # Wait up to 2.5s for old Cue instance(s) to exit cleanly before LaunchServices launches the replacement
    if [ "${#OLD_PIDS[@]}" -gt 0 ]; then
        for _ in $(seq 1 25); do
            STILL_ALIVE=0
            for old_pid in "${OLD_PIDS[@]}"; do
                if kill -0 "$old_pid" 2>/dev/null; then
                    STILL_ALIVE=1
                    break
                fi
            done
            [ "$STILL_ALIVE" -eq 0 ] && break
            sleep 0.1
        done
    fi
fi

mkdir -p "$(dirname "$LOG_FILE")"

if [ "$FOREGROUND" -eq 1 ]; then
    echo "[start-cue] Launching single-process NSH Cue in foreground (zero TCP ports; live m575-voice-helper untouched)..."
    exec "$APP_BIN"
fi

echo "[start-cue] Launching single-process NSH Cue via macOS LaunchServices (detached from caller session; zero TCP ports; live m575-voice-helper untouched)..."
OPEN_ARGS=(-g --env "CUE_LOG=$LOG_FILE" --stderr "$LOG_FILE")
if [ -n "${CUE_LOCK_PATH:-}" ]; then
    OPEN_ARGS+=(--env "CUE_LOCK_PATH=$CUE_LOCK_PATH")
fi
if [ -n "${CUE_CONFIG_DIR:-}" ]; then
    OPEN_ARGS+=(--env "CUE_CONFIG_DIR=$CUE_CONFIG_DIR")
fi

open "${OPEN_ARGS[@]}" "$APP_DIR"

NEW_PID=""
for _ in $(seq 1 40); do
    if [ -f "$LOCK_PATH" ]; then
        CANDIDATE="$(cat "$LOCK_PATH" 2>/dev/null || true)"
        if [ -n "$CANDIDATE" ] && kill -0 "$CANDIDATE" 2>/dev/null; then
            NEW_PID="$CANDIDATE"
            break
        fi
    fi
    sleep 0.1
done

if [ -n "$NEW_PID" ] && kill -0 "$NEW_PID" 2>/dev/null; then
    NEW_PPID="$(ps -p "$NEW_PID" -o ppid= 2>/dev/null | tr -d ' ' || true)"
    NEW_PGID="$(ps -p "$NEW_PID" -o pgid= 2>/dev/null | tr -d ' ' || true)"
    echo "[start-cue] Cue running (PID $NEW_PID, ppid=${NEW_PPID:-?}, pgid=${NEW_PGID:-?}, detached via LaunchServices, log: $LOG_FILE)"
else
    echo "[start-cue] WARN: Cue did not acquire $LOCK_PATH within 4s; check $LOG_FILE" >&2
    exit 1
fi
