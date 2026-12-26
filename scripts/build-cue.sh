#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$ROOT_DIR/build"
APP_DIR="$BUILD_DIR/Cue.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RES_DIR="$CONTENTS_DIR/Resources"

RAW_VERSION="${CUE_VERSION:-${SUPERFN_VERSION:-2.0.0}}"
VERSION="${RAW_VERSION#v}"
BUILD_NUMBER="${CUE_BUILD_NUMBER:-${SUPERFN_BUILD_NUMBER:-1}}"

if [[ ! "$VERSION" =~ ^[0-9A-Za-z._+-]+$ ]]; then
    echo "[build-cue] ERROR: Invalid CUE_VERSION: $RAW_VERSION" >&2
    exit 1
fi
if [[ ! "$BUILD_NUMBER" =~ ^[0-9A-Za-z._-]+$ ]]; then
    echo "[build-cue] ERROR: Invalid CUE_BUILD_NUMBER: $BUILD_NUMBER" >&2
    exit 1
fi

MODEL_SRC="$ROOT_DIR/resources/voice_command_model.bin"
if [ ! -f "$MODEL_SRC" ]; then
    echo "[build-cue] ERROR: Missing trained model weights at $MODEL_SRC" >&2
    exit 1
fi

LICENSE_SRC="$ROOT_DIR/LICENSE"
if [ ! -s "$LICENSE_SRC" ]; then
    echo "[build-cue] ERROR: Missing LICENSE file at $LICENSE_SRC" >&2
    exit 1
fi

echo "[build-cue] Building Cue.app v${VERSION} (${BUILD_NUMBER}) -> $APP_DIR (live daemon untouched)..."
rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RES_DIR"

SOURCES=(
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
    "$ROOT_DIR/src/magnifier/MagnifierConfig.swift"
    "$ROOT_DIR/src/magnifier/MagnifierGeometry.swift"
    "$ROOT_DIR/src/magnifier/AdaptiveRefreshController.swift"
    "$ROOT_DIR/src/magnifier/ScreenCaptureEngine.swift"
    "$ROOT_DIR/src/magnifier/MagnifierHotkeyManager.swift"
    "$ROOT_DIR/src/magnifier/BoundlessLensWindow.swift"
    "$ROOT_DIR/src/magnifier/BoundlessMagnifierEngine.swift"
    "$ROOT_DIR/src/boundless/CueRuntimeMigration.swift"
    "$ROOT_DIR/src/boundless/BoundlessTheme.swift"
    "$ROOT_DIR/src/boundless/BoundlessViewModel.swift"
    "$ROOT_DIR/src/boundless/BoundlessViews.swift"
    "$ROOT_DIR/src/boundless/MenuBarHubViews.swift"
    "$ROOT_DIR/src/boundless/MenuBarHubPanel.swift"
    "$ROOT_DIR/src/boundless/BoundlessWindowController.swift"
    "$ROOT_DIR/src/boundless/CueServer.swift"
    "$ROOT_DIR/src/boundless/CueAppMain.swift"
)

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
    -framework AVFoundation \
    -framework Speech \
    -framework IOKit \
    -framework Network \
    -framework Carbon \
    "${SOURCES[@]}" \
    -o "$MACOS_DIR/Cue"

cp "$MODEL_SRC" "$RES_DIR/voice_command_model.bin"
cp "$LICENSE_SRC" "$RES_DIR/LICENSE"

cat > "$CONTENTS_DIR/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleExecutable</key>
    <string>Cue</string>
    <key>CFBundleIdentifier</key>
    <string>io.grinzero.cue</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Cue</string>
    <key>CFBundleDisplayName</key>
    <string>Cue</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHumanReadableCopyright</key>
    <string>Copyright © 2026 GrinZero. Licensed under GNU AGPL v3.0.</string>
    <key>NSMicrophoneUsageDescription</key>
    <string>Cue 需要访问麦克风以在桌面/非输入框场景下识别语音意图。</string>
    <key>NSSpeechRecognitionUsageDescription</key>
    <string>Cue 使用本地语音识别器执行快捷意图，语音仅在本机处理。</string>
    <key>NSScreenCaptureUsageDescription</key>
    <string>Cue 使用 ScreenCaptureKit 在光标周围实时局部放大屏幕细节，不保存或上传任何画面。</string>
</dict>
</plist>
EOF

test -x "$MACOS_DIR/Cue"
test -s "$RES_DIR/voice_command_model.bin"
test -s "$RES_DIR/LICENSE"
test -s "$CONTENTS_DIR/Info.plist"

codesign -f -s - --identifier io.grinzero.cue "$APP_DIR"
codesign --verify --deep --strict "$APP_DIR"
echo "[build-cue] Done: $APP_DIR (v${VERSION}, build ${BUILD_NUMBER})"
