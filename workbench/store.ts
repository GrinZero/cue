import { batch, signal } from "nsh";
import ws from "websocket";
import type {
  CommandDefinitionInfo,
  CommandRuleConfig,
  ExecutionMode,
  GrayZoneEntry,
  HealthSnapshot,
  KeyTelemetryState,
  L1ConnectivityTestResult,
  L1DecisionConfig,
  MouseButtonConfig,
  PlaygroundResult,
  SessionRecord,
  SidecarConfig,
  WorkbenchStateSnapshot,
  WorkbenchTabId,
} from "./types";

const BASE_HTTP = "http://127.0.0.1:18765";
const BASE_WS = "ws://127.0.0.1:18765/ws";

const DEFAULT_COMMANDS: CommandDefinitionInfo[] = [
  { id: 1, canonicalName: "PASTE", displayName: "粘贴", shortcut: "⌘V", sampleTriggers: ["粘贴", "帮我贴一下", "贴进来"], defaultHighRisk: false, isGlobalWithoutTextField: true },
  { id: 2, canonicalName: "COPY", displayName: "复制", shortcut: "⌘C", sampleTriggers: ["复制", "拷贝一下", "把这段复制下来"], defaultHighRisk: false, isGlobalWithoutTextField: true },
  { id: 3, canonicalName: "CUT", displayName: "剪切", shortcut: "⌘X", sampleTriggers: ["剪切", "剪掉", "切一下"], defaultHighRisk: true, isGlobalWithoutTextField: false },
  { id: 4, canonicalName: "SELECT_ALL", displayName: "全选", shortcut: "⌘A", sampleTriggers: ["全选", "全都选", "选全部"], defaultHighRisk: false, isGlobalWithoutTextField: true },
  { id: 5, canonicalName: "UNDO", displayName: "撤销", shortcut: "⌘Z", sampleTriggers: ["撤销", "撤回", "退回上一步"], defaultHighRisk: true, isGlobalWithoutTextField: true },
  { id: 6, canonicalName: "REDO", displayName: "重做", shortcut: "⌘⇧Z", sampleTriggers: ["重做", "反撤销", "恢复上一步"], defaultHighRisk: false, isGlobalWithoutTextField: true },
  { id: 7, canonicalName: "PIN_IMAGE", displayName: "贴图", shortcut: "F3", sampleTriggers: ["贴图", "F3", "钉在屏幕上"], defaultHighRisk: false, isGlobalWithoutTextField: true },
  { id: 8, canonicalName: "SCREENSHOT", displayName: "截图", shortcut: "F1", sampleTriggers: ["截图", "截屏", "F1"], defaultHighRisk: false, isGlobalWithoutTextField: true },
  { id: 9, canonicalName: "ENTER", displayName: "发送 / 回车", shortcut: "↵", sampleTriggers: ["发送", "回车", "发出去"], defaultHighRisk: true, isGlobalWithoutTextField: true },
  { id: 10, canonicalName: "NEWLINE", displayName: "换行", shortcut: "⇧↵", sampleTriggers: ["换行", "换一行", "另起一行"], defaultHighRisk: false, isGlobalWithoutTextField: false },
  { id: 11, canonicalName: "SAVE", displayName: "保存", shortcut: "⌘S", sampleTriggers: ["保存", "存盘", "存一下"], defaultHighRisk: false, isGlobalWithoutTextField: true },
  { id: 12, canonicalName: "PASTE_AND_SEND", displayName: "粘贴并发送", shortcut: "⌘V+↵", sampleTriggers: ["粘贴并发送", "贴进来直接发", "粘贴完发送"], defaultHighRisk: true, isGlobalWithoutTextField: false },
];

function makeDefaultCommandRules(): Record<string, CommandRuleConfig> {
  const rules: Record<string, CommandRuleConfig> = {};
  for (const c of DEFAULT_COMMANDS) {
    rules[c.canonicalName] = {
      enabled: true,
      confidenceThreshold: 0.88,
      highRiskGuard: c.defaultHighRisk,
    };
  }
  return rules;
}

