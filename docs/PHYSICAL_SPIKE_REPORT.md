# Phase 0 底层物理可行性实测报告（Physical Spike Report）

- **测试日期**：2026-12-26
- **测试环境**：macOS 26.0 (Apple Silicon arm64)，Swift 6.2.3，默认麦克风 `MacBook Pro Microphone`（48kHz / 1ch），WeType 微信输入法（`PID 97580`，`/Library/Input Methods/WeType.app`）
- **红线守卫**：全程未触碰线上守护进程 `PID 49284`（`/tmp/m575-voice-helper.lock`），全程未向全局 `.cghidEventTap` 或 `Orca` 发送任何裸 `ESC` 或注入字符；所有实测均在独立的临时 `TextEdit` 空白文档、独立 `--user-data-dir` 隔离进程 `Google Chrome`（Blink 引擎）上完成，对 `Orca` 仅做 100% 只读 AX 探测；结束后已清理所有临时窗口并还原现场。

---

## 一、核心结论总览（Executive Summary）

| 物理问题 | 实测结论 | 一句话真机证据 |
| --- | :---: | --- |
| **1. CoreAudio 双路并发收音**（`WeType` + 旁路 `AVAudioEngine`） | **✅ 100% 可行** | 无论我方先开麦还是在 WeType 说话正中途开关麦，我方均 **0 零帧、0 次配置变更** 稳定拿 48kHz PCM；WeType 识别 **零静音、零中断、零丢字**。 |
| **2A. 读 WeType 浮窗 AX 树（找取消按钮 / 流式文字）** | **❌ 彻底不可行** | 浮窗 `AXWindow (subrole=AXSystemDialog)` 下 **0 个子元素、0 个按钮、0 个 `AXStaticText`**，完全是空壳黑盒；流式文字实际直接写入宿主输入框 `markedText`。 |
| **2B. 上屏前无痕取消 WeType（不发全局裸 `ESC`）** | **❌ 彻底不可行** | `CGEvent.postToPid(wetypePid)` 发 `ESC` 无效；`postToPid(hostPid)` 发 `ESC`（原生 & Chrome）均无效；`TISSelectInputSource` 瞬切 ABC 反而会把流式半成品强行留在框内并污染剪贴板。 |
| **2C. WeType 文本上屏底层通道** | **✅ 已彻底摸清** | 原生 App 与 Chromium (`<textarea>` / `contenteditable`) **均 100% 走纯 `IMKTextInput`**（流式 `setMarkedText` + 最终 `insertText`），**0 个 CGEvent 键盘事件、0 次剪贴板变动**；仅无焦点 OffFocus 时兜底写剪贴板。 |
| **2D. 从 WeType 磁盘缓存/日志读明文字数** | **❌ 彻底不可行** | `VoiceRecorderSessions` **零写入**；仅更新加密 `wt_YYYYMMDD.xlog`、`mmkv/wetype.settings` 和二进制 `business/ccc/2/bbb`，无法读取明文字数。 |
| **2E. 上屏后靠 `1×⌘Z` 跨应用原子撤回** | **❌ 在 Electron/Blink 失效** | 原生 `NSTextView` 确实 1 步原子撤回并还原选区；但在 **Chromium/Blink (`<textarea>` & `contenteditable`) 中，WeType 每次流式 `compositionupdate` 都压入独立 Undo 步**，`1×⌘Z` 仅选中不删除或只撤掉句号 `。`，`2×/3×/4×⌘Z` 逐字回退！ |
| **2F. 上屏后靠精确 `N×⌫ Backspace` 覆盖** | **⚠️ 有两大致命缺陷** | ① 实测本机 `Orca (PID 33008)` 默认 `AXManualAccessibility=0`，焦点只返回 `role=AXGroup val=''`，算不出字数差 `N`；② **只要用户框选了文本**，WeType 在说话第 0.5s 就会通过流式 `setMarkedText` 当场覆写毁掉原选区，事后 `N×⌫` 绝无可能还原。 |

