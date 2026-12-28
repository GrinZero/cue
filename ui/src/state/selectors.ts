import type { Size } from "nsh";
import type { CueSnapshot, CueVoicePack } from "cue-native";
import { ISLAND_HEIGHTS, ISLAND_WIDTH } from "../theme";
import type { PanelView } from "./defaults";
import { isDraggingAppCapsule, previewMissingPermission } from "./runtime";

export function isAlreadyRunningError(err: unknown): boolean {
  const msg = String((err as Error)?.message ?? err ?? "");
  return msg.includes("E_ALREADY_RUNNING") || msg.includes("already active");
}

export function hasMissingPermission(s: CueSnapshot): boolean {
  return !s.permissions.accessibility || (s.magnifier.featureEnabled && !s.magnifier.permissionGranted);
}

export function visibleVoicePacks(s: CueSnapshot): CueVoicePack[] {
  return s.magnifier.featureEnabled
    ? s.voicePacks
    : s.voicePacks.filter((p) => p.id !== "optics");
}

export function activeMissingPermissionKind(s: CueSnapshot): "accessibility" | "screen" | null {
  if (!s.permissions.accessibility) return "accessibility";
  if (s.magnifier.featureEnabled && !s.magnifier.permissionGranted) return "screen";
  return null;
}

export function shouldShowPermissionDock(s: CueSnapshot): boolean {
  return hasMissingPermission(s) && (!s.noTapMode || previewMissingPermission() !== null);
}

/**
 * Keeps the Hub popup pinned open (no close-on-blur) while required permissions are missing
 * or an active `Cue.app` drag session is underway, so opening System Settings never dismisses
 * the drag capsule before the user drops `Cue.app` into the privacy list.
 */
export function shouldPinHubWindow(s: CueSnapshot): boolean {
  return isDraggingAppCapsule() || shouldShowPermissionDock(s);
}

export function scopeSummaryLabel(s: CueSnapshot): string {
  const packs = visibleVoicePacks(s);
  const total = packs.length;
  const enabled = packs.filter((p) => p.enabled).length;
  if (total === 0 || enabled === total) return "全部";
  if (enabled === 0) return "已关";
  return `${enabled} / ${total}`;
}

export function computeIslandSize(s: CueSnapshot, view: PanelView): Size {
  const magFeatureOn = s.magnifier.featureEnabled;
  if (view === "prefs") {
    const needsAudioAuth =
      s.enableRightPathAsr &&
      !s.noTapMode &&
      (!s.permissions.microphone || !s.permissions.speechRecognition);
    const basePrefsH = magFeatureOn ? ISLAND_HEIGHTS.prefs : ISLAND_HEIGHTS.prefsNoMagnifier;
    return {
      width: ISLAND_WIDTH,
      height: basePrefsH + (needsAudioAuth ? ISLAND_HEIGHTS.prefsAudioAuthExtra : 0),
    };
  }
  if (view === "scope") {
    return {
      width: ISLAND_WIDTH,
      height: magFeatureOn ? ISLAND_HEIGHTS.scope : ISLAND_HEIGHTS.scopeNoMagnifier,
    };
  }
  if (view === "diag") {
    return { width: ISLAND_WIDTH, height: ISLAND_HEIGHTS.diag };
  }
  const missingPerm = shouldShowPermissionDock(s);
  const baseH = !magFeatureOn
    ? ISLAND_HEIGHTS.mainVoiceOnly
    : s.magnifier.enabled
      ? ISLAND_HEIGHTS.mainLensActive
      : ISLAND_HEIGHTS.mainIdle;
  return {
    width: ISLAND_WIDTH,
    height: baseH + (missingPerm ? ISLAND_HEIGHTS.permissionExtra : 0),
  };
}
