#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="$ROOT_DIR/build/Cue.app"
OUT_DIR="${OUT_DIR:-$ROOT_DIR/build/release}"
REQUESTED_VERSION="${CUE_VERSION:-${SUPERFN_VERSION:-}}"
REQUESTED_BUILD_NUMBER="${CUE_BUILD_NUMBER:-${SUPERFN_BUILD_NUMBER:-}}"
REQUESTED_SIGN_IDENTITY=""
REBUILD=0

usage() {
    cat << 'EOF'
Usage: ./scripts/package-cue.sh [options]

Options:
  --version <ver>        Override CFBundleShortVersionString (e.g. 2.0.0 or v2.0.0)
  --build-number <num>   Override CFBundleVersion (default: 1)
  --out-dir <dir>        Output directory for release artifacts (default: ./build/release)
  --sign <identity>      Override code signing identity (or set CUE_CODESIGN_IDENTITY / CODESIGN_IDENTITY; use '-' for ad-hoc)
  --rebuild              Force rebuilding build/Cue.app before packaging
  -h, --help             Show this help message
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --version)
            [ $# -ge 2 ] || { echo "[package] ERROR: --version requires a value" >&2; exit 1; }
            REQUESTED_VERSION="$2"
            shift 2
            ;;
        --build-number)
            [ $# -ge 2 ] || { echo "[package] ERROR: --build-number requires a value" >&2; exit 1; }
            REQUESTED_BUILD_NUMBER="$2"
            shift 2
            ;;
        --out-dir)
            [ $# -ge 2 ] || { echo "[package] ERROR: --out-dir requires a value" >&2; exit 1; }
            OUT_DIR="$2"
            shift 2
            ;;
        --sign)
            [ $# -ge 2 ] || { echo "[package] ERROR: --sign requires a value" >&2; exit 1; }
            REQUESTED_SIGN_IDENTITY="$2"
            shift 2
            ;;
        --rebuild)
            REBUILD=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "[package] ERROR: Unknown argument: $1" >&2
            usage >&2
            exit 1
            ;;
    esac
done

