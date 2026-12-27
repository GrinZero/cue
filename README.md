# Cue

**Local `Fn` voice-intent & optical reading-pane companion for macOS** — pairing a 137 KB on-device phoneme neural net with a zero-parallax, click-through `ScreenCaptureKit` cursor magnifier. Zero external hardware required, with optional ERGO M575 side-button support.

> Requires **macOS 14.0+**, Apple Command Line Tools (`swiftc`), and **Accessibility** permission (plus **Screen Recording** for the optical magnifier).

## Quick Start

```bash
# 1. Build Cue.app (plus optional sidecar & Phase 1 daemon) into ./build/
make build

# 2. Launch Cue on 127.0.0.1:18775
make start

# 3. Run the full Swift unit test suite
make test
```

Without `make`, invoke `./scripts/build.sh`, `./scripts/start.sh`, and `./scripts/test.sh` directly. To rebuild and hot-restart the running `Cue` instance:

```bash
./scripts/start-cue.sh --rebuild --replace
```

## What You Get

| Mode | Size / Footprint | What It Does |
| --- | --- | --- |
| **Menu Bar Hub & Floating Orb** | Menu bar + on-demand `46×46 pt` orb | Expressive frosted-glass popover (`⌘` free, first-click responsive), live `Fn` acoustic ring, quick magnifier toggle, orb visibility mode (on-demand / compact / hidden) |
| **Optical Micro-Deck** | `392×568 pt` expandable | Built-in `VCM1-INT8` neural playground, 12 voice command rules, region-first 1:1 viewfinder pad & pin-in-place reading controls, permission health & optional L1 AI fallback |
| **Optical Reading Magnifier** | Click-through up to `120/6/3/0Hz` | Native `ScreenCaptureKit` region-first reading pane (`220×140`–`1440×900 pt`, spacious default `820×520 pt` at gentle `1.25×` within `1.10×–2.20×`), ProMotion 120Hz VSync, pin-in-place mode, self-exclusion & `Fn + wheel` zero-click resize/close |

### Voice Commands & Global Shortcuts

Voice commands work alongside WeType (`微信输入法`): speak a short atomic command while holding `Fn` (or ERGO M575 `▲`), and Cue safely erases the spoken command text before firing the shortcut — restoring your `t=0ms` clipboard first if the IME mutated it.

| Category | Examples / Shortcut |
| --- | --- |
| **Editing commands** | 粘贴 `⌘V` · 复制 `⌘C` · 剪切 `⌘X` · 全选 `⌘A` · 撤销 `⌘Z` · 重做 `⌘⇧Z` · 保存 `⌘S` |
| **Flow commands** | 发送/回车 `↵` · 换行 `⇧↵` · 粘贴并发送 `⌘V+↵` · 贴图 `F3` · 截图 `F1` |
| **Magnifier voice intents** | 打开放大镜 · 关闭放大镜 · 放大一点 / 区域大一点 / 你这块的区域可以大一点（撑大区域） · 小一点 / 区域小一点 · 钉住 / 锁住这块 · 取消钉住 / 跟着鼠标 · 字大一点 / 倍率高一点（轻倍率微调） · 圆形放大镜 ·（开启时）取消 / 关掉 / 收起 |
| **Magnifier gestures & hotkeys** | `Fn + scroll wheel` open / resize / shrink-to-close · `ESC` or `Fn + right-click` instant close · `⌥⌘Z` toggle · `⌥⌘]` / `⌥⌘[` pane area · `⌥⌘P` pin / follow cursor · `⌥⌘=` / `⌥⌘-` gentle zoom · `⌥⌘,` toggle hub |

## Install, Packaging & Releases

### Prebuilt Releases (GitHub Actions)

Download `Cue-<version>-macos-<arch>.dmg` (drag **Cue.app** to **Applications**) or `.zip` from **GitHub Releases**, and verify integrity with `SHA256SUMS.txt`:

```bash
shasum -a 256 -c SHA256SUMS.txt
```

> Release builds are ad-hoc signed (`codesign --verify --deep --strict`). On first launch, right-click **Cue.app** → **Open** (or allow under **System Settings → Privacy & Security**), then grant **Accessibility** and **Screen Recording** permissions.

