import { Canvas, Scroll, Text, token, View } from "nsh";
import {
  config,
  health,
  keyState,
  resetMouseConfig,
  updateMouseConfig,
} from "../store";
import { UiButton } from "../ui/Button";
import { HorizontalSlider, ToggleSwitch } from "../ui/Field";
import { UiIcon } from "../ui/Icon";
import { Badge, Card, Divider, SectionHeader, StatusDot } from "../ui/Surface";

function ErgoM575Schematic() {
  const ks = () => keyState();
  const cfg = () => config();

  return (
    <View class="items-center justify-center py-2">
      <Canvas
        style={{ width: 290, height: 340 }}
        accessibilityElementsHidden={true}
        draw={(cx, size) => {
          const w = size.width || 290;
          const h = size.height || 340;
          cx.clearRect(0, 0, w, h);

          const shell = token("hardware-shell");
          const pad = token("hardware-pad");
          const border = token("border");
          const fg = token("foreground");
          const muted = token("muted-foreground");
          const signal = token("signal");
          const verified = token("verified");
          const warning = token("warning");

          const upActive = ks().upPressed;
          const downActive = ks().downPressed;
          const chordActive = ks().chordActive;

          // Sculpted ERGO M575 ergonomic body outline
          cx.save();
          cx.fillStyle = shell;
          cx.strokeStyle = border;
          cx.lineWidth = 2;
          cx.beginPath();
          cx.moveTo(118, 24);
          cx.bezierCurveTo(185, 18, 242, 62, 248, 152);
          cx.bezierCurveTo(254, 248, 218, 318, 148, 320);
          cx.bezierCurveTo(86, 320, 48, 268, 46, 198);
          cx.bezierCurveTo(44, 134, 62, 32, 118, 24);
          cx.closePath();
          cx.fill();
          cx.stroke();

          // Left-click & Right-click split seam
          cx.strokeStyle = border;
          cx.lineWidth = 1.4;
          cx.beginPath();
          cx.moveTo(156, 26);
          cx.lineTo(156, 132);
          cx.stroke();

          // Thumb Trackball (iconic blue-accented ergonomic sphere on left side)
          cx.beginPath();
          cx.arc(82, 182, 42, 0, Math.PI * 2);
          cx.fillStyle = pad;
          cx.fill();
          cx.lineWidth = 2.5;
          cx.strokeStyle = signal;
          cx.stroke();

          // Subtle inner trackball highlight ring
          cx.beginPath();
          cx.arc(76, 174, 24, 0, Math.PI * 2);
          cx.lineWidth = 1;
          cx.strokeStyle = border;
          cx.stroke();

          // Scroll Wheel (Middle Click = 100% passthrough)
          cx.fillStyle = verified;
          cx.beginPath();
          cx.roundRect(146, 58, 20, 52, 9);
          cx.fill();

          // ▲ Upper Side Button (btn 4, left edge of left-click)
          cx.fillStyle = chordActive ? warning : upActive ? signal : pad;
          cx.strokeStyle = chordActive ? warning : upActive ? signal : fg;
          cx.lineWidth = upActive || chordActive ? 2.5 : 1.5;
          cx.beginPath();
          cx.roundRect(78, 52, 26, 34, 6);
          cx.fill();
          cx.stroke();

          // ▼ Lower Side Button (btn 3)
          cx.fillStyle = chordActive ? warning : downActive ? signal : pad;
          cx.strokeStyle = chordActive ? warning : downActive ? signal : fg;
          cx.lineWidth = downActive || chordActive ? 2.5 : 1.5;
          cx.beginPath();
          cx.roundRect(72, 92, 26, 34, 6);
          cx.fill();
          cx.stroke();

          // Callout guide lines
          cx.strokeStyle = muted;
          cx.lineWidth = 1;
          cx.beginPath();
          // Up button callout
          cx.moveTo(78, 69);
          cx.lineTo(26, 69);
          // Down button callout
          cx.moveTo(72, 109);
          cx.lineTo(26, 109);
          // Wheel callout
          cx.moveTo(166, 84);
          cx.lineTo(264, 84);
          cx.stroke();

          // Small marker dots
          cx.fillStyle = upActive ? signal : fg;
          cx.beginPath();
          cx.arc(26, 69, 3, 0, Math.PI * 2);
          cx.fill();

          cx.fillStyle = downActive ? signal : fg;
          cx.beginPath();
          cx.arc(26, 109, 3, 0, Math.PI * 2);
          cx.fill();

          cx.fillStyle = verified;
          cx.beginPath();
          cx.arc(264, 84, 3, 0, Math.PI * 2);
          cx.fill();

          // Label markings inside buttons (vector chevrons)
          cx.strokeStyle = upActive || chordActive ? token("hardware-pad-active-fg") : fg;
          cx.lineWidth = 2;
          cx.beginPath();
          cx.moveTo(86, 72);
          cx.lineTo(91, 65);
          cx.lineTo(96, 72);
          cx.stroke();

          cx.strokeStyle = downActive || chordActive ? token("hardware-pad-active-fg") : fg;
          cx.beginPath();
          cx.moveTo(80, 106);
          cx.lineTo(85, 113);
          cx.lineTo(90, 106);
          cx.stroke();

          // Palm rest badge dot
          cx.fillStyle = cfg().mouse.swapButtons ? warning : muted;
          cx.beginPath();
          cx.arc(154, 252, 4, 0, Math.PI * 2);
          cx.fill();

          cx.restore();
        }}
      />
    </View>
  );
}

