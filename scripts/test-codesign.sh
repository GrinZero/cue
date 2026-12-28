#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"

# shellcheck source=scripts/lib/codesign.sh
source "$ROOT_DIR/scripts/lib/codesign.sh"

PASS_COUNT=0
FAIL_COUNT=0

assert_eq() {
    local actual="$1"
    local expected="$2"
    local label="$3"
    if [ "$actual" = "$expected" ]; then
        PASS_COUNT=$((PASS_COUNT + 1))
        echo "[test-codesign] PASS: $label"
    else
        FAIL_COUNT=$((FAIL_COUNT + 1))
        echo "[test-codesign] FAIL: $label (expected='$expected', actual='$actual')" >&2
    fi
}

assert_contains() {
    local haystack="$1"
    local needle="$2"
    local label="$3"
    if printf '%s\n' "$haystack" | grep -Fq -- "$needle"; then
        PASS_COUNT=$((PASS_COUNT + 1))
        echo "[test-codesign] PASS: $label"
    else
        FAIL_COUNT=$((FAIL_COUNT + 1))
        echo "[test-codesign] FAIL: $label (missing '$needle')" >&2
    fi
}

assert_not_contains() {
    local haystack="$1"
    local needle="$2"
    local label="$3"
    if ! printf '%s\n' "$haystack" | grep -Fq -- "$needle"; then
        PASS_COUNT=$((PASS_COUNT + 1))
        echo "[test-codesign] PASS: $label"
    else
        FAIL_COUNT=$((FAIL_COUNT + 1))
        echo "[test-codesign] FAIL: $label (unexpected '$needle')" >&2
    fi
}

run_resolve_case() {
    local env_cue="$1"
    local env_generic="$2"
    local synth_identities="$3"
    (
        unset CUE_CODESIGN_IDENTITY CODESIGN_IDENTITY CUE_CODESIGN_KEYCHAIN
        if [ "$env_cue" != "__UNSET__" ]; then
            export CUE_CODESIGN_IDENTITY="$env_cue"
        fi
        if [ "$env_generic" != "__UNSET__" ]; then
            export CODESIGN_IDENTITY="$env_generic"
        fi
        export CUE_CODESIGN_IDENTITIES_OUTPUT="$synth_identities"
        cue_resolve_codesign_identity
        printf '%s|%s|%s|%s\n' \
            "$CUE_RESOLVED_CODESIGN_IDENTITY" \
            "$CUE_RESOLVED_CODESIGN_KIND" \
            "$CUE_RESOLVED_CODESIGN_LABEL" \
            "$CUE_RESOLVED_CODESIGN_SOURCE"
    )
}

echo "[test-codesign] 1. Testing identity resolution and precedence..."

EMPTY_KC="     0 valid identities found"
APPLE_DEV_ONLY=$'  1) 1111111111111111111111111111111111111111 "Apple Development: Test Dev (TEAMDEV001)"\n     1 valid identities found'
BOTH_CERTS=$'  1) 1111111111111111111111111111111111111111 "Apple Development: Test Dev (TEAMDEV001)"\n  2) 2222222222222222222222222222222222222222 "Developer ID Application: Test Org (TEAMORG002)"\n     2 valid identities found'
EXPIRED_DEVID=$'  1) 3333333333333333333333333333333333333333 "Developer ID Application: Expired Org (OLD)" (CSSMERR_TP_CERT_EXPIRED)\n  2) 1111111111111111111111111111111111111111 "Apple Development: Test Dev (TEAMDEV001)"\n     1 valid identities found'
UNRELATED_ONLY=$'  1) 4444444444444444444444444444444444444444 "Self-Signed Other Cert"\n     1 valid identities found'

assert_eq \
    "$(run_resolve_case __UNSET__ __UNSET__ "$EMPTY_KC")" \
    "-|adhoc|ad-hoc (-)|fallback-adhoc" \
    "empty keychain falls back to ad-hoc"

assert_eq \
    "$(run_resolve_case __UNSET__ __UNSET__ "$UNRELATED_ONLY")" \
    "-|adhoc|ad-hoc (-)|fallback-adhoc" \
    "unrelated cert without Apple Development / Developer ID falls back to ad-hoc"

