#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
LABEL="io.pocketlake.cue"
LEGACY_LABELS=("io.grinzero.cue" "com.yuanxinsuo.SuperFn")
PLIST_PATH="$HOME/Library/LaunchAgents/${LABEL}.plist"
LOG_PATH="$HOME/Library/Logs/cue.log"
PORT="${CUE_PORT:-${SUPERFN_PORT:-18775}}"
INSTALL_DEST="${CUE_APP_PATH:-${SUPERFN_APP_PATH:-$ROOT_DIR/build/Cue.app}}"

if [ ! -x "$INSTALL_DEST/Contents/MacOS/Cue" ]; then
    echo "[install-launch-agent] Cue.app not found at $INSTALL_DEST; building..."
    "$ROOT_DIR/scripts/build-cue.sh"
    INSTALL_DEST="$ROOT_DIR/build/Cue.app"
fi

mkdir -p "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
UID_NUM="$(id -u)"

# Cleanly retire legacy Cue / SuperFn LaunchAgents if present so old/new never collide on login
for LEGACY_LABEL in "${LEGACY_LABELS[@]}"; do
    LEGACY_PLIST_PATH="$HOME/Library/LaunchAgents/${LEGACY_LABEL}.plist"
    if [ -f "$LEGACY_PLIST_PATH" ]; then
        launchctl bootout "gui/${UID_NUM}" "$LEGACY_PLIST_PATH" 2>/dev/null || true
        rm -f "$LEGACY_PLIST_PATH"
        echo "[install-launch-agent] Removed legacy LaunchAgent $LEGACY_PLIST_PATH"
    fi
done

cat > "$PLIST_PATH" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>${LABEL}</string>
    <key>ProgramArguments</key>
    <array>
        <string>${INSTALL_DEST}/Contents/MacOS/Cue</string>
        <string>--no-prompt</string>
        <string>--port</string>
        <string>${PORT}</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <dict>
        <key>SuccessfulExit</key>
        <false/>
    </dict>
    <key>StandardOutPath</key>
    <string>${LOG_PATH}</string>
    <key>StandardErrorPath</key>
    <string>${LOG_PATH}</string>
    <key>ProcessType</key>
    <string>Interactive</string>
</dict>
</plist>
EOF

echo "[install-launch-agent] Wrote $PLIST_PATH"
launchctl bootout "gui/${UID_NUM}" "$PLIST_PATH" 2>/dev/null || true
launchctl bootstrap "gui/${UID_NUM}" "$PLIST_PATH"
echo "[install-launch-agent] Loaded ${LABEL} (port=${PORT}, log=${LOG_PATH})."
echo "[install-launch-agent] Note: m575-voice-helper (/tmp/m575-voice-helper.lock) is untouched."
