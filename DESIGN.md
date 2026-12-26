# VoiceMouse Workbench — Design Standards & Motion Inventory

## Visual Language
- **Target**: macOS Desktop (Native Shell AppKit host, default `1320×860`, responsive from `1040×720` up).
- **Aesthetic**: Restrained, high-information-density hardware & on-device neural instrumentation console.
- **Tokens**: All colors come strictly from semantic tokens in `theme.json` (`background`, `card`, `sidebar`, `muted`, `border`, `foreground`, `muted-foreground`, `verified`, `warning`, `destructive`, `signal`, `neural`, `hardware-*`, `chart-bar-*`), supporting both Light and Dark appearances via `setColorScheme`.
- **Icons**: Drawn vector icons via `workbench/ui/Icon.tsx` (`Canvas`), zero emoji/text-glyph icons.

## Motion Inventory
| Element / Transition | Trigger | Native Tool & Tokens | Reduced Motion |
|---|---|---|---|
| Tab navigation indicator | Switching between Telemetry / Button Matrix / Commands & L1 | `Tabs` native spring `indicatorClass` | Instant snap (handled by NSH `Tabs`) |
| Button press feedback | Pointer / keyboard activation | `transition duration-150 active:scale-[0.98]` | `motion-reduce:transition-none motion-reduce:active:scale-100` |
| Switch thumb slide | Toggling copilot, HUD pill, command rules, L1 | `Switch` `transition-transform duration-150` | `motion-reduce:transition-none` |
| Mode segmented toggle | Switching Preview vs Live execution mode | `transition-colors duration-150` | `motion-reduce:transition-none` |
| Hardware key signal pad | Physical/synthetic `▲`, `▼`, `Fn` press & hold | `transition-colors duration-100` + live `ms` readout | Immediate state fill |
| Neural probability bars | Live session arrival or Playground inference | Width bound to real softmax probability (`0..100%`) | Direct layout update |