case "$OUT_DIR" in
    /*) ;;
    *) OUT_DIR="$ROOT_DIR/$OUT_DIR" ;;
esac

NORMALIZED_REQ_VERSION="${REQUESTED_VERSION#v}"
CURRENT_VERSION=""
CURRENT_BUILD_NUMBER=""
if [ -f "$APP_DIR/Contents/Info.plist" ]; then
    CURRENT_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_DIR/Contents/Info.plist" 2>/dev/null || true)"
    CURRENT_BUILD_NUMBER="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP_DIR/Contents/Info.plist" 2>/dev/null || true)"
fi

if [ -n "$REQUESTED_SIGN_IDENTITY" ]; then
    export CUE_CODESIGN_IDENTITY="$REQUESTED_SIGN_IDENTITY"
fi

# shellcheck source=scripts/lib/codesign.sh
source "$ROOT_DIR/scripts/lib/codesign.sh"

REBUILT=0
if [ "$REBUILD" -eq 1 ] || [ ! -d "$APP_DIR" ] \
    || { [ -n "$NORMALIZED_REQ_VERSION" ] && [ "$CURRENT_VERSION" != "$NORMALIZED_REQ_VERSION" ]; } \
    || { [ -n "$REQUESTED_BUILD_NUMBER" ] && [ "$CURRENT_BUILD_NUMBER" != "$REQUESTED_BUILD_NUMBER" ]; }; then
    ENV_ARGS=()
    if [ -n "$NORMALIZED_REQ_VERSION" ]; then
        ENV_ARGS+=("CUE_VERSION=$NORMALIZED_REQ_VERSION")
    fi
    if [ -n "$REQUESTED_BUILD_NUMBER" ]; then
        ENV_ARGS+=("CUE_BUILD_NUMBER=$REQUESTED_BUILD_NUMBER")
    fi
    if [ ${#ENV_ARGS[@]} -gt 0 ]; then
        env "${ENV_ARGS[@]}" "$ROOT_DIR/scripts/build-cue.sh"
    else
        "$ROOT_DIR/scripts/build-cue.sh"
    fi
    REBUILT=1
fi

# Verify single-process NSH .app bundle structure, Info.plist, NSH bytecode bundle, LICENSE, and code signature
BIN_PATH="$APP_DIR/Contents/MacOS/Cue"
PLIST_PATH="$APP_DIR/Contents/Info.plist"
NSH_BUNDLE_PATH="$APP_DIR/Contents/Resources/nsh/bundle.nshc"
LICENSE_PATH="$APP_DIR/Contents/Resources/LICENSE"

if [ ! -x "$BIN_PATH" ]; then
    echo "[package] ERROR: Missing executable at $BIN_PATH" >&2
    exit 1
fi
if [ ! -s "$PLIST_PATH" ]; then
    echo "[package] ERROR: Missing Info.plist at $PLIST_PATH" >&2
    exit 1
fi
if [ ! -s "$NSH_BUNDLE_PATH" ]; then
    echo "[package] ERROR: Missing NSH bytecode bundle at $NSH_BUNDLE_PATH" >&2
    exit 1
fi
if [ ! -s "$APP_DIR/Contents/Resources/AppIcon.icns" ]; then
    echo "[package] ERROR: Missing AppIcon.icns at $APP_DIR/Contents/Resources/AppIcon.icns" >&2
    exit 1
fi
if [ ! -s "$LICENSE_PATH" ]; then
    echo "[package] ERROR: Missing LICENSE at $LICENSE_PATH" >&2
    exit 1
fi

if [ "$REBUILT" -eq 0 ]; then
    cue_resolve_codesign_identity
    EXISTING_SIG_INFO="$(codesign -dv "$APP_DIR" 2>&1 || true)"
    NEED_RESIGN=0
    if [ -n "$REQUESTED_SIGN_IDENTITY" ] || [ -n "${CUE_CODESIGN_IDENTITY:-}" ] || [ -n "${CODESIGN_IDENTITY:-}" ]; then
        NEED_RESIGN=1
    elif [ "$CUE_RESOLVED_CODESIGN_KIND" != "adhoc" ] && printf '%s\n' "$EXISTING_SIG_INFO" | grep -q '^Signature=adhoc$'; then
        NEED_RESIGN=1
    fi
    if [ "$NEED_RESIGN" -eq 1 ]; then
        echo "[package] Re-signing existing $APP_DIR with resolved identity (${CUE_RESOLVED_CODESIGN_KIND})..."
        cue_codesign_bundle "$APP_DIR" "io.pocketlake.cue" "$ROOT_DIR"
    fi
fi

echo "[package] Verifying code signature on $APP_DIR..."
codesign --verify --deep --strict --verbose=2 "$APP_DIR"
plutil -lint "$PLIST_PATH"

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST_PATH")"
if [ -z "$VERSION" ]; then
    echo "[package] ERROR: Empty CFBundleShortVersionString in $PLIST_PATH" >&2
    exit 1
fi

ARCH="$(uname -m)"
ZIP_NAME="Cue-${VERSION}-macos-${ARCH}.zip"
DMG_NAME="Cue-${VERSION}-macos-${ARCH}.dmg"
OUT_ZIP="$OUT_DIR/$ZIP_NAME"
OUT_DMG="$OUT_DIR/$DMG_NAME"
SUMS_FILE="$OUT_DIR/SHA256SUMS.txt"

mkdir -p "$OUT_DIR"
rm -f "$OUT_ZIP" "$OUT_DMG" "$SUMS_FILE"

STAGING_DIR="$(mktemp -d "$OUT_DIR/.dmg-staging.XXXXXX")"
VERIFY_DIR="$(mktemp -d "${TMPDIR:-/tmp}/cue-zip-verify.XXXXXX")"
cleanup() {
    rm -rf "$STAGING_DIR" "$VERIFY_DIR"
}
trap cleanup EXIT

echo "[package] Creating ZIP archive -> $OUT_ZIP ..."
ditto -c -k --sequesterRsrc --keepParent "$APP_DIR" "$OUT_ZIP"

echo "[package] Verifying ZIP archive extraction & signature..."
ditto -x -k "$OUT_ZIP" "$VERIFY_DIR"
test -s "$VERIFY_DIR/Cue.app/Contents/Resources/nsh/bundle.nshc"
test -s "$VERIFY_DIR/Cue.app/Contents/Resources/LICENSE"
codesign --verify --deep --strict "$VERIFY_DIR/Cue.app"

echo "[package] Preparing DMG staging folder (Cue.app + LICENSE + /Applications symlink)..."
ditto "$APP_DIR" "$STAGING_DIR/Cue.app"
cp "$LICENSE_PATH" "$STAGING_DIR/LICENSE"
ln -s /Applications "$STAGING_DIR/Applications"

echo "[package] Creating drag-to-install DMG -> $OUT_DMG ..."
DMG_CREATED=0
for attempt in 1 2 3; do
    if hdiutil create \
        -volname "Cue ${VERSION}" \
        -srcfolder "$STAGING_DIR" \
        -ov \
        -format UDZO \
        -imagekey zlib-level=9 \
        "$OUT_DMG"; then
        DMG_CREATED=1
        break
    fi
    echo "[package] hdiutil create attempt $attempt failed; retrying in 2s..." >&2
    rm -f "$OUT_DMG"
    sleep 2
done

if [ "$DMG_CREATED" -ne 1 ]; then
    echo "[package] ERROR: Failed to create DMG image after 3 attempts" >&2
    exit 1
fi

echo "[package] Verifying DMG image integrity..."
hdiutil verify "$OUT_DMG"

echo "[package] Generating and verifying SHA256SUMS.txt..."
(
    cd "$OUT_DIR"
    shasum -a 256 "$ZIP_NAME" "$DMG_NAME" > SHA256SUMS.txt
    shasum -a 256 -c SHA256SUMS.txt
)

echo "[package] Done:"
echo "  - $OUT_ZIP ($(du -h "$OUT_ZIP" | awk '{print $1}'))"
echo "  - $OUT_DMG ($(du -h "$OUT_DMG" | awk '{print $1}'))"
echo "  - $SUMS_FILE"
