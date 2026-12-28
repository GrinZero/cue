import { type Bounds, cleanup, effect, mount, type Point, setColorScheme, type Size, signal } from "nsh";
import { Application, displays, Tray, type TrayClickEvent, Window } from "nsh/desktop";
import { Cue } from "cue-native";
import { HubPanel } from "./src/HubPanel";
import {
  bootRuntime,
  computeIslandSize,
  type PanelView,
  panelView,
  patchConfig,
  previewMissingPermission,
  shouldPinHubWindow,
  snapshot,
  subscribeRuntime,
  toggleMagnifier,
} from "./src/store";
import { ISLAND_HEIGHTS, ISLAND_WIDTH } from "./src/theme";
import { resolveTrayIcon } from "./src/trayIcons";

const GAP = 6;
const DEFAULT_SIZE: Size = { width: ISLAND_WIDTH, height: ISLAND_HEIGHTS.mainIdle };

function atIcon(icon: Bounds | null | undefined, size: Size): Point {
  const allDisplays = displays();
  if (!icon) {
    const primary = allDisplays[0];
    if (!primary) return { x: 1000, y: 34 };
    const area = primary.visibleBounds;
    return {
      x: Math.max(area.origin.x + 8, area.origin.x + area.size.width - size.width - 14),
      y: area.origin.y + 8,
    };
  }
  const inside = (b: Bounds, p: Point) =>
    p.x >= b.origin.x &&
    p.x < b.origin.x + b.size.width &&
    p.y >= b.origin.y &&
    p.y < b.origin.y + b.size.height;
  const display = allDisplays.find((d) => inside(d.bounds, icon.origin)) ?? allDisplays[0];
  if (!display) {
    return { x: icon.origin.x, y: icon.origin.y + icon.size.height + GAP };
  }
  const area = display.visibleBounds;
  const x = icon.origin.x + (icon.size.width - size.width) / 2;
  const y = icon.origin.y + icon.size.height + GAP;
  const clamp = (v: number, min: number, max: number) => Math.min(Math.max(v, min), max);
  return {
    x: clamp(x, area.origin.x + 8, area.origin.x + area.size.width - size.width - 8),
    y: clamp(y, area.origin.y + 4, area.origin.y + area.size.height - size.height - 8),
  };
}

