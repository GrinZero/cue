#!/usr/bin/env bash
set -euo pipefail

# Default application entrypoint: launches the boundless native SuperFn.app.
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
exec "$ROOT_DIR/scripts/start-superfn.sh" "$@"
