#!/usr/bin/env bash
# Shared macOS code signing helpers for Cue builds and release packaging.
#
# Identity resolution order (no personal certificate data is ever hardcoded):
#   1. Explicit override via CUE_CODESIGN_IDENTITY or CODESIGN_IDENTITY
#      - "-" / "adhoc" / "ad-hoc": force ad-hoc signing
#      - "auto": force automatic keychain lookup
#      - any other non-empty string: passed directly to codesign (fails fast if missing)
#   2. Automatic lookup via `security find-identity -v -p codesigning`:
#      - Prefer a valid "Developer ID Application: ..." identity
#      - Otherwise prefer a valid "Apple Development: ..." identity
#        (keeps macOS TCC bound to Bundle ID + certificate identity across rebuilds)
#   3. Smooth fallback to ad-hoc ("-") when no valid certificate is available (e.g. external CI).

_cue_codesign_trim() {
    local value="$1"
    # Trim leading and trailing whitespace using POSIX character classes (Bash 3.2 safe).
    value="${value#"${value%%[![:space:]]*}"}"
    value="${value%"${value##*[![:space:]]}"}"
    printf '%s' "$value"
}

_cue_codesign_lower() {
    printf '%s' "$1" | tr '[:upper:]' '[:lower:]'
}

_cue_codesign_kind_from_label() {
    local label="$1"
    case "$label" in
        "Developer ID Application:"*)
            printf '%s' "developer-id"
            ;;
        "Apple Development:"*)
            printf '%s' "apple-development"
            ;;
        "-")
            printf '%s' "adhoc"
            ;;
        *)
            printf '%s' "explicit"
            ;;
    esac
}

# Query valid code-signing identities from the macOS keychain (or an explicit keychain path).
# Tests may inject synthetic output via CUE_CODESIGN_IDENTITIES_OUTPUT.
cue_list_codesign_identities() {
    if [ "${CUE_CODESIGN_IDENTITIES_OUTPUT+set}" = "set" ]; then
        printf '%s\n' "$CUE_CODESIGN_IDENTITIES_OUTPUT"
        return 0
    fi
    if ! command -v security >/dev/null 2>&1; then
        return 0
    fi
    if [ -n "${CUE_CODESIGN_KEYCHAIN:-}" ]; then
        security find-identity -v -p codesigning "$CUE_CODESIGN_KEYCHAIN" 2>/dev/null || true
    else
        security find-identity -v -p codesigning 2>/dev/null || true
    fi
}

# Pure parser over `security find-identity -v -p codesigning` output.
# Prints three tab-separated fields: <identity_sha1_or_dash>\t<kind>\t<display_label>
cue_parse_codesign_identity() {
    local raw_output="$1"
    python3 - "$raw_output" << 'PY'
import re
import sys

raw = sys.argv[1]
line_re = re.compile(r'^\s*\d+\)\s+([0-9A-Fa-f]{40})\s+"([^"]+)"(.*)$')
bad_tokens = ("CSSMERR_", "REVOKED", "EXPIRED", "NOT_TRUSTED")

dev_id = None
apple_dev = None

for line in raw.splitlines():
    m = line_re.match(line)
    if not m:
        continue
    sha1, label, trailing = m.group(1).upper(), m.group(2).strip(), m.group(3)
    upper_tail = trailing.upper()
    if any(tok in upper_tail for tok in bad_tokens):
        continue
    if label.startswith("Developer ID Application:") and dev_id is None:
        dev_id = (sha1, "developer-id", label)
    elif label.startswith("Apple Development:") and apple_dev is None:
        apple_dev = (sha1, "apple-development", label)

selected = dev_id or apple_dev
if selected is None:
    print("-\tadhoc\tad-hoc (-)")
else:
    print(f"{selected[0]}\t{selected[1]}\t{selected[2]}")
PY
}

# Look up the display label for a specific 40-char SHA-1 fingerprint if present in keychain output.
_cue_lookup_label_for_sha1() {
    local target_sha1="$1"
    local raw_output="$2"
    python3 - "$target_sha1" "$raw_output" << 'PY'
import re
import sys

target = sys.argv[1].upper()
raw = sys.argv[2]
line_re = re.compile(r'^\s*\d+\)\s+([0-9A-Fa-f]{40})\s+"([^"]+)"(.*)$')
bad_tokens = ("CSSMERR_", "REVOKED", "EXPIRED", "NOT_TRUSTED")

for line in raw.splitlines():
    m = line_re.match(line)
    if not m:
        continue
    sha1, label, trailing = m.group(1).upper(), m.group(2).strip(), m.group(3)
    if any(tok in trailing.upper() for tok in bad_tokens):
        continue
    if sha1 == target:
        print(label)
        break
PY
}

