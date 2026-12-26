import { colorScheme, setColorScheme, Text, View } from "nsh";
import {
  activeTab,
  config,
  connected,
  health,
  openSystemSettings,
  refreshState,
  setCopilotEnabled,
  setExecutionMode,
  setHudPillEnabled,
  statusNotice,
} from "../store";
import type { WorkbenchTabId } from "../types";
import { UiButton } from "../ui/Button";
import { ToggleSwitch } from "../ui/Field";
import { UiIcon } from "../ui/Icon";
import { Badge, Divider, StatusDot } from "../ui/Surface";
import { ModeSegmentedControl, WorkbenchTabs, type TabOption } from "../ui/Tabs";

const TAB_OPTIONS: TabOption<WorkbenchTabId>[] = [
  { id: "telemetry", label: "实时透视 & 沙盒", icon: "activity", testID: "tab-telemetry" },
  { id: "mouse", label: "键位矩阵 & 阈值", icon: "mouse", testID: "tab-mouse" },
  { id: "commands", label: "口令表 & L1 兜底", icon: "command", testID: "tab-commands" },
];

function HealthChip(props: {
  label: string;
  detail?: string;
  ok: boolean;
  warn?: boolean;
  testID?: string;
}) {
  const tone = () => (props.ok ? "verified" : props.warn ? "warning" : "destructive");
  const boxClass = () =>
    props.ok
      ? "bg-verified-bg border-verified-border"
      : props.warn
        ? "bg-warning-bg border-warning-border"
        : "bg-destructive-bg border-destructive-border";
  const labelClass = () =>
    props.ok ? "text-verified" : props.warn ? "text-warning" : "text-destructive";

  return (
    <View
      testID={props.testID}
      class={`px-2 py-0.5 rounded-md border flex-row items-center gap-1.5 ${boxClass()}`}
    >
      <StatusDot tone={tone()} />
      <Text class={`text-[11px] font-medium ${labelClass()}`}>{props.label}</Text>
      <If when={Boolean(props.detail)}>
        <Text class="text-[11px] font-mono text-muted-foreground">{props.detail}</Text>
      </If>
    </View>
  );
}