assert_eq \
    "$(run_resolve_case __UNSET__ __UNSET__ "$APPLE_DEV_ONLY")" \
    "1111111111111111111111111111111111111111|apple-development|Apple Development: Test Dev (TEAMDEV001)|keychain-auto" \
    "auto-selects valid Apple Development certificate by SHA-1"

assert_eq \
    "$(run_resolve_case __UNSET__ __UNSET__ "$BOTH_CERTS")" \
    "2222222222222222222222222222222222222222|developer-id|Developer ID Application: Test Org (TEAMORG002)|keychain-auto" \
    "prefers Developer ID Application over Apple Development"

assert_eq \
    "$(run_resolve_case __UNSET__ __UNSET__ "$EXPIRED_DEVID")" \
    "1111111111111111111111111111111111111111|apple-development|Apple Development: Test Dev (TEAMDEV001)|keychain-auto" \
    "skips expired Developer ID and selects valid Apple Development"

assert_eq \
    "$(run_resolve_case __UNSET__ "Apple Development: Override (OVR)" "$BOTH_CERTS")" \
    "Apple Development: Override (OVR)|apple-development|Apple Development: Override (OVR)|CODESIGN_IDENTITY" \
    "CODESIGN_IDENTITY overrides keychain auto-detection"

assert_eq \
    "$(run_resolve_case "Developer ID Application: Cue Primary (PRI)" "Apple Development: Generic (GEN)" "$EMPTY_KC")" \
    "Developer ID Application: Cue Primary (PRI)|developer-id|Developer ID Application: Cue Primary (PRI)|CUE_CODESIGN_IDENTITY" \
    "CUE_CODESIGN_IDENTITY takes precedence over CODESIGN_IDENTITY"

assert_eq \
    "$(run_resolve_case "ad-hoc" __UNSET__ "$BOTH_CERTS")" \
    "-|adhoc|ad-hoc (-)|CUE_CODESIGN_IDENTITY" \
    "explicit ad-hoc forces '-' even when keychain has valid certificates"

assert_eq \
    "$(run_resolve_case "auto" "Apple Development: Ignored" "$APPLE_DEV_ONLY")" \
    "1111111111111111111111111111111111111111|apple-development|Apple Development: Test Dev (TEAMDEV001)|keychain-auto" \
    "CUE_CODESIGN_IDENTITY=auto forces automatic keychain resolution"

assert_eq \
    "$(run_resolve_case "2222222222222222222222222222222222222222" __UNSET__ "$BOTH_CERTS")" \
    "2222222222222222222222222222222222222222|developer-id|Developer ID Application: Test Org (TEAMORG002)|CUE_CODESIGN_IDENTITY" \
    "explicit SHA-1 resolves matching certificate kind and label"

echo "[test-codesign] 2. Testing codesign CLI argument assembly & entitlements..."

ENTITLEMENTS_FILE="$ROOT_DIR/resources/cue-hardened.entitlements"
plutil -lint "$ENTITLEMENTS_FILE" >/dev/null
AUDIO_ENT="$(/usr/libexec/PlistBuddy -c 'Print :com.apple.security.device.audio-input' "$ENTITLEMENTS_FILE" 2>/dev/null || true)"
assert_eq "$AUDIO_ENT" "true" "cue-hardened.entitlements enables com.apple.security.device.audio-input"

run_args_case() {
    local target="$1"
    local identity="$2"
    local kind="$3"
    local identifier="$4"
    local ent="$5"
    local hr_env="${6:-__UNSET__}"
    local ts_env="${7:-__UNSET__}"
    local kc_env="${8:-__UNSET__}"
    (
        unset CUE_CODESIGN_HARDENED_RUNTIME CUE_CODESIGN_TIMESTAMP CUE_CODESIGN_KEYCHAIN
        [ "$hr_env" = "__UNSET__" ] || export CUE_CODESIGN_HARDENED_RUNTIME="$hr_env"
        [ "$ts_env" = "__UNSET__" ] || export CUE_CODESIGN_TIMESTAMP="$ts_env"
        [ "$kc_env" = "__UNSET__" ] || export CUE_CODESIGN_KEYCHAIN="$kc_env"
        _cue_codesign_build_args "$target" "$identity" "$kind" "$identifier" "$ent"
        printf '%s\n' "${CUE_CODESIGN_CMD_ARGS[*]}"
    )
}