# Resolve effective signing identity and export:
#   CUE_RESOLVED_CODESIGN_IDENTITY  (SHA-1, certificate name, or "-")
#   CUE_RESOLVED_CODESIGN_KIND      ("developer-id" | "apple-development" | "explicit" | "adhoc")
#   CUE_RESOLVED_CODESIGN_LABEL     (human-readable label for logs)
#   CUE_RESOLVED_CODESIGN_SOURCE    ("CUE_CODESIGN_IDENTITY" | "CODESIGN_IDENTITY" | "keychain-auto" | "fallback-adhoc")
cue_resolve_codesign_identity() {
    local override=""
    local source_name=""

    if [ -n "$(_cue_codesign_trim "${CUE_CODESIGN_IDENTITY:-}")" ]; then
        override="$(_cue_codesign_trim "$CUE_CODESIGN_IDENTITY")"
        source_name="CUE_CODESIGN_IDENTITY"
    elif [ -n "$(_cue_codesign_trim "${CODESIGN_IDENTITY:-}")" ]; then
        override="$(_cue_codesign_trim "$CODESIGN_IDENTITY")"
        source_name="CODESIGN_IDENTITY"
    fi

    if [ -n "$override" ]; then
        local lower_override
        lower_override="$(_cue_codesign_lower "$override")"
        if [ "$lower_override" = "-" ] || [ "$lower_override" = "adhoc" ] || [ "$lower_override" = "ad-hoc" ]; then
            export CUE_RESOLVED_CODESIGN_IDENTITY="-"
            export CUE_RESOLVED_CODESIGN_KIND="adhoc"
            export CUE_RESOLVED_CODESIGN_LABEL="ad-hoc (-)"
            export CUE_RESOLVED_CODESIGN_SOURCE="$source_name"
            return 0
        fi
        if [ "$lower_override" != "auto" ]; then
            local label="$override"
            local kind
            kind="$(_cue_codesign_kind_from_label "$label")"
            if [[ "$override" =~ ^[0-9A-Fa-f]{40}$ ]]; then
                local raw_identities matched_label
                raw_identities="$(cue_list_codesign_identities)"
                matched_label="$(_cue_lookup_label_for_sha1 "$override" "$raw_identities")"
                if [ -n "$matched_label" ]; then
                    label="$matched_label"
                    kind="$(_cue_codesign_kind_from_label "$matched_label")"
                fi
            fi
            export CUE_RESOLVED_CODESIGN_IDENTITY="$override"
            export CUE_RESOLVED_CODESIGN_KIND="$kind"
            export CUE_RESOLVED_CODESIGN_LABEL="$label"
            export CUE_RESOLVED_CODESIGN_SOURCE="$source_name"
            return 0
        fi
    fi

    local raw_identities parsed identity kind label
    raw_identities="$(cue_list_codesign_identities)"
    parsed="$(cue_parse_codesign_identity "$raw_identities")"
    IFS=$'\t' read -r identity kind label <<< "$parsed"

    export CUE_RESOLVED_CODESIGN_IDENTITY="$identity"
    export CUE_RESOLVED_CODESIGN_KIND="$kind"
    export CUE_RESOLVED_CODESIGN_LABEL="$label"
    if [ "$kind" = "adhoc" ]; then
        export CUE_RESOLVED_CODESIGN_SOURCE="fallback-adhoc"
    else
        export CUE_RESOLVED_CODESIGN_SOURCE="keychain-auto"
    fi
}

_cue_codesign_should_use_hardened_runtime() {
    local kind="$1"
    local setting
    setting="$(_cue_codesign_lower "${CUE_CODESIGN_HARDENED_RUNTIME:-}")"
    case "$setting" in
        1|true|yes|on)
            return 0
            ;;
        0|false|no|off)
            return 1
            ;;
        *)
            [ "$kind" = "developer-id" ]
            return $?
            ;;
    esac
}