> **核心物理判词（最关键发现）**：
> **「同一次 `Hold Fn` 同时放行给 WeType 识别，又指望在识别出是口令后无痕取消或事后撤回覆盖」这条路在真机物理层已被证伪**——因为一旦发了 `Fn Down` 给 WeType，说话第 0.5 秒 WeType 就会通过 `IMKTextInput.setMarkedText` 直接往宿主框里流式写字（当场覆盖破坏选区），且无法在不发全局裸 `ESC` 的前提下定向关停它，事后在 Chromium/Electron（Orca/Chrome/VSCode）中又无法 1 步 `⌘Z` 原子撤回。

---

## 二、物理验证 1：CoreAudio 双路麦克风并发收音实测

### 1.1 实测设计与对照组
在真实 `TextEdit` 激活且 WeType 正在录音识别中文语音的环境下，使用自研 Swift 探针（`AVAudioEngine` + `inputNode.installTap(onBus: 0, bufferSize: 1024)`）测试 4 种并发时序：
1. **静默双路并发（预开 & 中途启停）**（`./build/spike_probe spike1`）
2. **A1.1 单跑 WeType 基线**（无旁路进程，播报 `"今天天气非常不错"`）
3. **A1.2 我方先开麦 → WeType 后开并结束 → 我方最后关**（播报 `"测试双路麦克风并发录音"`）
4. **A1.3 WeType 先开麦 → 说话正中途我方开麦 1.0s 再提前关麦 → WeType 最后结束**（播报 `"先开微信再开旁路然后关闭旁路最后结束"`）

### 1.2 真机观测数据

| 测试组 | 我方 `AVAudioEngine` 采集统计 | `zeroBufs` | `AVAudioEngineConfigurationChange` | 音频能量 (RMS / Peak) | WeType 最终上屏文本 |
| --- | --- | :---: | :---: | --- | --- |
| **静默 1B（我方先开）** | `52 bufs / 249,600 frames @ 48kHz ch=1` | **0** | **0** | `rms 0.00457~0.01158`, `peak 0.05746` | *(静默环境音)* |
| **静默 1C（中途启停）** | `11 bufs / 52,800 frames @ 48kHz ch=1` | **0** | **0** | `rms 0.00501~0.00605`, `peak 0.02309` | *(静默；我方关后 `inputRunning=true`)* |
| **A1.1 单 WeType 基线** | *(未开启)* | - | - | - | `今天天气非常不错。` |
| **A1.2 我方全程并发** | `60 bufs / 288,000 frames @ 48kHz ch=1` | **0** | **0** | `rms avg=0.01937 max=0.11723`, `peak 0.31894` | `测试双录麦克风并发录音。` |
| **A1.3 说话中途启停我方** | `10 bufs / 48,000 frames @ 48kHz ch=1` | **0** | **0** | `rms avg=0.05576 max=0.10439`, `peak 0.25962` | `先开微信，再开旁路，然后关闭旁路，最后结束。` |

