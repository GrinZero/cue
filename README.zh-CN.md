<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/banner-dark.svg" />
    <source media="(prefers-color-scheme: light)" srcset="docs/images/banner-light.svg" />
    <img src="docs/images/banner-dark.svg" alt="Cue — macOS 端侧 Fn 语音意图与零视差光学阅读视窗" width="100%" />
  </picture>
</p>

<p align="center">
  <a href="README.md">English</a> · <strong>简体中文</strong>
</p>

<h1 align="center">Cue</h1>

<p align="center">
  <strong>按住 <code>Fn</code> 开口即达，滚轮轻推即刻看清。</strong><br />
  单进程原生 macOS 极客伴侣：将 137 KiB 端侧音素神经网络（47 项离线语音能力）与零视差、78% 死区推墙 <code>ScreenCaptureKit</code> 阅读视窗融为一体。
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/badges-dark.svg" />
    <source media="(prefers-color-scheme: light)" srcset="docs/images/badges-light.svg" />
    <img src="docs/images/badges-dark.svg" alt="macOS 14+ Apple Silicon · 单进程 NSH · 137 KiB VCM1-INT8 · 47 项离线能力 · 120Hz/60fps 光学视窗 · AGPL-3.0 协议" />
  </picture>
</p>

> **macOS 14.0+ · 单进程 Native Shell (NSH) · [GNU AGPL-3.0](LICENSE)。** 零本地端口、零 Sidecar 子进程、零云端请求。仅用 Mac 键盘 `Fn` 键即可完整体验，可选配罗技 ERGO M575 侧键方案。隶属开源组织 [PocketLake](https://github.com/pocketlake)。

<p align="center">
  <a href="#how-it-feels">上手体感</a> ·
  <a href="#voice-intents">47 项语音能力</a> ·
  <a href="#fn-gestures">Fn 手势仲裁</a> ·
  <a href="#optical-lens">光学阅读视窗</a> ·
  <a href="#architecture">单进程架构</a> ·
  <a href="#install">安装与构建</a> ·
  <a href="#safety-and-limits">安全边界与限制</a>
</p>

---

<a id="how-it-feels"></a>

## 上手体感

平时静默栖身于菜单栏，只在按住 `Fn` 的瞬间响起。三个日常动作就是它的全部：

1. **输入框里张口发快捷键** —— 使用微信输入法（WeType）时，按住 `Fn` 说一句 `“粘贴并发送”` 或 `“撤销”`。Cue 在输入框场景下绝不争抢麦克风，待输入法落字后精准识别口令，无痕擦除口令文字、还原剪贴板与选区，随即派发 `⌘V + ↵` 或 `⌘Z`；正常聊天长句则原样放行。
2. **桌面与浏览器里免输入框全局声控** —— 光标不在任何输入框时，按住 `Fn` 直接说 `“关闭标签”`（`⌘W`）、`“打开放大镜”`、`“截图”`（`F1`）或 `“聚焦搜索”`（`⌘Space`），端侧离线语音识别自动接管执行。
3. **按住 `Fn + 滚轮` 唤出稳锚阅读视窗** —— 宽裕的 `960×600 pt`（默认 `1.25×`）零视差视窗即刻覆盖光标所在区域。指针在中央 `78%` 安全区内自由阅读、划词、点击，画面 `0.00 pt` 纹丝不动；抵住边界即顺滑推墙平移，回滚缩窗自动关闭，或轻敲 `ESC` 秒退。

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/twin-island-dark.svg" />
    <source media="(prefers-color-scheme: light)" srcset="docs/images/twin-island-light.svg" />
    <img src="docs/images/twin-island-dark.svg" alt="Cue Twin Tactile Island 界面：248x154 待机态、248x218 视窗呼吸展开态、三态薄荷小猫菜单栏图标与 46pt 按需浮动球" width="100%" />
  </picture>
</p>

| 界面形态 | 尺寸与体量 | 交互特征 |
| --- | --- | --- |
| **Twin Tactile Island 双触控岛** | 待机 `248×154 pt` · 视窗开启 `248×218 pt` | 哑光曜石黑浮层，严格 `22 / 12 px` 同心圆角。待机态仅保留 4 个交互控件（语音开关、视窗开关、偏好、退出）；仅在阅读视窗开启时向下呼吸展开**钉住**与 **±0.25× 倍率微调条**。偏好、指令范围与神经网络试说页统一保持 `248 pt` 窄幅流畅滚动。 |
| **三态薄荷小猫菜单栏** | 菜单栏常驻（`LSUIElement`） | 无 Dock 图标。薄荷小猫剪影实时反馈三种状态：**待机**、**聆听中**（耳顶声波射线）与**视窗激活**（光学护目镜）。 |
| **按需桌面光球** | `46×46 pt` 光球 → `244×46 pt` 反馈胶囊 | 非激活态 `NSPanel`，支持 `按需浮现 / 极简常驻 / 纯菜单栏`。默认按需浮现，隐藏时零后台定时器，仅在按住 `Fn` 或命中反馈时优雅浮出 2 秒。 |

---

<a id="voice-intents"></a>

## 47 项离线语音能力与不争麦双路分流

在 `Fn Down (t=0ms)` 瞬间，Cue 根据当前焦点 `inTextField` 自动切分两条物理隔离的语音通路，既彻底杜绝与微信输入法争抢麦克风，又打通了桌面与浏览器的全局离线声控：

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/dual-path-voice-dark.svg" />
    <source media="(prefers-color-scheme: light)" srcset="docs/images/dual-path-voice-light.svg" />
    <img src="docs/images/dual-path-voice-dark.svg" alt="输入框不争麦双路分流、137 KiB VCM1-INT8 音素模型与 Post-Commit 无痕回滚管线" width="100%" />
  </picture>
</p>

### 4 大语义能力包（共 47 项离线语音能力）

所有意图均由内嵌 `VCM1-INT8` 音素神经网络（`140,336 B ≈ 137 KiB`，`86,813` 参数，CRC32 `0xd18d4ebb`）与 `<0.15 ms` 确定性本地规则引擎离线完成，并受 P0-1/P0-2/P0-3 闭锁安全护栏保护。可在 **偏好 → 指令范围** 按领域独立开关：

| 语义能力包 | 数量 | 覆盖指令与快捷键 | 常用口令示例 |
| --- | :---: | --- | --- |
| **编辑与文本** | **17** | 10 项神经网络：粘贴 `⌘V`、复制 `⌘C`、剪切 `⌘X`、全选 `⌘A`、撤销 `⌘Z`、重做 `⌘⇧Z`、发送/回车 `↵`、换行 `⇧↵`、保存 `⌘S`、粘贴并发送 `⌘V+↵`<br />7 项确定性本地意图：清空内容 `⌘A+⌫`、删掉这行 `⌘⌫`、全选复制 `⌘A+⌘C`、查找 `⌘F`、查找替换 `⌥⌘F`、退出/ESC `⎋`、表情面板 `⌃⌘Space` | `“粘贴”` · `“复制”` · `“粘贴并发送”` · `“全选复制”` · `“删掉这行”` · `“查找替换”` · `“按ESC”` |
| **浏览与窗口** | **10** | 新建标签 `⌘T`、关闭标签 `⌘W`、恢复标签 `⌘⇧T`、下个标签 `⌃⇥`、上个标签 `⌃⇧⇥`、刷新页面 `⌘R`、后退一页 `⌘[`、前进一页 `⌘]`、切换应用 `⌘⇥`、最小化窗口 `⌘M` | `“新建标签”` · `“关闭标签”` · `“恢复标签”` · `“下个标签”` · `“刷新页面”` · `“切换应用”` |
| **系统与截图** | **7** | 截图 `F1`、贴图 `F3`、聚焦搜索 `⌘Space`、新建窗口 `⌘N`、页面放大 `⌘+`、页面缩小 `⌘-`、还原缩放 `⌘0` | `“截图”` · `“贴图”` · `“聚焦搜索”` · `“新建窗口”` · `“页面放大”` · `“还原缩放”` |
| **阅读视窗** | **13** | 开启 / 关闭 / 切换视窗、扩大 / 缩小区域、钉住原地 / 跟随鼠标、轻调字大 / 字小、圆形镜片 / 圆角视窗、大屏视窗（`1360×850`） / 宽幅视窗（`1520×520`） | `“打开放大镜”` · `“区域大一点”` · `“钉住这块”` · `“字大一点”` · `“宽幅视窗”` ·（开启时）`“收起”` |

### 端侧模型实测指标（`resources/model_metrics.json`）

| 指标项 | 实测数值 | 说明 |
| --- | --- | --- |
| **格式与体积** | `VCM1-INT8` · `140,336 B`（约 137 KiB） | 逐行对称 INT8 量化，`86,813` 参数，经 `include_bytes!` 直接编译进单文件二进制 |
| **完整性校验** | CRC32 `0xd18d4ebb` | 故障闭锁（Fail-Closed）：权重异常时自动停用指令改写，普通打字与视窗照常运行 |
| **未见正样本召回** | `93.06%` | 默认置信度阈值 `0.88`，叠加 P0-1 词干/音素锚点与句式结构护栏 |
| **验证集负样本误触** | `0.685%` | 疑问句、引号引用、否定句、多子句长句与第三人称叙述前缀一律拦截放行 |
| **高难干扰陷阱误触** | `0.0%`（`0 / 340`） | 340 条近音词与日常口述高难陷阱零误触 |

---

<a id="fn-gestures"></a>

## `Fn` 单键多义手势仲裁与可选 ERGO M575 映射

无需额外外设，单凭键盘 `Fn`（`keyCode 63`）即可由状态机 `FnWheelGestureState` 精准仲裁五种交互手势；搭配罗技 **ERGO M575** 3×2 侧键守护进程（`m575-voice-helper`）时可无缝单手联动：

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/fn-gesture-map-dark.svg" />
    <source media="(prefers-color-scheme: light)" srcset="docs/images/fn-gesture-map-light.svg" />
    <img src="docs/images/fn-gesture-map-dark.svg" alt="Fn 单键多义手势仲裁与可选罗技 ERGO M575 3x2 侧键映射一图流" width="100%" />
  </picture>
</p>

### 键盘 `Fn` 多义手势

| 手势组合 | 触发行为 | 冲突仲裁与防误触机制 |
| --- | --- | --- |
| **按住 `Fn` + 说话** | 命中 47 项离线语音指令，或原样保留普通口述 | 同一次按住期间若触发滚轮或右键，自动静默取消语音会话，绝不误改输入框 |
| **按住 `Fn` + 滚轮** | 唤出阅读视窗、按比例缩放画幅（每格 `+128 / -192 pt`），缩至 `380×240 pt` 以下自动收起 | 自动过滤触控板惯性滚动、归一化自然/传统滚轮方向，收起后自动恢复 `960×600 pt` 默认画幅 |
| **按住 `Fn + ⌥` + 滚轮** | 精细调节光学倍率（`1.10×–3.00×`） | 零视差实时缩放，死锁光标下方像素（`0.00 pt` 跳动） |
| **按住 `Fn` + 右键** | 阅读视窗开启时单手秒关 | 完整吞掉 `rightMouseDown` 与 `rightMouseUp`（绝不弹右键菜单），并抑制鼠标侧键残留的 `Enter` |
| **轻按 `ESC`** | 秒关已开启的阅读视窗或菜单栏浮窗 | 条件拦截：两者均关闭时 `0 ms` 原样透传给底层应用 |

### 可选：ERGO M575 3×2 鼠标侧键映射

搭配 `m575-voice-helper` 使用时，滚轮中键（`buttonNumber == 2`）在 `CGEventTap` 回调第一行硬编码直通放行，确保 Unity、Blender 与浏览器原生中键 100% 零干扰：

| 物理按键 | 短按（Tap） | 长按（Hold） |
| --- | --- | --- |
| **▲ 上侧键**（`btn=4`） | `< 190 ms` → `Enter ↵` | `≥ 190 ms` → `按住 Fn`（语音 / `▲ + 滚轮` 视窗） |
| **▼ 下侧键**（`btn=3`） | `< 240 ms` → `⌫ 退格删除` | `≥ 240 ms` → 连续高速删除（约 `22 字/秒`） |
| **▲ + ▼ 骑缝双按** | `< 240 ms` → `F1`（截图） | `≥ 240 ms` → `ESC`（退出截屏 / 关闭浮窗） |
| **滚轮中键**（`btn=2`） | **第一行原生直通放行** | **第一行原生直通放行** |

---

<a id="optical-lens"></a>

## 零视差无界光学阅读视窗

传统屏幕放大镜每动一像素就晃得眼花，高刷屏下容易撕裂，还会挡住鼠标点击。Cue 采用“区域优先、温和倍率”的工程方案（默认 `960×600 pt`、`1.25×`）：

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/optical-lens-dark.svg" />
    <source media="(prefers-color-scheme: light)" srcset="docs/images/optical-lens-light.svg" />
    <img src="docs/images/optical-lens-dark.svg" alt="零视差无界光学阅读视窗：78% 死区推墙、点击穿透双空间光标、零拷贝 IOSurface、120Hz/60fps 解耦降频与动态防递归" width="100%" />
  </picture>
</p>

- **零视差 + 78% 死区推墙（`deadzonePush`）**：唤出瞬间在光标处零视差定锚（`Φ(R₀) = R₀`）。光标在中央 `78%` 安全区（可在 `55%–90%` 调节）内阅读、划词、点按按钮时，视窗与采样框 `0.00 pt` 绝对静止；抵住边界即顺滑推墙平移，且支持无缝贴边抵达屏幕四角。
- **点击 100% 穿透与双空间坐标对齐**：浮层窗口开启 `ignoresMouseEvents = true`，所有点击、拖拽与悬停直接穿透命中底层真实像素；同时在视窗内以 `V = Φ(R)` 同步绘制视觉光标，误差 `0.00 pt`。
- **零拷贝 `IOSurface` + 120Hz / 60fps 解耦降频**：静态全屏 `BoundlessLensPanel` 全程在纯 GPU `CALayer` 上合成，将 `lensClipLayer` 与 `imageLayer.contentsRect` 放在同一事务原子提交，ProMotion 呈现帧率自适应 `120 / 6 / 3 / 0 Hz` 且彻底告别 `NSWindow.setFrame` 抖动撕裂；`ScreenCaptureKit` 采集端则解耦降频至 `60 / 10 / 3 / 0 fps`，直接将 WindowServer 显存带宽砍半（如 16 寸 MBP 上由 `3.70 GB/s` 降至 `1.85 GB/s`），关闭时严格 `0 Hz` 零开销。
- **动态 `SCContentFilter` 防递归（零断流）**：通过 `SCStream.updateContentFilter` 在线热更新排除列表，实时排除镜片窗口、46 pt 悬浮球以及由 Rust `window_probe` 上报真实 `CGWindowID` 的 NSH 主浮窗，零镜中镜死循环、零流重启闪烁。

### 画幅预设与全局 Carbon 快捷键

| 画幅预设 | 逻辑尺寸 | 全局快捷键 | 功能说明 |
| --- | --- | --- | --- |
| **小窗（Compact）** | `560 × 350 pt` | `⌥⌘Z` | 开关光学阅读视窗 |
| **整段（Balanced，默认）** | `960 × 600 pt` | `⌥⌘]` / `⌥⌘[` | 扩大 / 缩小画幅区域（范围 `220×140`–`2240×1400 pt`） |
| **大屏（Large）** | `1360 × 850 pt` | `⌥⌘P` | 钉住原地 / 恢复跟随鼠标 |
| **宽幅（Code Strip）** | `1520 × 520 pt` | `⌥⌘=` / `⌥⌘-` / `⌥⌘0` | 轻调放大 / 缩小倍率（`1.10×–3.00×`） / 重置为 `1.25×` |
| **形态与锐化** | 圆角视窗 · 圆形镜片 · 文字锐化 | `⌥⌘,` | 唤出 / 收起 Twin Tactile Island 主浮窗 |

---

<a id="architecture"></a>

## 单进程零 Sidecar NSH 架构

Cue 整体编译为单一原生进程 `Cue.app`（`io.pocketlake.cue`，`LSUIElement = true`）—— 无本地 HTTP 端口、无 WebSocket 桥接、无常驻 Sidecar 子进程，且绝不向 UI 层透传原始口述正文或剪贴板明文：

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/architecture-dark.svg" />
    <source media="(prefers-color-scheme: light)" srcset="docs/images/architecture-light.svg" />
    <img src="docs/images/architecture-dark.svg" alt="Cue 单进程零 Sidecar NSH 架构：NSH TSX UI、Rust cue-native C ABI 桥接与 Swift libCueCore.a 静态核心" width="100%" />
  </picture>
</p>

1. **Native Shell (NSH) TSX 表现层（`ui/`）**：无边框响应式 `TwinIslandView`、`PrefsView`、`ScopeView` 与 `DiagnosticsView`（内置实时神经网络试说与诊断），编译为 `bundle.nshc`，配合三态薄荷小猫菜单栏与 `0×0` 无交互窗口探针 `CueWindowProbe`。
2. **Rust 进程内桥接层（`ui/ext/cue-native`）**：向 TSX 暴露 `import { Cue } from "cue-native"`，通过 `include_bytes!` 将 `137 KiB` 的 `VCM1-INT8` 权重直接打入二进制，经 6 个 C ABI 符号（`cue_start`、`cue_request`、`cue_set_event_callback`、`cue_set_hub_window`、`cue_shutdown`、`cue_string_free`）直连 Swift，并通过 `tokio` watch/broadcast 通道推送隐私脱敏快照。
3. **Swift 静态核心层（`libCueCore.a`）**：静态链接进主二进制，统筹 `CGEventTap`、`AXHelper` + `PrefixSuffixDiff`、`PostCommitRewriter`、`PhonemeNeuralNet`（`VCM1-INT8`）、`RightPathASR`、`ScreenCaptureEngine` + `BoundlessMagnifierEngine` 及 `OrbController`。

---

<a id="install"></a>

## 安装与构建

### Homebrew 安装（推荐）

通过官方 [Homebrew Tap](https://github.com/pocketlake/homebrew-tap) 一行安装——Cask 内置自动清理 macOS 隔离属性，无需额外传入 `--no-quarantine`：

```bash
brew install --cask pocketlake/tap/cue
```

### 下载预构建版本

前往 [GitHub Releases](https://github.com/pocketlake/cue/releases) 下载 `Cue-<version>-macos-<arch>.dmg`（将 **Cue.app** 拖入 **应用程序**）或 `.zip`，并在启动前校验 SHA-256：

```bash
shasum -a 256 -c SHA256SUMS.txt
```

> 预构建 CI 发布包默认使用 ad-hoc 签名（`codesign --verify --deep --strict`），除非构建环境配置了签名证书。首次打开请右键 **Cue.app** → **打开**（或在 **系统设置 → 隐私与安全性** 中允许运行）。

### 本地固定代码签名（重编译不丢 macOS TCC 权限）

`scripts/build-cue.sh` 与 `scripts/package-cue.sh` 会在构建时动态查询本机钥匙串（`security find-identity -v -p codesigning`），绝不向仓库硬编码任何个人证书信息：

1. 优先使用显式覆盖：`CUE_CODESIGN_IDENTITY` 或 `CODESIGN_IDENTITY`（也支持 `./scripts/package-cue.sh --sign <identity>`；传入 `-` 或 `ad-hoc` 可强制使用 ad-hoc 签名）。
2. 自动选择本机钥匙串有效证书：优先 **`Developer ID Application`**（自动开启 Hardened Runtime 并附带 `com.apple.security.device.audio-input`），其次 **`Apple Development`**（可在 Xcode → 设置 → 账号 中登录免费 Apple ID 生成）。
3. 当钥匙串无有效证书（如外部无证书 CI）时，自动平滑回退到 `-`（ad-hoc）签名，并统一执行 `codesign --verify --deep --strict` 校验。

使用本机固定的 `Apple Development` 证书签名后，macOS TCC（辅助功能、录屏、麦克风、语音识别）将校验 `Bundle ID + 证书身份` 而非单次二进制 `cdhash`，后续重新编译覆盖安装不会丢失已授权限。

### 从源码本地构建

**前置环境**：**macOS 14.0+**、Xcode 命令行工具（`swiftc`）、Rust/Cargo，以及 **`nsh` CLI**（位于 `PATH` 或通过 `NSH_BIN` 指定）。

```bash
git clone https://github.com/pocketlake/cue.git
cd cue

# 1. 构建单进程 Cue.app 到 ./build/Cue.app
make build

# 2. 启动 Cue.app（POSIX setsid 彻底脱离终端，零 TCP 端口）
make start

# 3. 运行 Swift 核心回归测试（CueTests + SidecarTests）与 NSH UI/桥接测试
make test
```

其他常用命令（全部产物严格输出在 `./build/` 下，绝不干扰线上守护进程）：

```bash
make restart          # 重新构建 ./build/Cue.app 并平滑替换运行中的 Cue 实例
make package          # 在 ./build/release/ 生成签名 .zip、.dmg 与 SHA256SUMS.txt
make install-agent    # 安装登录自启 LaunchAgent（~/Library/LaunchAgents/io.pocketlake.cue.plist）
make uninstall-agent  # 干净卸载登录自启项
```

### macOS 系统权限说明

Cue 采用按需授权策略——未使用的能力即使拒绝权限，也不影响其余功能正常运行：

| 权限项 | 对应能力 | 系统设置路径 |
| --- | --- | --- |
| **辅助功能（Accessibility）** | 全局 `Fn` / 侧键监听、输入框 AX 差分读取与快捷键派发 | 隐私与安全性 → 辅助功能 |
| **录屏与系统录音（Screen Recording）** | 零拷贝 `ScreenCaptureKit` 光学阅读视窗 | 隐私与安全性 → 录屏与系统录音 |
| **麦克风与语音识别** *（可选）* | 桌面 / 浏览器等非输入框场景的全局离线语音指令（`RightPathASR`） | 隐私与安全性 → 麦克风 / 语音识别 |

---

<a id="safety-and-limits"></a>

## 安全边界与当前限制

- **严格进程与配置隔离**：`Cue.app` 独占 `/tmp/cue-app.lock`，配置保存在 `~/.config/cue/`。首次启动若检测到旧版 `~/.config/superfn-boundless/` 且新目录尚未建立，会自动无损迁移 `config.json`、`magnifier.json`、`ui.json` 并保留原备份。绝不触碰 `/tmp/m575-voice-helper.lock`，也不改写鼠标硬件 DPI。
- **`t=0ms` 多格式剪贴板与选区无痕保护**：`Fn Down` 瞬间采集有界多 UTI 剪贴板快照（支持纯文本、文件 URL、链接、PNG、JPEG、RTF、HTML、TIFF；单类型 `≤ 4 MB`，总量 `≤ 8 MB`），若微信输入法在会话中改写了剪贴板，执行指令前自动还原。对于非替换型指令（复制、保存、截图、贴图等），会先还原被覆盖的选中文本并回读校验通过后再派发快捷键。
- **Electron / Chromium 空输入框占位符兼容**：自动识别通过 `AXPlaceholderValue` 或 `AXDescription` 暴露在 `AXValue` 中的占位提示文案，在不放松闭锁校验的前提下正确差分。
- **条件 `ESC` 与显式语音 `ESC`**：物理按 `ESC` 仅在视窗或主浮窗打开时消费以秒关，关闭态 `0 ms` 原样放行；显式说出 `“按ESC”` 或 `“退出弹窗”` 时则会派发 `⎋`（`keyCode 53`）。
- **v1 纯离线策略**：v1 强制关闭外部 L1 云端接口（`enforceL1Disabled = true`），零网络请求。[`docs/AI_DECISION_RFC.md`](docs/AI_DECISION_RFC.md) 中的预拦截 / 云端 LLM 路由方案属于归档中的 Phase 2 设计提案，**并未在 v1 实装**。
- **平台支持**：专为 macOS 14.0+ 原生框架（ScreenCaptureKit、CoreAnimation、Accessibility）打造；语音口令同时支持自然中文与简洁英文，应用界面当前为简体中文。

---

<a id="contributing"></a>

## 参与贡献与技术文档

开发规范、测试命令、模型重训（`python3 training/train.py`）与发版检查清单已收纳至维护者文档：

- [CONTRIBUTING.md](CONTRIBUTING.md) —— 目录结构、开发红线、`make` 命令集、模型重训与发版自检。
- [docs/PHYSICAL_SPIKE_REPORT.md](docs/PHYSICAL_SPIKE_REPORT.md) —— 硬件侧键与事件钩子物理探针报告。
- [docs/AI_DECISION_RFC.md](docs/AI_DECISION_RFC.md) —— 归档的 Phase 2 架构提案*（仅作设计参考，未在 v1 落地）*。

---

<a id="license"></a>

## 开源协议

Copyright (C) 2026 PocketLake / Cue Contributors.

Cue 基于 [GNU Affero General Public License v3.0 (AGPL-3.0)](LICENSE) 开源发布（`SPDX-License-Identifier: AGPL-3.0-only`）。