# Build codesign arguments into the caller-visible array CUE_CODESIGN_CMD_ARGS (Bash 3.2 safe).
_cue_codesign_build_args() {
    local target="$1"
    local identity="$2"
    local kind="$3"
    local identifier="${4:-}"
    local entitlements_path="${5:-}"

    CUE_CODESIGN_CMD_ARGS=(--force --sign "$identity")

    if [ -n "${CUE_CODESIGN_KEYCHAIN:-}" ] && [ "$identity" != "-" ]; then
        CUE_CODESIGN_CMD_ARGS+=(--keychain "$CUE_CODESIGN_KEYCHAIN")
    fi

    if [ -n "$identifier" ]; then
        CUE_CODESIGN_CMD_ARGS+=(--identifier "$identifier")
    fi

    if [ "$identity" = "-" ]; then
        CUE_CODESIGN_CMD_ARGS+=(--timestamp=none)
    else
        if _cue_codesign_should_use_hardened_runtime "$kind"; then
            CUE_CODESIGN_CMD_ARGS+=(--options runtime)
            if [ -n "$entitlements_path" ] && [ -f "$entitlements_path" ]; then
                CUE_CODESIGN_CMD_ARGS+=(--entitlements "$entitlements_path")
            fi
        fi

        local ts_mode
        ts_mode="$(_cue_codesign_lower "${CUE_CODESIGN_TIMESTAMP:-}")"
        case "$ts_mode" in
            1|true|yes|on|secure)
                CUE_CODESIGN_CMD_ARGS+=(--timestamp)
                ;;
            0|false|no|off|none)
                CUE_CODESIGN_CMD_ARGS+=(--timestamp=none)
                ;;
            *)
                if [ "$kind" = "developer-id" ]; then
                    CUE_CODESIGN_CMD_ARGS+=(--timestamp)
                else
                    CUE_CODESIGN_CMD_ARGS+=(--timestamp=none)
                fi
                ;;
        esac
    fi

    CUE_CODESIGN_CMD_ARGS+=("$target")
}

_cue_codesign_sign_item() {
    local target="$1"
    local identity="$2"
    local kind="$3"
    local identifier="${4:-}"
    local entitlements_path="${5:-}"

    _cue_codesign_build_args "$target" "$identity" "$kind" "$identifier" "$entitlements_path"
    codesign "${CUE_CODESIGN_CMD_ARGS[@]}" || return 1
}

# Sign a standalone Mach-O binary (outside or inside a build tree) and verify strictly.
cue_codesign_binary() {
    local bin_path="$1"
    local identifier="${2:-}"
    local entitlements_path="${3:-}"

    if [ ! -f "$bin_path" ]; then
        echo "[codesign] ERROR: Native binary not found: $bin_path" >&2
        return 1
    fi

    cue_resolve_codesign_identity || return 1
    xattr -c "$bin_path" 2>/dev/null || true
    _cue_codesign_sign_item "$bin_path" "$CUE_RESOLVED_CODESIGN_IDENTITY" "$CUE_RESOLVED_CODESIGN_KIND" "$identifier" "$entitlements_path" || return 1
    codesign --verify --strict "$bin_path" || return 1
}

# Sign all nested native binaries/libraries/bundles inside a macOS .app inside-out,
# sign the main executable and the .app bundle itself, and strictly verify with --deep --strict.
cue_codesign_bundle() {
    local app_dir="$1"
    local bundle_id="${2:-io.pocketlake.cue}"
    local root_dir="${3:-}"

    if [ ! -d "$app_dir" ]; then
        echo "[codesign] ERROR: App bundle not found: $app_dir" >&2
        return 1
    fi

    cue_resolve_codesign_identity

    local entitlements_path="${CUE_CODESIGN_ENTITLEMENTS:-}"
    if [ -z "$entitlements_path" ] && [ -n "$root_dir" ] && [ -f "$root_dir/resources/cue-hardened.entitlements" ]; then
        entitlements_path="$root_dir/resources/cue-hardened.entitlements"
    fi

    local identity="$CUE_RESOLVED_CODESIGN_IDENTITY"
    local kind="$CUE_RESOLVED_CODESIGN_KIND"
    local label="$CUE_RESOLVED_CODESIGN_LABEL"
    local source_name="$CUE_RESOLVED_CODESIGN_SOURCE"

    case "$kind" in
        developer-id)
            echo "[codesign] Using Developer ID Application identity (${source_name}): ${label}"
            ;;
        apple-development)
            echo "[codesign] Using Apple Development identity (${source_name}): ${label}"
            ;;
        explicit)
            echo "[codesign] Using explicit signing identity (${source_name}): ${label}"
            ;;
        adhoc)
            if [ "$source_name" = "fallback-adhoc" ]; then
                echo "[codesign] No valid Developer ID Application or Apple Development identity found in keychain; falling back to ad-hoc ('-')."
            else
                echo "[codesign] Using ad-hoc signing ('-') via ${source_name}."
            fi
            ;;
    esac

    # Strip Finder/quarantine extended attributes that can break strict codesign sealing.
    xattr -cr "$app_dir" 2>/dev/null || true

    local plist_path="$app_dir/Contents/Info.plist"
    local exec_name=""
    if [ -f "$plist_path" ]; then
        exec_name="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$plist_path" 2>/dev/null || true)"
    fi
    if [ -z "$exec_name" ]; then
        exec_name="$(basename "$app_dir" .app)"
    fi
    local main_bin="$app_dir/Contents/MacOS/$exec_name"
    if [ ! -x "$main_bin" ]; then
        echo "[codesign] ERROR: Main executable missing or not executable: $main_bin" >&2
        return 1
    fi

    # 1. Sign nested native artifacts inside-out (deepest paths first, excluding the main binary).
    local nested_list
    nested_list="$(python3 - "$app_dir" "$main_bin" << 'PY'
