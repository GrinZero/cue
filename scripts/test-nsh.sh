#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"

# shellcheck source=scripts/lib/nsh-stage.sh
source "$ROOT_DIR/scripts/lib/nsh-stage.sh"
nsh_prepare_stage "$ROOT_DIR"

echo "[test-nsh] Running nsh check & headless nsh test (fake native backend; live daemon untouched)..."
(
    cd "$NSH_STAGE_DIR"
    CUE_FAKE_BACKEND=1 "$NSH_BIN_RESOLVED" check
    CUE_FAKE_BACKEND=1 "$NSH_BIN_RESOLVED" test
)