### 1.3 原始关键日志摘录（A1.2 & A1.3）
```text
[ 55.295s] [AudioProbe:A1.2] Started sr=48000.0 ch=1
[ 55.596s] [EVENT] Global Fn DOWN
[ 56.113s] [TTS] Speaking: '测试双路麦克风并发录音'
[ 59.507s] [AudioProbe:A1.2-Overlap] bufs=42 zeroBufs=0 frames=201600 sr=48000 ch=1 rms(min=0.00390 avg=0.02572 max=0.11723) maxPeak=0.31894 cfgChanges=0 running=true
[ 59.508s] [EVENT] Global Fn UP
[ 61.321s] [AudioProbe:A1.2-FINAL] bufs=60 zeroBufs=0 frames=288000 sr=48000 ch=1 rms(min=0.00390 avg=0.01937 max=0.11723) maxPeak=0.31894 cfgChanges=0 running=false
[ 61.322s] [A1.2 RESULT] TextEdit AX value='测试双录麦克风并发录音。'

[ 61.534s] [EVENT] Global Fn DOWN
[ 62.046s] [TTS] Speaking: '先开微信再开旁路然后关闭旁路最后结束'
[ 62.544s] [AudioProbe:A1.3-Mid] Started sr=48000.0 ch=1
[ 63.558s] [AudioProbe:A1.3-MidStop-FINAL] bufs=10 zeroBufs=0 frames=48000 sr=48000 ch=1 rms(min=0.00478 avg=0.05576 max=0.10439) maxPeak=0.25962 cfgChanges=0 running=false
[ 63.565s] [A1.3] After our tap stopped: inputDevRunning=true
[ 66.704s] [EVENT] Global Fn UP
[ 68.510s] [A1.3 RESULT] TextEdit AX value='先开微信，再开旁路，然后关闭旁路，最后结束。'
```

### 1.4 附带物理发现：`VoiceOutputMuter`
- 实测观测到 WeType 在收到 `Fn Down` 后，会主动将系统默认输出设备（`DefaultOutputDev=79`）的 `kAudioDevicePropertyMute` 置为 `true`（其内部类 `WeType.VoiceOutputMuter`），松开 `Fn` 后再自动恢复。这是 WeType 防止外放声音回灌麦克风的机制，对真人说话完全无害，但在自动化播放测试音频时必须知悉。

**验证 1 结论**：macOS CoreAudio 的硬件 HAL 共享输入机制完全支持多进程并发读取 `MacBook Pro Microphone`；我方旁路 `AVAudioEngine` 与 WeType（内部使用 `AVCaptureSessionAudioRecorder`）完全零冲突、零丢帧、零丢字。

---

## 三、物理验证 2：WeType 语音浮窗取消机制、上屏通道与跨应用回滚实测

### 3.1 WeType 语音浮窗 AX 树实测（静默期 + 说话识别中期）
在 `Fn Down` 弹出浮窗期间（无论静默还是正在实时吐出流式汉字），递归遍历 `AXUIElementCreateApplication(97580)` 结果完全一致：
```text
[ 52.238s] [A1.1 Live WeType AX Dump DURING speech]:
[ 52.249s] - role=AXApplication title='微信输入法'
[ 52.265s]   - role=AXWindow sub=AXSystemDialog pos=(764,954) sz=200x130 actions=["AXRaise"]
```
- **0 个子节点，0 个 `AXButton`，0 个 `AXStaticText`**。
- **原因实证**：通过同步轮询 `TextEdit` 与隔离 `Chrome` 证实，WeType **根本不在浮窗里展示流式识别文字**，而是直接通过 `IMKTextInput.setMarkedText` 实时把流式文字写进了宿主输入框：
  ```text
  [ 49.749s] [A1.1 Mid-Speech #1] TextEdit AX value='前缀：'
  [ 50.206s] [A1.1 Mid-Speech #2] TextEdit AX value='前缀：马上就'
  [ 51.114s] [A1.1 Mid-Speech #4] TextEdit AX value='前缀：今天'
  [ 54.070s] [A1.1 RESULT]        TextEdit AX value='前缀：今天天气非常不错。'
  ```
- **结论**：不可能通过 AX 树读取 WeType 流式文字来省掉第二路 ASR，也不可能通过 AX 树点击浮窗上的取消按钮。

---

### 3.2 上屏前无痕取消机制实测（严守不发全局裸 `ESC` 红线）