import os
import pathlib
import sys

app_dir = pathlib.Path(sys.argv[1]).resolve()
main_bin = pathlib.Path(sys.argv[2]).resolve()
contents_dir = app_dir / "Contents"

bundle_suffixes = {".framework", ".xpc", ".appex", ".app", ".plugin", ".bundle"}
lib_suffixes = {".dylib", ".so"}
search_roots = [
    contents_dir / "Frameworks",
    contents_dir / "PlugIns",
    contents_dir / "Helpers",
    contents_dir / "Library",
    contents_dir / "XPCServices",
    contents_dir / "MacOS",
]

candidates = []
seen = set()

def is_macho(path: pathlib.Path) -> bool:
    try:
        with path.open("rb") as fh:
            magic = fh.read(4)
        return magic in (
            b"\xfe\xed\xfa\xce",
            b"\xce\xfa\xed\xfe",
            b"\xfe\xed\xfa\xcf",
            b"\xcf\xfa\xed\xfe",
            b"\xca\xfe\xba\xbe",
            b"\xbe\xba\xfe\xca",
            b"\xca\xfe\xba\xbf",
            b"\xbf\xba\xfe\xca",
        )
    except OSError:
        return False

for root in search_roots:
    if not root.exists():
        continue
    for dirpath, dirnames, filenames in os.walk(root):
        dpath = pathlib.Path(dirpath)
        for d in dirnames:
            full = (dpath / d)
            if full.is_symlink():
                continue
            if full.suffix in bundle_suffixes:
                resolved = str(full.resolve())
                if resolved not in seen:
                    seen.add(resolved)
                    candidates.append(full)
        for f in filenames:
            full = (dpath / f)
            if full.is_symlink():
                continue
            resolved_path = full.resolve()
            if resolved_path == main_bin:
                continue
            if full.suffix in lib_suffixes or (os.access(full, os.X_OK) and is_macho(full)):
                resolved = str(resolved_path)
                if resolved not in seen:
                    seen.add(resolved)
                    candidates.append(full)

# Deepest items first, and regular binaries/libraries before enclosing bundles at equal depth.
candidates.sort(key=lambda p: (len(p.parts), 0 if p.is_dir() else 1), reverse=True)
for item in candidates:
    print(str(item))
PY
)" || return 1

    if [ -n "$nested_list" ]; then
        local nested
        while IFS= read -r nested; do
            [ -n "$nested" ] || continue
            _cue_codesign_sign_item "$nested" "$identity" "$kind" "" "" || return 1
        done <<< "$nested_list"
    fi

    # 2. Explicitly sign the main native executable, then seal the .app bundle.
    _cue_codesign_sign_item "$main_bin" "$identity" "$kind" "$bundle_id" "$entitlements_path" || return 1
    codesign --verify --strict "$main_bin" || return 1

    _cue_codesign_sign_item "$app_dir" "$identity" "$kind" "$bundle_id" "$entitlements_path" || return 1
    codesign --verify --deep --strict --verbose=2 "$app_dir" || return 1

    cue_print_codesign_summary "$app_dir" "$kind"
}

cue_print_codesign_summary() {
    local app_dir="$1"
    local kind="${2:-}"
    local details req
    details="$(codesign -dv --verbose=2 "$app_dir" 2>&1 || true)"
    req="$(codesign -d -r - "$app_dir" 2>&1 | grep -E '^designated =>' || true)"

    local summary_lines
    summary_lines="$(printf '%s\n' "$details" | grep -E '^(Identifier|Format|Signature|Authority|TeamIdentifier|Timestamp|CDHash)=' || true)"
    if [ -n "$summary_lines" ]; then
        while IFS= read -r line; do
            [ -n "$line" ] && echo "[codesign]   $line"
        done <<< "$summary_lines"
    fi
    if [ -n "$req" ]; then
        echo "[codesign]   $req"
    fi

    if [ "$kind" = "adhoc" ] || printf '%s\n' "$details" | grep -q '^Signature=adhoc$'; then
        echo "[codesign] Note: ad-hoc signature is cdhash-bound; sign in to Xcode with an Apple ID to generate an 'Apple Development' certificate (or set CUE_CODESIGN_IDENTITY) for stable TCC permissions across rebuilds."
    else
        echo "[codesign] Verified certificate-backed signature: macOS TCC binds to Bundle ID + certificate identity across rebuilds."
    fi
}
