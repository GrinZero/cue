import { colorScheme } from "nsh";

/**
 * Cue Visual Design Tokens — Twin Tactile Island (Dark & Light Dual Mode)
 *
 * Aesthetic direction: Dieter Rams · "Less, but better."
 * - Dark Mode ("Obsidian Instrument"): matte obsidian glass shell (`#131820`) with crisp specular rims.
 * - Light Mode ("Optical Ceramic"): cool satin alabaster shell (`#F2F4F8`) with crisp white
 *   ceramic tactile cards, machined carbon hairlines, and deepened high-contrast accents.
 *
 * Exposes both a reactive `theme` getter-object AND `useTheme()` helper backed by `colorScheme()`,
 * so switching macOS appearance (or `setColorScheme`) repaints every surface, glyph, and drag capsule live.
 */

export const isDark = () => colorScheme() !== "light";

export interface ThemeTokens {
  // Shell & outer rim
  canvas: string;
  canvasRim: string;
  canvasLensRim: string;
  canvasListeningRim: string;

  // Tactile tile surfaces
  tileOff: string;
  tileOffHover: string;
  tileOffRim: string;
  tileOffRimHover: string;
  tileVoiceBg: string;
  tileVoiceBgHover: string;
  tileVoiceOn: string;
  tileVoiceRim: string;
  tileVoiceRimHover: string;
  tileLensBg: string;
  tileLensBgHover: string;
  tileLensOn: string;
  tileLensRim: string;
  tileLensRimHover: string;
  dotOff: string;

  // Grouped preferences & interactive feedback surfaces
  groupBg: string;
  groupRim: string;
  hairline: string;
  well: string;
  thumb: string;
  thumbBorder: string;
  subtleBtn: string;
  btnHover: string;
  btnPress: string;
  rowHover: string;
  rowPress: string;
  backHover: string;
  backPress: string;
  diagLinkBg: string;
  switchOff: string;
  switchThumb: string;

  // Typography ink
  ink: string;
  inkSoft: string;
  slate: string;
  slateDim: string;

  // Semantic chromatic signals
  mint: string;
  mintSoft: string;
  mintHover: string;
  mintPress: string;
  mintInk: string;
  cyan: string;
  cyanSoft: string;
  cyanInk: string;
  amber: string;
  amberSoft: string;
  amberSoftHover: string;
  amberRim: string;
  amberRimHover: string;
  amberText: string;
  jade: string;
  voidInk: string;

  // Signature Permission Drag Dock & Tactile Cue.app Capsule
  dragDockBg: string;
  dragDockRim: string;
  dragCapsuleBg: string;
  dragCapsuleBgHover: string;
  dragCapsuleBgActive: string;
  dragCapsuleRim: string;
  dragCapsuleRimHover: string;
  dragGripDot: string;
}