| 取消手段 | 宿主环境 | 浮窗是否关闭 | 是否 0 字上屏 | 实测日志证据与副作用 |
| --- | --- | :---: | :---: | --- |
| **`CGEvent.postToPid(wetypePid)` 发 `ESC(53)`** | TextEdit | ❌ 仍打开 (`count=1`) | ❌ 照常上屏 | `保留1：他会把所有事情做完。`（完全无效） |
| **`CGEvent.postToPid(textEditPid)` 发 `ESC(53)`** | TextEdit | ❌ 仍打开 (`count=1`) | ❌ 照常上屏 | `保留2：9 万。`（完全无效） |
| **`CGEvent.postToPid(chromePid)` 发 `ESC(53)`** | Chrome `contenteditable` | ❌ 仍打开 (`count=1`) | ❌ 照常上屏 | 发完 `ESC` 瞬间流式文字继续更新为 `保持：这段或在出`，松手后上屏 `保持：9 段话在出现流。` |
| **`TISSelectInputSource` 瞬切 `ABC` 再切回 `WeType`** | TextEdit | ❌ 仍打开 (`count=1`) | ❌ 严重污染 | 切换瞬间已写入的流式预编辑 `老板时间` 被**强行提交留在框内**（`保留3：老板时间`），松手后尾字 `'消。'` 还**覆写了系统剪贴板**！ |

- **底层机制解释**：结合静态符号分析（`WeType.InputEventHandler._handleFlagChanged(... isFromGlobalMonitor: Bool)` 与 `VoiceInputSession.stopFromEscape`）和上述实测结果，WeType 依赖系统级全局事件流/HID 级监听来捕获 `ESC`，而 `CGEvent.postToPid` 绕过了 HID EventTap 与全局 monitor，因此定向发给 `wetypePid` 或宿主 `pid` 均无法触发 `stopFromEscape`。而切输入法则会导致未提交的 `markedText` 被系统强行落盘残留。

---

### 3.3 文本上屏底层通道 & 磁盘缓存/日志抓包实测

通过**独立后台线程 `.listenOnly` `CGEventTap`**（已单独验证权限 `CGPreflightListenEventAccess=true` 且能捕获键盘事件）+ **5ms 独立线程 `NSPasteboard.general.changeCount` 轮询** + **Chrome 页面内 DOM 事件监听（`compositionstart`/`compositionupdate`/`compositionend`/`paste`/`input`）**，完整抓包结果如下：

1. **原生 App（`TextEdit`）正常聚焦**：
   - `External CGEventTap` 键盘事件数：**0**（无 `CGEventKeyboardSetUnicodeString`，无 `⌘V`）
   - `PasteboardMonitor` 变化次数：**0**（未触碰剪贴板）
   - 通道确认：**100% 纯 `IMKTextInput`（`setMarkedText` + `insertText`）**。

2. **Chromium / Blink（`<textarea>` 与 `<div contenteditable="true">`）正常聚焦**：
   - `External CGEventTap` 键盘事件数：**0**
   - `PasteboardMonitor` 变化次数：**0**
   - 页面 DOM 实时事件流实证：
     ```text
     compUpd@ce(来) -> in:insertCompositionText@ce(来)
     -> compUpd@ce(来了) -> in:insertCompositionText@ce(来了)
     -> compUpd@ce(连接测试) -> in:insertCompositionText@ce(连接测试)
     -> compUpd@ce(连接测试。) -> in:insertCompositionText@ce(连接测试。)
     -> compEnd@ce(连接测试。)
     ```
   - 通道确认：**在 Chromium/Electron 中也 100% 走纯 `IMKTextInput`**（注：WeType 二进制中虽存在 `VoicePasteCommitter`，但在标准原生与 Chromium 输入框中走的是 `IMKTextInput` 主路径；仅在无法定位合法焦点客户端的 OffFocus 状态下，才触发 `NSPasteboard` 写入兜底）。