export function CueApp() {
  const hubOpen = signal(false);
  const hubPosition = signal<Point>(atIcon(null, DEFAULT_SIZE));
  const hubActivate = signal(false);

  // Isolated visual preview overrides (active ONLY when CUE_NO_TAP=1 / CUE_TEST_MODE=1; empty in production).
  const overrides = Cue.previewOverrides();
  if (overrides.appearance === "light" || overrides.appearance === "dark") {
    setColorScheme(overrides.appearance);
  }
  if (
    overrides.missingPermission === "accessibility" ||
    overrides.missingPermission === "screen" ||
    overrides.missingPermission === "both"
  ) {
    previewMissingPermission.set(overrides.missingPermission);
  }
  const initialPreviewView =
    overrides.view === "prefs" || overrides.view === "scope" || overrides.view === "diag"
      ? overrides.view
      : "main";

  let lastBlurClosedAt = 0;
  let lastTrayBounds: Bounds | null = null;
  let quitting = false;
  let qaViewOverride: PanelView | null = null;

  const openHubAt = (bounds?: Bounds | null) => {
    if (bounds) lastTrayBounds = bounds;
    const initialView: PanelView = qaViewOverride ?? initialPreviewView;
    panelView.set(initialView);
    const targetSize = computeIslandSize(snapshot(), initialView);
    hubPosition.set(atIcon(bounds ?? lastTrayBounds, targetSize));
    hubActivate.set(false);
    hubOpen.set(true);
  };

  const closeHub = () => {
    hubOpen.set(false);
    hubActivate.set(false);
    panelView.set("main");
    Cue.reportHubOpen(false);
  };

  const toggleHubFromTray = ({ bounds }: TrayClickEvent) => {
    if (bounds) lastTrayBounds = bounds;
    if (hubOpen()) {
      closeHub();
      return;
    }
    if (Date.now() - lastBlurClosedAt < 380) return;
    openHubAt(bounds ?? lastTrayBounds);
  };

  const requestCleanQuit = async () => {
    if (quitting) return;
    quitting = true;
    try {
      await Cue.shutdown();
    } catch {
      // Bounded best-effort native cleanup
    }
    Application.quit();
  };

  // Subscribe to native Swift -> Rust -> TSX events BEFORE starting runtime.
  const unsubscribeEvents = subscribeRuntime({
    onOrbClicked: () => {
      if (hubOpen()) closeHub();
      else openHubAt(lastTrayBounds);
    },
    onHubToggle: () => {
      if (hubOpen()) closeHub();
      else openHubAt(lastTrayBounds);
    },
    onHubClose: () => {
      closeHub();
    },
    onQaState: (appearance, view) => {
      if (appearance === "light" || appearance === "dark" || appearance === "system") {
        setColorScheme(appearance);
      }
      if (view === "main" || view === "prefs" || view === "scope" || view === "diag") {
        qaViewOverride = view;
        panelView.set(view);
      }
    },
  });

  const stopQuitRequest = Application.on("quitRequest", () => {
    void requestCleanQuit();
  });
  const stopQuit = Application.on("quit", () => {
    void Cue.shutdown();
  });

  // Start idempotent single-process native runtime.
  void bootRuntime().then((res) => {
    if (res.alreadyRunning) {
      quitting = true;
      Tray.set(null);
      Application.quit();
    }
  });

  // Keep the frameless popup window cleanly sized to the active Island state (124px / 154px / 218px / prefs).
  let lastBoundsKey = "";
  effect(() => {
    if (!hubOpen()) {
      lastBoundsKey = "";
      return;
    }
    const targetSize = computeIslandSize(snapshot(), panelView());
    const key = `${targetSize.width}x${targetSize.height}`;
    if (key === lastBoundsKey) return;
    lastBoundsKey = key;
    const win = Window.get("hub");
    if (win) {
      win.setBounds({
        origin: atIcon(lastTrayBounds, targetSize),
        size: targetSize,
        animated: true,
      });
    }
  });

  // Minimal Tray context menu (adapts cleanly when Screen Magnification is disabled).
  let lastTrayKey = "";
  effect(() => {
    const s = snapshot();
    if (!s.running) return;
    const magFeatureOn = s.magnifier.featureEnabled;
    const magActive = magFeatureOn && s.magnifier.enabled;
    const tooltip = s.isListening
      ? "Cue · 聆听中"
      : magActive
        ? `Cue · 视窗 ${s.magnifier.formattedZoom}`
        : s.copilotEnabled
          ? "Cue · 按住 Fn"
          : "Cue · 已暂停";

    const trayKey = `${s.isListening}|${magFeatureOn}|${magActive}|${s.copilotEnabled}|${tooltip}`;
    if (trayKey === lastTrayKey) return;
    lastTrayKey = trayKey;

    const icon = resolveTrayIcon({
      isListening: s.isListening,
      magnifierEnabled: magActive,
      copilotEnabled: s.copilotEnabled,
    });

    const menuItems = [
      {
        label: s.copilotEnabled ? "暂停语音指令" : "恢复语音指令",
        onSelect: () => void patchConfig({ copilotEnabled: !s.copilotEnabled }),
      },
      ...(magFeatureOn
        ? [
            {
              label: magActive ? "关闭阅读视窗 (⌥⌘Z)" : "开启阅读视窗 (⌥⌘Z)",
              onSelect: () => void toggleMagnifier(),
            },
          ]
        : []),
      { type: "separator" as const },
      {
        label: "退出 Cue",
        onSelect: () => void requestCleanQuit(),
      },
    ];

    Tray.set({
      icon,
      tooltip,
      onClick: toggleHubFromTray,
      menu: menuItems,
    });
  });

  cleanup(() => {
    unsubscribeEvents();
    stopQuitRequest();
    stopQuit();
    Tray.set(null);
  });

  return (
    <Window
      id="hub"
      kind="popup"
      level="aboveDock"
      workspaces="all"
      transparent
      backdrop="none"
      shadow={true}
      activate={hubActivate()}
      focusable={true}
      closeOnBlur={!shouldPinHubWindow(snapshot())}
      closeOnEscape={true}
      open={hubOpen()}
      defaultSize={computeIslandSize(snapshot(), panelView())}
      defaultPosition={hubPosition()}
      onOpenChange={({ open, reason }) => {
        if (!open) {
          hubOpen.set(false);
          hubActivate.set(false);
          panelView.set("main");
          Cue.reportHubOpen(false);
          if (reason === "blur") {
            lastBlurClosedAt = Date.now();
          }
        }
      }}
    >
      <HubPanel
        onFocusRequest={() => {
          hubActivate.set(true);
        }}
        onQuit={() => void requestCleanQuit()}
      />
    </Window>
  );
}

mount(CueApp);