const DEFAULT_CONFIG: SidecarConfig = {
  copilotEnabled: true,
  executionMode: "preview",
  confidenceThreshold: 0.88,
  marginOverPassThreshold: 0.15,
  enableRightPathASR: false,
  enableHudPill: true,
  weTypeSettleStableMs: 80,
  weTypeNoOverlayStableMs: 520,
  weTypeNoOverlayFirstTextWaitMs: 600,
  weTypeMaxWaitMs: 1400,
  weTypeOverlayGraceMs: 240,
  backspaceDelayMs: 12,
  postBackspaceSettleMs: 35,
  maxFnHoldSec: 30,
  axPermissionTimeoutSec: 300,
  workbenchPort: 18765,
  mouse: {
    upHoldFnMs: 190,
    downHoldDeleteMs: 240,
    deleteRepeatMs: 45,
    chordHoldEscMs: 240,
    swapButtons: false,
    middleButtonPassthrough: true,
  },
  commandRules: makeDefaultCommandRules(),
  l1Decision: {
    enabled: false,
    endpoint: "https://api.openai.com/v1/chat/completions",
    model: "gpt-4o-mini",
    apiKey: "",
    apiKeyEnv: "VOICE_MOUSE_L1_API_KEY",
    timeoutMs: 550,
    minProbToQuery: 0.35,
    maxProbToQuery: 0.88,
  },
};

const DEFAULT_KEY_STATE: KeyTelemetryState = {
  upPressed: false,
  upHoldMs: 0,
  downPressed: false,
  downHoldMs: 0,
  fnPressed: false,
  fnHoldMs: 0,
  chordActive: false,
  lastEvent: "等待硬件按键信号...",
  timestampMs: 0,
};

// Signals (single owner store)
export const activeTab = signal<WorkbenchTabId>("telemetry");
export const connected = signal<boolean>(false);
export const connectionError = signal<string | null>(null);
export const health = signal<HealthSnapshot | null>(null);
export const config = signal<SidecarConfig>(DEFAULT_CONFIG);
export const keyState = signal<KeyTelemetryState>(DEFAULT_KEY_STATE);
export const sessions = signal<SessionRecord[]>([]);
export const grayZoneLog = signal<GrayZoneEntry[]>([]);
export const commands = signal<CommandDefinitionInfo[]>(DEFAULT_COMMANDS);

// Playground signals
export const playgroundInput = signal<string>("帮我贴一下");
export const playgroundHadSelection = signal<boolean>(false);
export const playgroundInTextField = signal<boolean>(true);
export const playgroundResult = signal<PlaygroundResult | null>(null);
export const playgroundBusy = signal<boolean>(false);
export const playgroundError = signal<string | null>(null);

// L1 test signals
export const l1TestBusy = signal<boolean>(false);
export const l1TestResult = signal<L1ConnectivityTestResult | null>(null);

// Status toast message
export const statusNotice = signal<string | null>(null);

let noticeTimer: ReturnType<typeof setTimeout> | null = null;
export function flashNotice(msg: string) {
  statusNotice.set(msg);
  if (noticeTimer) clearTimeout(noticeTimer);
  noticeTimer = setTimeout(() => {
    statusNotice.set(null);
  }, 2600);
}

function applyFullState(snap: WorkbenchStateSnapshot) {
  batch(() => {
    health.set(snap.health);
    config.set(snap.config);
    keyState.set(snap.keyState);
    sessions.set(snap.sessions);
    grayZoneLog.set(snap.grayZoneLog);
    if (snap.commands && snap.commands.length > 0) {
      commands.set(snap.commands);
    }
    connected.set(true);
    connectionError.set(null);
  });
}

export async function refreshState(): Promise<boolean> {
  try {
    const res = await fetch(`${BASE_HTTP}/api/state`, { method: "GET" });
    if (!res.ok) {
      throw new Error(`HTTP ${res.status}`);
    }
    const snap = (await res.json()) as WorkbenchStateSnapshot;
    applyFullState(snap);
    return true;
  } catch (err) {
    connected.set(false);
    connectionError.set(
      err instanceof Error ? err.message : "无法连接到本地 VoiceCommandSidecar (127.0.0.1:18765)",
    );
    return false;
  }
}

