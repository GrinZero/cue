#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$ROOT_DIR/build"
mkdir -p "$BUILD_DIR"

# 1. Preserve Phase 1 m575-voice-helper local candidate build (live daemon untouched!)
echo "[build] Compiling Phase 1 candidate binary to $BUILD_DIR/m575-voice-helper (live daemon untouched)..."
swiftc -O "$ROOT_DIR/src/main.swift" -o "$BUILD_DIR/m575-voice-helper"
codesign -f -s - --identifier com.yuanxinsuo.m575-voice-helper "$BUILD_DIR/m575-voice-helper"

# 2. Build standalone VoiceCommandSidecar.app bundle
APP_DIR="$BUILD_DIR/VoiceCommandSidecar.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RES_DIR="$CONTENTS_DIR/Resources"

MODEL_SRC="$ROOT_DIR/resources/voice_command_model.bin"
if [ ! -f "$MODEL_SRC" ]; then
    echo "[build] ERROR: Missing trained model weights at $MODEL_SRC" >&2
    echo "[build] Run training/train.py first." >&2
    exit 1
fi

LICENSE_SRC="$ROOT_DIR/LICENSE"
if [ ! -s "$LICENSE_SRC" ]; then
    echo "[build] ERROR: Missing LICENSE file at $LICENSE_SRC" >&2
    exit 1
fi

echo "[build] Building $APP_DIR ..."
rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RES_DIR"

SIDECAR_SOURCES=(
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
    "$ROOT_DIR/src/sidecar/AppMain.swift"
)

swiftc -O -parse-as-library \
    -framework Cocoa \
    -framework ApplicationServices \
    -framework CoreGraphics \
    -framework AVFoundation \
    -framework Speech \
    -framework IOKit \
    -framework Network \
    -framework Carbon \
    "${SIDECAR_SOURCES[@]}" \
    -o "$MACOS_DIR/VoiceCommandSidecar"

cp "$MODEL_SRC" "$RES_DIR/voice_command_model.bin"
cp "$LICENSE_SRC" "$RES_DIR/LICENSE"

cat > "$CONTENTS_DIR/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleExecutable</key>
    <string>VoiceCommandSidecar</string>
    <key>CFBundleIdentifier</key>
    <string>com.yuanxinsuo.VoiceCommandSidecar</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>VoiceCommandSidecar</string>
    <key>CFBundleDisplayName</key>
    <string>VoiceCommandSidecar</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHumanReadableCopyright</key>
    <string>Copyright © 2026 GrinZero. Licensed under GNU AGPL v3.0.</string>
    <key>NSMicrophoneUsageDescription</key>
    <string>VoiceCommandSidecar 需要访问麦克风以实现双路并行收音，在无输入框桌面场景或交叉验证时识别您的语音指令。</string>
    <key>NSSpeechRecognitionUsageDescription</key>
    <string>VoiceCommandSidecar 使用本地语音识别器在桌面/非输入框场景下识别语音快捷键指令（如 F3 贴图、F1 截图），语音仅在本地处理。</string>
</dict>
</plist>
EOF

codesign -f -s - --identifier com.yuanxinsuo.VoiceCommandSidecar "$APP_DIR"

# 3. Build default boundless Cue.app bundle
"$ROOT_DIR/scripts/build-cue.sh"

echo "[build] Done:"
echo "  - $BUILD_DIR/Cue.app (default app)"
echo "  - $BUILD_DIR/m575-voice-helper"
echo "  - $APP_DIR"
