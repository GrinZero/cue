/**
 * Cue Visual Design Tokens — Quiet Optical-Acoustic Precision Instrument
 *
 * Aesthetic direction: "Less is most, we can be less."
 * Disciplined translucent obsidian glass over native macOS behind-window popover blur,
 * hairline Fresnel rims, porcelain ink typography, and strictly two semantic chromatic signals:
 * - Focal Amber (#F2B44D): voice listening, fired shortcuts, pinned lens, pending permissions.
 * - Optic Cyan (#4FD9DF): active reading lens, live readiness, optical presets.
 */
export const theme = {
  // Surfaces (machined frosted obsidian)
  glassBase: "rgba(11, 14, 20, 0.94)",
  heroSurface: "rgba(17, 23, 34, 0.96)",
  surfaceQuiet: "rgba(255, 255, 255, 0.048)",
  surfaceRaised: "rgba(255, 255, 255, 0.088)",
  surfaceRecessed: "rgba(0, 0, 0, 0.30)",

  // Hairlines & Fresnel edges
  hairline: "rgba(220, 231, 255, 0.10)",
  rimOuter: "rgba(220, 231, 255, 0.20)",
  rimListening: "rgba(242, 180, 77, 0.72)",
  rimCyan: "rgba(79, 217, 223, 0.42)",
  rimAmber: "rgba(242, 180, 77, 0.46)",

  // Typography ink
  ink: "#F2F5FA",
  inkSoft: "rgba(242, 245, 250, 0.82)",
  slate: "#8D98AB",
  slateDim: "rgba(141, 152, 171, 0.72)",

  // Strictly two semantic chromatic signals + ready jade
  amber: "#F2B44D",
  amberSoft: "rgba(242, 180, 77, 0.15)",
  cyan: "#4FD9DF",
  cyanSoft: "rgba(79, 217, 223, 0.14)",
  jade: "#61DA9F",
  jadeSoft: "rgba(97, 218, 159, 0.14)",
  voidInk: "#0B0E14",
} as const;

export const HUB_PANEL_SIZE = { width: 384, height: 612 } as const;
