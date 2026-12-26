import { signal } from "nsh";
import {
  Cue,
  type ConfigPatch,
  type CueEvent,
  type CueSnapshot,
  type MagnifierPatch,
  type PredictResult,
  type StartOptions,
} from "cue-native";

export type HubTab = "hub" | "intent" | "optics" | "settings";

const INITIAL_SNAPSHOT: CueSnapshot = {
  generation: 0,
  seq: 0,
  running: false,
  noTapMode: false,
  copilotEnabled: true,
  executionMode: "live",
  isListening: false,
  pulseBanner: null,
  isPulseAmber: true,
  orbMode: "smartAuto",
  m575Online: false,
  devicesCount: 0,
  permissions: {
    accessibility: false,
    screenRecording: false,
    eventTapActive: false,
  },
  weType: {
    installed: false,
    running: false,
    overlayVisible: false,
  },
  model: {
    ready: false,
    format: "VCM1-INT8",
    resourceName: "embedded://voice_command_model.bin",
    sizeBytes: 0,
    vocabSize: 263,
    dModel: 64,
    numCommands: 13,
    crcVerified: false,
    errorMessage: null,
  },
  magnifier: {
    enabled: false,
    pinned: false,
    lensWidth: 820,
    lensHeight: 520,
    zoomFactor: 1.25,
    formattedSize: "820×520",
    formattedZoom: "1.25×",
    shape: "roundedRect",
    placement: "centered",
    trackingMode: "deadzonePush",
    deadzoneRatio: 0.78,
    crosshair: "auto",
    crispPixelMode: false,
    activePreset: "balanced",
    areaScaleProgress: 0.49,
    permissionGranted: false,
    permissionState: "deniedWaiting",
    refreshTier: "休眠 0Hz",
    targetFps: 0,
    lensVisible: false,
    excludedWindowCount: 0,
  },
  mouse: {
    upHoldFnMs: 190,
    downHoldDeleteMs: 240,
    deleteRepeatMs: 45,
    chordHoldEscMs: 240,
    swapButtons: false,
    middleButtonPassthrough: true,
  },
  commandRules: [],
  recentSessions: [],
};

export const snapshot = signal<CueSnapshot>(INITIAL_SNAPSHOT);
export const activeTab = signal<HubTab>("hub");
export const playgroundText = signal<string>("");
export const playgroundResult = signal<PredictResult | null>(null);
export const lastError = signal<string | null>(null);

let lastGen = 0;
let lastSeq = 0;

export function applySnapshot(next: CueSnapshot) {
  if (next.generation < lastGen) return;
  if (next.generation === lastGen && next.seq < lastSeq) return;
  lastGen = next.generation;
  lastSeq = next.seq;
  snapshot.set(next);
}

export interface BootResult {
  ok: boolean;
  alreadyRunning: boolean;
  snapshot: CueSnapshot;
  error: string | null;
}

export function isAlreadyRunningError(err: unknown): boolean {
  const msg = String((err as Error)?.message ?? err ?? "");
  return msg.includes("E_ALREADY_RUNNING") || msg.includes("already active");
}

export async function bootRuntime(options?: StartOptions): Promise<BootResult> {
  try {
    const snap = await Cue.start(options);
    applySnapshot(snap);
    lastError.set(null);
    return { ok: true, alreadyRunning: false, snapshot: snap, error: null };
  } catch (e) {
    const msg = String((e as Error)?.message ?? e);
    const alreadyRunning = isAlreadyRunningError(e);
    lastError.set(msg);
    return { ok: false, alreadyRunning, snapshot: snapshot(), error: msg };
  }
}

export function subscribeRuntime(handlers: {
  onOrbClicked: () => void;
  onHubToggle: () => void;
  onHubClose: () => void;
}): () => void {
  return Cue.onEvent((ev: CueEvent) => {
    if (ev.kind === "snapshot" && ev.snapshot) {
      applySnapshot(ev.snapshot);
      return;
    }
    if (ev.kind === "orb_clicked") {
      handlers.onOrbClicked();
      return;
    }
    if (ev.kind === "hub_toggle") {
      handlers.onHubToggle();
      return;
    }
    if (ev.kind === "hub_close") {
      handlers.onHubClose();
      return;
    }
    if (ev.kind === "resync") {
      Cue.snapshot()
        .then((s) => applySnapshot(s))
        .catch(() => {});
    }
  });
}

export async function runPlayground(text: string) {
  playgroundText.set(text);
  const trimmed = text.trim();
  if (!trimmed) {
    playgroundResult.set(null);
    return;
  }
  try {
    const res = await Cue.predict({
      text: trimmed,
      durationMs: 620,
      hadSelection: false,
      inTextField: true,
    });
    playgroundResult.set(res);
  } catch (e) {
    lastError.set(String((e as Error)?.message ?? e));
  }
}

export async function toggleMagnifier() {
  applySnapshot(await Cue.toggleMagnifier());
}

export async function toggleMagnifierPin() {
  applySnapshot(await Cue.toggleMagnifierPin());
}

export async function patchMagnifier(patch: MagnifierPatch) {
  applySnapshot(await Cue.patchMagnifier(patch));
}

export async function applyPreset(preset: string) {
  applySnapshot(await Cue.applyMagnifierPreset(preset));
}

export async function stepArea(deltaWidth: number, deltaHeight: number) {
  applySnapshot(await Cue.stepMagnifierArea(deltaWidth, deltaHeight));
}

export async function stepZoom(delta: number) {
  applySnapshot(await Cue.stepMagnifierZoom(delta));
}

export async function setOrbMode(mode: string) {
  applySnapshot(await Cue.setOrbMode(mode));
}

export async function previewOrb() {
  applySnapshot(await Cue.previewOrb());
}

export async function cycleCoreMode() {
  applySnapshot(await Cue.cycleCoreMode());
}

export async function patchConfig(patch: ConfigPatch) {
  applySnapshot(await Cue.patchConfig(patch));
}

export async function toggleCommandRule(canonicalName: string) {
  applySnapshot(await Cue.toggleCommandRule(canonicalName));
}

export async function requestPermission(kind: "accessibility" | "screen" | "microphone") {
  applySnapshot(await Cue.requestPermission(kind));
}

export function hasMissingPermission(s: CueSnapshot): boolean {
  return !s.permissions.accessibility || !s.magnifier.permissionGranted;
}

export function secondaryStatusCopy(s: CueSnapshot): string {
  if (s.pulseBanner) return s.pulseBanner;
  if (s.isListening) return "松手执行 · 普通话原样输入";
  if (!s.model.ready) return "音素模型未就绪 · 已保护普通听写";
  if (!s.permissions.accessibility && !s.noTapMode) return "需开启辅助功能以启用全局 Fn";
  if (!s.copilotEnabled) return "已静默暂停 · 点击左侧光环随时恢复";
  const mode = s.executionMode === "live" ? "实时就绪" : "仅预览";
  if (s.magnifier.enabled) {
    const state = s.magnifier.pinned
      ? "已钉住"
      : s.magnifier.trackingMode === "deadzonePush"
        ? "定锚推墙"
        : "实时跟随";
    return `${mode} · ${state} · ${s.magnifier.formattedZoom}`;
  }
  return `${mode} · 原生单进程音素引擎`;
}