export async function saveConfigPatch(updater: (prev: SidecarConfig) => SidecarConfig): Promise<void> {
  const prev = config();
  const next = updater(prev);
  // Optimistic update for responsive desktop controls
  config.set(next);
  try {
    const res = await fetch(`${BASE_HTTP}/api/config`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(next),
    });
    if (!res.ok) throw new Error(`HTTP ${res.status}`);
    const saved = (await res.json()) as SidecarConfig;
    config.set(saved);
    // Keep health summary badges in sync immediately
    const curHealth = health();
    if (curHealth) {
      health.set({
        ...curHealth,
        copilotEnabled: saved.copilotEnabled,
        executionMode: saved.executionMode,
      });
    }
  } catch (err) {
    flashNotice(`配置保存失败: ${err instanceof Error ? err.message : String(err)}`);
  }
}

export function setCopilotEnabled(enabled: boolean) {
  void saveConfigPatch((prev) => ({ ...prev, copilotEnabled: enabled }));
  flashNotice(enabled ? "副驾驶已恢复运行" : "副驾驶已暂停（硬件信号灯保持实时监控）");
}

export function setExecutionMode(mode: ExecutionMode) {
  void saveConfigPatch((prev) => ({ ...prev, executionMode: mode }));
  flashNotice(
    mode === "preview"
      ? "已切换为「仅预览观测」：不退格、不发快捷键"
      : "已切换为「实弹改写执行」：命中口令将自动退格并触发快捷键",
  );
}

export function setHudPillEnabled(enabled: boolean) {
  void saveConfigPatch((prev) => ({ ...prev, enableHudPill: enabled }));
}

export function updateMouseConfig(patch: Partial<MouseButtonConfig>) {
  void saveConfigPatch((prev) => ({
    ...prev,
    mouse: { ...prev.mouse, ...patch, middleButtonPassthrough: true },
  }));
}

export function resetMouseConfig() {
  updateMouseConfig({
    upHoldFnMs: 190,
    downHoldDeleteMs: 240,
    deleteRepeatMs: 45,
    chordHoldEscMs: 240,
    swapButtons: false,
    middleButtonPassthrough: true,
  });
  flashNotice("鼠标键位阈值已恢复出厂推荐值");
}

export function updateCommandRule(canonicalName: string, patch: Partial<CommandRuleConfig>) {
  void saveConfigPatch((prev) => {
    const existing = prev.commandRules[canonicalName] ?? {
      enabled: true,
      confidenceThreshold: 0.88,
      highRiskGuard: false,
    };
    return {
      ...prev,
      commandRules: {
        ...prev.commandRules,
        [canonicalName]: { ...existing, ...patch },
      },
    };
  });
}

export function updateL1Config(patch: Partial<L1DecisionConfig>) {
  void saveConfigPatch((prev) => ({
    ...prev,
    l1Decision: { ...prev.l1Decision, ...patch },
  }));
}

export async function runPlaygroundPredict(customText?: string): Promise<void> {
  const text = (customText ?? playgroundInput()).trim();
  if (customText !== undefined) {
    playgroundInput.set(customText);
  }
  if (!text) {
    playgroundResult.set(null);
    return;
  }
  playgroundBusy.set(true);
  playgroundError.set(null);
  try {
    const res = await fetch(`${BASE_HTTP}/api/playground/predict`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        text,
        durationMs: 650,
        hadSelection: playgroundHadSelection(),
        inTextField: playgroundInTextField(),
      }),
    });
    if (!res.ok) throw new Error(`HTTP ${res.status}`);
    const data = (await res.json()) as PlaygroundResult;
    playgroundResult.set(data);
  } catch (err) {
    playgroundError.set(err instanceof Error ? err.message : String(err));
  } finally {
    playgroundBusy.set(false);
  }
}

