# Contributing & Maintainer Guide

This document holds development internals, architecture details, safety invariants, and release procedures kept out of [README.md](README.md) ([简体中文](README.zh-CN.md)).

## Repository Layout

| Path | Responsibility |
| --- | --- |
| `ui/` | Native Shell (NSH) TSX UI (`TwinIslandView`, `PrefsView`, `ScopeView`, `DiagnosticsView`), 3-state Mint Cat tray icons (`ui/assets/icons/`), and headless NSH tests (`ui/tests/`) |
| `ui/ext/cue-native/` | Rust in-process NSH bridge (`lib.rs`, `ffi.rs`, `types.rs`, `fake.rs`, `window_probe.rs`), embedding `voice_command_model.bin` (`137 KiB`) via `include_bytes!` and linking `libCueCore.a` over C ABI |
| `src/native/` | Swift runtime host (`CueRuntime.swift`), 6-symbol C ABI exports (`CueBridge.swift`), and non-activating `46×46 pt` floating orb (`OrbController.swift`) |
| `src/magnifier/` | Zero-copy `ScreenCaptureKit` engine (`ScreenCaptureEngine.swift`), static GPU `CALayer` lens (`BoundlessLensWindow.swift`), 78% deadzone edge-push controller (`DeadzoneViewportController.swift`), decoupled `120Hz/60fps` refresh controller (`AdaptiveRefreshController.swift`), and global Carbon hotkeys (`MagnifierHotkeyManager.swift`) |
| `src/sidecar/` | `CGEventTap` listener & `Fn` gesture arbiter (`SidecarCoordinator.swift`), `VCM1-INT8` phoneme neural net (`PhonemeNeuralNet.swift`), 22 deterministic local system/window intents (`SystemVoiceIntent.swift`), 13 magnifier intents (`MagnifierVoiceIntent.swift`), on-device desktop ASR (`RightPathASR.swift`), AX placeholder-aware diffing (`AXHelper.swift` + `PrefixSuffixDiff.swift`), and `t=0ms` clipboard guard + trace-free `PostCommitRewriter.swift` |
| `src/boundless/` | Lossless config/lock migration (`CueRuntimeMigration.swift`) and native theme tokens (`BoundlessTheme.swift`) |
| `src/main.swift` | Phase 1 standalone `m575-voice-helper` daemon (ERGO M575 3×2 side-button state machine) |
| `resources/` | Quantized `voice_command_model.bin` (`140,336 bytes ≈ 137 KiB`, CRC32 `0xd18d4ebb`), `model_metrics.json`, and PyTorch↔Swift parity vectors (`test_vectors.json`) |
| `training/` | Python/PyTorch pipeline to train, quantize, and export `VCM1-INT8` weights (`python3 training/train.py`) |
| `tests/` | Standalone Swift regression suites (`CueTests.swift`, `SidecarTests.swift`) |
| `scripts/` | Single-process NSH build, test, start, package, LaunchAgent, and hygiene scripts |
| `docs/` | Architecture diagrams (`docs/images/*.svg`), hardware spike report ([PHYSICAL_SPIKE_REPORT.md](docs/PHYSICAL_SPIKE_REPORT.md)), and archived Phase 2 RFC ([AI_DECISION_RFC.md](docs/AI_DECISION_RFC.md) — design proposal only, not shipped in v1) |

## Development Safety Redlines

Read [AGENTS.md](AGENTS.md) before touching live daemons or event taps:

1. **Never interrupt the live base mouse daemon** (`~/.local/bin/m575-voice-helper`, lock `/tmp/m575-voice-helper.lock`). All routine builds output strictly to `./build/`.
2. **Middle mouse button passthrough**: `CGEvent` `buttonNumber == 2` must pass through untouched on line 1 of every `CGEventTap` callback.
3. **No mouse hardware DPI writes and zero background network calls in v1** (`enforceL1Disabled = true`).
4. **Strict process and config isolation**:
   - `Cue.app` (`io.pocketlake.cue`): single-process NSH app with zero TCP ports, lock `/tmp/cue-app.lock` (gracefully replaces legacy `/tmp/superfn-boundless.lock`), config `~/.config/cue/` (losslessly auto-migrated from `~/.config/superfn-boundless/` on first run).
   - `m575-voice-helper`: lock `/tmp/m575-voice-helper.lock`, binary `~/.local/bin/m575-voice-helper`.

