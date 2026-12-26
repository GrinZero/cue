# Contributing & Maintainer Guide

This document holds development internals, architecture details, safety invariants, and release procedures kept out of [README.md](README.md).

## Repository Layout

| Path | Responsibility |
| --- | --- |
| `src/boundless/` | Native SwiftUI + AppKit frameless optical orb & menu bar hub UI, ViewModel, lossless config/lock migration (`CueRuntimeMigration.swift`), local HTTP bridge (`127.0.0.1:18775`), and `Cue.app` entry point (`CueAppMain.swift`) |
| `src/magnifier/` | `ScreenCaptureKit` capture engine, click-through lens window, self-exclusion geometry, parking logic, and adaptive `120/6/3/0Hz` refresh controller |
| `src/sidecar/` | Lossless `CGEventTap` listener, `VCM1-INT8` phoneme neural net (`PhonemeNeuralNet.swift`), AX placeholder-aware diffing (`AXHelper.swift` + `PrefixSuffixDiff.swift`), `t=0ms` clipboard guard & safe post-commit rewriter (`PostCommitRewriter.swift`), magnifier voice intent matcher, optional L1 API client, and headless `WorkbenchServer` |
| `src/main.swift` | Phase 1 standalone `m575-voice-helper` daemon (ERGO M575 3×2 side-button state machine) |
| `resources/` | Quantized `voice_command_model.bin` (137 KB, CRC32 verified), `model_metrics.json`, and PyTorch↔Swift parity vectors (`test_vectors.json`) |
| `training/` | Python/PyTorch pipeline to train, quantize, and export `VCM1-INT8` weights (`python3 training/train.py`) |
| `tests/` | Standalone Swift test runners (`CueTests.swift`, `SidecarTests.swift`) |
| `scripts/` | Build, test, start, package, LaunchAgent, and hygiene scripts |
| `docs/` | Architecture notes and hardware spike reports ([PHYSICAL_SPIKE_REPORT.md](docs/PHYSICAL_SPIKE_REPORT.md), [AI_DECISION_RFC.md](docs/AI_DECISION_RFC.md)) |

## Development Safety Redlines

Read [AGENTS.md](AGENTS.md) before touching live daemons or event taps:

1. **Never interrupt the live base mouse daemon** (`~/.local/bin/m575-voice-helper`, lock `/tmp/m575-voice-helper.lock`). All routine builds output strictly to `./build/`.
2. **Middle mouse button passthrough**: `CGEvent` `buttonNumber == 2` must pass through untouched on the first line of every `CGEventTap` callback.
3. **No global bare `ESC` (`keyCode 53`) and no hardware DPI writes**.
4. **Strict process, port, and config isolation**:
   - `Cue.app` (`io.grinzero.cue`): lock `/tmp/cue-app.lock` (gracefully replaces legacy `/tmp/superfn-boundless.lock`), port `18775`, config `~/.config/cue/` (auto-migrated losslessly from `~/.config/superfn-boundless/` on first run).
   - `VoiceCommandSidecar.app` (headless optional target): lock `/tmp/voice-command-sidecar.lock`, port `18765`, config `~/.config/voice-mouse/`.
   - `m575-voice-helper`: lock `/tmp/m575-voice-helper.lock`, binary `~/.local/bin/m575-voice-helper`.

## Key Safety Mechanisms

### 1. Chromium / Electron Empty-Box Placeholder Diffing

`contenteditable` composers (such as Orca) may expose empty-box placeholder text in `kAXValueAttribute` while `AXPlaceholderValue` is empty (`kAXErrorNoValue`) and `AXDescription` contains the placeholder string. `AXHelper.captureSnapshot()` records non-empty `AXPlaceholderValue` and `AXDescription` candidates; `PrefixSuffixDiff.compute()` only falls back to an empty baseline when strict diff invariants fail, `beforeValue` matches a real candidate, and `beforeRange` is `(0, 0)` or `nil`. Non-placeholder mismatches continue to fail closed.

### 2. `t=0ms` Clipboard Protection Against IME Mutation

On `Fn Down` (`onSessionDown`), `SidecarCoordinator` captures a bounded multi-UTI `PasteboardSnapshot` (`changeCount`, text, file URL, URL, PNG, JPEG, RTF, HTML, TIFF; skips lazy/promise types; capped at `4 MB` per type / `8 MB` total). Before executing `PASTE` (`⌘V`), `PASTE_AND_SEND` (`⌘V+↵`), `PIN_IMAGE` (`F3`), or other rewritten commands, `PostCommitRewriter` restores the `t=0ms` snapshot whenever `changeCount` changed during the voice session. Truncated empty snapshots refuse to wipe the clipboard.

### 3. P0-1 / P0-2 / P0-3 Guardrails

- **P0-1 (`CommandGuardrail`)**: Lexical/phonetic anchor and structure checks block questions, negations, quotes, multi-clause text, and narration prefixes before any rewrite.
- **P0-2 (`AXHelper.verifyTarget`)**: Re-verifies frontmost PID, exact `AXUIElement` identity (`CFEqual`), full `AXValue`, and collapsed caret position immediately before sending backspaces.
- **P0-3 (`PostCommitRewriter`)**: Restores overwritten selection text and verifies full `AXValue` read-back before firing non-replacing shortcuts (`⌘S`, `F3`, `F1`, etc.).

## Common Commands

```bash
make build          # Build all targets into ./build/
make test           # Run CueTests + SidecarTests
make check-hygiene  # Scan tracked files for secrets, paths, artifacts, and broken doc links
make package        # Create build/release/Cue-<version>-macos-<arch>.{zip,dmg} + SHA256SUMS.txt
make install-agent  # Install optional login LaunchAgent for Cue.app
make uninstall-agent
```

### Headless Sidecar Target

`./scripts/build.sh` also compiles `build/VoiceCommandSidecar.app` (headless HTTP/WebSocket engine on port `18765`, launchable via `./scripts/run-sidecar.sh`) and `build/m575-voice-helper` (Phase 1 mouse daemon candidate).

### Retraining the On-Device Phoneme Model

```bash
# Requires Python 3.10+ with PyTorch and NumPy
python3 training/train.py
make test   # Verifies PyTorch <-> Swift parity across resources/test_vectors.json
```

### Release Checklist

1. `make check-hygiene` passes with zero errors.
2. `make build` compiles with zero warnings.
3. `make test` reports 0 failures across both suites.
4. `make package` produces a clean `.zip`, `.dmg`, and `SHA256SUMS.txt` in `build/release/`.
5. CI workflow [`.github/workflows/ci.yml`](.github/workflows/ci.yml) passes on `main`.

## Licensing

Cue is licensed under the [GNU Affero General Public License v3.0](LICENSE) (`AGPL-3.0-only`). By submitting a contribution, you agree that your work will be licensed under the same terms.
