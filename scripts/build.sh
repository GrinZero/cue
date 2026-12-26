#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
mkdir -p "$ROOT_DIR/build"

echo "[build] Compiling local candidate binary to $ROOT_DIR/build/m575-voice-helper (live daemon untouched)..."
swiftc -O "$ROOT_DIR/src/main.swift" -o "$ROOT_DIR/build/m575-voice-helper"
codesign -f -s - --identifier com.yuanxinsuo.m575-voice-helper "$ROOT_DIR/build/m575-voice-helper"
echo "[build] Done: $ROOT_DIR/build/m575-voice-helper"
