#!/usr/bin/env bash
# Shared staging helper for Cue's single-process Native Shell (NSH) builds and tests.
# Keeps all build caches, .nsh/, Cargo targets, and Swift module caches strictly inside ./build/.

nsh_prepare_stage() {
    local root_dir="$1"
    local build_dir="$root_dir/build"
    local stage_dir="$build_dir/nsh-stage"

    mkdir -p "$build_dir" "$stage_dir" "$build_dir/nsh-home" "$build_dir/nsh-rust-target" "$build_dir/swift-module-cache" "$build_dir/bin"

    # Prefer cargo.rustup when present so CARGO_TARGET_DIR is strictly honored and cross-repo dirs stay clean.
    if [ -x "$HOME/.cargo/bin/cargo.rustup" ]; then
        ln -sf "$HOME/.cargo/bin/cargo.rustup" "$build_dir/bin/cargo"
        export PATH="$build_dir/bin:$PATH"
    fi

    # Locate optional local NSH source checkout without hardcoding personal absolute paths.
    local nsh_src="${NSH_SRC_DIR:-}"
    if [ -z "$nsh_src" ]; then
        for candidate in "$root_dir/../nsh" "$HOME/project/nsh"; do
            if [ -f "$candidate/Cargo.toml" ] && [ -d "$candidate/crates/nsh-core" ]; then
                nsh_src="$(cd "$candidate" && pwd)"
                break
            fi
        done
    fi

    # Locate or build nsh CLI strictly inside ./build/nsh-target/ (never mutating external repos).
    local nsh_bin="${NSH_BIN:-}"
    if [ -z "$nsh_bin" ]; then
        if [ -x "$build_dir/nsh-target/release/nsh" ]; then
            nsh_bin="$build_dir/nsh-target/release/nsh"
        elif command -v nsh >/dev/null 2>&1; then
            nsh_bin="$(command -v nsh)"
        elif [ -n "$nsh_src" ]; then
            echo "[nsh-stage] Building nsh CLI from $nsh_src into $build_dir/nsh-target ..." >&2
            CARGO_TARGET_DIR="$build_dir/nsh-target" cargo build --release --manifest-path "$nsh_src/Cargo.toml" -p nsh-cli --locked >&2
            nsh_bin="$build_dir/nsh-target/release/nsh"
        else
            echo "[nsh-stage] ERROR: 'nsh' CLI not found. Install nsh or set NSH_BIN / NSH_SRC_DIR." >&2
            return 1
        fi
    fi

    # Sync ui/ into build/nsh-stage while preserving .nsh/ incremental caches and unchanged mtimes.
    rsync -a --checksum --delete \
        --exclude '.nsh' \
        --exclude 'target' \
        --exclude 'node_modules' \
        --exclude 'ext/cue-native/Cargo.toml' \
        "$root_dir/ui/" "$stage_dir/"

    # Stage ext/cue-native/Cargo.toml (rewriting nsh-* to local checkout if present) only when content changes,
    # keeping Cargo's mtime-based incremental build cache hot.
    python3 - "$root_dir/ui/ext/cue-native/Cargo.toml" "$stage_dir/ext/cue-native/Cargo.toml" "${nsh_src:-}" << 'PY'
import pathlib, re, sys

src_toml = pathlib.Path(sys.argv[1])
dst_toml = pathlib.Path(sys.argv[2])
nsh_src = sys.argv[3].strip()

text = src_toml.read_text(encoding="utf-8")
if nsh_src and (pathlib.Path(nsh_src) / "crates/nsh-core").is_dir():
    root = pathlib.Path(nsh_src).resolve()
    text = re.sub(
        r'^nsh-core\s*=\s*"[^"]+"',
        f'nsh-core = {{ path = "{root / "crates/nsh-core"}" }}',
        text,
        flags=re.MULTILINE,
    )
    text = re.sub(
        r'^nsh-platform-macos\s*=\s*\{[^}]+\}',
        f'nsh-platform-macos = {{ path = "{root / "crates/nsh-platform-macos"}", default-features = false }}',
        text,
        flags=re.MULTILINE,
    )

dst_toml.parent.mkdir(parents=True, exist_ok=True)
if not dst_toml.exists() or dst_toml.read_text(encoding="utf-8") != text:
    dst_toml.write_text(text, encoding="utf-8")
PY

    if [ -n "$nsh_src" ] && [ -d "$nsh_src/crates/nsh-core" ]; then
        if [ -f "$nsh_src/Cargo.lock" ] && [ ! -f "$stage_dir/.nsh/rust/Cargo.lock" ]; then
            mkdir -p "$stage_dir/.nsh/rust"
            cp "$nsh_src/Cargo.lock" "$stage_dir/.nsh/rust/Cargo.lock"
        fi
        export CARGO_NET_OFFLINE="${CARGO_NET_OFFLINE:-true}"
    fi

    export CUE_REPO_ROOT="$root_dir"
    export NSH_HOME="$build_dir/nsh-home"
    export CARGO_TARGET_DIR="$build_dir/nsh-rust-target"
    export CUE_SWIFT_MODULE_CACHE="$build_dir/swift-module-cache"
    export NSH_STAGE_DIR="$stage_dir"
    export NSH_BIN_RESOLVED="$nsh_bin"
}
