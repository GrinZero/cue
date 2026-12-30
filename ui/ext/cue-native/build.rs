use std::{
    env,
    path::{Path, PathBuf},
    process::Command,
};

const SWIFT_SOURCES: &[&str] = &[
    "sidecar/Logger.swift",
    "sidecar/CommandTypes.swift",
    "sidecar/MagnifierVoiceIntent.swift",
    "sidecar/SystemVoiceIntent.swift",
    "sidecar/Config.swift",
    "sidecar/TelemetryModels.swift",
    "sidecar/PrefixSuffixDiff.swift",
    "sidecar/PhonemeTokenizer.swift",
    "sidecar/PhonemeNeuralNet.swift",
    "sidecar/L1DecisionClient.swift",
    "sidecar/AXHelper.swift",
    "sidecar/HardwareProbe.swift",
    "sidecar/RightPathASR.swift",
    "sidecar/PostCommitRewriter.swift",
    "sidecar/HudOverlay.swift",
    "sidecar/context/VisualContextEye.swift",
    "sidecar/context/LazyProfileStore.swift",
    "sidecar/context/ContextVoiceRouter.swift",
    "sidecar/context/GhostTransformController.swift",
    "sidecar/SidecarCoordinator.swift",
    "magnifier/MagnifierConfig.swift",
    "magnifier/MagnifierGeometry.swift",
    "magnifier/DeadzoneViewportController.swift",
    "magnifier/SystemCursorGuard.swift",
    "magnifier/AdaptiveRefreshController.swift",
    "magnifier/ScreenCaptureEngine.swift",
    "magnifier/MagnifierHotkeyManager.swift",
    "magnifier/BoundlessLensWindow.swift",
    "magnifier/BoundlessMagnifierEngine.swift",
    "boundless/CueRuntimeMigration.swift",
    "boundless/BoundlessTheme.swift",
    "native/OrbController.swift",
    "native/CueAppDragView.swift",
    "native/CueRuntime.swift",
    "native/CueBridge.swift",
];

const MACOS_FRAMEWORKS: &[&str] = &[
    "Cocoa",
    "AppKit",
    "Foundation",
    "SwiftUI",
    "Combine",
    "QuartzCore",
    "ApplicationServices",
    "CoreGraphics",
    "CoreMedia",
    "CoreVideo",
    "IOSurface",
    "ScreenCaptureKit",
    "Vision",
    "NaturalLanguage",
    "AVFoundation",
    "Speech",
    "IOKit",
    "Carbon",
];

fn resolve_repo_root(manifest_dir: &Path) -> PathBuf {
    if let Ok(explicit) = env::var("CUE_REPO_ROOT") {
        let p = PathBuf::from(explicit);
        if p.join("src/native/CueBridge.swift").exists() {
            return p;
        }
    }
    // Check staged layout (stage/ext/cue-native -> stage/) or repo layout (repo/ui/ext/cue-native -> repo/)
    let mut cur = manifest_dir.to_path_buf();
    for _ in 0..5 {
        if cur.join("src/native/CueBridge.swift").exists() {
            return cur;
        }
        if !cur.pop() {
            break;
        }
    }
    panic!(
        "Could not locate Cue Swift sources from {} (set CUE_REPO_ROOT)",
        manifest_dir.display()
    );
}

fn swift_target_triple(cargo_target: &str) -> String {
    let arch = if cargo_target.starts_with("x86_64") {
        "x86_64"
    } else {
        "arm64"
    };
    format!("{arch}-apple-macosx14.0")
}

fn query_swift_runtime_paths(swift_target: &str) -> Vec<String> {
    let out = Command::new("xcrun")
        .args(["swiftc", "-target", swift_target, "-print-target-info"])
        .output()
        .expect("run xcrun swiftc -print-target-info");
    if !out.status.success() {
        panic!(
            "swiftc -print-target-info failed: {}",
            String::from_utf8_lossy(&out.stderr)
        );
    }
    let text = String::from_utf8_lossy(&out.stdout);
    // Extract runtimeLibraryPaths entries without pulling extra build-dependencies.
    let mut paths = Vec::new();
    if let Some(pos) = text.find("\"runtimeLibraryPaths\"") {
        let slice = &text[pos..];
        if let (Some(open), Some(close)) = (slice.find('['), slice.find(']')) {
            for item in slice[open + 1..close].split(',') {
                let cleaned = item.trim().trim_matches('"').trim();
                if !cleaned.is_empty() && Path::new(cleaned).exists() {
                    paths.push(cleaned.to_string());
                }
            }
        }
    }
    paths
}

fn main() {
    println!("cargo:rerun-if-env-changed=CUE_REPO_ROOT");
    println!("cargo:rerun-if-env-changed=CUE_SWIFT_MODULE_CACHE");

    let manifest_dir = PathBuf::from(env::var("CARGO_MANIFEST_DIR").unwrap());
    let repo_root = resolve_repo_root(&manifest_dir);
    let model_path = repo_root.join("resources/voice_command_model.bin");
    assert!(
        model_path.exists(),
        "Missing VCM1 model weights at {}",
        model_path.display()
    );
    println!("cargo:rerun-if-changed={}", model_path.display());
    println!(
        "cargo:rustc-env=CUE_MODEL_BIN_PATH={}",
        model_path.display()
    );

    let target_os = env::var("CARGO_CFG_TARGET_OS").unwrap_or_default();
    if target_os != "macos" {
        return;
    }

    let out_dir = PathBuf::from(env::var("OUT_DIR").unwrap());
    let cargo_target = env::var("TARGET").unwrap_or_else(|_| "aarch64-apple-darwin".to_string());
    let swift_target = swift_target_triple(&cargo_target);
    let lib_path = out_dir.join("libCueCore.a");
    let module_cache = env::var("CUE_SWIFT_MODULE_CACHE")
        .map(PathBuf::from)
        .unwrap_or_else(|_| out_dir.join("swift-module-cache"));
    let _ = std::fs::create_dir_all(&module_cache);

    let mut cmd = Command::new("xcrun");
    cmd.args([
        "swiftc",
        "-O",
        "-parse-as-library",
        "-emit-library",
        "-static",
        "-module-name",
        "CueCore",
        "-target",
        &swift_target,
        "-module-cache-path",
    ]);
    cmd.arg(&module_cache);

    for rel in SWIFT_SOURCES {
        let full = repo_root.join("src").join(rel);
        assert!(full.exists(), "Missing Swift source {}", full.display());
        println!("cargo:rerun-if-changed={}", full.display());
        cmd.arg(&full);
    }

    cmd.arg("-o").arg(&lib_path);
    let status = cmd.status().expect("failed to invoke xcrun swiftc");
    assert!(status.success(), "xcrun swiftc failed compiling libCueCore.a");

    println!("cargo:rustc-link-search=native={}", out_dir.display());
    println!("cargo:rustc-link-lib=static=CueCore");

    for dir in query_swift_runtime_paths(&swift_target) {
        println!("cargo:rustc-link-search=native={dir}");
    }
    if Path::new("/usr/lib/swift").exists() {
        println!("cargo:rustc-link-search=native=/usr/lib/swift");
    }

    for fw in MACOS_FRAMEWORKS {
        println!("cargo:rustc-link-lib=framework={fw}");
    }
}
