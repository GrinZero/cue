#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="$ROOT_DIR/build/SuperFn.app"
APP_BIN="$APP_DIR/Contents/MacOS/SuperFn"
PORT="${SUPERFN_PORT:-18775}"
LOG_FILE="${SUPERFN_LOG:-$HOME/Library/Logs/superfn-boundless.log}"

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

# 1. Build SuperFn.app locally if needed (NEVER touches live m575-voice-helper!)
if [ "$REBUILD" -eq 1 ] || [ ! -x "$APP_BIN" ]; then
    "$ROOT_DIR/scripts/build-superfn.sh"
fi

# 2. Avoid disrupting an already-running SuperFn instance unless --replace was explicitly requested
if [ "$REPLACE" -eq 0 ] && curl -sf "http://127.0.0.1:${PORT}/api/status" >/dev/null 2>&1; then
    echo "[start-superfn] SuperFn is already running on http://127.0.0.1:${PORT} (pass --replace to restart)."
    exit 0
fi

mkdir -p "$(dirname "$LOG_FILE")"

if [ "$FOREGROUND" -eq 1 ]; then
    echo "[start-superfn] Launching SuperFn (boundless) in foreground on 127.0.0.1:${PORT} (live m575-voice-helper untouched)..."
    exec "$APP_BIN" --no-prompt --port "$PORT" "${EXTRA_ARGS[@]}"
fi

echo "[start-superfn] Launching SuperFn (boundless) on 127.0.0.1:${PORT} (lock=/tmp/superfn-boundless.lock; live m575-voice-helper untouched)..."
nohup "$APP_BIN" --no-prompt --port "$PORT" "${EXTRA_ARGS[@]}" >>"$LOG_FILE" 2>&1 &

for _ in $(seq 1 25); do
    if curl -sf "http://127.0.0.1:${PORT}/api/status" >/dev/null 2>&1; then
        echo "[start-superfn] SuperFn ready at http://127.0.0.1:${PORT} (log: $LOG_FILE)"
        exit 0
    fi
    sleep 0.2
done

echo "[start-superfn] WARN: SuperFn did not respond on 127.0.0.1:${PORT} yet; check $LOG_FILE" >&2
