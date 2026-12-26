/**
 * Cue Visual Design Tokens — Borderless Obsidian Luminance Layering
 *
 * Aesthetic direction: "Less is most, we can be less."
 * Hierarchy comes from quiet dark-glass luminance steps, soft ambient Hero glow,
 * and generous breathing room — never chalky 1px wireframe boxes or full-width rules.
 * Strictly two semantic chromatic signals:
 * - Focal Amber (#F2B44D): voice listening, fired shortcuts, pinned lens, pending permissions.
 * - Optic Cyan (#4FD9DF): active reading lens, active tab underline, optical presets.
 */
export const theme = {
  // Borderless dark-glass tonal ramp (luminance layering instead of wireframes)
  canvas: "rgba(14, 17, 23, 0.96)",
  heroBase: "rgba(22, 27, 36, 0.92)",
  heroGlow:
    "linear-gradient(125deg, rgba(79, 217, 223, 0.11) 0%, rgba(22, 27, 36, 0.88) 46%, rgba(242, 180, 77, 0.12) 100%)",
  heroListeningGlow:
    "linear-gradient(125deg, rgba(242, 180, 77, 0.22) 0%, rgba(26, 24, 28, 0.92) 55%, rgba(242, 180, 77, 0.14) 100%)",
  card: "rgba(255, 255, 255, 0.045)",
  cardRaised: "rgba(255, 255, 255, 0.082)",
  well: "rgba(0, 0, 0, 0.28)",
  thumb: "rgba(255, 255, 255, 0.12)",

  // Whisper-thin rims (used ONLY on outer glass shell & focal selected preset/listening state)
  shellRim: "rgba(255, 255, 255, 0.085)",
  whisperLine: "rgba(255, 255, 255, 0.05)",
  rimListening: "rgba(242, 180, 77, 0.55)",
  rimCyan: "rgba(79, 217, 223, 0.42)",
  rimAmber: "rgba(242, 180, 77, 0.45)",

  // Typography ink
  ink: "#F2F5FA",
  inkSoft: "rgba(242, 245, 250, 0.84)",
  slate: "#8D98AB",
  slateDim: "rgba(141, 152, 171, 0.66)",

  // Semantic chromatic signals + ready jade
  amber: "#F2B44D",
  amberSoft: "rgba(242, 180, 77, 0.15)",
  cyan: "#4FD9DF",
  cyanSoft: "rgba(79, 217, 223, 0.14)",
  cyanTile: "rgba(79, 217, 223, 0.11)",
  jade: "#61DA9F",
  voidInk: "#0B0E14",
} as const;

export const HUB_PANEL_SIZE = { width: 384, height: 616 } as const;
