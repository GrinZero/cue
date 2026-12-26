#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="$ROOT_DIR/build/SuperFn.app"
DIST_DIR="$ROOT_DIR/dist"

if [ ! -d "$APP_DIR" ]; then
    "$ROOT_DIR/scripts/build-superfn.sh"
fi

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_DIR/Contents/Info.plist" 2>/dev/null || echo '2.0.0')"
ARCH="$(uname -m)"
OUT_ZIP="$DIST_DIR/SuperFn-${VERSION}-macos-${ARCH}.zip"

mkdir -p "$DIST_DIR"
rm -f "$OUT_ZIP" "${OUT_ZIP}.sha256"

echo "[package] Packaging $APP_DIR -> $OUT_ZIP ..."
ditto -c -k --sequesterRsrc --keepParent "$APP_DIR" "$OUT_ZIP"
(
    cd "$DIST_DIR"
    shasum -a 256 "$(basename "$OUT_ZIP")" > "$(basename "$OUT_ZIP").sha256"
)

echo "[package] Done:"
echo "  - $OUT_ZIP"
echo "  - ${OUT_ZIP}.sha256"
