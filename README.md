# voice-mouse · Super Fn（无界版）

macOS 原生「**超级 Fn（Super Fn）**」完全无界桌面应用：融合 **Fn 语音意图引擎**、**光标跟随局部光学放大镜** 与 **可选多键鼠标外设微调**，让懒人的单手与远距操作能力无限放大。

## 默认主应用：无界版 Super Fn (`build/SuperFn.app`)

摒弃传统带标题栏与红黄绿按钮的厚重设置窗口，以**无边框实时桌面磨砂玻璃 + 光学镀膜高光**直接悬浮在桌面上：

- **态 0 · 无界微核（Ambient Capsule，`324×60 pt`）**：
  - 左侧 60fps 活体 `Fn` 声纹光圈（静息微光呼吸 / 按住 `Fn` 展开焦距金珀×青虹流动声波 / 单击循环切换「实时执行 / 仅预览 / 暂停」）。
  - 中段自解释意图语带（显示当前就绪态或最近触发结果，点击原地展开光学微盘）。
  - 右侧光学放大镜快切与倍率显示（单击开/关，**悬停微核直接滚动滚轮即可丝滑调倍率**）。
- **态 1 · 渐进光学微盘（Micro-Deck，`384×530 pt`，从微核原位生长）**：
  - **意图**：内置真实 `VCM1-INT8` 音素神经网络试炼场（毫秒级推理 + 音素展示）、12 项系统快捷意图（粘贴 `⌘V`、复制 `⌘C`、剪切 `⌘X`、全选 `⌘A`、撤销 `⌘Z`、重做 `⌘⇧Z`、贴图 `F3`、截图 `F1`、发送 `↵`、换行 `⇧↵`、保存 `⌘S`、粘贴并发送 `⌘V+↵`）以及放大镜语音直控（“打开放大镜”“关闭放大镜”“放大一点”“缩小一点”“视野大一点”“圆形放大镜”等，带 fail-closed 安全护栏）。
  - **视界**：交互式**迷你屏幕取景器**（直接拖拽右下角实时感受视野面积）+ 4 档远距预设（精读 / 适中 / 大视野 / 宽幅）+ 倍率标尺（`1.3×–6.0×`）+ 圆角/圆形镜片、跟随居中/偏置避让、像素锐化。
  - **灵枢**：辅助功能 / 屏幕录制 / 音素模型健康自愈状态 + 零外设开箱即用 / 接入多键鼠标（如 ERGO M575）时可选微调侧键手感（始终锁定**滚轮中键 100% 物理直通**）+ 可扩展 L1 AI Decision 灰区仲裁配置（关闭即 0 网络请求）。
- **态 2 · 无界镀膜光学放大镜（`ScreenCaptureKit` 原生实时采样）**：
  - 100% 点击与滚轮穿透（`ignoresMouseEvents = true`）。
  - `SCContentFilter` 排除镜片与微盘自身窗口，杜绝镜中镜套娃。
  - 活跃 `60Hz` → 静置 `6Hz` → 深度静置 `3Hz` → 暂停 `0Hz` 自适应节能。
  - 全局安全快捷键（无裸 `ESC`）：`⌥⌘Z` 开关镜片、`⌥⌘=` / `⌥⌘-` 调倍率、`⌥⌘]` / `⌥⌘[` 调视野尺寸、`⌥⌘,` 展开/收起微盘。

## 快速开始（默认启动无界版 Super Fn）

```bash
# 1. 一键构建（产出 ./build/SuperFn.app，同步保留 Phase 1 与 Sidecar 候选产物，绝不触碰线上守护进程）
./scripts/build.sh

# 2. 启动默认无界版 Super Fn（独立端口 18775、独立锁 /tmp/superfn-boundless.lock，零干扰线上 m575-voice-helper）
./scripts/start-superfn.sh
# 或使用默认启动入口：
./scripts/start.sh

# 如需重新编译并热重启 SuperFn 实例：
./scripts/start-superfn.sh --rebuild --replace

# 3. 运行全量 Swift 单元测试（SuperFnTests 41 项 + SidecarTests 651 项 = 692 项）
./scripts/test.sh
```

> 隔离与安全红线：
> - 线上 `m575-voice-helper`（锁 `/tmp/m575-voice-helper.lock`）完全隔离，构建与测试永不触碰。
> - 无界版 `SuperFn` 使用独立端口 `18775`、独立锁 `/tmp/superfn-boundless.lock` 与独立配置 `~/.config/superfn-boundless/`。
> - 滚轮中键（`buttonNumber == 2`）在 `CGEventTap` 回调最外层 100% 原样放行；绝不修改硬件 DPI，绝不发送全局裸 `ESC`。

## 目录结构

- `src/boundless/` — 无界版 `SuperFn.app` 原生 SwiftUI + AppKit 透明无框光学界面、ViewModel、独立本地 HTTP 桥（`127.0.0.1:18775`）与程序入口
- `src/magnifier/` — 原生 `ScreenCaptureKit` 零拷贝采集引擎、镀膜光学镜片窗口、空间几何/防遮挡泊车与自适应省电状态机
- `src/sidecar/` — 双路无损 `CGEventTap` 监听、137KB `VCM1-INT8` 本地音素神经网络、AX 差分安全改写、放大镜语音意图匹配器（`MagnifierVoiceIntent.swift`）与 L1 AI Decision 客户端
- `src/main.swift` — Phase 1 单手鼠标 `CGEventTap` 守护程序（ERGO M575 3×2 空间状态机）
- `scripts/build.sh` / `scripts/build-superfn.sh` — 本地构建脚本（默认产出 `./build/SuperFn.app`）
- `scripts/start.sh` / `scripts/start-superfn.sh` — 默认无界版 `SuperFn` 启动脚本
- `scripts/test.sh` / `scripts/test-superfn.sh` — 全量 692 项单元测试脚本
- `scripts/deploy-live.sh` — 仅用于线上 `m575-voice-helper` 守护进程热替换
- `scripts/start-nsh.sh` / `workbench/` — 旧版 NSH 桌面工作台（保留兼容）

## Phase 1 硬件键位参考（可选外设 · ERGO M575 3×2 空间状态机）

零外设直接按住键盘 `Fn` 即可使用；接入 **Logitech ERGO M575** 时，可叠加双侧键 3×2 单手映射（滚轮中键 `Button 3` 始终 100% 原生直通）：

| 物理触发区 | 轻点 (`Tap`) | 按住 (`Hold`) |
| --- | --- | --- |
| **▲ 上侧键**（`btn=4` · 正向推进） | `< 190ms` → **`Enter ↵`**（确认 / 发送；配 `⇧` 换行） | `≥ 190ms` → **`Hold Fn`**（按住语音输入，松手收麦上屏） |
| **▼ 下侧键**（`btn=3` · 反向回退） | `< 240ms` → **`⌫ Delete`**（退格删单字，高频连点零误触） | `≥ 240ms` → **`高速连删`**（~22 字/秒，松手立停） |
| **▲ + ▼ 骑缝同按**（双键组合） | `< 240ms` → **`F1`**（区域截图） | `≥ 240ms` → **`ESC`**（满 0.24s 当场触发：退出截图 / 关弹窗） |