Maintainers can trigger the automated macOS release pipeline ([`.github/workflows/release.yml`](.github/workflows/release.yml)) in two ways:
- **Tag push**: Push a version tag (`git tag v0.1.0 && git push origin v0.1.0`) to run hygiene checks, full unit tests, build & verify `Cue.app`, package `.zip` + `.dmg` + `SHA256SUMS.txt`, upload Actions artifacts, and publish/update the GitHub Release.
- **Manual dispatch**: Run the **Release** workflow from the GitHub Actions tab (`workflow_dispatch`) to produce downloadable Actions artifacts on demand, with optional version override and Draft Release publishing.

### Local Packaging & Login Auto-Start

Package a local signed `.zip`, drag-to-install `.dmg`, and `SHA256SUMS.txt` into `./build/release/` (untracked by Git):

```bash
make package                # Outputs build/release/Cue-<version>-macos-<arch>.{zip,dmg} + SHA256SUMS.txt
make package VERSION=0.1.0  # Override bundle & archive version
```

Start Cue automatically at login via macOS `LaunchAgent`:

```bash
make install-agent    # Writes & loads ~/Library/LaunchAgents/io.pocketlake.cue.plist
make uninstall-agent  # Removes the LaunchAgent cleanly
```

## Optional: ERGO M575 3×2 Mouse Mapping

Cue works with keyboard `Fn` alone. When a Logitech **ERGO M575** is paired with the optional Phase 1 daemon (`m575-voice-helper`), middle-button clicks (`buttonNumber == 2`) remain 100% passthrough:

| Button | Tap | Hold |
| --- | --- | --- |
| **▲ Upper side** (`btn=4`) | `< 190ms` → `Enter ↵` | `≥ 190ms` → `Hold Fn` (voice input) |
| **▼ Lower side** (`btn=3`) | `< 240ms` → `⌫ Delete` | `≥ 240ms` → rapid delete (~22 chars/s) |
| **▲ + ▼ Chord** | `< 240ms` → `F1` (screenshot) | `≥ 240ms` → `ESC` (exit capture / dismiss) |

## Caveats

- **Isolation & Seamless Upgrade**: `Cue.app` (`io.pocketlake.cue`) uses lock `/tmp/cue-app.lock`, port `18775`, and config `~/.config/cue/`. On first launch, if `~/.config/cue/` does not exist yet and legacy `~/.config/superfn-boundless/` is present, `config.json`, `magnifier.json`, and `ui.json` are migrated losslessly; `--replace` also gracefully takes over any legacy `/tmp/superfn-boundless.lock` instance so two listeners never overlap. It never touches `/tmp/m575-voice-helper.lock` or modifies mouse hardware DPI.
- **No bare `ESC` injection**: Cue never posts global bare `ESC` (`keyCode 53`).
- **Electron/Chromium empty boxes**: `contenteditable` fields that expose placeholder text in `AXValue` (via `AXPlaceholderValue` or `AXDescription`) are handled automatically without weakening strict surrounding-text checks.
- **Clipboard protection**: On `Fn Down` (`t=0ms`), a bounded multi-UTI clipboard snapshot (`≤ 8 MB`) is captured and automatically restored if WeType modifies the clipboard before a command fires.
- **L1 AI fallback is off by default**: Zero network requests are sent unless you explicitly configure an endpoint and key.

## Contributing & Architecture

See [CONTRIBUTING.md](CONTRIBUTING.md) for repository layout, safety guardrails, model retraining, headless sidecar usage, and release checks. Hardware spike notes live in [docs/PHYSICAL_SPIKE_REPORT.md](docs/PHYSICAL_SPIKE_REPORT.md) and [docs/AI_DECISION_RFC.md](docs/AI_DECISION_RFC.md).

## License

Copyright (C) 2026 PocketLake.

Cue is licensed under the [GNU Affero General Public License v3.0 (AGPL-3.0)](LICENSE) (`SPDX-License-Identifier: AGPL-3.0-only`).
