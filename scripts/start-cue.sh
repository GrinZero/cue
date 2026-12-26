#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="$ROOT_DIR/build/Cue.app"
APP_BIN="$APP_DIR/Contents/MacOS/Cue"
PORT="${CUE_PORT:-${SUPERFN_PORT:-18775}}"
LOG_FILE="${CUE_LOG:-${SUPERFN_LOG:-$HOME/Library/Logs/cue.log}}"

REBUILD=0
REPLACE=0
FOREGROUND=0
EXTRA_ARGS=()

while [ "$#" -gt 0 ]; do
    case "$1" in
        --rebuild)
            REBUILD=1
            shift
            ;;
        --replace)
            REPLACE=1
            EXTRA_ARGS+=("--replace")
            shift
            ;;
        --foreground)
            FOREGROUND=1
            shift
            ;;
        --port)
            PORT="${2:?missing port}"
            shift 2
            ;;
        *)
            EXTRA_ARGS+=("$1")
            shift
            ;;
    esac
done

# 1. Build Cue.app locally if needed (NEVER touches live m575-voice-helper!)
if [ "$REBUILD" -eq 1 ] || [ ! -x "$APP_BIN" ]; then
    "$ROOT_DIR/scripts/build-cue.sh"
fi

# 2. Avoid disrupting an already-running Cue (or legacy SuperFn) instance unless --replace was explicitly requested
if [ "$REPLACE" -eq 0 ] && curl -sf "http://127.0.0.1:${PORT}/api/status" >/dev/null 2>&1; then
    echo "[start-cue] Cue is already running on http://127.0.0.1:${PORT} (pass --replace to restart)."
    exit 0
fi

mkdir -p "$(dirname "$LOG_FILE")"

if [ "$FOREGROUND" -eq 1 ]; then
    echo "[start-cue] Launching Cue in foreground on 127.0.0.1:${PORT} (live m575-voice-helper untouched)..."
    exec "$APP_BIN" --no-prompt --port "$PORT" "${EXTRA_ARGS[@]}"
fi

echo "[start-cue] Launching Cue on 127.0.0.1:${PORT} (lock=/tmp/cue-app.lock; live m575-voice-helper untouched)..."
nohup "$APP_BIN" --no-prompt --port "$PORT" "${EXTRA_ARGS[@]}" >>"$LOG_FILE" 2>&1 &

for _ in $(seq 1 25); do
    if curl -sf "http://127.0.0.1:${PORT}/api/status" >/dev/null 2>&1; then
        echo "[start-cue] Cue ready at http://127.0.0.1:${PORT} (log: $LOG_FILE)"
        exit 0
    fi
    sleep 0.2
done

echo "[start-cue] WARN: Cue did not respond on 127.0.0.1:${PORT} yet; check $LOG_FILE" >&2