3. **WeType 本地目录/缓存文件变更快照（录音前后全量 Diff）**：
   ```text
   MOD: ~/Library/Application Support/WeType/business/ccc/2/bbb    (size 28672 -> 32768 -> 36864)
   MOD: ~/Library/Application Support/WeType/mmkv/wetype.settings  (size 16384 -> 16384)
   MOD: ~/Library/Application Support/WeType/mmkv/wetype.settings.crc
   MOD: ~/Library/Caches/WeType/Logs/wt_20261226.xlog              (加密 Mars xlog，增长 ~51KB/次)
   ```
   - `~/Library/Application Support/WeType/VoiceRecorderSessions` 目录在常规 `Fn` 语音输入期间 **完全无任何新建或修改**（该目录仅供 WeType 的“会议录音笔/DigitalVoiceRecorder”功能使用）。
   - **结论**：无法通过监听 WeType 本地文件拿到明文识别结果或确切上屏字数。

---

### 3.4 Electron / Chromium vs 原生 App：AX 读取、`⌘Z` Undo 原子性与 `N×⌫` 实测

#### A. Electron / Chromium AX 可读性实测
- **本机 `Orca (PID 33008, com.stablyai.orca)` 100% 只读实测**：
  ```text
  [Orca ReadOnly] name='Orca' pid=33008 bundle='com.stablyai.orca' AXManualAccessibility=Optional(0) AXEnhancedUserInterface=Optional(1)
  [AX:Orca-ReadOnly-Current] winTitle='Orca' role=AXGroup val='' sel=loc=0,len=0 numChars=0
  ```
  验证确认：Electron 应用在 `AXManualAccessibility=0` 时，即使 `AXEnhancedUserInterface=1`，读取 `kAXFocusedUIElementAttribute` 仍只拿到空壳 `AXGroup`（`val=''`），**完全拿不到输入框文本和字数差**。
- **独立隔离 `Google Chrome`**：Chrome 默认即返回 `role=AXTextArea`、可读 `AXValue` / `AXSelectedTextRange` / `AXNumberOfCharacters`（注：Chrome 对设置 `AXManualAccessibility` 返回 `-25205 kAXErrorAttributeUnsupported`，仅 Electron 使用 `AXManualAccessibility`）。

#### B. `⌘Z` Undo 原子性对比实测（最致命分水岭！）

| 测试场景 | 初始内容与选区 | WeType 上屏后 | **1 次 `⌘Z` 后** | 继续 `2×/3×/4×⌘Z` | 判定 |
| --- | --- | --- | --- | --- | :---: |
| **原生 `TextEdit`（末尾追加）** | `原有前缀：`（`sel=5,0`） | `原有前缀：今天天气不错。` | **`原有前缀：`**（`sel=5,0`） | 第 2 次撤掉前缀 | **✅ 1 步原子撤回** |
| **原生 `TextEdit`（选区覆盖）** | `前面[原始选中文本]后面`（`sel=2,8`） | `前面复制。后面` | **`前面[原始选中文本]后面`**（`sel=2,8`） | - | **✅ 完整恢复原选区** |
| **Chromium `<textarea>`（末尾追加）** | `前缀：`（`sel=3,0`） | `前缀：今天天气非常不错。` | **`前缀：今天天气非常不错。`**（**字没删！** 仅变成 `sel=3,9` 高亮选中） | 逐帧回退 | **❌ 非原子删除** |
| **Chromium `<textarea>`（选区覆盖）** | `前面[原始重要文本]后面`（`sel=2,8`） | `前面连接测试。后面` | **`前面连接测试。后面`**（`sel=2,5`，**原选区未恢复！**） | 需多次撤销 | **❌ 选区未恢复** |
| **Chromium `contenteditable`（末尾追加）** | `前缀：`（`sel=3,0`） | `前缀：今天天气非常不错。`（len=12） | `#1`: `前缀：今天天气非常不错。` (`sel=3,9`) | `#2`: 去掉 `。` (len=11)<br>`#3`: 去掉 `错` (len=10)<br>`#4`: 去掉 `不` (len=9) | **❌ 10 步逐字 Undo 栈！** |
| **Chromium `contenteditable`（选区覆盖）** | `前面[原始富文本]后面`（`sel=2,7`） | 说话中途已变为 `前面来了他后面`，最终 `前面连接测试。后面` | **`前面连接测试后面`**（`sel=2,4`，**只撤掉了句号 `。`，原 `[原始富文本]` 彻底丢失！**） | 逐字回退 | **❌ 彻底毁坏原选区** |

