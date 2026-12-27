/**
 * Cue Visual Design Tokens — Twin Tactile Island
 *
 * Aesthetic direction: Dieter Rams · "Less, but better."
 * Default serene state is a 248×152 floating obsidian glass island housing two
 * physical-feel sensory switches (Voice & Lens), zero Hero banner, zero Tabs,
 * zero self-congratulatory status footers.
 */
export const theme = {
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
  tileVoiceOn:
    "linear-gradient(145deg, rgba(82, 224, 196, 0.22) 0%, rgba(82, 224, 196, 0.07) 58%, rgba(255, 255, 255, 0.03) 100%)",
  tileVoiceRim: "rgba(82, 224, 196, 0.30)",
  tileVoiceRimHover: "rgba(82, 224, 196, 0.52)",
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
  subtleBtn: "rgba(255, 255, 255, 0.055)",
  btnHover: "rgba(255, 255, 255, 0.11)",
  btnPress: "rgba(255, 255, 255, 0.17)",
  rowHover: "rgba(255, 255, 255, 0.055)",
  rowPress: "rgba(255, 255, 255, 0.10)",
  switchOff: "rgba(255, 255, 255, 0.16)",

  // Typography ink
  ink: "#F4F7FB",
  inkSoft: "rgba(244, 247, 251, 0.78)",
  slate: "rgba(164, 177, 198, 0.70)",
  slateDim: "rgba(164, 177, 198, 0.48)",

  // Semantic chromatic signals
  mint: "#52E0C4",
  mintSoft: "rgba(82, 224, 196, 0.18)",
  mintInk: "rgba(170, 246, 228, 0.90)",
  cyan: "#4FD9DF",
  cyanSoft: "rgba(79, 217, 223, 0.20)",
  cyanInk: "rgba(174, 244, 248, 0.92)",
  amber: "#F2B44D",
  amberSoft: "rgba(242, 180, 77, 0.14)",
  amberRim: "rgba(242, 180, 77, 0.28)",
  amberText: "#FCE2B6",
  jade: "#61DA9F",
  voidInk: "#0B0E14",
} as const;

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
  permissionExtra: 42,  // 32 bar + 10 gap
  prefs: 468,           // Compact viewport with smoothWheel Scroll for all 3 groups + diagnostics
  prefsAudioAuthExtra: 36,
  scope: 252,           // 4 compact domain rows with balanced bottom margin + Scroll safety
  diag: 368,            // Compact diagnostics viewport with smoothWheel Scroll
} as const;
