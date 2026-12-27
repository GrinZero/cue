import { Cue, type ConfigPatch, type MagnifierPatch } from "cue-native";
import { applySnapshot, lastError, playgroundResult, playgroundText } from "./runtime";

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

export async function stepZoom(delta: number) {
  applySnapshot(await Cue.stepMagnifierZoom(delta));
}

export async function setOrbMode(mode: string) {
  applySnapshot(await Cue.setOrbMode(mode));
}

export async function patchConfig(patch: ConfigPatch) {
  applySnapshot(await Cue.patchConfig(patch));
}

export async function toggleVoicePack(packId: string) {
  applySnapshot(await Cue.toggleVoicePack(packId));
}

export async function requestPermission(
  kind: "accessibility" | "screen" | "microphone" | "speech",
) {
  applySnapshot(await Cue.requestPermission(kind));
}