export function StatusHeaderBar() {
  const h = () => health();
  const cfg = () => config();
  const isDark = () => colorScheme() === "dark";

  const m575Label = () => {
    const cur = h();
    if (!cur) return "硬件探测中";
    const m575 = cur.devices.find((d) => d.isM575);
    if (m575) return `${m575.product} (${m575.vendorIdHex}:${m575.productIdHex})`;
    if (cur.devices.length > 0) {
      const first = cur.devices[0];
      return `${first.product} (${first.vendorIdHex}:${first.productIdHex})`;
    }
    return "未检测到蓝牙鼠标";
  };

  const modelDetail = () => {
    const m = h()?.model;
    if (!m) return "137KB";
    const kb = m.fileSizeBytes > 0 ? `${Math.round(m.fileSizeBytes / 1024)}KB` : "137KB";
    return `${kb} · ${m.numCommands}类`;
  };

  const needsPermission = () => {
    const cur = h();
    return Boolean(cur && (!cur.accessibilityGranted || !cur.eventTapActive));
  };

  return (
    <View class="bg-card border-b border-border px-4 py-2.5 gap-2.5">
      {/* Row 1: App Title, Tab Switcher, Legacy Daemon Coexistence Badge, Theme Toggle */}
      <View class="flex-row items-center justify-between gap-3 flex-wrap">
        <View class="flex-row items-center gap-2.5">
          <View class="w-7 h-7 rounded-lg bg-signal-bg border border-signal-border items-center justify-center">
            <UiIcon name="mouse" size={16} tone="signal" />
          </View>
          <View>
            <Text class="text-sm font-semibold text-foreground">VoiceMouse Workbench</Text>
            <Text class="text-[11px] text-muted-foreground">
              ERGO M575 单手语音指令副驾驶 · 原生 Swift VCM1 控制台
            </Text>
          </View>
        </View>

        <WorkbenchTabs
          options={TAB_OPTIONS}
          activeId={activeTab()}
          onSelect={(id) => activeTab.set(id)}
        />

        <View class="flex-row items-center gap-2">
          <If when={Boolean(h()?.legacyDaemonRunning)}>
            <Badge
              label={`基础守护 PID ${h()?.legacyDaemonPid ?? ""} 安全并存`}
              tone="verified"
              mono
            />
          </If>
          <If when={!connected()}>
            <Badge label="Sidecar 离线" tone="destructive" />
          </If>
          <UiButton
            testID="refresh-health-btn"
            label="刷新"
            icon="refresh"
            size="xs"
            variant="outline"
            onPress={() => void refreshState()}
          />
          <UiButton
            testID="theme-toggle-btn"
            label={isDark() ? "浅色" : "深色"}
            icon={isDark() ? "sun" : "moon"}
            size="xs"
            variant="outline"
            onPress={() => setColorScheme(isDark() ? "light" : "dark")}
          />
        </View>
      </View>

      <Divider />

      {/* Row 2: Live Health Status Lights + Master Controls */}
      <View class="flex-row items-center justify-between gap-3 flex-wrap">
        {/* Left: Live Status Lights */}
        <View class="flex-row items-center gap-1.5 flex-wrap flex-1 min-w-0">
          <HealthChip
            testID="health-bluetooth"
            label={m575Label()}
            ok={Boolean(h()?.m575Online || (h()?.devices.length ?? 0) > 0)}
            warn={Boolean(h() && !h()?.m575Online)}
          />
          <HealthChip
            testID="health-ax"
            label="辅助功能 AX"
            ok={Boolean(h()?.accessibilityGranted)}
          />
          <HealthChip
            testID="health-tap"
            label="钩子 CGEventTap"
            ok={Boolean(h()?.eventTapActive)}
          />
          <HealthChip
            testID="health-wetype"
            label={h()?.weTypeRunning ? "微信输入法在线" : h()?.weTypeInstalled ? "微信输入法待唤醒" : "微信输入法未检测"}
            ok={Boolean(h()?.weTypeRunning)}
            warn={Boolean(h()?.weTypeInstalled && !h()?.weTypeRunning)}
          />
          <HealthChip
            testID="health-model"
            label="VCM1 模型"
            detail={modelDetail()}
            ok={Boolean(h()?.model.ready)}
          />

          <If when={needsPermission()}>
            <UiButton
              testID="open-ax-settings-btn"
              label="授权系统设置"
              icon="settings"
              size="xs"
              variant="danger"
              onPress={() => void openSystemSettings("accessibility")}
            />
          </If>
        </View>

        {/* Right: Three Master Controls */}
        <View class="flex-row items-center gap-3 shrink-0">
          <View class="flex-row items-center gap-1.5">
            <Text class="text-xs font-medium text-muted-foreground">
              {cfg().copilotEnabled ? "副驾驶运行中" : "副驾驶已暂停"}
            </Text>
            <ToggleSwitch
              testID="master-copilot-switch"
              accessibilityLabel="副驾驶总开关"
              checked={cfg().copilotEnabled}
              onChange={(checked) => setCopilotEnabled(checked)}
            />
          </View>

          <Divider vertical class="h-5" />

          <ModeSegmentedControl
            mode={cfg().executionMode}
            onChange={(mode) => setExecutionMode(mode)}
          />

          <Divider vertical class="h-5" />

          <View class="flex-row items-center gap-1.5">
            <Text class="text-xs text-muted-foreground">悬浮胶囊</Text>
            <ToggleSwitch
              testID="master-hud-switch"
              accessibilityLabel="底部悬浮胶囊提示开关"
              checked={cfg().enableHudPill}
              onChange={(checked) => setHudPillEnabled(checked)}
            />
          </View>
        </View>
      </View>

      <If when={Boolean(statusNotice())}>
        <View class="px-2.5 py-1 rounded-md bg-signal-bg border border-signal-border flex-row items-center gap-1.5">
          <UiIcon name="sparkles" size={13} tone="signal" />
          <Text class="text-[11px] font-medium text-signal">{statusNotice()}</Text>
        </View>
      </If>
    </View>
  );
}
