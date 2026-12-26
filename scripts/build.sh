#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"

# Single-process Native Shell (NSH) build: produces only ./build/Cue.app (live daemon untouched!).
"$ROOT_DIR/scripts/build-cue.sh"

echo "[build] Done:"
echo "  - $ROOT_DIR/build/Cue.app (single-process NSH app; zero sidecar, zero TCP ports)"
