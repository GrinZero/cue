# voice-mouse

单手轨迹球 / 多键鼠标 × 语音输入 × AI Decision API 系统控制器（macOS 原生 `CGEventTap` 架构）。

## 当前已上线能力（Phase 1 · ERGO M575 3×2 空间状态机）

仅利用 **Logitech ERGO M575** 左键左上角的 **2 颗侧键**（`▲ Button 5` / `▼ Button 4`），按「空间方向 × 按压时长」无冲突承载 **6 个核心高频动作**，同时保持**滚轮中键（`Button 3`）100% 原生直通**（零干扰 Unity / Blender / 浏览器）：

| 物理触发区 | 轻点 (`Tap`) | 按住 (`Hold`) |
| --- | --- | --- |
| **▲ 上侧键**（`btn=4` · 正向推进） | `< 190ms` → **`Enter ↵`**（确认 / 发送；配 `⇧` 换行） | `≥ 190ms` → **`Hold Fn`**（按住语音输入，松手收麦上屏） |
| **▼ 下侧键**（`btn=3` · 反向回退） | `< 240ms` → **`⌫ Delete`**（退格删单字，高频连点零误触） | `≥ 240ms` → **`高速连删`**（~22 字/秒，松手立停） |
| **▲ + ▼ 骑缝同按**（双键组合） | `< 240ms` → **`F1`**（Snipaste 区域截图） | `≥ 240ms` → **`ESC`**（满 0.24s 当场触发：退出截图 / 关弹窗） |

## 目录结构

- `src/main.swift` — macOS 原生 `CGEventTap` 单文件守护程序（含防重复 `flock`、休眠超时自动重挂、修饰键透传）
- `scripts/build.sh` — 仅编译至本地 `./build/m575-voice-helper`（**绝不触碰线上运行中的进程**）
- `scripts/deploy-live.sh` — 原子替换 `~/.local/bin/m575-voice-helper` 并毫秒级平滑热重载
- `docs/AI_DECISION_RFC.md` — **Phase 2：语音 + AI Decision API 指令路由与输入法兼容架构方案**
- `docs/ergo-m575-blueprint.html` — 3×2 硬件工程键位蓝图（支持中/英切换）
- `docs/ai-decision-architecture.html` — 语音 + AI Decision Router 架构对比图
