#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
NSH_BIN="$("$ROOT_DIR/scripts/resolve-nsh.sh")"
APP_DIR="$ROOT_DIR/build/VoiceCommandSidecar.app"
PORT="${VOICE_MOUSE_PORT:-18765}"

REBUILD=0
RESTART_SIDECAR=0
EXTRA_NSH_ARGS=()

while [ "$#" -gt 0 ]; do
    case "$1" in
        --rebuild)
            REBUILD=1
            RESTART_SIDECAR=1
            shift
            ;;
        --restart-sidecar)
            RESTART_SIDECAR=1
            shift
            ;;
        *)
            EXTRA_NSH_ARGS+=("$1")
            shift
            ;;
    esac
done

# 1. Build VoiceCommandSidecar.app locally if needed (NEVER touches live m575-voice-helper!)
if [ "$REBUILD" -eq 1 ] || [ ! -d "$APP_DIR" ]; then
    "$ROOT_DIR/scripts/build.sh"
fi

# 2. Ensure VoiceCommandSidecar native engine is running on 127.0.0.1:$PORT
#    Strictly uses its own /tmp/voice-command-sidecar.lock (never touches PID 49284 / m575-voice-helper!)
if [ "$RESTART_SIDECAR" -eq 1 ] || ! curl -sf "http://127.0.0.1:${PORT}/api/health" >/dev/null 2>&1; then
    echo "[start-nsh] Launching VoiceCommandSidecar engine on 127.0.0.1:${PORT} (live base mouse daemon untouched)..."
    open -n -g "$APP_DIR" --args --replace --no-prompt --port "$PORT"
    for _ in $(seq 1 30); do
        if curl -sf "http://127.0.0.1:${PORT}/api/health" >/dev/null 2>&1; then
            break
        fi
        sleep 0.2
    done
fi

if curl -sf "http://127.0.0.1:${PORT}/api/health" >/dev/null 2>&1; then
    echo "[start-nsh] VoiceCommandSidecar engine ready at http://127.0.0.1:${PORT}"
else
    echo "[start-nsh] WARN: VoiceCommandSidecar did not respond on 127.0.0.1:${PORT} yet; UI will auto-reconnect." >&2
fi

# 3. Launch NSH Desktop Workbench window
cd "$ROOT_DIR"
echo "[start-nsh] Launching VoiceMouse Workbench via $NSH_BIN ..."
exec "$NSH_BIN" run --target macos --window-size 1360x860 --name "VoiceMouse Workbench" "${EXTRA_NSH_ARGS[@]}"