function ThresholdSliderCard(props: {
  title: string;
  keyBadge: string;
  tapAction: string;
  holdAction: string;
  valueMs: number;
  minMs: number;
  maxMs: number;
  stepMs: number;
  testID: string;
  onChange: (ms: number) => void;
}) {
  return (
    <Card class="p-3.5 gap-2.5">
      <View class="flex-row items-center justify-between gap-2">
        <View class="flex-row items-center gap-2">
          <Badge label={props.keyBadge} tone="signal" mono />
          <Text class="text-xs font-semibold text-foreground">{props.title}</Text>
        </View>
        <Badge label={`${props.valueMs} ms`} tone="neutral" mono />
      </View>

      <View class="flex-row gap-2">
        <View class="flex-1 rounded-md bg-muted border border-border px-2.5 py-1.5">
          <Text class="text-[10px] text-muted-foreground">轻点 (&lt; {props.valueMs}ms)</Text>
          <Text class="text-xs font-medium text-foreground">{props.tapAction}</Text>
        </View>
        <View class="flex-1 rounded-md bg-muted border border-border px-2.5 py-1.5">
          <Text class="text-[10px] text-muted-foreground">按住 (≥ {props.valueMs}ms)</Text>
          <Text class="text-xs font-medium text-foreground">{props.holdAction}</Text>
        </View>
      </View>

      <View class="gap-0.5">
        <HorizontalSlider
          testID={props.testID}
          accessibilityLabel={`${props.title} 判定阈值`}
          value={props.valueMs}
          min={props.minMs}
          max={props.maxMs}
          step={props.stepMs}
          onChange={(v) => props.onChange(Math.round(v))}
        />
        <View class="flex-row justify-between">
          <Text class="text-[10px] font-mono text-muted-foreground">{props.minMs} ms</Text>
          <Text class="text-[10px] font-mono text-muted-foreground">{props.maxMs} ms</Text>
        </View>
      </View>
    </Card>
  );
}