export async function testL1Connectivity(): Promise<void> {
  l1TestBusy.set(true);
  l1TestResult.set(null);
  try {
    const res = await fetch(`${BASE_HTTP}/api/l1/test`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(config().l1Decision),
    });
    if (!res.ok) throw new Error(`HTTP ${res.status}`);
    const data = (await res.json()) as L1ConnectivityTestResult;
    l1TestResult.set(data);
  } catch (err) {
    l1TestResult.set({
      ok: false,
      statusCode: 0,
      latencyMs: 0,
      message: err instanceof Error ? err.message : String(err),
      replyPreview: null,
    });
  } finally {
    l1TestBusy.set(false);
  }
}

export async function openSystemSettings(pane: "accessibility" | "input-monitoring") {
  try {
    await fetch(`${BASE_HTTP}/api/system/open-settings`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ pane }),
    });
    flashNotice("已打开系统设置，勾选后工作台将自动刷新绿灯");
  } catch (err) {
    flashNotice(`打开系统设置失败: ${err instanceof Error ? err.message : String(err)}`);
  }
}

export async function clearSessions() {
  sessions.set([]);
  try {
    await fetch(`${BASE_HTTP}/api/sessions/clear`, { method: "POST" });
  } catch {
    // ignore
  }
}

export async function addGrayZoneSample(entry: GrayZoneEntry) {
  try {
    const res = await fetch(`${BASE_HTTP}/api/grayzone/add-sample`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        id: entry.id,
        text: entry.text,
        targetCommand: entry.rawTopCommand,
      }),
    });
    if (!res.ok) throw new Error(`HTTP ${res.status}`);
    grayZoneLog.update((list) =>
      list.map((item) => (item.id === entry.id ? { ...item, addedToDataset: true } : item)),
    );
    flashNotice(`已写入增量训练样本库: 「${entry.text}」`);
  } catch (err) {
    flashNotice(`写入样本失败: ${err instanceof Error ? err.message : String(err)}`);
  }
}

// Live WebSocket stream loop with clean stop & auto-reconnect
let bridgeRunning = false;
let activeSocket: { close: () => Promise<void> } | null = null;
let reconnectTimer: ReturnType<typeof setTimeout> | null = null;

async function connectWebSocketLoop() {
  if (!bridgeRunning) return;
  try {
    const conn = await ws.connect(BASE_WS);
    activeSocket = conn;
    connected.set(true);
    connectionError.set(null);

    while (bridgeRunning) {
      const msg = await conn.read();
      if (msg === null) break;
      if (typeof msg !== "string") continue;
      try {
        const env = JSON.parse(msg) as { type: string; payload: unknown };
        switch (env.type) {
          case "init":
            applyFullState(env.payload as WorkbenchStateSnapshot);
            break;
          case "health":
            health.set(env.payload as HealthSnapshot);
            break;
          case "config":
            config.set(env.payload as SidecarConfig);
            break;
          case "key_state":
            keyState.set(env.payload as KeyTelemetryState);
            break;
          case "session": {
            const rec = env.payload as SessionRecord;
            sessions.update((list) => [rec, ...list].slice(0, 50));
            break;
          }
          case "grayzone": {
            const gz = env.payload as GrayZoneEntry;
            grayZoneLog.update((list) => [gz, ...list].slice(0, 100));
            break;
          }
        }
      } catch {
        // Ignore malformed frame
      }
    }
  } catch {
    connected.set(false);
  } finally {
    activeSocket = null;
    if (bridgeRunning) {
      reconnectTimer = setTimeout(() => {
        void connectWebSocketLoop();
      }, 1500);
    }
  }
}

export function startWorkbenchBridge(): () => void {
  if (bridgeRunning) return () => {};
  bridgeRunning = true;

  void refreshState().then((ok) => {
    if (ok && playgroundResult() === null) {
      void runPlaygroundPredict("帮我贴一下");
    }
  });
  void connectWebSocketLoop();

  return () => {
    bridgeRunning = false;
    if (reconnectTimer) {
      clearTimeout(reconnectTimer);
      reconnectTimer = null;
    }
    if (activeSocket) {
      void activeSocket.close().catch(() => {});
      activeSocket = null;
    }
  };
}
