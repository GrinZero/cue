import { signal } from "nsh";
import {
  Cue,
  type CueEvent,
  type CueSnapshot,
  type PredictResult,
  type StartOptions,
} from "cue-native";
import { INITIAL_SNAPSHOT, type PanelView } from "./defaults";
import { isAlreadyRunningError } from "./selectors";

export const snapshot = signal<CueSnapshot>(INITIAL_SNAPSHOT);
export const panelView = signal<PanelView>("main");
export const playgroundText = signal<string>("");
export const playgroundResult = signal<PredictResult | null>(null);
export const lastError = signal<string | null>(null);
export const isDraggingAppCapsule = signal<boolean>(false);
export const previewMissingPermission = signal<"accessibility" | "screen" | "both" | null>(null);

let lastGen = 0;
let lastSeq = 0;

function applyPreviewPermissionMask(next: CueSnapshot): CueSnapshot {
  const mode = previewMissingPermission();
  if (!mode) return next;
  const missingAx = mode === "accessibility" || mode === "both";
  const missingScreen = mode === "screen" || mode === "both";
  return {
    ...next,
    permissions: {
      ...next.permissions,
      accessibility: missingAx ? false : next.permissions.accessibility,
      screenRecording: missingScreen ? false : next.permissions.screenRecording,
    },
    magnifier: {
      ...next.magnifier,
      permissionGranted: missingScreen ? false : next.magnifier.permissionGranted,
      permissionState: missingScreen ? "deniedWaiting" : next.magnifier.permissionState,
    },
  };
}

export function applySnapshot(next: CueSnapshot) {
  if (next.generation < lastGen) return;
  if (next.generation === lastGen && next.seq < lastSeq) return;
  lastGen = next.generation;
  lastSeq = next.seq;
  snapshot.set(applyPreviewPermissionMask(next));
}

export interface BootResult {
  ok: boolean;
  alreadyRunning: boolean;
  snapshot: CueSnapshot;
  error: string | null;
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
  onQaState?: (appearance: string, view: string) => void;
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
    if (ev.kind === "qa_state" && ev.message) {
      const [appearance = "", view = ""] = ev.message.split("|");
      handlers.onQaState?.(appearance, view);
      return;
    }
    if (ev.kind === "resync") {
      Cue.snapshot()
        .then((s) => applySnapshot(s))
        .catch(() => {});
    }
  });
}