export function ButtonMatrixTab() {
  const cfg = () => config();
  const h = () => health();
  const m575 = () => h()?.devices.find((d) => d.isM575) ?? h()?.devices[0] ?? null;

  return (
    <Scroll class="flex-1 min-h-0">
      <View class="p-4 flex-row gap-4">
        {/* Left Column: ERGO M575 Top-Down Interactive Visual + Read-Only Hardware Panel */}
        <View class="w-[360px] shrink-0 gap-3.5">
          <Card testID="m575-visual-card" class="p-4 gap-3">
            <SectionHeader
              title="ERGO M575 俯视键位图"
              subtitle="按压鼠标实体按键可实时联动高亮对应位置"
            />
            <ErgoM575Schematic />

            <View class="gap-1.5">
              <View class="flex-row items-center justify-between px-2.5 py-1.5 rounded-lg bg-muted border border-border">
                <View class="flex-row items-center gap-1.5">
                  <StatusDot tone="signal" />
                  <Text class="text-xs text-foreground">▲ 上侧键 (btn 4)</Text>
                </View>
                <Text class="text-[11px] font-mono text-muted-foreground">Enter / Hold Fn</Text>
              </View>
              <View class="flex-row items-center justify-between px-2.5 py-1.5 rounded-lg bg-muted border border-border">
                <View class="flex-row items-center gap-1.5">
                  <StatusDot tone="signal" />
                  <Text class="text-xs text-foreground">▼ 下侧键 (btn 3)</Text>
                </View>
                <Text class="text-[11px] font-mono text-muted-foreground">Delete / Auto-Del</Text>
              </View>
              <View class="flex-row items-center justify-between px-2.5 py-1.5 rounded-lg bg-verified-bg border border-verified-border">
                <View class="flex-row items-center gap-1.5">
                  <UiIcon name="lock" size={13} tone="verified" />
                  <Text class="text-xs font-medium text-verified">滚轮中键 (btn 2)</Text>
                </View>
                <Text class="text-[11px] font-mono font-semibold text-verified">100% 原生直通</Text>
              </View>
            </View>
          </Card>

          {/* Strictly Read-Only Hardware Spec Panel */}
          <Card testID="hardware-readonly-card" class="p-4 gap-2.5">
            <SectionHeader
              title="蓝牙 / HID 设备信息（只读）"
              subtitle="仅从 macOS IORegistry 被动读取，绝不写入硬件 DPI"
              right={<Badge label="DPI 只读保护" tone="verified" />}
            />

            <If
              when={Boolean(m575())}
              else={
                <View class="rounded-lg bg-muted border border-border p-3">
                  <Text class="text-xs text-muted-foreground">
                    未检测到外置蓝牙鼠标，当前仍支持键盘 Fn 键位与沙盒调试。
                  </Text>
                </View>
              }
            >
              {() => {
                const dev = () => m575()!;
                return (
                  <View class="gap-1.5 rounded-lg bg-muted border border-border p-3">
                    <View class="flex-row justify-between">
                      <Text class="text-xs text-muted-foreground">设备型号</Text>
                      <Text class="text-xs font-semibold text-foreground">{dev().product}</Text>
                    </View>
                    <View class="flex-row justify-between">
                      <Text class="text-xs text-muted-foreground">厂商 / VID:PID</Text>
                      <Text class="text-xs font-mono text-foreground">
                        {dev().manufacturer} · {dev().vendorIdHex}:{dev().productIdHex}
                      </Text>
                    </View>
                    <View class="flex-row justify-between">
                      <Text class="text-xs text-muted-foreground">连接通道</Text>
                      <Text class="text-xs font-mono text-foreground">{dev().transport}</Text>
                    </View>
                    <If when={dev().batteryPercent != null}>
                      <View class="flex-row justify-between">
                        <Text class="text-xs text-muted-foreground">电池电量</Text>
                        <Text class="text-xs font-mono text-verified">{dev().batteryPercent}%</Text>
                      </View>
                    </If>
                  </View>
                );
              }}
            </If>
          </Card>
        </View>

        {/* Right Column: Interactive Threshold Matrix & Persistence */}
        <View class="flex-1 min-w-0 gap-3.5">
          <Card class="p-4 gap-2">
            <SectionHeader
              title="按键手势与时间阈值矩阵"
              subtitle="所有调整实时生效并自动持久化至 ~/.config/voice-mouse/config.json"
              right={
                <UiButton
                  testID="reset-mouse-defaults-btn"
                  label="恢复推荐阈值"
                  icon="refresh"
                  size="xs"
                  variant="outline"
                  onPress={() => resetMouseConfig()}
                />
              }
            />
          </Card>

          <ThresholdSliderCard
            testID="slider-up-hold-fn"
            title="▲ 上侧键（前进键 · 语音主触发）"
            keyBadge="BTN 4"
            tapAction="发送回车 Enter (↵)"
            holdAction="按住触发 Fn 语音输入 & 副驾驶监听"
            valueMs={cfg().mouse.upHoldFnMs}
            minMs={120}
            maxMs={350}
            stepMs={5}
            onChange={(ms) => updateMouseConfig({ upHoldFnMs: ms })}
          />

          <ThresholdSliderCard
            testID="slider-down-hold-del"
            title="▼ 下侧键（后退键 · 智能退格）"
            keyBadge="BTN 3"
            tapAction="单次退格 Delete (⌫)"
            holdAction={`连续快速退格（每 ${cfg().mouse.deleteRepeatMs}ms 删一字）`}
            valueMs={cfg().mouse.downHoldDeleteMs}
            minMs={150}
            maxMs={400}
            stepMs={5}
            onChange={(ms) => updateMouseConfig({ downHoldDeleteMs: ms })}
          />

          <ThresholdSliderCard
            testID="slider-chord-hold-esc"
            title="▲ + ▼ 双键骑缝（同时按住）"
            keyBadge="CHORD"
            tapAction="触发截图快捷键 F1"
            holdAction="触发取消 / 返回 ESC"
            valueMs={cfg().mouse.chordHoldEscMs}
            minMs={150}
            maxMs={450}
            stepMs={5}
            onChange={(ms) => updateMouseConfig({ chordHoldEscMs: ms })}
          />

          {/* Delete Repeat Interval + Swap Buttons + Middle Click Iron Rule */}
          <Card class="p-3.5 gap-3">
            <View class="flex-row items-center justify-between gap-3">
              <View class="flex-1 gap-0.5">
                <Text class="text-xs font-semibold text-foreground">连删重复间隔 (Delete Repeat)</Text>
                <Text class="text-[11px] text-muted-foreground">
                  按住 ▼ 进入连删模式后的退格速率，默认 45 ms（约 22 字/秒）
                </Text>
              </View>
              <Badge label={`${cfg().mouse.deleteRepeatMs} ms`} tone="neutral" mono />
            </View>
            <HorizontalSlider
              testID="slider-delete-repeat"
              accessibilityLabel="连删重复间隔"
              value={cfg().mouse.deleteRepeatMs}
              min={25}
              max={100}
              step={5}
              onChange={(ms) => updateMouseConfig({ deleteRepeatMs: Math.round(ms) })}
            />

            <Divider />

            <View class="flex-row items-center justify-between gap-3">
              <View class="flex-1 gap-0.5">
                <Text class="text-xs font-semibold text-foreground">交换 ▲ / ▼ 上下侧键映射</Text>
                <Text class="text-[11px] text-muted-foreground">
                  若更习惯用下方侧键触发语音、上方侧键执行删除，可开启此项
                </Text>
              </View>
              <ToggleSwitch
                testID="swap-buttons-switch"
                accessibilityLabel="交换上下侧键"
                checked={cfg().mouse.swapButtons}
                onChange={(checked) => updateMouseConfig({ swapButtons: checked })}
              />
            </View>

            <Divider />

            <View class="flex-row items-center justify-between gap-3">
              <View class="flex-1 gap-0.5">
                <View class="flex-row items-center gap-1.5">
                  <UiIcon name="shield" size={14} tone="verified" />
                  <Text class="text-xs font-semibold text-foreground">
                    滚轮中键 (buttonNumber == 2) 零延迟直通铁律
                  </Text>
                </View>
                <Text class="text-[11px] text-muted-foreground">
                  事件回调最外层原样放行，确保 Unity / Blender / 浏览器中键拖拽与旋转 100% 零干扰
                </Text>
              </View>
              <Badge label="已锁定直通" tone="verified" />
            </View>
          </Card>
        </View>
      </View>
    </Scroll>
  );
}
