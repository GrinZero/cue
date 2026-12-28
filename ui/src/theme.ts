import { colorScheme } from "nsh";

/**
 * Cue Visual Design Tokens — Twin Tactile Island (Dual-Mode: Dark & Light)
 *
 * Aesthetic direction: Dieter Rams · "Less, but better."
 * - Dark mode: Anodized obsidian matte glass shell (`#131820`) with crisp specular rims.
 * - Light mode: Machined optical porcelain shell (`#F6F7F9`) with precision graphite ink.
 *
 * Every property is backed by a reactive getter reading `colorScheme()` so switching macOS
 * appearance (or `setColorScheme`) updates every surface, hairline, glyph, and badge live.
 */

export const isDark = () => colorScheme() !== "light";

const DARK_TOKENS = {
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
  switchOff: "rgba(255, 255, 255, 0.16)",
  dotOff: "rgba(255, 255, 255, 0.14)",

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
} as const;

type ThemeTokens = { [K in keyof typeof DARK_TOKENS]: string };

const LIGHT_TOKENS: ThemeTokens = {
  // Machined optical porcelain shell
  canvas: "#F6F7F9",
  canvasRim: "rgba(15, 23, 36, 0.11)",
  canvasLensRim: "rgba(11, 147, 168, 0.34)",
  canvasListeningRim: "rgba(201, 122, 18, 0.48)",

  // Tactile tile surfaces
  tileOff: "rgba(15, 23, 36, 0.042)",
  tileOffHover: "rgba(15, 23, 36, 0.075)",
  tileOffRim: "rgba(15, 23, 36, 0.085)",
  tileOffRimHover: "rgba(15, 23, 36, 0.17)",
  tileVoiceBg: "rgba(14, 159, 132, 0.085)",
  tileVoiceBgHover: "rgba(14, 159, 132, 0.14)",
  tileVoiceOn:
    "linear-gradient(145deg, rgba(14, 159, 132, 0.15) 0%, rgba(14, 159, 132, 0.05) 60%, rgba(255, 255, 255, 0.72) 100%)",
  tileVoiceRim: "rgba(14, 159, 132, 0.30)",
  tileVoiceRimHover: "rgba(14, 159, 132, 0.50)",
  tileLensBg: "rgba(11, 147, 168, 0.085)",
  tileLensBgHover: "rgba(11, 147, 168, 0.14)",
  tileLensOn:
    "linear-gradient(145deg, rgba(11, 147, 168, 0.16) 0%, rgba(11, 147, 168, 0.05) 60%, rgba(255, 255, 255, 0.72) 100%)",
  tileLensRim: "rgba(11, 147, 168, 0.32)",
  tileLensRimHover: "rgba(11, 147, 168, 0.52)",

  // Grouped preferences & interactive feedback surfaces
  groupBg: "rgba(255, 255, 255, 0.84)",
  groupRim: "rgba(15, 23, 36, 0.085)",
  hairline: "rgba(15, 23, 36, 0.075)",
  well: "rgba(15, 23, 36, 0.068)",
  thumb: "#FFFFFF",
  thumbBorder: "rgba(15, 23, 36, 0.10)",
  subtleBtn: "rgba(15, 23, 36, 0.055)",
  btnHover: "rgba(15, 23, 36, 0.095)",
  btnPress: "rgba(15, 23, 36, 0.145)",
  rowHover: "rgba(15, 23, 36, 0.045)",
  rowPress: "rgba(15, 23, 36, 0.085)",
  switchOff: "rgba(15, 23, 36, 0.18)",
  dotOff: "rgba(15, 23, 36, 0.18)",

  // Typography ink
  ink: "#121822",
  inkSoft: "rgba(18, 24, 34, 0.80)",
  slate: "rgba(62, 76, 98, 0.74)",
  slateDim: "rgba(62, 76, 98, 0.52)",

  // Semantic chromatic signals (calibrated for crisp legibility on porcelain)
  mint: "#0E9F84",
  mintSoft: "rgba(14, 159, 132, 0.13)",
  mintHover: "rgba(14, 159, 132, 0.10)",
  mintPress: "rgba(14, 159, 132, 0.18)",
  mintInk: "#0A735F",
  cyan: "#0B93A8",
  cyanSoft: "rgba(11, 147, 168, 0.13)",
  cyanInk: "#096D7E",
  amber: "#C97A12",
  amberSoft: "rgba(201, 122, 18, 0.10)",
  amberSoftHover: "rgba(201, 122, 18, 0.17)",
  amberRim: "rgba(201, 122, 18, 0.28)",
  amberRimHover: "rgba(201, 122, 18, 0.46)",
  amberText: "#7C4706",
  jade: "#129B62",
  voidInk: "#FFFFFF",

  // Signature Permission Drag Dock & Tactile Cue.app Capsule
  dragDockBg: "rgba(201, 122, 18, 0.085)",
  dragDockRim: "rgba(201, 122, 18, 0.25)",
  dragCapsuleBg: "#FFFFFF",
  dragCapsuleBgHover: "#FFFDF9",
  dragCapsuleBgActive: "rgba(201, 122, 18, 0.13)",
  dragCapsuleRim: "rgba(15, 23, 36, 0.12)",
  dragCapsuleRimHover: "rgba(201, 122, 18, 0.52)",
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

export const theme: ThemeTokens = createReactiveTheme(DARK_TOKENS, LIGHT_TOKENS);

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
  mainIdle: 154,        // 22 chrome + 24 top + 10 gap + 98 tiles
  mainLensActive: 218,  // 154 + 10 gap + 34 strip + 6 gap + 14 gesture hint
  permissionExtra: 86,  // 76 PermissionDock (row 22 + gap 6 + drag capsule 32 + 16 chrome) + 10 gap
  prefs: 468,           // Compact viewport with smoothWheel Scroll for all 3 groups + diagnostics
  prefsAudioAuthExtra: 36,
  scope: 252,           // 4 compact domain rows with balanced bottom margin + Scroll safety
  diag: 368,            // Compact diagnostics viewport with smoothWheel Scroll
} as const;