export const DARK_THEME: ThemeTokens = {
  // Opaque matte obsidian glass shell (zero unblurred background text bleed-through)
  canvas: "#131820",
  canvasRim: "rgba(255, 255, 255, 0.13)",
  canvasLensRim: "rgba(79, 217, 223, 0.30)",
  canvasListeningRim: "rgba(242, 180, 77, 0.48)",

  // Tactile tile surfaces
  tileOff: "rgba(255, 255, 255, 0.045)",
  tileOffHover: "rgba(255, 255, 255, 0.082)",
  tileOffRim: "rgba(255, 255, 255, 0.07)",
  tileOffRimHover: "rgba(255, 255, 255, 0.16)",
  tileVoiceBg: "rgba(82, 224, 196, 0.08)",
  tileVoiceBgHover: "rgba(82, 224, 196, 0.13)",
  tileVoiceOn:
    "linear-gradient(145deg, rgba(82, 224, 196, 0.22) 0%, rgba(82, 224, 196, 0.07) 58%, rgba(255, 255, 255, 0.03) 100%)",
  tileVoiceRim: "rgba(82, 224, 196, 0.30)",
  tileVoiceRimHover: "rgba(82, 224, 196, 0.52)",
  tileLensBg: "rgba(79, 217, 223, 0.09)",
  tileLensBgHover: "rgba(79, 217, 223, 0.14)",
  tileLensOn:
    "linear-gradient(145deg, rgba(79, 217, 223, 0.26) 0%, rgba(79, 217, 223, 0.08) 58%, rgba(255, 255, 255, 0.03) 100%)",
  tileLensRim: "rgba(79, 217, 223, 0.34)",
  tileLensRimHover: "rgba(79, 217, 223, 0.56)",
  dotOff: "rgba(255, 255, 255, 0.14)",

  // Grouped preferences & interactive feedback surfaces
  groupBg: "rgba(255, 255, 255, 0.042)",
  groupRim: "rgba(255, 255, 255, 0.06)",
  hairline: "rgba(255, 255, 255, 0.065)",
  well: "rgba(0, 0, 0, 0.34)",
  thumb: "rgba(255, 255, 255, 0.14)",
  thumbBorder: "rgba(255, 255, 255, 0.08)",
  subtleBtn: "rgba(255, 255, 255, 0.055)",
  btnHover: "rgba(255, 255, 255, 0.11)",
  btnPress: "rgba(255, 255, 255, 0.17)",
  rowHover: "rgba(255, 255, 255, 0.055)",
  rowPress: "rgba(255, 255, 255, 0.10)",
  backHover: "rgba(82, 224, 196, 0.11)",
  backPress: "rgba(82, 224, 196, 0.20)",
  diagLinkBg: "rgba(255, 255, 255, 0.032)",
  switchOff: "rgba(255, 255, 255, 0.16)",
  switchThumb: "#FFFFFF",

  // Typography ink
  ink: "#F4F7FB",
  inkSoft: "rgba(244, 247, 251, 0.78)",
  slate: "rgba(164, 177, 198, 0.72)",
  slateDim: "rgba(164, 177, 198, 0.50)",

  // Semantic chromatic signals
  mint: "#52E0C4",
  mintSoft: "rgba(82, 224, 196, 0.18)",
  mintHover: "rgba(82, 224, 196, 0.11)",
  mintPress: "rgba(82, 224, 196, 0.20)",
  mintInk: "rgba(170, 246, 228, 0.90)",
  cyan: "#4FD9DF",
  cyanSoft: "rgba(79, 217, 223, 0.20)",
  cyanInk: "rgba(174, 244, 248, 0.92)",
  amber: "#F2B44D",
  amberSoft: "rgba(242, 180, 77, 0.13)",
  amberSoftHover: "rgba(242, 180, 77, 0.22)",
  amberRim: "rgba(242, 180, 77, 0.28)",
  amberRimHover: "rgba(242, 180, 77, 0.48)",
  amberText: "#FCE2B6",
  jade: "#61DA9F",
  voidInk: "#0B0E14",

  // Signature Permission Drag Dock & Tactile Cue.app Capsule
  dragDockBg: "rgba(242, 180, 77, 0.095)",
  dragDockRim: "rgba(242, 180, 77, 0.24)",
  dragCapsuleBg: "rgba(255, 255, 255, 0.075)",
  dragCapsuleBgHover: "rgba(255, 255, 255, 0.125)",
  dragCapsuleBgActive: "rgba(242, 180, 77, 0.20)",
  dragCapsuleRim: "rgba(255, 255, 255, 0.14)",
  dragCapsuleRimHover: "rgba(242, 180, 77, 0.52)",
  dragGripDot: "rgba(244, 247, 251, 0.44)",
};

