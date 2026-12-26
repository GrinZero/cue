#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"

# 1. Explicit override or PATH
if [ -n "${NSH_CLI_PATH:-}" ] && [ -x "${NSH_CLI_PATH}" ]; then
    echo "${NSH_CLI_PATH}"
    exit 0
fi

if command -v nsh >/dev/null 2>&1; then
    command -v nsh
    exit 0
fi

# 2. Local cached NSH 0.11.0 binary + prebuilt macOS host paired inside repo build/nsh-bin/
NSH_BIN_SRC=""
for candidate in \
    "$HOME/.cache/super-looi/nsh/02c8f4fbae450c705340178e1ce34e49a44961c8/target/debug/nsh" \
    "$HOME/.cache/super-looi/nsh/dev-cli/02c8f4f-0a23ec016e89/nsh" \
    "$HOME/.cache/super-looi/nsh/dev-cli/02c8f4f-0edad478bf69/nsh" \
    "$HOME/.nsh/bin/nsh" \
    "$HOME/.cargo/bin/nsh"
do
    if [ -x "$candidate" ]; then
        NSH_BIN_SRC="$candidate"
        break
    fi
done

if [ -z "$NSH_BIN_SRC" ]; then
    echo "[resolve-nsh] ERROR: Could not locate nsh CLI. Set NSH_CLI_PATH or install nsh." >&2
    exit 1
fi

HOST_SRC="$HOME/.cache/super-looi/nsh/02c8f4fbae450c705340178e1ce34e49a44961c8/target/debug/nsh-macos-host"
if [ -x "$HOST_SRC" ] && [ ! -x "$(dirname "$NSH_BIN_SRC")/nsh-macos-host" ]; then
    BIN_DIR="$ROOT_DIR/build/nsh-bin"
    mkdir -p "$BIN_DIR"
    if [ -L "$BIN_DIR/nsh" ] || [ ! -x "$BIN_DIR/nsh" ]; then
        rm -f "$BIN_DIR/nsh"
        cp -c "$NSH_BIN_SRC" "$BIN_DIR/nsh" 2>/dev/null || cp "$NSH_BIN_SRC" "$BIN_DIR/nsh"
    fi
    if [ -L "$BIN_DIR/nsh-macos-host" ] || [ ! -x "$BIN_DIR/nsh-macos-host" ]; then
        rm -f "$BIN_DIR/nsh-macos-host"
        cp -c "$HOST_SRC" "$BIN_DIR/nsh-macos-host" 2>/dev/null || cp "$HOST_SRC" "$BIN_DIR/nsh-macos-host"
    fi
    echo "$BIN_DIR/nsh"
    exit 0
fi

echo "$NSH_BIN_SRC"
