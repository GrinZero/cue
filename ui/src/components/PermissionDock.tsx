import { Image, nativeComponent, signal, Text, View } from "nsh";
import appIcon from "../../assets/icons/AppIcon.png";
import { isDraggingAppCapsule } from "../state/runtime";
import { INTERACTIVE_TRANSITION, TILE_RADIUS, theme } from "../theme";

/**
 * Native macOS `NSDraggingSource` overlay (`ext/cue-native/src/drag_badge.rs` -> `CueAppDragView`).
 * Starts a genuine cross-application AppKit `NSDraggingSession` carrying `Bundle.main.bundleURL`
 * (`public.file-url` / `NSURL`, operations `.copy | .generic`) on the very first `mouseDragged` frame,
 * so the user can drag `Cue.app` straight into macOS System Settings -> Privacy & Security lists.
 */
const CueAppDragSurface = nativeComponent<
  { active?: boolean },
  {
    dragStart: unknown;
    dragEnd: unknown;
    tap: unknown;
    hoverEnter: unknown;
    hoverExit: unknown;
    pressDown: unknown;
  }
>("cue-native.app-drag-badge", {
  props: ["active"],
  events: ["dragStart", "dragEnd", "tap", "hoverEnter", "hoverExit", "pressDown"],
});

function GripDotsGlyph() {
  return (
    <View style={{ flexDirection: "row", gap: 2.5, alignItems: "center" }}>
      {[0, 1].map(() => (
        <View style={{ gap: 2.5 }}>
          {[0, 1, 2].map(() => (
            <View
              style={{
                width: 2.2,
                height: 2.2,
                borderRadius: 1.1,
                backgroundColor: theme.dragGripDot,
              }}
            />
          ))}
        </View>
      ))}
    </View>
  );
}

/**
 * Tactile draggable `Cue.app` capsule.
 * Visually rendered in TSX for pixel-exact dual-mode aesthetics and overlaid by `CueAppDragSurface`
 * (`NSView` + `NSDraggingSource`) so holding left mouse and moving immediately drags `Cue.app`.
 */
export function CueAppDragCapsule(props: {
  testID?: string;
  onTap?: () => void;
}) {
  const hovered = signal(false);
  const dragging = signal(false);

  const hintText = () => {
    if (dragging()) return "松手放入列表";
    if (hovered()) return "按住拖入 ↗";
    return "拖入列表 ↗";
  };

  return (
    <View
      testID={props.testID ?? "permission-drag-capsule"}
      accessibilityLabel="拖拽 Cue.app 到系统设置隐私列表"
      style={{
        position: "relative",
        height: 32,
        borderRadius: 8.5,
        paddingHorizontal: 9,
        flexDirection: "row",
        alignItems: "center",
        justifyContent: "space-between",
        backgroundColor: dragging()
          ? theme.dragCapsuleBgActive
          : hovered()
            ? theme.dragCapsuleBgHover
            : theme.dragCapsuleBg,
        borderWidth: 1,
        borderColor: dragging() || hovered() ? theme.dragCapsuleRimHover : theme.dragCapsuleRim,
        transitionProperty: "background-color, border-color, transform",
        transitionDuration: 110,
        transform: dragging() ? [{ scale: 0.985 }] : [{ scale: 1 }],
      }}
    >
      <View style={{ flexDirection: "row", alignItems: "center", gap: 7, pointerEvents: "none" }}>
        <GripDotsGlyph />
        <Image
          src={appIcon}
          style={{
            width: 18,
            height: 18,
            borderRadius: 4.5,
          }}
        />
        <Text
          style={{
            fontSize: 11.5,
            fontWeight: "600",
            color: theme.ink,
          }}
        >
          Cue.app
        </Text>
      </View>

      <Text
        testID="permission-drag-hint"
        style={{
          fontSize: 10,
          fontWeight: dragging() ? "600" : "500",
          color: dragging() ? theme.amber : theme.slate,
          pointerEvents: "none",
        }}
      >
        {hintText()}
      </Text>

      {/* Topmost native NSDraggingSource view receiving real NSEvent mouseDown / mouseDragged */}
      <CueAppDragSurface
        active={true}
        style={{
          position: "absolute",
          top: 0,
          left: 0,
          right: 0,
          bottom: 0,
        }}
        onHoverEnter={() => hovered.set(true)}
        onHoverExit={() => hovered.set(false)}
        onDragStart={() => {
          dragging.set(true);
          isDraggingAppCapsule.set(true);
        }}
        onDragEnd={() => {
          dragging.set(false);
          isDraggingAppCapsule.set(false);
        }}
        onTap={() => {
          props.onTap?.();
        }}
      />
    </View>
  );
}

/**
 * Self-explaining compact Permission Dock (76px tall, zero internal hairlines, zero walls of text).
 * Appears ONLY when Accessibility or Screen Recording is missing, and vanishes automatically once ready.
 */
export function PermissionDock(props: {
  kind: "accessibility" | "screen";
  onOpenSettings: () => void;
}) {
  const title = () => (props.kind === "accessibility" ? "开启辅助功能" : "开启屏幕录制");

  return (
    <View
      testID="permission-alert-bar"
      style={{
        height: 76,
        borderRadius: TILE_RADIUS,
        padding: 7,
        backgroundColor: theme.dragDockBg,
        borderWidth: 1,
        borderColor: theme.dragDockRim,
        justifyContent: "space-between",
      }}
    >
      {/* Row 1: Quiet Status + One-Click Native Request & Open Settings CTA */}
      <View
        style={{
          height: 22,
          paddingHorizontal: 2,
          flexDirection: "row",
          alignItems: "center",
          justifyContent: "space-between",
          gap: 6,
        }}
      >
        <View style={{ flexDirection: "row", alignItems: "center", gap: 6, flex: 1 }}>
          <View
            style={{
              width: 6,
              height: 6,
              borderRadius: 3,
              backgroundColor: theme.amber,
            }}
          />
          <Text
            testID="permission-alert-title"
            style={{
              flex: 1,
              fontSize: 11,
              fontWeight: "600",
              color: theme.amberText,
              numberOfLines: 1,
            }}
          >
            {title()}
          </Text>
        </View>

        <View
          testID="permission-alert-cta"
          role="button"
          accessibilityLabel="打开系统设置"
          onPress={props.onOpenSettings}
          style={{
            ...INTERACTIVE_TRANSITION,
            paddingHorizontal: 8,
            height: 20,
            borderRadius: 10,
            alignItems: "center",
            justifyContent: "center",
            backgroundColor: theme.amber,
          }}
          hoverStyle={{ opacity: 0.90 }}
          activeStyle={{ transform: [{ scale: 0.94 }], opacity: 0.80 }}
        >
          <Text style={{ fontSize: 10, fontWeight: "700", color: theme.voidInk }}>打开设置</Text>
        </View>
      </View>

      {/* Row 2: Signature Tactile Cue.app Drag Capsule (native NSDraggingSource) */}
      <CueAppDragCapsule onTap={props.onOpenSettings} />
    </View>
  );
}
