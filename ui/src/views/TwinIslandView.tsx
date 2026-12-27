import { Image, Text, View } from "nsh";
import appIcon from "../../assets/icons/AppIcon.png";
import { LensGlyph, PowerGlyph, SlidersGlyph, WaveformGlyph } from "../components/Glyphs";
import {
  patchConfig,
  requestPermission,
  stepZoom,
  toggleMagnifier,
  toggleMagnifierPin,
} from "../state/actions";
import { panelView, snapshot } from "../state/runtime";
import { hasMissingPermission } from "../state/selectors";
import { INTERACTIVE_TRANSITION, TILE_RADIUS, theme } from "../theme";

/**
 * Primary View — "Twin Tactile Island"
 * Default idle size: 248×152 (only 4 interactive controls: Voice tile, Lens tile, Prefs, Quit).
 * Breathes open to 248×214 ONLY while the Reading Lens is active (Pin + compact Zoom stepper).
 */
export function TwinIslandView(props: { onQuit: () => void }) {
  const s = () => snapshot();
  const mag = () => s().magnifier;
  const missingPerm = () => hasMissingPermission(s()) && !s().noTapMode;
  const voiceSub = () => {
    if (!s().model.ready) return "暂不可用";
    if (!s().copilotEnabled) return "已暂停";
    if (s().isListening) return "聆听中…";
    if (s().executionMode === "preview") return "仅预览";
    return "按住 Fn";
  };

  return (
    <View style={{ flex: 1, gap: 10 }}>
      {/* Whisper 24px Top Chrome (No Hero banner, no tabs) */}
      <View
        style={{
          height: 24,
          paddingHorizontal: 2,
          flexDirection: "row",
          alignItems: "center",
          justifyContent: "space-between",
        }}
      >
        <View style={{ flexDirection: "row", alignItems: "center", gap: 7 }}>
          <Image
            src={appIcon}
            style={{
              width: 17,
              height: 17,
              borderRadius: 4.5,
              opacity: s().copilotEnabled ? 1 : 0.5,
            }}
          />
          <Text style={{ fontSize: 13, fontWeight: "600", color: theme.ink }}>Cue</Text>
        </View>

        {s().pulseBanner ? (
          <View
            testID="pulse-echo-pill"
            style={{
              paddingHorizontal: 8,
              height: 20,
              borderRadius: 10,
              alignItems: "center",
              justifyContent: "center",
              backgroundColor: s().isPulseAmber ? theme.amberSoft : theme.cyanSoft,
              borderWidth: 1,
              borderColor: s().isPulseAmber ? theme.amberRim : theme.tileLensRim,
            }}
          >
            <Text
              style={{
                fontSize: 10,
                fontWeight: "600",
                color: s().isPulseAmber ? theme.amber : theme.cyan,
                numberOfLines: 1,
              }}
            >
              {s().pulseBanner}
            </Text>
          </View>
        ) : (
          <View style={{ flexDirection: "row", alignItems: "center", gap: 4 }}>
            <View
              testID="open-prefs-btn"
              role="button"
              accessibilityLabel="偏好"
              onPress={() => panelView.set("prefs")}
              style={{
                ...INTERACTIVE_TRANSITION,
                width: 24,
                height: 24,
                borderRadius: 7,
                alignItems: "center",
                justifyContent: "center",
                backgroundColor: "transparent",
              }}
              hoverStyle={{ backgroundColor: theme.btnHover }}
              activeStyle={{ backgroundColor: theme.btnPress, transform: [{ scale: 0.91 }] }}
            >
              <SlidersGlyph />
            </View>
            <View
              testID="quit-cue-btn"
              role="button"
              accessibilityLabel="退出 Cue"
              onPress={props.onQuit}
              style={{
                ...INTERACTIVE_TRANSITION,
                width: 24,
                height: 24,
                borderRadius: 7,
                alignItems: "center",
                justifyContent: "center",
                backgroundColor: "transparent",
              }}
              hoverStyle={{ backgroundColor: theme.btnHover }}
              activeStyle={{ backgroundColor: theme.btnPress, transform: [{ scale: 0.91 }] }}
            >
              <PowerGlyph />
            </View>
          </View>
        )}
      </View>

      {/* Silence is Golden: Permission bar only renders when something actually needs attention */}
      {missingPerm() ? (
        <View
          testID="permission-alert-bar"
          style={{
            height: 32,
            flexDirection: "row",
            alignItems: "center",
            justifyContent: "space-between",
            paddingHorizontal: 9,
            borderRadius: 10,
            backgroundColor: theme.amberSoft,
            borderWidth: 1,
            borderColor: theme.amberRim,
            gap: 6,
          }}
        >
          <Text style={{ flex: 1, fontSize: 10.5, fontWeight: "500", color: theme.amberText, numberOfLines: 1 }}>
            {!s().permissions.accessibility ? "开启辅助功能以监听 Fn" : "开启屏幕录制以启用视窗"}
          </Text>
          <View
            testID="permission-alert-cta"
            role="button"
            accessibilityLabel="前往授权"
            onPress={() => void requestPermission(!s().permissions.accessibility ? "accessibility" : "screen")}
            style={{
              ...INTERACTIVE_TRANSITION,
              paddingHorizontal: 8,
              height: 20,
              borderRadius: 10,
              alignItems: "center",
              justifyContent: "center",
              backgroundColor: theme.amber,
            }}
            hoverStyle={{ opacity: 0.92 }}
            activeStyle={{ transform: [{ scale: 0.94 }], opacity: 0.80 }}
          >
            <Text style={{ fontSize: 10, fontWeight: "700", color: theme.voidInk }}>前往</Text>
          </View>
        </View>
      ) : null}

      {/* Twin Tactile Tiles — Ergonomic 108×98 switches built for one-handed M575 flicks */}
      <View style={{ flexDirection: "row", gap: 8 }}>
        {/* Left Tile: Voice Copilot (On / Paused) */}
        <View
          testID="tile-voice"
          role="button"
          accessibilityLabel="切换语音指令"
          onPress={() => void patchConfig({ copilotEnabled: !s().copilotEnabled })}
          style={{
            ...INTERACTIVE_TRANSITION,
            flex: 1,
            height: 98,
            borderRadius: TILE_RADIUS,
            paddingHorizontal: 11,
            paddingTop: 11,
            paddingBottom: 11,
            justifyContent: "space-between",
            backgroundColor: s().copilotEnabled ? "rgba(82, 224, 196, 0.08)" : theme.tileOff,
            backgroundImage: s().copilotEnabled ? theme.tileVoiceOn : undefined,
            borderWidth: 1,
            borderColor: s().copilotEnabled ? theme.tileVoiceRim : theme.tileOffRim,
          }}
          hoverStyle={{
            backgroundColor: s().copilotEnabled ? "rgba(82, 224, 196, 0.13)" : theme.tileOffHover,
            borderColor: s().copilotEnabled ? theme.tileVoiceRimHover : theme.tileOffRimHover,
          }}
          activeStyle={{
            transform: [{ scale: 0.965 }],
            opacity: 0.88,
          }}
        >
          <View style={{ flexDirection: "row", alignItems: "flex-start", justifyContent: "space-between" }}>
            <View
              style={{
                width: 32,
                height: 32,
                borderRadius: 9,
                alignItems: "center",
                justifyContent: "center",
                backgroundColor: s().copilotEnabled ? theme.mintSoft : theme.subtleBtn,
              }}
            >
              <WaveformGlyph active={s().copilotEnabled} />
            </View>
            <View
              style={{
                width: 6,
                height: 6,
                borderRadius: 3,
                marginTop: 3,
                marginRight: 1,
                backgroundColor: s().copilotEnabled
                  ? s().isListening
                    ? theme.amber
                    : theme.mint
                  : "rgba(255, 255, 255, 0.14)",
              }}
            />
          </View>
          <View style={{ gap: 2 }}>
            <Text
              style={{
                fontSize: 13.5,
                fontWeight: "600",
                color: s().copilotEnabled ? theme.ink : theme.inkSoft,
              }}
            >
              语音
            </Text>
            <Text
              testID="tile-voice-sub"
              style={{
                fontSize: 11,
                fontWeight: "500",
                color: s().copilotEnabled ? theme.mintInk : theme.slate,
              }}
            >
              {voiceSub()}
            </Text>
          </View>
        </View>

        {/* Right Tile: Optical Reading Lens (On / Standby) */}
        <View
          testID="tile-lens"
          role="button"
          accessibilityLabel="切换阅读视窗"
          onPress={() => void toggleMagnifier()}
          style={{
            ...INTERACTIVE_TRANSITION,
            flex: 1,
            height: 98,
            borderRadius: TILE_RADIUS,
            paddingHorizontal: 11,
            paddingTop: 11,
            paddingBottom: 11,
            justifyContent: "space-between",
            backgroundColor: mag().enabled ? "rgba(79, 217, 223, 0.09)" : theme.tileOff,
            backgroundImage: mag().enabled ? theme.tileLensOn : undefined,
            borderWidth: 1,
            borderColor: mag().enabled ? theme.tileLensRim : theme.tileOffRim,
          }}
          hoverStyle={{
            backgroundColor: mag().enabled ? "rgba(79, 217, 223, 0.14)" : theme.tileOffHover,
            borderColor: mag().enabled ? theme.tileLensRimHover : theme.tileOffRimHover,
          }}
          activeStyle={{
            transform: [{ scale: 0.965 }],
            opacity: 0.88,
          }}
        >
          <View style={{ flexDirection: "row", alignItems: "flex-start", justifyContent: "space-between" }}>
            <View
              style={{
                width: 32,
                height: 32,
                borderRadius: 9,
                alignItems: "center",
                justifyContent: "center",
                backgroundColor: mag().enabled ? theme.cyanSoft : theme.subtleBtn,
              }}
            >
              <LensGlyph active={mag().enabled} />
            </View>
            <View
              style={{
                width: 6,
                height: 6,
                borderRadius: 3,
                marginTop: 3,
                marginRight: 1,
                backgroundColor: mag().enabled
                  ? mag().pinned
                    ? theme.amber
                    : theme.cyan
                  : "rgba(255, 255, 255, 0.14)",
              }}
            />
          </View>
          <View style={{ gap: 2 }}>
            <Text
              style={{
                fontSize: 13.5,
                fontWeight: "600",
                color: mag().enabled ? theme.ink : theme.inkSoft,
              }}
            >
              视窗
            </Text>
            <Text
              testID="tile-lens-sub"
              style={{
                fontSize: 11,
                fontWeight: "500",
                color: mag().enabled ? theme.cyanInk : theme.slate,
              }}
            >
              {mag().enabled ? `${mag().formattedZoom} · 开启` : "待机"}
            </Text>
          </View>
        </View>
      </View>

      {/* Contextual Strip — ONLY materializes while Reading Lens is open! */}
      {mag().enabled ? (
        <View style={{ gap: 6 }}>
          <View style={{ flexDirection: "row", alignItems: "center", gap: 7 }}>
            <View
              testID="lens-pin-btn"
              role="button"
              accessibilityLabel={mag().pinned ? "取消钉住" : "钉住"}
              onPress={() => void toggleMagnifierPin()}
              style={{
                ...INTERACTIVE_TRANSITION,
                height: 34,
                paddingHorizontal: 11,
                borderRadius: 11,
                alignItems: "center",
                justifyContent: "center",
                backgroundColor: mag().pinned ? theme.amberSoft : theme.subtleBtn,
                borderWidth: 1,
                borderColor: mag().pinned ? theme.amberRim : theme.tileOffRim,
              }}
              hoverStyle={{
                backgroundColor: mag().pinned ? "rgba(242, 180, 77, 0.22)" : theme.btnHover,
                borderColor: mag().pinned ? "rgba(242, 180, 77, 0.45)" : theme.tileOffRimHover,
              }}
              activeStyle={{ transform: [{ scale: 0.95 }], opacity: 0.86 }}
            >
              <Text
                style={{
                  fontSize: 11.5,
                  fontWeight: "600",
                  color: mag().pinned ? theme.amber : theme.inkSoft,
                }}
              >
                {mag().pinned ? "已钉住" : "钉住"}
              </Text>
            </View>

            <View
              style={{
                flex: 1,
                height: 34,
                borderRadius: 11,
                paddingHorizontal: 4,
                flexDirection: "row",
                alignItems: "center",
                justifyContent: "space-between",
                backgroundColor: theme.well,
                borderWidth: 1,
                borderColor: theme.tileOffRim,
              }}
            >
              <View
                testID="zoom-minus-btn"
                role="button"
                accessibilityLabel="减小倍率"
                onPress={() => void stepZoom(-0.25)}
                style={{
                  ...INTERACTIVE_TRANSITION,
                  width: 26,
                  height: 26,
                  borderRadius: 8,
                  alignItems: "center",
                  justifyContent: "center",
                  backgroundColor: theme.subtleBtn,
                }}
                hoverStyle={{ backgroundColor: theme.btnHover }}
                activeStyle={{ backgroundColor: theme.btnPress, transform: [{ scale: 0.90 }] }}
              >
                <Text style={{ fontSize: 14, fontWeight: "500", color: theme.inkSoft }}>−</Text>
              </View>
              <Text testID="zoom-value-label" style={{ fontSize: 12, fontWeight: "700", color: theme.cyan }}>
                {mag().formattedZoom}
              </Text>
              <View
                testID="zoom-plus-btn"
                role="button"
                accessibilityLabel="增大倍率"
                onPress={() => void stepZoom(0.25)}
                style={{
                  ...INTERACTIVE_TRANSITION,
                  width: 26,
                  height: 26,
                  borderRadius: 8,
                  alignItems: "center",
                  justifyContent: "center",
                  backgroundColor: theme.subtleBtn,
                }}
                hoverStyle={{ backgroundColor: theme.btnHover }}
                activeStyle={{ backgroundColor: theme.btnPress, transform: [{ scale: 0.90 }] }}
              >
                <Text style={{ fontSize: 14, fontWeight: "500", color: theme.inkSoft }}>+</Text>
              </View>
            </View>
          </View>

          <Text style={{ fontSize: 9.5, lineHeight: 14, height: 14, color: theme.slateDim, textAlign: "center" }}>
            Fn+滚轮 调画幅 · 加 ⌥ 调倍率 · ESC 秒关
          </Text>
        </View>
      ) : null}
    </View>
  );
}