export const LIGHT_THEME: ThemeTokens = {
  // Machined optical ceramic shell (cool alabaster, crisp edge definition)
  canvas: "#F2F4F8",
  canvasRim: "rgba(15, 23, 36, 0.12)",
  canvasLensRim: "rgba(10, 142, 160, 0.34)",
  canvasListeningRim: "rgba(200, 121, 14, 0.46)",

  // Tactile ceramic tile surfaces
  tileOff: "rgba(255, 255, 255, 0.78)",
  tileOffHover: "#FFFFFF",
  tileOffRim: "rgba(15, 23, 36, 0.09)",
  tileOffRimHover: "rgba(15, 23, 36, 0.18)",
  tileVoiceBg: "#FFFFFF",
  tileVoiceBgHover: "rgba(14, 159, 132, 0.08)",
  tileVoiceOn:
    "linear-gradient(145deg, rgba(14, 159, 132, 0.11) 0%, rgba(14, 159, 132, 0.035) 55%, rgba(14, 159, 132, 0.0) 100%)",
  tileVoiceRim: "rgba(14, 159, 132, 0.30)",
  tileVoiceRimHover: "rgba(14, 159, 132, 0.50)",
  tileLensBg: "#FFFFFF",
  tileLensBgHover: "rgba(10, 142, 160, 0.08)",
  tileLensOn:
    "linear-gradient(145deg, rgba(10, 142, 160, 0.12) 0%, rgba(10, 142, 160, 0.035) 55%, rgba(10, 142, 160, 0.0) 100%)",
  tileLensRim: "rgba(10, 142, 160, 0.34)",
  tileLensRimHover: "rgba(10, 142, 160, 0.54)",
  dotOff: "rgba(15, 23, 36, 0.16)",

  // Grouped preferences & interactive feedback surfaces
  groupBg: "#FFFFFF",
  groupRim: "rgba(15, 23, 36, 0.08)",
  hairline: "rgba(15, 23, 36, 0.075)",
  well: "rgba(15, 23, 36, 0.06)",
  thumb: "#FFFFFF",
  thumbBorder: "rgba(15, 23, 36, 0.10)",
  subtleBtn: "rgba(15, 23, 36, 0.055)",
  btnHover: "rgba(15, 23, 36, 0.10)",
  btnPress: "rgba(15, 23, 36, 0.15)",
  rowHover: "rgba(15, 23, 36, 0.04)",
  rowPress: "rgba(15, 23, 36, 0.08)",
  backHover: "rgba(14, 159, 132, 0.10)",
  backPress: "rgba(14, 159, 132, 0.18)",
  diagLinkBg: "rgba(255, 255, 255, 0.85)",
  switchOff: "rgba(15, 23, 36, 0.18)",
  switchThumb: "#FFFFFF",

  // Typography ink (high-contrast carbon slate)
  ink: "#111824",
  inkSoft: "rgba(17, 24, 36, 0.80)",
  slate: "rgba(63, 76, 98, 0.78)",
  slateDim: "rgba(63, 76, 98, 0.56)",

  // Semantic chromatic signals (deepened for WCAG AA+ clarity on ceramic light)
  mint: "#0E9F84",
  mintSoft: "rgba(14, 159, 132, 0.13)",
  mintHover: "rgba(14, 159, 132, 0.10)",
  mintPress: "rgba(14, 159, 132, 0.18)",
  mintInk: "#0A7460",
  cyan: "#0A8EA0",
  cyanSoft: "rgba(10, 142, 160, 0.13)",
  cyanInk: "#076977",
  amber: "#C8790E",
  amberSoft: "rgba(200, 121, 14, 0.11)",
  amberSoftHover: "rgba(200, 121, 14, 0.19)",
  amberRim: "rgba(200, 121, 14, 0.28)",
  amberRimHover: "rgba(200, 121, 14, 0.46)",
  amberText: "#7C4706",
  jade: "#129C63",
  voidInk: "#FFFFFF",

  // Signature Permission Drag Dock & Tactile Cue.app Capsule
  dragDockBg: "rgba(200, 121, 14, 0.085)",
  dragDockRim: "rgba(200, 121, 14, 0.25)",
  dragCapsuleBg: "#FFFFFF",
  dragCapsuleBgHover: "#FFFDF9",
  dragCapsuleBgActive: "rgba(200, 121, 14, 0.13)",
  dragCapsuleRim: "rgba(15, 23, 36, 0.12)",
  dragCapsuleRimHover: "rgba(200, 121, 14, 0.52)",
  dragGripDot: "rgba(18, 24, 34, 0.34)",
};

function createReactiveTheme(dark: ThemeTokens, light: ThemeTokens): ThemeTokens {
  const out = {} as ThemeTokens;
  for (const key of Object.keys(dark) as (keyof ThemeTokens)[]) {
    Object.defineProperty(out, key, {
      enumerable: true,
      get: () => (isDark() ? dark : light)[key],
    });
  }
  return out;
}

export const theme: ThemeTokens = createReactiveTheme(DARK_THEME, LIGHT_THEME);

export function useTheme(): ThemeTokens {
  return isDark() ? DARK_THEME : LIGHT_THEME;
}

export const ISLAND_WIDTH = 248;
export const ISLAND_PADDING = 10;
export const ISLAND_RADIUS = 22;
export const TILE_RADIUS = 12; // Exact concentric inner radius: 22 - 10 = 12

export const INTERACTIVE_TRANSITION = {
  cursor: "pointer" as const,
  transitionProperty: "transform, background-color, border-color, opacity",
  transitionDuration: 110,
} as const;

export const ISLAND_HEIGHTS = {
  mainIdle: 154,          // 22 chrome + 24 top + 10 gap + 98 twin tiles
  mainVoiceOnly: 124,     // 22 chrome + 24 top + 10 gap + 68 serene single acoustic card
  mainLensActive: 218,    // 154 + 10 gap + 34 strip + 6 gap + 14 gesture hint
  permissionExtra: 86,    // 76 PermissionDock (row 22 + gap 6 + drag capsule 32 + 16 chrome) + 10 gap
  prefs: 486,             // Compact viewport with smoothWheel Scroll for all 3 groups + diagnostics
  prefsNoMagnifier: 358,  // Collapsed single-row Optics group + Diagnostics fits 100% with zero scroll clipping
  prefsAudioAuthExtra: 36,
  scope: 252,             // 4 compact domain rows with balanced bottom margin + Scroll safety
  scopeNoMagnifier: 204,  // 3 voice domain rows when optics magnification is disabled
  diag: 368,              // Compact diagnostics viewport with smoothWheel Scroll
} as const;