## Key Safety Mechanisms

### 1. Chromium / Electron Empty-Box Placeholder Diffing

`contenteditable` composers (such as Orca) may expose empty-box placeholder text in `kAXValueAttribute` while `AXPlaceholderValue` is empty (`kAXErrorNoValue`) and `AXDescription` contains the placeholder string. `AXHelper.captureSnapshot()` records non-empty `AXPlaceholderValue` and `AXDescription` candidates; `PrefixSuffixDiff.compute()` only falls back to an empty baseline when strict diff invariants fail, `beforeValue` matches a real candidate, and `beforeRange` is `(0, 0)` or `nil`. Non-placeholder mismatches continue to fail closed.

### 2. `t=0ms` Clipboard Protection Against IME Mutation

On `Fn Down` (`onSessionDown`), `SidecarCoordinator` captures a bounded multi-UTI `PasteboardSnapshot` (`changeCount`, text, file URL, URL, PNG, JPEG, RTF, HTML, TIFF; skips lazy/promise types; capped at `4 MB` per type / `8 MB` total). Before executing `PASTE` (`⌘V`), `PASTE_AND_SEND` (`⌘V+↵`), `PIN_IMAGE` (`F3`), or other rewritten commands, `PostCommitRewriter` restores the `t=0ms` snapshot whenever `changeCount` changed during the voice session. Truncated empty snapshots refuse to wipe the clipboard.

### 3. P0-1 / P0-2 / P0-3 Guardrails

- **P0-1 (`CommandGuardrail`)**: Lexical/phonetic anchor and structure checks block questions, negations, quotes, multi-clause text, and narration prefixes before any rewrite.
- **P0-2 (`AXHelper.verifyTarget`)**: Re-verifies frontmost PID, exact `AXUIElement` identity (`CFEqual`), full `AXValue`, and collapsed caret position immediately before sending backspaces.
- **P0-3 (`PostCommitRewriter`)**: Restores overwritten selection text and verifies full `AXValue` read-back before firing non-replacing shortcuts (`⌘S`, `F3`, `F1`, `⌘C`, etc.).

## Common Commands

```bash
make build          # Build single-process NSH Cue.app into ./build/Cue.app
make test           # Run Swift regression suites (CueTests + SidecarTests) + NSH tests
make test-swift     # Run Swift regression suites only
make test-nsh       # Run NSH typecheck (nsh check) and headless UI/bridge tests
make test-codesign  # Run macOS code-signing resolution & bundle verification tests
make check-hygiene  # Scan tracked files for secrets, paths, artifacts, and broken doc links
make package        # Create build/release/Cue-<version>-macos-<arch>.{zip,dmg} + SHA256SUMS.txt
make install-agent  # Install optional login LaunchAgent for Cue.app
make uninstall-agent
```

### Retraining the On-Device Phoneme Model

```bash
# Requires Python 3.10+ with PyTorch and NumPy
python3 training/train.py
make test   # Verifies PyTorch <-> Swift parity across resources/test_vectors.json
```

### Release Pipeline & Checklist

Maintainers can trigger [`.github/workflows/release.yml`](.github/workflows/release.yml) either by pushing a tag (`git tag v2.0.0 && git push origin v2.0.0`) or via manual `workflow_dispatch`. Before tagging:

1. `make check-hygiene` passes with zero errors.
2. `make build` produces a verified `build/Cue.app` bundle (`Info.plist`, `bundle.nshc`, `AppIcon.icns`, `LICENSE`, portable `otool -L`).
3. `make test` reports 0 failures across Swift and NSH suites.
4. `make package` produces clean `.zip`, `.dmg`, and `SHA256SUMS.txt` in `build/release/`.
5. CI workflow [`.github/workflows/ci.yml`](.github/workflows/ci.yml) passes on `main`.

## Licensing

Cue is licensed under the [GNU Affero General Public License v3.0](LICENSE) (`AGPL-3.0-only`). By submitting a contribution, you agree that your work will be licensed under the same terms.
