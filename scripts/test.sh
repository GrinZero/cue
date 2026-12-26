#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$ROOT_DIR/build"
mkdir -p "$BUILD_DIR"

TEST_BIN="$BUILD_DIR/SidecarTests"

LIB_SOURCES=(
    "$ROOT_DIR/src/sidecar/Logger.swift"
    "$ROOT_DIR/src/sidecar/CommandTypes.swift"
    "$ROOT_DIR/src/sidecar/MagnifierVoiceIntent.swift"
    "$ROOT_DIR/src/sidecar/Config.swift"
    "$ROOT_DIR/src/sidecar/TelemetryModels.swift"
    "$ROOT_DIR/src/sidecar/PrefixSuffixDiff.swift"
    "$ROOT_DIR/src/sidecar/PhonemeTokenizer.swift"
    "$ROOT_DIR/src/sidecar/PhonemeNeuralNet.swift"
    "$ROOT_DIR/src/sidecar/L1DecisionClient.swift"
    "$ROOT_DIR/src/sidecar/AXHelper.swift"
    "$ROOT_DIR/src/sidecar/HardwareProbe.swift"
    "$ROOT_DIR/src/sidecar/RightPathASR.swift"
    "$ROOT_DIR/src/sidecar/PostCommitRewriter.swift"
    "$ROOT_DIR/src/sidecar/HudOverlay.swift"
    "$ROOT_DIR/src/sidecar/SidecarCoordinator.swift"
    "$ROOT_DIR/src/sidecar/WorkbenchServer.swift"
)

echo "[test] Compiling SidecarTests with -O..."
swiftc -O -parse-as-library \
    -framework Cocoa \
    -framework ApplicationServices \
    -framework CoreGraphics \
    -framework AVFoundation \
    -framework Speech \
    -framework IOKit \
    -framework Network \
    -framework Carbon \
    "${LIB_SOURCES[@]}" \
    "$ROOT_DIR/tests/SidecarTests.swift" \
    -o "$TEST_BIN"

echo "[test] Running SuperFn boundless suite..."
"$ROOT_DIR/scripts/test-superfn.sh"

echo "[test] Running SidecarTests..."
"$TEST_BIN" "$ROOT_DIR"
