#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
"$ROOT_DIR/scripts/build.sh"

mkdir -p "$HOME/.local/bin" "$HOME/Library/Logs"
cp "$ROOT_DIR/build/m575-voice-helper" "$HOME/.local/bin/m575-voice-helper.next"
mv -f "$HOME/.local/bin/m575-voice-helper.next" "$HOME/.local/bin/m575-voice-helper"

python3 -c '
import os, subprocess
log_path = os.path.expanduser("~/Library/Logs/m575-voice-helper.log")
bin_path = os.path.expanduser("~/.local/bin/m575-voice-helper")
with open(log_path, "ab") as f:
    subprocess.Popen([bin_path, "--replace"], stdin=subprocess.DEVNULL, stdout=f, stderr=f, start_new_session=True)
'
sleep 0.5
tail -n 3 "$HOME/Library/Logs/m575-voice-helper.log"