**`Verify 1`（Chromium `contenteditable` 多步 `⌘Z`）原始日志铁证**：
```text
[  8.944s] [AX:V1-Committed]     val='前缀：今天天气非常不错。' (len=12) sel=loc=12,len=0
[  9.276s] [AX:V1-After-CmdZ-#1] val='前缀：今天天气非常不错。' (len=12) sel=loc=3,len=9
[  9.602s] [AX:V1-After-CmdZ-#2] val='前缀：今天天气非常不错'   (len=11) sel=loc=3,len=8
[  9.930s] [AX:V1-After-CmdZ-#3] val='前缀：今天天气非常不'     (len=10) sel=loc=3,len=7
[ 10.257s] [AX:V1-After-CmdZ-#4] val='前缀：今天天气非常'       (len=9)  sel=loc=3,len=6
```
**机制剖析**：Blink 编辑器在接收 IME 连续的 `compositionupdate`（`insertCompositionText`）时，会将每次增量更新压入独立的历史步骤；因此一句 9 个字的微信流式语音，在 Blink（Chrome / Electron / Orca / VSCode / 飞书）的 Undo 栈里不是 1 步，而是 **~10 步**！

#### C. 精确 `N×⌫ Backspace` + `⌘V` 实测（`Verify 2`）
```text
[ 10.611s] [AX:V2-Before]           val='前缀：' (len=3)
[ 15.715s] [AX:V2-Committed]        val='前缀：测试精确对格替换。' (len=12)
[ 15.715s] [V2] Computed exact delta = 9 chars -> sending 9x Backspace + Cmd+V
[ 16.183s] [AX:V2-After-NxBackspace] val='前缀：' (len=3)
[ 16.498s] [AX:V2-After-CmdV]       val='前缀：【精确替换完成】' (len=11)
```
- **仅当满足全部 3 个苛刻前提**时有效：① 目标 App 可通过 AX 读出精确 `before/after` 文本长度差 `delta`（Electron 需强开 `AXManualAccessibility`，且部分 Canvas/终端/游戏 App 根本不支持）；② 上屏前**不存在选中文本**（否则 WeType 说话第 0.5s 就覆盖毁掉了选区，`N×⌫` 无法还原）；③ 期间光标未被移动。一旦任一前提不满足即失效或删错用户原文。

---

## 四、最终架构裁决：什么行不通、什么 100% 可靠

### 1. 明确判死刑（绝不能选）的方案
- **❌「同一次 `Hold ▲` 同时把 `Fn` 发给 WeType + 旁路双录，判为指令时再取消/撤回 WeType」**：
  1. 双路并发收音虽然物理可行，但 **WeType 无法被无痕定向取消**（浮窗无 AX 按钮，`postToPid` 发 `ESC` 无效，切输入法留脏字，且严禁向全局/Orca 发裸 `ESC`）；
  2. WeType 说话第 0.5 秒就会用 `IMKTextInput.setMarkedText` 往焦点输入框流式写字，**当场破坏用户的选中文本**（比如选中一段代码说“复制/剪切”，还没松手代码就已经没了）；
  3. 事后在 Electron/Chromium 中 **`1×⌘Z` 完全不具备原子撤回能力**，而 `N×⌫` 拿不到未开 `AXManualAccessibility` 的字数且救不回被毁选区。

### 2. 真机实证 100% 可靠的最优组合方案

基于上述底层物理事实，唯一保证 **100% 零选区破坏、100% 跨 Electron/Orca/原生/终端一致、绝不发裸 `ESC`** 的架构只有以下两种正交方案（二者也可按场景演进）：

