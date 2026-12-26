import type { ImageAsset } from "nsh";
import idleIcon from "../assets/icons/idle.svg";
import lensActiveIcon from "../assets/icons/lens-active.svg";
import listeningIcon from "../assets/icons/listening.svg";

/**
 * Resolves the finalized G1-Mint 3-state macOS menu bar template icon.
 * All three SVGs are rendered by NSH as macOS template images, adapting
 * automatically to light and dark menu bars.
 */
export function resolveTrayIcon(state: {
  isListening: boolean;
  magnifierEnabled: boolean;
  copilotEnabled: boolean;
}): ImageAsset {
  if (state.isListening) return listeningIcon;
  if (state.magnifierEnabled) return lensActiveIcon;
  return idleIcon;
}
