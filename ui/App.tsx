import { type Bounds, cleanup, effect, mount, type Point, type Size, signal } from "nsh";
import { Application, displays, Tray, type TrayClickEvent, Window } from "nsh/desktop";
import { Cue } from "cue-native";
import { HubPanel } from "./src/HubPanel";
import {
  bootRuntime,
  setOrbMode,
  snapshot,
  subscribeRuntime,
  toggleMagnifier,
} from "./src/store";
import { HUB_PANEL_SIZE } from "./src/theme";
import { resolveTrayIcon } from "./src/trayIcons";

const GAP = 6;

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
  const hubPosition = signal<Point>(atIcon(null, HUB_PANEL_SIZE));
  const hubActivate = signal(false);

  let lastBlurClosedAt = 0;
  let lastTrayBounds: Bounds | null = null;
  let quitting = false;

  const openHubAt = (bounds?: Bounds | null) => {
    if (bounds) lastTrayBounds = bounds;
    hubPosition.set(atIcon(bounds ?? lastTrayBounds, HUB_PANEL_SIZE));
    hubActivate.set(false);
    hubOpen.set(true);
  };

  const closeHub = () => {
    hubOpen.set(false);
    hubActivate.set(false);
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
  });

  const stopQuitRequest = Application.on("quitRequest", () => {
    void requestCleanQuit();
  });
  const stopQuit = Application.on("quit", () => {
    void Cue.shutdown();
  });

  // Start idempotent single-process native runtime.
  // Single-instance enforcement: if another Cue instance already holds /tmp/cue-app.lock,
  // exit immediately without creating a duplicate menu-bar tray icon or zombie process!
  void bootRuntime().then((res) => {
    if (res.alreadyRunning) {
      quitting = true;
      Tray.set(null);
      Application.quit();
    }
  });

  // Keep macOS NSStatusItem icon & menu reactive to listening / magnifier / paused states.
  // Never mount a tray icon until the native single-instance lock is confirmed acquired, and
  // deduplicate Tray.set() updates so unrelated snapshot ticks never re-decode SVG or rebuild NSMenu!
  let lastTrayKey = "";
  effect(() => {
    const s = snapshot();
    if (!s.running) return;
    const isOpen = hubOpen();
    const tooltip = s.isListening
      ? "Cue · 聆听中"
      : s.magnifier.enabled
        ? `Cue · 阅读视窗 ${s.magnifier.formattedSize} · ${s.magnifier.formattedZoom}`
        : s.copilotEnabled
          ? "Cue · 按住 Fn 开口即达"
          : "Cue · 已静默暂停";

    const trayKey = `${s.isListening}|${s.magnifier.enabled}|${s.copilotEnabled}|${s.orbMode}|${isOpen}|${tooltip}`;
    if (trayKey === lastTrayKey) return;
    lastTrayKey = trayKey;

    const icon = resolveTrayIcon({
      isListening: s.isListening,
      magnifierEnabled: s.magnifier.enabled,
      copilotEnabled: s.copilotEnabled,
    });

    Tray.set({
      icon,
      tooltip,
      onClick: toggleHubFromTray,
      menu: [
        {
          label: isOpen ? "收起控制面板" : "打开控制面板",
          onSelect: () => {
            if (hubOpen()) closeHub();
            else openHubAt(lastTrayBounds);
          },
        },
        {
          label: s.magnifier.enabled ? "关闭阅读视窗 (⌥⌘Z)" : "开启阅读视窗 (⌥⌘Z)",
          onSelect: () => void toggleMagnifier(),
        },
        {
          label: "桌面 46pt 微光球",
          submenu: [
            {
              label: "按需浮现",
              checked: s.orbMode === "smartAuto",
              onSelect: () => void setOrbMode("smartAuto"),
            },
            {
              label: "极简常驻",
              checked: s.orbMode === "alwaysCompact",
              onSelect: () => void setOrbMode("alwaysCompact"),
            },
            {
              label: "纯菜单栏",
              checked: s.orbMode === "hidden",
              onSelect: () => void setOrbMode("hidden"),
            },
          ],
        },
        { type: "separator" },
        {
          label: "退出 Cue",
          onSelect: () => void requestCleanQuit(),
        },
      ],
    });
  });

  cleanup(() => {
    unsubscribeEvents();
    stopQuitRequest();
    stopQuit();
    Tray.set(null);
  });

  // Zero visible main window on cold start: only this controlled frameless popup Window exists.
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
      closeOnBlur={true}
      closeOnEscape={true}
      open={hubOpen()}
      defaultSize={HUB_PANEL_SIZE}
      defaultPosition={hubPosition()}
      onOpenChange={({ open, reason }) => {
        if (!open) {
          hubOpen.set(false);
          hubActivate.set(false);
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