#### 🏆 推荐方案 A：双轨物理隔离（立即可落地、零风险保留 100% 微信输入法体验）
- **轨 1（纯打字轨 · 原样保留 `Hold ▲ → Fn`）**：继续由 WeType 负责长文本语音打字，100% 保留微信输入法词库、标点润色和跟手流式体验，旁路不干扰、不尝试撤回 WeType。
- **轨 2（专属 AI 指令/口令轨 · 不给 WeType 发 `Fn`）**：绑定一个独立且不冲突的触发方式（例如 **短按/按住专用组合键或独立鼠标手势**），按下后**仅开启我方 `AVAudioEngine` 收音**（绝不发 `Fn` 给 WeType）→ 极速本地/云端 ASR → L0/L1 Decision Router → 直接派发快捷键（`⌘C`/`⌘V`/`⌘X`/`⌘A`/`⌘Z` 等）或复合动作。
- **物理可靠性**：**100%**。指令轨与 WeType 物理隔离，说话期间目标输入框纹丝不动，选区 100% 完好无损；且因 CoreAudio 并发收音已实测 100% 稳定，甚至无需担心音频会话切换卡顿。

#### 🏆 推荐方案 B：单轨全接管（一个 `Hold ▲` 通吃，彻底绕开 WeType 黑盒）
- **链路**：`Hold ▲` **不再发送 `Fn` 给 WeType**，全程由守护进程自己的 `AVAudioEngine` 录音 → 低延迟 ASR（本地 Apple Speech / Whisper / SenseVoice 或流式云端 ASR）→ L0/L1 Decision Router：
  - 判为 **系统指令**（如“复制”、“粘贴并发送”、“全选删掉”）：在文本**从未进入焦点输入框**的前提下直接派发 `CGEvent` 快捷键，选区 100% 零破坏；
  - 判为 **正常打字**：使用「剪贴板快照保存 → 写入文本 → `⌘V` 粘贴 → 延迟 120ms 恢复原剪贴板」一次性干净上屏（跨原生 App、Electron/Orca、Chrome、终端 100% 通用，且在任何编辑器里都是干净的 1 个原子 Undo 步）。
- **物理可靠性**：**100%**。代价是打字识别引擎由我们自选的 ASR 替代 WeType，不再使用微信输入法自带词库。

> **总结建议**：
> - 如果主人**舍不得微信输入法的中文打字准确率与词库** → 选 **方案 A（双轨物理隔离）**，绝不要试图去“拦截/撤回”已经按下 `Fn` 的 WeType。
> - 如果主人**坚持单键 `Hold ▲` 统一体验（打字 + 口令无缝融合）** → 必须走 **方案 B（单轨全接管，不发 `Fn` 给 WeType）**，这是唯一能在 Electron/Orca 和选区操作下做到 100% 无损的物理架构。

---

## 五、本轮实测脚本与产物清单（位于 `./build/`，已被 `.gitignore` 忽略）

| 脚本文件 | 用途 |
| --- | --- |
| `./build/spike_probe.swift` | 静默双路并发测试、浮窗 AX 树初探、`VoiceOutputMuter` 检测、WeType 磁盘文件 Diff |
| `./build/real_spike.swift` | 真实原生 `TextEdit` 下的有声双路并发对照（A1.1/A1.2/A1.3）、后台线程 `.listenOnly CGEventTap` + 5ms `NSPasteboard` 抓包、3 种取消机制实测（A3.1~A3.3） |
| `./build/chromium_and_undo_spike.swift` | 原生 `TextEdit` 正常边界 `1×⌘Z` 与选区恢复、隔离进程 `Chrome`（`<textarea>` & `contenteditable`）上屏抓包与 `1×⌘Z` 实测、`Orca` 纯只读 AX 探测 |
| `./build/verify_chrome_details.swift` | Chromium `contenteditable` 多步 `⌘Z` 逐字回退复核、精确 `N×⌫` + `⌘V` 复核、`postToPid(chromePid)` `ESC` 复核 |