ADHOC_ARGS="$(run_args_case "Cue.app" "-" "adhoc" "io.pocketlake.cue" "$ENTITLEMENTS_FILE")"
assert_eq \
    "$ADHOC_ARGS" \
    "--force --sign - --identifier io.pocketlake.cue --timestamp=none Cue.app" \
    "ad-hoc args use '-' and --timestamp=none without hardened runtime"

APPLE_DEV_ARGS="$(run_args_case "Cue.app" "1111111111111111111111111111111111111111" "apple-development" "io.pocketlake.cue" "$ENTITLEMENTS_FILE")"
assert_eq \
    "$APPLE_DEV_ARGS" \
    "--force --sign 1111111111111111111111111111111111111111 --identifier io.pocketlake.cue --timestamp=none Cue.app" \
    "Apple Development args stay offline-friendly without forced hardened runtime"

APPLE_DEV_HR_ARGS="$(run_args_case "Cue.app" "1111111111111111111111111111111111111111" "apple-development" "io.pocketlake.cue" "$ENTITLEMENTS_FILE" "1")"
assert_eq \
    "$APPLE_DEV_HR_ARGS" \
    "--force --sign 1111111111111111111111111111111111111111 --identifier io.pocketlake.cue --options runtime --entitlements ${ENTITLEMENTS_FILE} --timestamp=none Cue.app" \
    "CUE_CODESIGN_HARDENED_RUNTIME=1 attaches runtime + audio-input entitlements"

DEVID_ARGS="$(run_args_case "Cue.app" "2222222222222222222222222222222222222222" "developer-id" "io.pocketlake.cue" "$ENTITLEMENTS_FILE")"
assert_eq \
    "$DEVID_ARGS" \
    "--force --sign 2222222222222222222222222222222222222222 --identifier io.pocketlake.cue --options runtime --entitlements ${ENTITLEMENTS_FILE} --timestamp Cue.app" \
    "Developer ID args enable Hardened Runtime, audio-input entitlements, and secure timestamp"

DEVID_OFFLINE_KC_ARGS="$(run_args_case "Cue.app" "2222222222222222222222222222222222222222" "developer-id" "io.pocketlake.cue" "$ENTITLEMENTS_FILE" "__UNSET__" "none" "/tmp/ci.keychain-db")"
assert_eq \
    "$DEVID_OFFLINE_KC_ARGS" \
    "--force --sign 2222222222222222222222222222222222222222 --keychain /tmp/ci.keychain-db --identifier io.pocketlake.cue --options runtime --entitlements ${ENTITLEMENTS_FILE} --timestamp=none Cue.app" \
    "Developer ID respects CUE_CODESIGN_KEYCHAIN and CUE_CODESIGN_TIMESTAMP=none"

if [ "$(uname -s)" != "Darwin" ]; then
    echo "[test-codesign] Non-macOS host; skipping live codesign binary/bundle tests."
    [ "$FAIL_COUNT" -eq 0 ]
    exit 0
fi

echo "[test-codesign] 3. Testing end-to-end native artifact + .app bundle signing..."

TMP_WORK="$(mktemp -d "${TMPDIR:-/tmp}/cue-codesign-test.XXXXXX")"
cleanup() {
    rm -rf "$TMP_WORK"
}
trap cleanup EXIT

STUB_APP="$TMP_WORK/CueStub.app"
mkdir -p "$STUB_APP/Contents/MacOS" "$STUB_APP/Contents/Frameworks" "$STUB_APP/Contents/Resources"

cat > "$STUB_APP/Contents/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>CueStub</string>
    <key>CFBundleIdentifier</key>
    <string>io.pocketlake.cue</string>
    <key>CFBundleName</key>
    <string>CueStub</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>2.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
</dict>
</plist>
EOF

cat > "$TMP_WORK/helper.c" << 'EOF'
int cue_helper_version(void) { return 2; }
EOF

cat > "$TMP_WORK/main.c" << 'EOF'
int main(void) { return 0; }
EOF

cc -dynamiclib -install_name "@rpath/libcuehelper.dylib" "$TMP_WORK/helper.c" -o "$STUB_APP/Contents/Frameworks/libcuehelper.dylib"
cc "$TMP_WORK/main.c" -o "$STUB_APP/Contents/MacOS/CueStub"
cp "$STUB_APP/Contents/MacOS/CueStub" "$TMP_WORK/CueStandalone"

