#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
LABEL="com.yuanxinsuo.SuperFn"
PLIST_PATH="$HOME/Library/LaunchAgents/${LABEL}.plist"
LOG_PATH="$HOME/Library/Logs/superfn-boundless.log"
PORT="${SUPERFN_PORT:-18775}"
INSTALL_DEST="${SUPERFN_APP_PATH:-$ROOT_DIR/build/SuperFn.app}"

if [ ! -x "$INSTALL_DEST/Contents/MacOS/SuperFn" ]; then
    echo "[install-launch-agent] SuperFn.app not found at $INSTALL_DEST; building..."
    "$ROOT_DIR/scripts/build-superfn.sh"
    INSTALL_DEST="$ROOT_DIR/build/SuperFn.app"
fi

mkdir -p "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"

cat > "$PLIST_PATH" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>${LABEL}</string>
    <key>ProgramArguments</key>
    <array>
        <string>${INSTALL_DEST}/Contents/MacOS/SuperFn</string>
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
UID_NUM="$(id -u)"
launchctl bootout "gui/${UID_NUM}" "$PLIST_PATH" 2>/dev/null || true
launchctl bootstrap "gui/${UID_NUM}" "$PLIST_PATH"
echo "[install-launch-agent] Loaded ${LABEL} (port=${PORT}, log=${LOG_PATH})."
echo "[install-launch-agent] Note: m575-voice-helper (/tmp/m575-voice-helper.lock) is untouched."
