import { nativeComponent, View } from "nsh";
import { panelView, snapshot } from "./state/runtime";
import { computeIslandSize } from "./state/selectors";
import { ISLAND_PADDING, ISLAND_RADIUS, useTheme } from "./theme";
import { DiagnosticsView } from "./views/DiagnosticsView";
import { PrefsView } from "./views/PrefsView";
import { ScopeView } from "./views/ScopeView";
import { TwinIslandView } from "./views/TwinIslandView";

/**
 * Zero-interaction macOS NSView probe (`ext/cue-native/src/window_probe.rs`).
 * Reports this popup NSPanel's real `CGWindowID` to Swift `CueRuntime` so
 * `ScreenCaptureKit` excludes it (zero mirror recursion), elevates the popup to
 * `.popUpMenu` above all regular windows, and notifies `CGEventTap` ESC dismiss.
 */
const CueWindowProbe = nativeComponent<{ active: boolean }>("cue-native.window-probe", {
  props: ["active"],
});

export function HubPanel(props: {
  onFocusRequest: () => void;
  onQuit: () => void;
}) {
  const s = () => snapshot();
  const t = () => useTheme();
  const view = () => panelView();
  const size = () => computeIslandSize(s(), view());
  const borderColor = () => {
    if (s().isListening) return t().canvasListeningRim;
    if (view() === "main" && s().magnifier.featureEnabled && s().magnifier.enabled) {
      return t().canvasLensRim;
    }
    return t().canvasRim;
  };

  return (
    <View
      testID="cue-hub-root"
      style={{
        width: size().width,
        height: size().height,
        borderRadius: ISLAND_RADIUS,
        padding: ISLAND_PADDING,
        overflow: "hidden",
        backgroundColor: t().canvas,
        borderWidth: 1,
        borderColor: borderColor(),
      }}
    >
      {/* Hidden 0x0 native NSView probe: binds CGWindowID & enforces topmost popup level */}
      <CueWindowProbe active={true} style={{ position: "absolute", width: 0, height: 0 }} />

      {view() === "main" ? (
        <TwinIslandView onQuit={props.onQuit} />
      ) : view() === "prefs" ? (
        <PrefsView />
      ) : view() === "scope" ? (
        <ScopeView />
      ) : (
        <DiagnosticsView onFocusRequest={props.onFocusRequest} />
      )}
    </View>
  );
}
