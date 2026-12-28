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
import { INTERACTIVE_TRANSITION, TILE_RADIUS, useTheme } from "../theme";

/**
 * Primary View — "Twin Tactile Island" (adapts into a serene Single Voice Island
 * when Screen Magnification is disabled in Preferences).
 * - Magnifier enabled (idle): 248×154 (Voice + Lens tactile tiles)
 * - Magnifier enabled (active): 248×218 (contextual Pin + compact Zoom stepper)
 * - Magnifier disabled: 248×124 (single horizontal Voice acoustic card, zero dead controls)
 */
export function TwinIslandView(props: { onQuit: () => void }) {
  const s = () => snapshot();
  const t = () => useTheme();
  const mag = () => s().magnifier;
  const magFeatureOn = () => mag().featureEnabled;
  const magActive = () => magFeatureOn() && mag().enabled;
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
          <Text style={{ fontSize: 13, fontWeight: "600", color: t().ink }}>Cue</Text>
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
              backgroundColor: s().isPulseAmber ? t().amberSoft : t().cyanSoft,
              borderWidth: 1,
              borderColor: s().isPulseAmber ? t().amberRim : t().tileLensRim,
            }}
          >
            <Text
              style={{
                fontSize: 10,
                fontWeight: "600",
                color: s().isPulseAmber ? t().amber : t().cyan,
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
              hoverStyle={{ backgroundColor: t().btnHover }}
              activeStyle={{ backgroundColor: t().btnPress, transform: [{ scale: 0.91 }] }}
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
              hoverStyle={{ backgroundColor: t().btnHover }}
              activeStyle={{ backgroundColor: t().btnPress, transform: [{ scale: 0.91 }] }}
            >
              <PowerGlyph />
            </View>
          </View>
        )}
      </View>

      {/* Silence is Golden: Permission bar only renders when an enabled feature needs attention */}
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
            backgroundColor: t().amberSoft,
            borderWidth: 1,
            borderColor: t().amberRim,
            gap: 6,
          }}
        >
          <Text style={{ flex: 1, fontSize: 10.5, fontWeight: "500", color: t().amberText, numberOfLines: 1 }}>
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
              backgroundColor: t().amber,
            }}
            hoverStyle={{ opacity: 0.92 }}
            activeStyle={{ transform: [{ scale: 0.94 }], opacity: 0.80 }}
          >
            <Text style={{ fontSize: 10, fontWeight: "700", color: t().voidInk }}>前往</Text>
          </View>
        </View>
      ) : null}

      {magFeatureOn() ? (
        /* Twin Tactile Tiles — Ergonomic 108×98 switches built for one-handed M575 flicks */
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
              backgroundColor: s().copilotEnabled ? t().tileVoiceBg : t().tileOff,
              backgroundImage: s().copilotEnabled ? t().tileVoiceOn : undefined,
              borderWidth: 1,
              borderColor: s().copilotEnabled ? t().tileVoiceRim : t().tileOffRim,
            }}
            hoverStyle={{
              backgroundColor: s().copilotEnabled ? t().tileVoiceBgHover : t().tileOffHover,
              borderColor: s().copilotEnabled ? t().tileVoiceRimHover : t().tileOffRimHover,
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
                  backgroundColor: s().copilotEnabled ? t().mintSoft : t().subtleBtn,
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
                      ? t().amber
                      : t().mint
                    : t().dotOff,
                }}
              />
            </View>
            <View style={{ gap: 2 }}>
              <Text
                style={{
                  fontSize: 13.5,
                  fontWeight: "600",
                  color: s().copilotEnabled ? t().ink : t().inkSoft,
                }}
              >
                语音
              </Text>
              <Text
                testID="tile-voice-sub"
                style={{
                  fontSize: 11,
                  fontWeight: "500",
                  color: s().copilotEnabled ? t().mintInk : t().slate,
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
              backgroundColor: magActive() ? t().tileLensBg : t().tileOff,
              backgroundImage: magActive() ? t().tileLensOn : undefined,
              borderWidth: 1,
              borderColor: magActive() ? t().tileLensRim : t().tileOffRim,
            }}
            hoverStyle={{
              backgroundColor: magActive() ? t().tileLensBgHover : t().tileOffHover,
              borderColor: magActive() ? t().tileLensRimHover : t().tileOffRimHover,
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
                  backgroundColor: magActive() ? t().cyanSoft : t().subtleBtn,
                }}
              >
                <LensGlyph active={magActive()} />
              </View>
              <View
                style={{
                  width: 6,
                  height: 6,
                  borderRadius: 3,
                  marginTop: 3,
                  marginRight: 1,
                  backgroundColor: magActive()
                    ? mag().pinned
                      ? t().amber
                      : t().cyan
                    : t().dotOff,
                }}
              />
            </View>
            <View style={{ gap: 2 }}>
              <Text
                style={{
                  fontSize: 13.5,
                  fontWeight: "600",
                  color: magActive() ? t().ink : t().inkSoft,
                }}
              >
                视窗
              </Text>
              <Text
                testID="tile-lens-sub"
                style={{
                  fontSize: 11,
                  fontWeight: "500",
                  color: magActive() ? t().cyanInk : t().slate,
                }}
              >
                {magActive() ? `${mag().formattedZoom} · 开启` : "待机"}
              </Text>
            </View>
          </View>
        </View>
      ) : (
        /* Serene Single Acoustic Island — zero dead controls when Screen Magnification is off */
        <View
          testID="tile-voice"
          role="button"
          accessibilityLabel="切换语音指令"
          onPress={() => void patchConfig({ copilotEnabled: !s().copilotEnabled })}
          style={{
            ...INTERACTIVE_TRANSITION,
            height: 68,
            borderRadius: TILE_RADIUS,
            paddingHorizontal: 12,
            flexDirection: "row",
            alignItems: "center",
            justifyContent: "space-between",
            gap: 11,
            backgroundColor: s().copilotEnabled ? t().tileVoiceBg : t().tileOff,
            backgroundImage: s().copilotEnabled ? t().tileVoiceOn : undefined,
            borderWidth: 1,
            borderColor: s().copilotEnabled ? t().tileVoiceRim : t().tileOffRim,
          }}
          hoverStyle={{
            backgroundColor: s().copilotEnabled ? t().tileVoiceBgHover : t().tileOffHover,
            borderColor: s().copilotEnabled ? t().tileVoiceRimHover : t().tileOffRimHover,
          }}
          activeStyle={{
            transform: [{ scale: 0.97 }],
            opacity: 0.88,
          }}
        >
          <View
            style={{
              width: 36,
              height: 36,
              borderRadius: 10,
              alignItems: "center",
              justifyContent: "center",
              backgroundColor: s().copilotEnabled ? t().mintSoft : t().subtleBtn,
            }}
          >
            <WaveformGlyph active={s().copilotEnabled} />
          </View>
          <View style={{ flex: 1, gap: 2 }}>
            <Text
              style={{
                fontSize: 13.5,
                fontWeight: "600",
                color: s().copilotEnabled ? t().ink : t().inkSoft,
              }}
            >
              语音
            </Text>
            <Text
              testID="tile-voice-sub"
              style={{
                fontSize: 11,
                fontWeight: "500",
                color: s().copilotEnabled ? t().mintInk : t().slate,
              }}
            >
              {voiceSub()}
            </Text>
          </View>
          <View
            style={{
              width: 7,
              height: 7,
              borderRadius: 3.5,
              marginRight: 2,
              backgroundColor: s().copilotEnabled
                ? s().isListening
                  ? t().amber
                  : t().mint
                : t().dotOff,
            }}
          />
        </View>
      )}

      {/* Contextual Strip — ONLY materializes while Reading Lens is enabled & open! */}
      {magActive() ? (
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
                backgroundColor: mag().pinned ? t().amberSoft : t().subtleBtn,
                borderWidth: 1,
                borderColor: mag().pinned ? t().amberRim : t().tileOffRim,
              }}
              hoverStyle={{
                backgroundColor: mag().pinned ? t().amberSoftHover : t().btnHover,
                borderColor: mag().pinned ? t().amberRimHover : t().tileOffRimHover,
              }}
              activeStyle={{ transform: [{ scale: 0.95 }], opacity: 0.86 }}
            >
              <Text
                style={{
                  fontSize: 11.5,
                  fontWeight: "600",
                  color: mag().pinned ? t().amber : t().inkSoft,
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
                backgroundColor: t().well,
                borderWidth: 1,
                borderColor: t().tileOffRim,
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
                  backgroundColor: t().subtleBtn,
                }}
                hoverStyle={{ backgroundColor: t().btnHover }}
                activeStyle={{ backgroundColor: t().btnPress, transform: [{ scale: 0.90 }] }}
              >
                <Text style={{ fontSize: 14, fontWeight: "500", color: t().inkSoft }}>−</Text>
              </View>
              <Text testID="zoom-value-label" style={{ fontSize: 12, fontWeight: "700", color: t().cyan }}>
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
                  backgroundColor: t().subtleBtn,
                }}
                hoverStyle={{ backgroundColor: t().btnHover }}
                activeStyle={{ backgroundColor: t().btnPress, transform: [{ scale: 0.90 }] }}
              >
                <Text style={{ fontSize: 14, fontWeight: "500", color: t().inkSoft }}>+</Text>
              </View>
            </View>
          </View>

          <Text style={{ fontSize: 9.5, lineHeight: 14, height: 14, color: t().slateDim, textAlign: "center" }}>
            Fn+滚轮 调画幅 · 加 ⌥ 调倍率 · ESC 秒关
          </Text>
        </View>
      ) : null}
    </View>
  );
}
