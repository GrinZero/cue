/**
 * Cue Visual Design Tokens — Twin Tactile Island
 *
 * Aesthetic direction: Dieter Rams · "Less, but better."
 * Default serene state is a 248×152 floating obsidian glass island housing two
 * physical-feel sensory switches (Voice & Lens), zero Hero banner, zero Tabs,
 * zero self-congratulatory status footers.
 */
export const theme = {
  // Obsidian glass shell
  canvas: "rgba(18, 23, 31, 0.96)",
  canvasRim: "rgba(255, 255, 255, 0.11)",
  canvasLensRim: "rgba(79, 217, 223, 0.28)",
  canvasListeningRim: "rgba(242, 180, 77, 0.48)",

  // Tactile tile surfaces
  tileOff: "rgba(255, 255, 255, 0.045)",
  tileOffRim: "rgba(255, 255, 255, 0.065)",
  tileVoiceOn:
    "linear-gradient(145deg, rgba(82, 224, 196, 0.22) 0%, rgba(82, 224, 196, 0.07) 58%, rgba(255, 255, 255, 0.03) 100%)",
  tileVoiceRim: "rgba(82, 224, 196, 0.30)",
  tileLensOn:
    "linear-gradient(145deg, rgba(79, 217, 223, 0.26) 0%, rgba(79, 217, 223, 0.08) 58%, rgba(255, 255, 255, 0.03) 100%)",
  tileLensRim: "rgba(79, 217, 223, 0.34)",

  // Grouped preferences surfaces
  groupBg: "rgba(255, 255, 255, 0.042)",
  groupRim: "rgba(255, 255, 255, 0.06)",
  hairline: "rgba(255, 255, 255, 0.065)",
  well: "rgba(0, 0, 0, 0.34)",
  thumb: "rgba(255, 255, 255, 0.14)",
  subtleBtn: "rgba(255, 255, 255, 0.055)",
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

export const ISLAND_HEIGHTS = {
  mainIdle: 152,
  mainLensActive: 214,
  permissionExtra: 44,
  prefs: 446,
  scope: 294,
  diag: 392,
} as const;
