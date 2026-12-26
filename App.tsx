import { cleanup, colorScheme, effect, mount, platform, setColorScheme, Text, View } from "nsh";
import { currentWindow, isAvailable as desktopAvailable, Menu, Window } from "nsh/desktop";
import { ButtonMatrixTab } from "./workbench/screens/ButtonMatrixTab";
import { CommandsAndL1Tab } from "./workbench/screens/CommandsAndL1Tab";
import { StatusHeaderBar } from "./workbench/screens/StatusHeaderBar";
import { TelemetryInspectorTab } from "./workbench/screens/TelemetryInspectorTab";
import { activeTab, connectionError, refreshState, startWorkbenchBridge } from "./workbench/store";
import { UiButton } from "./workbench/ui/Button";
import { UiIcon } from "./workbench/ui/Icon";

function WorkbenchApp() {
  if (desktopAvailable) {
    const win = currentWindow();
    win.set({ title: "VoiceMouse Workbench" });

    effect(() => {
      const dark = colorScheme() === "dark";
      Menu.setApplicationMenu([
        platform.os === "macos" && {
          label: "VoiceMouse Workbench",
          submenu: [
            { role: "about" },
            { type: "separator" },
            { role: "hide" },
            { role: "hideOthers" },
            { role: "showAll" },
            { type: "separator" },
            { role: "quit" },
          ],
        },
        {
          label: "编辑",
          submenu: [
            { role: "undo" },
            { role: "redo" },
            { type: "separator" },
            { role: "cut" },
            { role: "copy" },
            { role: "paste" },
            { role: "selectAll" },
          ],
        },
        {
          label: "视图",
          submenu: [
            {
              label: "实时透视 & 沙盒",
              shortcut: "mod+1",
              checked: activeTab() === "telemetry",
              onSelect: () => activeTab.set("telemetry"),
            },
            {
              label: "键位矩阵 & 阈值",
              shortcut: "mod+2",
              checked: activeTab() === "mouse",
              onSelect: () => activeTab.set("mouse"),
            },
            {
              label: "口令表 & L1 兜底",
              shortcut: "mod+3",
              checked: activeTab() === "commands",
              onSelect: () => activeTab.set("commands"),
            },
            { type: "separator" },
            {
              label: dark ? "切换浅色主题" : "切换深色主题",
              shortcut: "mod+shift+l",
              onSelect: () => setColorScheme(dark ? "light" : "dark"),
            },
          ],
        },
        {
          label: "窗口",
          submenu: [{ role: "minimize" }, { role: "zoom" }, { type: "separator" }, { role: "close" }],
        },
      ]);
    });
  }

  const stopBridge = startWorkbenchBridge();
  cleanup(() => stopBridge());

  return (
    <View testID="workbench-root" class="flex-1 bg-background">
      <StatusHeaderBar />

      <If when={Boolean(connectionError())}>
        <View class="mx-4 mt-3 rounded-lg bg-destructive-bg border border-destructive-border px-3 py-2 flex-row items-center justify-between gap-2">
          <View class="flex-row items-center gap-2 flex-1 min-w-0">
            <UiIcon name="alert" size={15} tone="destructive" />
            <Text class="text-xs text-destructive flex-1" style={{ numberOfLines: 1 }}>
              未连接到本地原生引擎 (127.0.0.1:18765)：{connectionError()} — 请运行 ./scripts/start-nsh.sh 启动后端
            </Text>
          </View>
          <UiButton
            testID="retry-connect-btn"
            label="重试连接"
            icon="refresh"
            size="xs"
            variant="danger"
            onPress={() => void refreshState()}
          />
        </View>
      </If>

      <View class="flex-1 min-h-0">
        <If when={activeTab() === "telemetry"}>
          <TelemetryInspectorTab />
        </If>
        <If when={activeTab() === "mouse"}>
          <ButtonMatrixTab />
        </If>
        <If when={activeTab() === "commands"}>
          <CommandsAndL1Tab />
        </If>
      </View>
    </View>
  );
}

mount(() => (
  <Window id="main" title="VoiceMouse Workbench">
    {WorkbenchApp}
  </Window>
));
