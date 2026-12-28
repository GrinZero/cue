<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/banner-dark.svg" />
    <source media="(prefers-color-scheme: light)" srcset="docs/images/banner-light.svg" />
    <img src="docs/images/banner-dark.svg" alt="Cue — On-device Fn voice-intent &amp; zero-parallax optical reading pane for macOS" width="100%" />
  </picture>
</p>

<p align="center">
  <strong>English</strong> · <a href="README.zh-CN.md">简体中文</a>
</p>

<h1 align="center">Cue</h1>

<p align="center">
  <strong>Hold <code>Fn</code> to command. Scroll to see closer.</strong><br />
  A single-process native macOS companion pairing a 137 KiB on-device phoneme neural net (47 offline voice intents) with a zero-parallax, 78% deadzone <code>ScreenCaptureKit</code> reading pane.
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/badges-dark.svg" />
    <source media="(prefers-color-scheme: light)" srcset="docs/images/badges-light.svg" />
    <img src="docs/images/badges-dark.svg" alt="macOS 14+ Apple Silicon · Single-Process NSH · 137 KiB VCM1-INT8 · 47 Offline Intents · 120Hz/60fps Optics · AGPL-3.0 License" />
  </picture>
</p>

> **macOS 14.0+ · Single-Process Native Shell (NSH) · [GNU AGPL-3.0](LICENSE).** Zero TCP ports, zero sidecar subprocesses, zero cloud calls. Works with your Mac keyboard `Fn` key alone, with optional Logitech ERGO M575 side-button support. Part of [PocketLake](https://github.com/pocketlake).

<p align="center">
  <a href="#how-it-feels">How It Feels</a> ·
  <a href="#voice-intents">47 Voice Intents</a> ·
  <a href="#fn-gestures">Fn Gestures</a> ·
  <a href="#optical-lens">Optical Lens</a> ·
  <a href="#architecture">Architecture</a> ·
  <a href="#install">Install &amp; Build</a> ·
  <a href="#safety-and-limits">Safety &amp; Limits</a>
</p>

---

<a id="how-it-feels"></a>

## How It Feels in Use

Cue stays out of your way until you hold `Fn`. Three everyday interactions cover the whole product:

1. **Speak a shortcut inside any text box** — Hold `Fn` and say `"粘贴并发送"` (Paste & Send) or `"撤销"` (Undo) while using WeType (`微信输入法`). Cue lets WeType run solo without touching the microphone, detects the committed command, cleanly rolls back the spoken text, restores your clipboard/selection if needed, and fires `⌘V + ↵` or `⌘Z`. Ordinary dictation passes straight through untouched.
2. **Command your Mac without a text box** — On Desktop, Finder, or a browser tab, hold `Fn` and say `"关闭标签"` (`⌘W`), `"打开放大镜"` (Open Lens), `"截图"` (`F1`), or `"聚焦搜索"` (`⌘Space`). On-device Apple Speech recognition activates automatically when no text field is focused.
3. **Roll `Fn + Scroll` to summon a calm reading pane** — A spacious `960×600 pt` (`1.25×`) zero-parallax lens opens directly over your cursor. Move and click freely inside its `78%` safe zone while the viewport stays `0.00 pt` still; push past the edge to pan, scroll back down to auto-close, or tap `ESC`.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/twin-island-dark.svg" />
    <source media="(prefers-color-scheme: light)" srcset="docs/images/twin-island-light.svg" />
    <img src="docs/images/twin-island-dark.svg" alt="Cue Twin Tactile Island UI: 248x154 standby, 248x218 lens-active expansion, 3-state Mint Cat tray icons, and 46pt on-demand orb" width="100%" />
  </picture>
</p>

| Surface | Footprint | Behavior |
| --- | --- | --- |
| **Twin Tactile Island** | `248×154 pt` idle · `248×218 pt` lens active | Matte obsidian popover with concentric `22 / 12 px` radius. Just 4 controls in standby (Voice tile, Lens tile, Prefs, Quit); contextual **Pin** & **±0.25× Zoom** strip breathes open only while the reading lens is active. Sub-views (`Prefs`, `Scope`, `Neural Playground`) stay `248 pt` wide. |
| **3-State Mint Cat Tray** | Menu bar (`LSUIElement`) | No Dock icon. The Mint Cat silhouette reflects live state at a glance: **Idle**, **Listening** (acoustic ear rays), and **Lens Active** (optical visor). |
| **On-Demand Floating Orb** | `46×46 pt` orb → `244×46 pt` pill | Non-activating `NSPanel` (`smartAuto` / `alwaysCompact` / `hidden`). Default `smartAuto` hides with zero background timers and wakes only while holding `Fn` or flashing a 2-second execution echo. |

---

<a id="voice-intents"></a>

## 47 Offline Voice Intents & Zero-Mic-Contention Dual Path

Cue splits voice handling cleanly on `inTextField` at `Fn Down (t=0ms)` so dictation apps never fight over the microphone, while Desktop/Browser workflows still gain hands-free control:

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/dual-path-voice-dark.svg" />
    <source media="(prefers-color-scheme: light)" srcset="docs/images/dual-path-voice-light.svg" />
    <img src="docs/images/dual-path-voice-dark.svg" alt="Dual-path zero-mic-contention voice routing, 137 KiB VCM1-INT8 neural net, and trace-free Post-Commit rollback" width="100%" />
  </picture>
</p>

### 4 Toggleable Voice Capability Packs (47 Total)

Every intent runs 100% locally via the embedded `VCM1-INT8` phoneme neural net (`140,336 bytes ≈ 137 KiB`, `86,813` parameters, CRC32 `0xd18d4ebb`) plus `<0.15 ms` deterministic matchers protected by P0-1/P0-2/P0-3 fail-closed guardrails. Toggle any domain cleanly in **Prefs → Scope**:

| Pack | Count | Intents & Shortcuts | Example Phrases |
| --- | :---: | --- | --- |
| **Editing & Text** | **17** | 10 neural: Paste `⌘V`, Copy `⌘C`, Cut `⌘X`, Select All `⌘A`, Undo `⌘Z`, Redo `⌘⇧Z`, Send/Enter `↵`, Newline `⇧↵`, Save `⌘S`, Paste & Send `⌘V+↵`<br />7 deterministic: Clear All `⌘A+⌫`, Delete Line `⌘⌫`, Copy All `⌘A+⌘C`, Find `⌘F`, Find & Replace `⌥⌘F`, Escape `⎋`, Emoji Picker `⌃⌘Space` | `"粘贴"` · `"复制"` · `"粘贴并发送"` · `"全选复制"` · `"删掉这行"` · `"查找替换"` · `"按ESC"` |
| **Browser & Window** | **10** | New Tab `⌘T`, Close Tab `⌘W`, Reopen Tab `⌘⇧T`, Next Tab `⌃⇥`, Previous Tab `⌃⇧⇥`, Refresh `⌘R`, Go Back `⌘[`, Go Forward `⌘]`, Switch App `⌘⇥`, Minimize `⌘M` | `"新建标签"` · `"关闭标签"` · `"恢复标签"` · `"下个标签"` · `"刷新页面"` · `"切换应用"` |
| **System & Capture** | **7** | Screenshot `F1`, Pin Image `F3`, Spotlight `⌘Space`, New Window `⌘N`, Page Zoom In `⌘+`, Page Zoom Out `⌘-`, Page Zoom Reset `⌘0` | `"截图"` · `"贴图"` · `"聚焦搜索"` · `"新建窗口"` · `"页面放大"` · `"还原缩放"` |
| **Optical Reading Pane** | **13** | Open / Close / Toggle lens, Expand / Shrink area, Pin / Follow cursor, Gentle Zoom In / Out, Circle / Rounded-Rect shape, Large (`1360×850`) / Code Strip (`1520×520`) presets | `"打开放大镜"` · `"区域大一点"` · `"钉住这块"` · `"字大一点"` · `"宽幅视窗"` · (when open) `"收起"` |

### Verified On-Device Model Metrics (`resources/model_metrics.json`)

| Metric | Value | Notes |
| --- | --- | --- |
| **Format & Size** | `VCM1-INT8` · `140,336 B` (~137 KiB) | Symmetric per-row INT8, `86,813` params, embedded in binary via `include_bytes!` |
| **Integrity** | CRC32 `0xd18d4ebb` | Fail-closed: corrupted weights disable auto-rewrite while keeping dictation & lens alive |
| **Unseen Positive Recall** | `93.06%` | Default confidence threshold `0.88` + P0-1 lexical/structural anchor guardrail |
| **Validation Negative FPR** | `0.685%` | Questions, quotes, negations, multi-clause sentences, and narration prefixes are rejected |
| **Hard-Negative Trap FPR** | `0.0%` (`0 / 340`) | Zero false triggers across 340 adversarial near-homophone & prose traps |

---

<a id="fn-gestures"></a>

## Single-Key `Fn` Polysemous Gestures & Optional M575

No special mouse or macro pad is required. Cue's `FnWheelGestureState` arbitrates five distinct behaviors from a single `Fn` key (`keyCode 63`), and pairs seamlessly with the optional Logitech **ERGO M575** 3×2 daemon (`m575-voice-helper`):

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/fn-gesture-map-dark.svg" />
    <source media="(prefers-color-scheme: light)" srcset="docs/images/fn-gesture-map-light.svg" />
    <img src="docs/images/fn-gesture-map-dark.svg" alt="Single-key Fn polysemous gesture arbitration and optional Logitech ERGO M575 3x2 side-button map" width="100%" />
  </picture>
</p>

### Keyboard `Fn` Gestures

| Gesture | Action | Safeguards |
| --- | --- | --- |
| **Hold `Fn` + Speak** | Run any of 47 offline voice intents, or dictate normally | Cancels automatically if scroll wheel or right-click is used during the same hold |
| **Hold `Fn` + Scroll Wheel** | Open reading pane, resize area (`+128 / -192 pt` per notch), or shrink past `380×240 pt` to auto-close | Filters trackpad momentum, normalizes Natural/Traditional scroll, restores `960×600 pt` on close |
| **Hold `Fn + ⌥` + Scroll Wheel** | Fine-tune gentle optical zoom (`1.10×–3.00×`) | Zero-parallax resize keeps the pixel under the cursor locked (`0.00 pt` jump) |
| **Hold `Fn` + Right-Click** | Instant-close an active reading pane | Swallows both `rightMouseDown` & `rightMouseUp` (no stray context menu) and suppresses synthetic `Tap Enter` |
| **Tap `ESC`** | Dismiss an open reading pane or Hub popover | Context-aware: 100% zero-delay passthrough whenever both lens and Hub are closed |

### Optional ERGO M575 3×2 Side-Button Mapping

When `m575-voice-helper` is paired, middle-wheel clicks (`buttonNumber == 2`) pass through untouched on line 1 of the `CGEventTap` callback for 100% native Unity, Blender, and browser behavior:

| Button | Tap | Hold |
| --- | --- | --- |
| **▲ Upper side** (`btn=4`) | `< 190 ms` → `Enter ↵` | `≥ 190 ms` → `Hold Fn` (Voice / `▲ + Wheel` Lens) |
| **▼ Lower side** (`btn=3`) | `< 240 ms` → `⌫ Delete` | `≥ 240 ms` → Repeat `⌫` (`~22 chars/s`) |
| **▲ + ▼ Chord** | `< 240 ms` → `F1` (Screenshot) | `≥ 240 ms` → `ESC` (Dismiss) |
| **Scroll Wheel Click** (`btn=2`) | **Line-1 hardware passthrough** | **Line-1 hardware passthrough** |

---

<a id="optical-lens"></a>

## Zero-Parallax Boundless Optical Reading Pane

Traditional screen magnifiers wobble on every micro-movement, tear at high refresh rates, or trap mouse clicks. Cue treats magnification as a calm, region-first reading pane (`960×600 pt` at gentle `1.25×` by default):

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/optical-lens-dark.svg" />
    <source media="(prefers-color-scheme: light)" srcset="docs/images/optical-lens-light.svg" />
    <img src="docs/images/optical-lens-dark.svg" alt="Boundless optical reading pane: zero-parallax 78% safe-zone deadzone edge-push, zero-copy IOSurface, decoupled 120Hz/60fps capture, and dynamic SCContentFilter anti-recursion" width="100%" />
  </picture>
</p>

- **Zero-Parallax + 78% Safe-Zone Deadzone Edge-Push (`deadzonePush`)**: Locks immediately at the cursor (`Φ(R₀) = R₀`). While you read, select text, or click inside the central `78%` safe zone (configurable `55%–90%`), both source and lens stay `0.00 pt` still. Push against any boundary to pan smoothly flush to all 4 display edges and corners.
- **100% Click-Through Dual-Space Accuracy**: The overlay sets `ignoresMouseEvents = true` so clicks, drags, and hover states hit the real underlying pixels natively, while a synchronized visual cursor tracks at `V = Φ(R)` with `0.00 pt` error.
- **Zero-Copy `IOSurface` + Decoupled 120Hz / 60fps**: The static full-display `BoundlessLensPanel` renders strictly on GPU `CALayer` subtrees — committing `lensClipLayer` and `imageLayer.contentsRect` atomically on ProMotion VSync (`120 / 6 / 3 / 0 Hz`) with zero `NSWindow.setFrame` jitter. `ScreenCaptureKit` capture decouples to `60 / 10 / 3 / 0 fps`, halving WindowServer VRAM bandwidth (e.g. `3.70 → 1.85 GB/s` on 16" MacBook Pro).
- **Dynamic Anti-Recursion (Zero Stream Restart)**: `SCStream.updateContentFilter` hot-swaps excluded `CGWindowID`s in place — excluding the lens panel, `46 pt` orb, and live NSH Hub window probe — eliminating mirror-in-mirror loops without ever tearing down the capture stream.

### Spatial Presets & Global Carbon Hotkeys

| Preset | Dimensions | Global Hotkey | Action |
| --- | --- | --- | --- |
| **Compact** (`小窗`) | `560 × 350 pt` | `⌥⌘Z` | Toggle reading pane on / off |
| **Balanced** (`整段`, default) | `960 × 600 pt` | `⌥⌘]` / `⌥⌘[` | Expand / shrink pane area (`220×140`–`2240×1400 pt`) |
| **Large** (`大屏`) | `1360 × 850 pt` | `⌥⌘P` | Pin pane in place / resume cursor tracking |
| **Code Strip** (`宽幅`) | `1520 × 520 pt` | `⌥⌘=` / `⌥⌘-` / `⌥⌘0` | Gentle zoom in / out (`1.10×–3.00×`) / reset to `1.25×` |
| **Shapes & Sharpness** | Rounded Rect · Circle · `crispPixelMode` | `⌥⌘,` | Toggle Twin Tactile Island popover |

---

<a id="architecture"></a>

## Single-Process Zero-Sidecar Architecture

Cue compiles into a single native `Cue.app` (`io.pocketlake.cue`, `LSUIElement = true`) — no localhost HTTP port, no WebSocket bridge, no background sidecar child process, and no raw dictated text crossing the UI boundary:

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/architecture-dark.svg" />
    <source media="(prefers-color-scheme: light)" srcset="docs/images/architecture-light.svg" />
    <img src="docs/images/architecture-dark.svg" alt="Single-process NSH architecture connecting TSX UI, Rust cue-native C ABI bridge, and Swift libCueCore.a" width="100%" />
  </picture>
</p>

1. **Native Shell (NSH) TSX UI (`ui/`)**: Reactive frameless `TwinIslandView`, `PrefsView`, `ScopeView`, and `DiagnosticsView` (live neural playground) compiled to `bundle.nshc`, paired with the 3-state Mint Cat tray and zero-interaction `CueWindowProbe`.
2. **Rust In-Process Bridge (`ui/ext/cue-native`)**: Exposes `import { Cue } from "cue-native"`, embeds `resources/voice_command_model.bin` (`137 KiB`) via `include_bytes!`, bridges Swift over a 6-symbol C ABI (`cue_start`, `cue_request`, `cue_set_event_callback`, `cue_set_hub_window`, `cue_shutdown`, `cue_string_free`), and fans out privacy-safe snapshots over `tokio` watch/broadcast channels.
3. **Swift Static Core (`libCueCore.a`)**: Statically linked native engine owning `CGEventTap`, `AXHelper` + `PrefixSuffixDiff`, `PostCommitRewriter`, `PhonemeNeuralNet` (`VCM1-INT8`), `RightPathASR`, `ScreenCaptureEngine` + `BoundlessMagnifierEngine`, and `OrbController`.

---

<a id="install"></a>

## Install & Build

### Homebrew (Recommended)

Install via the official [Homebrew Tap](https://github.com/pocketlake/homebrew-tap) — the cask automatically clears macOS quarantine attributes, so no `--no-quarantine` flag is needed:

```bash
brew install --cask pocketlake/tap/cue
```

### Prebuilt Releases

Download `Cue-<version>-macos-<arch>.dmg` (drag **Cue.app** into **Applications**) or `.zip` from [GitHub Releases](https://github.com/pocketlake/cue/releases), and verify integrity before launching:

```bash
shasum -a 256 -c SHA256SUMS.txt
```

> Prebuilt CI release bundles are ad-hoc signed (`codesign --verify --deep --strict`) unless built with a signing certificate. On first launch, right-click **Cue.app** → **Open** (or allow under **System Settings → Privacy & Security**).

### Local Fixed Code Signing (Preserve macOS TCC Permissions Across Rebuilds)

`scripts/build-cue.sh` and `scripts/package-cue.sh` dynamically resolve a signing identity from your local keychain at build time (`security find-identity -v -p codesigning`) — nothing personal is stored in the repository:

1. Explicit override via `CUE_CODESIGN_IDENTITY` or `CODESIGN_IDENTITY` (or `scripts/package-cue.sh --sign <identity>`; pass `-` or `ad-hoc` to force ad-hoc signing).
2. Automatic keychain lookup: prefers a valid **`Developer ID Application`** certificate (enables Hardened Runtime + `com.apple.security.device.audio-input`), otherwise selects a valid **`Apple Development`** certificate (available free via Xcode → Settings → Accounts with any Apple ID).
3. Smooth fallback to ad-hoc (`-`) when no valid certificate is present (such as external CI runners).

Signing local builds with a persistent `Apple Development` certificate anchors macOS TCC permissions (Accessibility, Screen Recording, Microphone, Speech Recognition) to `Bundle ID + certificate identity` instead of a single binary `cdhash`, so rebuilding and replacing `Cue.app` preserves granted permissions.

### Build from Source

**Requirements**: **macOS 14.0+**, Xcode Command Line Tools (`swiftc`), Rust/Cargo, and the **`nsh` CLI** (`NSH_BIN` or `nsh` on `PATH`).

```bash
git clone https://github.com/pocketlake/cue.git
cd cue

# 1. Build single-process Cue.app into ./build/Cue.app
make build

# 2. Launch Cue.app (detached via POSIX setsid, zero TCP ports)
make start

# 3. Run Swift core suites (CueTests + SidecarTests) and NSH UI/bridge tests
make test
```

Other handy targets (all builds output strictly to `./build/`):

```bash
make restart          # Rebuild ./build/Cue.app and cleanly replace a running Cue instance
make package          # Create signed .zip, .dmg, and SHA256SUMS.txt in ./build/release/
make install-agent    # Install optional login LaunchAgent (~/Library/LaunchAgents/io.pocketlake.cue.plist)
make uninstall-agent  # Remove the login LaunchAgent cleanly
```

### macOS Permissions

Cue requests permissions lazily — every feature you do not use remains unaffected if you decline its permission:

| Permission | Required For | System Settings Path |
| --- | --- | --- |
| **Accessibility** | Global `Fn` / side-button listening, AX text-field diffing, and shortcut dispatch | Privacy & Security → Accessibility |
| **Screen Recording** | Zero-copy `ScreenCaptureKit` optical reading pane | Privacy & Security → Screen & System Audio Recording |
| **Microphone & Speech Recognition** *(optional)* | Global voice intents outside text fields (`RightPathASR`, on-device only) | Privacy & Security → Microphone / Speech Recognition |

---

<a id="safety-and-limits"></a>

## Safety Invariants & Current Limits

- **Strict Process & Config Isolation**: `Cue.app` acquires `/tmp/cue-app.lock` and stores settings in `~/.config/cue/`. On first launch, if `~/.config/cue/` is absent and legacy `~/.config/superfn-boundless/` exists, `config.json`, `magnifier.json`, and `ui.json` migrate losslessly while preserving the backup. Cue never touches `/tmp/m575-voice-helper.lock` or modifies mouse hardware DPI.
- **Trace-Free Clipboard & Selection Protection**: On `Fn Down` (`t=0ms`), Cue captures a bounded multi-UTI clipboard snapshot (text, file URL, URL, PNG, JPEG, RTF, HTML, TIFF; `≤ 4 MB/type`, `≤ 8 MB` total) and restores it if WeType mutates the pasteboard before a command fires. Non-replacing commands (`Copy`, `Save`, `Screenshot`, `Pin`, etc.) restore any overwritten text selection and verify read-back before firing.
- **Electron / Chromium Empty-Box Awareness**: `contenteditable` fields that expose placeholder text inside `AXValue` are reconciled automatically via `AXPlaceholderValue` / `AXDescription` without relaxing fail-closed diff checks.
- **Context-Aware `ESC` Handling**: Pressing physical `ESC` dismisses an open reading pane or Hub popover and passes straight through at `0 ms` when both are closed. Explicitly saying `"按ESC"` or `"退出弹窗"` dispatches `⎋` (`keyCode 53`).
- **100% Offline v1 Policy**: External L1 cloud decision calls are explicitly disabled in v1 (`enforceL1Disabled = true`). Cue sends zero network requests. The pre-commit / cloud-LLM design in [`docs/AI_DECISION_RFC.md`](docs/AI_DECISION_RFC.md) is an archived Phase 2 design RFC and is **not** shipped in v1.
- **macOS Only & Chinese UI Labels**: Built natively for macOS 14.0+ (ScreenCaptureKit, CoreAnimation, Accessibility). Voice triggers support natural Mandarin Chinese and concise English phrases; UI labels are currently in Simplified Chinese.

---

<a id="contributing"></a>

## Contributing & Documentation

Maintainer workflows, test commands, model retraining (`python3 training/train.py`), and release checklists live outside this README:

- [CONTRIBUTING.md](CONTRIBUTING.md) — repository layout, safety redlines, `make` targets, model retraining, and release checks.
- [docs/PHYSICAL_SPIKE_REPORT.md](docs/PHYSICAL_SPIKE_REPORT.md) — hardware & event-tap physical spike notes.
- [docs/AI_DECISION_RFC.md](docs/AI_DECISION_RFC.md) — archived Phase 2 architecture RFC *(design proposal only — not implemented in v1)*.

---

<a id="license"></a>

## License

Copyright (C) 2026 PocketLake / Cue Contributors.

Cue is free software licensed under the [GNU Affero General Public License v3.0 (AGPL-3.0)](LICENSE) (`SPDX-License-Identifier: AGPL-3.0-only`).