# 3a. Standalone native binary signing & strict verification.
(
    unset CUE_CODESIGN_IDENTITY CODESIGN_IDENTITY CUE_CODESIGN_KEYCHAIN
    export CUE_CODESIGN_IDENTITIES_OUTPUT="$EMPTY_KC"
    cue_codesign_binary "$TMP_WORK/CueStandalone" "io.pocketlake.cue.helper" >/dev/null
)
codesign --verify --strict "$TMP_WORK/CueStandalone"
STANDALONE_INFO="$(codesign -dv --verbose=2 "$TMP_WORK/CueStandalone" 2>&1)"
assert_contains "$STANDALONE_INFO" "Identifier=io.pocketlake.cue.helper" "standalone native binary carries requested identifier"

# 3b. Ad-hoc fallback signs nested dylib, main executable, and .app bundle and passes --verify --deep --strict.
(
    unset CUE_CODESIGN_IDENTITY CODESIGN_IDENTITY CUE_CODESIGN_KEYCHAIN
    export CUE_CODESIGN_IDENTITIES_OUTPUT="$EMPTY_KC"
    cue_codesign_bundle "$STUB_APP" "io.pocketlake.cue" "$ROOT_DIR" >/dev/null
)
codesign --verify --deep --strict "$STUB_APP"
codesign --verify --strict "$STUB_APP/Contents/Frameworks/libcuehelper.dylib"
ADHOC_INFO="$(codesign -dv --verbose=2 "$STUB_APP" 2>&1)"
assert_contains "$ADHOC_INFO" "Identifier=io.pocketlake.cue" "ad-hoc bundle carries io.pocketlake.cue identifier"
assert_contains "$ADHOC_INFO" "Signature=adhoc" "ad-hoc fallback signs as adhoc"

# 3c. Explicit nonexistent identity fails fast instead of silently downgrading to ad-hoc.
if (
    export CUE_CODESIGN_IDENTITY="Apple Development: Definitely Missing Cert (0000000000)"
    cue_codesign_bundle "$STUB_APP" "io.pocketlake.cue" "$ROOT_DIR" >/dev/null 2>&1
); then
    FAIL_COUNT=$((FAIL_COUNT + 1))
    echo "[test-codesign] FAIL: missing explicit identity unexpectedly succeeded" >&2
else
    PASS_COUNT=$((PASS_COUNT + 1))
    echo "[test-codesign] PASS: missing explicit identity fails fast"
fi

# 3d. If this host already has a trusted Apple Development / Developer ID identity, also verify live certificate signing.
HOST_AUTO="$(unset CUE_CODESIGN_IDENTITY CODESIGN_IDENTITY CUE_CODESIGN_KEYCHAIN CUE_CODESIGN_IDENTITIES_OUTPUT; cue_resolve_codesign_identity; printf '%s|%s\n' "$CUE_RESOLVED_CODESIGN_KIND" "$CUE_RESOLVED_CODESIGN_IDENTITY")"
HOST_KIND="${HOST_AUTO%%|*}"
if [ "$HOST_KIND" = "developer-id" ] || [ "$HOST_KIND" = "apple-development" ]; then
    echo "[test-codesign] Host keychain has a trusted ${HOST_KIND} certificate; verifying live certificate signing on stub bundle..."
    (
        unset CUE_CODESIGN_IDENTITY CODESIGN_IDENTITY CUE_CODESIGN_KEYCHAIN CUE_CODESIGN_IDENTITIES_OUTPUT
        cue_codesign_bundle "$STUB_APP" "io.pocketlake.cue" "$ROOT_DIR" >/dev/null
    )
    codesign --verify --deep --strict "$STUB_APP"
    LIVE_INFO="$(codesign -dv --verbose=2 "$STUB_APP" 2>&1)"
    LIVE_REQ="$(codesign -d -r - "$STUB_APP" 2>&1)"
    assert_not_contains "$LIVE_INFO" "Signature=adhoc" "live host certificate bundle is not ad-hoc"
    assert_contains "$LIVE_REQ" 'identifier "io.pocketlake.cue"' "live host certificate anchors TCC to bundle identifier"
else
    echo "[test-codesign] Host keychain has no trusted Apple signing certificate (resolved=${HOST_KIND}); ad-hoc fallback verified cleanly."
fi

echo "[test-codesign] Summary: ${PASS_COUNT} passed, ${FAIL_COUNT} failed."
[ "$FAIL_COUNT" -eq 0 ]
