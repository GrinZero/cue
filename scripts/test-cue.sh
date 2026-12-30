#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$ROOT_DIR/build"
mkdir -p "$BUILD_DIR"

TEST_BIN="$BUILD_DIR/CueTests"

SOURCES=(
    "$ROOT_DIR/src/sidecar/Logger.swift"
    "$ROOT_DIR/src/sidecar/CommandTypes.swift"
    "$ROOT_DIR/src/sidecar/MagnifierVoiceIntent.swift"
    "$ROOT_DIR/src/sidecar/SystemVoiceIntent.swift"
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
    "$ROOT_DIR/src/sidecar/context/VisualContextEye.swift"
    "$ROOT_DIR/src/sidecar/context/LazyProfileStore.swift"
    "$ROOT_DIR/src/sidecar/context/ContextVoiceRouter.swift"
    "$ROOT_DIR/src/sidecar/context/GhostTransformController.swift"
    "$ROOT_DIR/src/sidecar/SidecarCoordinator.swift"
    "$ROOT_DIR/src/magnifier/MagnifierConfig.swift"
    "$ROOT_DIR/src/magnifier/MagnifierGeometry.swift"
    "$ROOT_DIR/src/magnifier/DeadzoneViewportController.swift"
    "$ROOT_DIR/src/magnifier/SystemCursorGuard.swift"
    "$ROOT_DIR/src/magnifier/AdaptiveRefreshController.swift"
    "$ROOT_DIR/src/magnifier/ScreenCaptureEngine.swift"
    "$ROOT_DIR/src/magnifier/MagnifierHotkeyManager.swift"
    "$ROOT_DIR/src/magnifier/BoundlessLensWindow.swift"
    "$ROOT_DIR/src/magnifier/BoundlessMagnifierEngine.swift"
    "$ROOT_DIR/src/boundless/CueRuntimeMigration.swift"
    "$ROOT_DIR/src/boundless/BoundlessTheme.swift"
    "$ROOT_DIR/src/native/OrbController.swift"
    "$ROOT_DIR/src/native/CueAppDragView.swift"
    "$ROOT_DIR/src/native/CueRuntime.swift"
    "$ROOT_DIR/src/native/CueBridge.swift"
    "$ROOT_DIR/tests/CueTests.swift"
)

echo "[test-cue] Compiling CueTests with -O..."
swiftc -O -parse-as-library \
    -framework Cocoa \
    -framework SwiftUI \
    -framework Combine \
    -framework QuartzCore \
    -framework ApplicationServices \
    -framework CoreGraphics \
    -framework CoreMedia \
    -framework CoreVideo \
    -framework IOSurface \
    -framework ScreenCaptureKit \
    -framework Vision \
    -framework NaturalLanguage \
    -framework AVFoundation \
    -framework Speech \
    -framework IOKit \
    -framework Carbon \
    "${SOURCES[@]}" \
    -o "$TEST_BIN"

echo "[test-cue] Running CueTests..."
"$TEST_BIN" "$ROOT_DIR"
