#!/usr/bin/env bash
set -euo pipefail

# Default application entrypoint: launches Cue.app.
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
exec "$ROOT_DIR/scripts/start-cue.sh" "$@"
