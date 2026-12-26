# voice-mouse 仓库开发红线

1. **严禁中断线上鼠标守护进程**：
   用户本机正实时依赖 `~/.local/bin/m575-voice-helper` 进行单手语音输入与按键操作。**任何代理在开发、编译、重构或跑单元测试时，严禁 `kill`、停止或覆盖 `~/.local/bin/m575-voice-helper`，也严禁传 `--replace` 直接启动测试版抢占线上锁（`/tmp/m575-voice-helper.lock`）！**
2. **构建与上线严格隔离**：
   - 日常编译验证只允许输出到仓库内 `./build/`（使用 `./scripts/build.sh`）。
   - 仅在用户明确指示「上线 / 切换新版本」时，才允许执行 `./scripts/deploy-live.sh` 进行毫秒级热替换。
3. **中键直通铁律**：
   `CGEvent` `buttonNumber == 2`（滚轮中键）必须在事件回调最外层原样放行，绝不可拦截或引入延迟，确保 Unity / Blender / 浏览器原生中键 100% 零干扰。
