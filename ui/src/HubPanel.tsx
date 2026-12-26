import { Image, nativeComponent, Scroll, Text, View } from "nsh";
import { Input } from "nsh/base";
import appIcon from "../assets/icons/AppIcon.png";
import {
  activeTab,
  applyPreset,
  cycleCoreMode,
  hasMissingPermission,
  patchConfig,
  patchMagnifier,
  playgroundResult,
  playgroundText,
  previewOrb,
  requestPermission,
  runPlayground,
  secondaryStatusCopy,
  setOrbMode,
  snapshot,
  stepArea,
  stepZoom,
  toggleCommandRule,
  toggleMagnifier,
  toggleMagnifierPin,
  type HubTab,
} from "./store";
import { HUB_PANEL_SIZE, theme } from "./theme";

/**
 * Zero-interaction macOS NSView probe (`ext/cue-native/src/window_probe.rs`).
 * Reports this popup NSPanel's real `CGWindowID` to Swift `CueRuntime` so
 * `ScreenCaptureKit` excludes it (zero mirror recursion) and `CGEventTap` ESC
 * dismisses it synchronously.
 */
const CueWindowProbe = nativeComponent<{ active: boolean }>("cue-native.window-probe", {
  props: ["active"],
});

const TABS: { id: HubTab; label: string }[] = [
  { id: "hub", label: "总览" },
  { id: "intent", label: "意图" },
  { id: "optics", label: "视界" },
  { id: "settings", label: "设置" },
];

const QUICK_SAMPLES = ["帮我贴一下", "钉在屏幕上", "打开放大镜"];

const PRESETS = [
  { id: "compact", label: "卡片", size: "480×300" },
  { id: "balanced", label: "整段", size: "820×520" },
  { id: "large", label: "半屏", size: "1120×700" },
  { id: "codeStrip", label: "横幅", size: "1280×420" },
];

const ORB_MODES = [
  { id: "smartAuto", label: "按需" },
  { id: "alwaysCompact", label: "常驻" },
  { id: "hidden", label: "隐藏" },
];

export function HubPanel(props: {
  onFocusRequest: () => void;
  onQuit: () => void;
}) {
  const s = () => snapshot();
  const missingPerm = () => hasMissingPermission(s()) && !s().noTapMode;

  return (
    <View
      testID="cue-hub-root"
      style={{
        width: HUB_PANEL_SIZE.width,
        height: HUB_PANEL_SIZE.height,
        borderRadius: 18,
        overflow: "hidden",
        backgroundColor: theme.glassBase,
        borderWidth: 1,
        borderColor: s().isListening ? theme.rimListening : theme.rimOuter,
      }}
    >
      {/* Hidden 0x0 native NSView probe: binds this NSPanel's true CGWindowID */}
      <CueWindowProbe active={true} style={{ position: "absolute", width: 0, height: 0 }} />

      {/* 1. Signature Optical Aperture Hero */}
      <View style={{ paddingHorizontal: 14, paddingTop: 12, paddingBottom: 9 }}>
        <OpticalHero onToggleMagnifier={() => void toggleMagnifier()} onCycleMode={() => void cycleCoreMode()} />
      </View>

      {/* 2. Restrained 4-Tab Segmented Bar */}
      <View style={{ paddingHorizontal: 14, paddingBottom: 9 }}>
        <View
          style={{
            flexDirection: "row",
            gap: 3,
            padding: 3,
            borderRadius: 11,
            backgroundColor: theme.surfaceRecessed,
            borderWidth: 1,
            borderColor: theme.hairline,
          }}
        >
          {TABS.map((tab) => {
            const selected = () => activeTab() === tab.id;
            return (
              <View
                testID={`tab-${tab.id}`}
                role="button"
                accessibilityLabel={tab.label}
                onPress={() => activeTab.set(tab.id)}
                style={{
                  flex: 1,
                  height: 30,
                  borderRadius: 8,
                  alignItems: "center",
                  justifyContent: "center",
                  flexDirection: "row",
                  gap: 4,
                  backgroundColor: selected() ? "rgba(255,255,255,0.12)" : "transparent",
                  borderWidth: selected() ? 1 : 0,
                  borderColor: selected() ? theme.rimOuter : "transparent",
                }}
              >
                <Text
                  style={{
                    fontSize: 12,
                    fontWeight: selected() ? "600" : "500",
                    color: selected() ? theme.ink : theme.slate,
                  }}
                >
                  {tab.label}
                </Text>
                {tab.id === "settings" && missingPerm() ? (
                  <View
                    style={{
                      width: 5,
                      height: 5,
                      borderRadius: 3,
                      backgroundColor: theme.amber,
                    }}
                  />
                ) : null}
              </View>
            );
          })}
        </View>
      </View>

      <View style={{ height: 1, backgroundColor: theme.hairline }} />

      {/* 3. Active Pane */}
      <View style={{ flex: 1, overflow: "hidden" }}>
        {activeTab() === "hub" ? (
          <OverviewPane onFocusRequest={props.onFocusRequest} />
        ) : activeTab() === "intent" ? (
          <IntentPane onFocusRequest={props.onFocusRequest} />
        ) : activeTab() === "optics" ? (
          <OpticsPane />
        ) : (
          <SettingsPane />
        )}
      </View>

      <View style={{ height: 1, backgroundColor: theme.hairline }} />

      {/* 4. Calm Single-Process Utility Footer (Zero TCP ports) */}
      <View
        style={{
          flexDirection: "row",
          alignItems: "center",
          justifyContent: "space-between",
          paddingHorizontal: 14,
          paddingVertical: 9,
        }}
      >
        <View style={{ flexDirection: "row", alignItems: "center", gap: 7 }}>
          <View
            style={{
              width: 6,
              height: 6,
              borderRadius: 3,
              backgroundColor: !s().model.ready || missingPerm() ? theme.amber : theme.jade,
            }}
          />
          <Text style={{ fontSize: 10.5, color: theme.slate }}>
            {!s().model.ready
              ? "模型降级 · 普通听写已保护"
              : missingPerm()
                ? "部分系统权限待开启"
                : s().noTapMode
                  ? "隔离预览模式 · 单进程原生"
                  : `单进程原生 · ${s().model.format}`}
          </Text>
        </View>

        <View
          testID="quit-cue-btn"
          role="button"
          accessibilityLabel="退出 Cue"
          onPress={props.onQuit}
          style={{
            paddingHorizontal: 10,
            height: 24,
            borderRadius: 12,
            alignItems: "center",
            justifyContent: "center",
            backgroundColor: theme.surfaceQuiet,
            borderWidth: 1,
            borderColor: theme.hairline,
          }}
        >
          <Text style={{ fontSize: 10.5, fontWeight: "500", color: theme.slate }}>退出</Text>
        </View>
      </View>
    </View>
  );
}

function OpticalHero(props: {
  onCycleMode: () => void;
  onToggleMagnifier: () => void;
}) {
  const s = () => snapshot();
  const mag = () => s().magnifier;
  const modeBadge = () => {
    if (!s().copilotEnabled) return { label: "暂停", color: theme.slate, bg: theme.surfaceQuiet };
    return s().executionMode === "live"
      ? { label: "实时", color: theme.cyan, bg: theme.cyanSoft }
      : { label: "预览", color: theme.amber, bg: theme.amberSoft };
  };
  const ringColor = () => {
    if (s().isListening) return theme.amber;
    if (!s().copilotEnabled) return theme.slateDim;
    if (mag().enabled) return theme.cyan;
    return theme.rimOuter;
  };

  return (
    <View
      style={{
        height: 78,
        borderRadius: 14,
        paddingHorizontal: 12,
        flexDirection: "row",
        alignItems: "center",
        gap: 11,
        backgroundColor: theme.heroSurface,
        borderWidth: 1,
        borderColor: s().isListening ? theme.rimAmber : theme.hairline,
      }}
    >
      {/* G1-Mint Brand Mark Badge (click cycles Live / Preview / Paused) */}
      <View
        testID="hero-aperture-btn"
        role="button"
        accessibilityLabel="切换核心模式"
        onPress={props.onCycleMode}
        style={{
          width: 46,
          height: 46,
          borderRadius: 13,
          padding: 2,
          alignItems: "center",
          justifyContent: "center",
          borderWidth: 1.5,
          borderColor: ringColor(),
          backgroundColor: s().isListening
            ? theme.amberSoft
            : mag().enabled
              ? theme.cyanSoft
              : "rgba(11, 14, 20, 0.72)",
        }}
      >
        <Image
          src={appIcon}
          style={{
            width: 38,
            height: 38,
            borderRadius: 9,
            opacity: s().copilotEnabled ? 1 : 0.45,
          }}
        />
      </View>

      {/* Title + Live Status Line */}
      <View style={{ flex: 1, gap: 3 }}>
        <View style={{ flexDirection: "row", alignItems: "center", gap: 6 }}>
          <Text style={{ fontSize: 16, fontWeight: "700", color: theme.ink }}>Cue</Text>
          <View
            style={{
              paddingHorizontal: 7,
              height: 18,
              borderRadius: 9,
              alignItems: "center",
              justifyContent: "center",
              backgroundColor: modeBadge().bg,
            }}
          >
            <Text style={{ fontSize: 10, fontWeight: "600", color: modeBadge().color }}>
              {modeBadge().label}
            </Text>
          </View>
        </View>
        <Text
          style={{
            fontSize: 11,
            fontWeight: "500",
            numberOfLines: 1,
            color: s().pulseBanner
              ? s().isPulseAmber
                ? theme.amber
                : theme.cyan
              : theme.slate,
          }}
        >
          {secondaryStatusCopy(s())}
        </Text>
      </View>

      {/* Quick Reading Pane Toggle */}
      <View
        testID="hero-magnifier-toggle"
        role="button"
        accessibilityLabel="开关阅读视窗"
        onPress={props.onToggleMagnifier}
        style={{
          width: 58,
          height: 44,
          borderRadius: 11,
          alignItems: "center",
          justifyContent: "center",
          gap: 2,
          backgroundColor: mag().enabled
            ? mag().pinned
              ? theme.amberSoft
              : theme.cyanSoft
            : theme.surfaceQuiet,
          borderWidth: 1,
          borderColor: mag().enabled
            ? mag().pinned
              ? theme.rimAmber
              : theme.rimCyan
            : theme.hairline,
        }}
      >
        <Text
          style={{
            fontSize: 11.5,
            fontWeight: "700",
            color: mag().enabled ? (mag().pinned ? theme.amber : theme.cyan) : theme.inkSoft,
          }}
        >
          {mag().enabled ? (mag().pinned ? "已钉" : mag().formattedZoom) : "视窗"}
        </Text>
        <Text style={{ fontSize: 9.5, color: theme.slate }}>
          {mag().enabled ? "开启" : "待机"}
        </Text>
      </View>
    </View>
  );
}

function OverviewPane(props: { onFocusRequest: () => void }) {
  const s = () => snapshot();
  const mag = () => s().magnifier;
  const missingPerm = () => hasMissingPermission(s()) && !s().noTapMode;

  return (
    <Scroll contentStyle={{ paddingHorizontal: 14, paddingVertical: 11, gap: 9 }}>
      {missingPerm() ? (
        <View
          style={{
            flexDirection: "row",
            alignItems: "center",
            justifyContent: "space-between",
            paddingHorizontal: 10,
            paddingVertical: 8,
            borderRadius: 10,
            backgroundColor: theme.amberSoft,
            borderWidth: 1,
            borderColor: theme.rimAmber,
            gap: 8,
          }}
        >
          <Text style={{ flex: 1, fontSize: 11, fontWeight: "500", color: theme.ink, numberOfLines: 1 }}>
            {!s().permissions.accessibility ? "需开启辅助功能以监听全局 Fn" : "需开启屏幕录制以启用放大镜"}
          </Text>
          <View
            role="button"
            accessibilityLabel="前往授权"
            onPress={() => void requestPermission(!s().permissions.accessibility ? "accessibility" : "screen")}
            style={{
              paddingHorizontal: 9,
              height: 22,
              borderRadius: 11,
              alignItems: "center",
              justifyContent: "center",
              backgroundColor: theme.amber,
            }}
          >
            <Text style={{ fontSize: 10.5, fontWeight: "700", color: theme.voidInk }}>授权</Text>
          </View>
        </View>
      ) : null}

      {/* Dual Core Instrument Cards */}
      <View style={{ flexDirection: "row", gap: 8 }}>
        {/* Left: Magnifier Card */}
        <View
          style={{
            flex: 1,
            padding: 10,
            borderRadius: 12,
            gap: 8,
            backgroundColor: mag().enabled
              ? mag().pinned
                ? "rgba(242,180,77,0.09)"
                : "rgba(79,217,223,0.09)"
              : theme.surfaceQuiet,
            borderWidth: 1,
            borderColor: mag().enabled
              ? mag().pinned
                ? theme.rimAmber
                : theme.rimCyan
              : theme.hairline,
          }}
        >
          <View style={{ flexDirection: "row", alignItems: "center", justifyContent: "space-between" }}>
            <Text style={{ fontSize: 11, fontWeight: "600", color: theme.slate }}>阅读视窗</Text>
            <View
              testID="card-magnifier-toggle"
              role="button"
              accessibilityLabel="切换阅读视窗"
              onPress={() => void toggleMagnifier()}
              style={{
                paddingHorizontal: 8,
                height: 20,
                borderRadius: 10,
                alignItems: "center",
                justifyContent: "center",
                backgroundColor: mag().enabled ? theme.cyan : theme.surfaceRaised,
              }}
            >
              <Text
                style={{
                  fontSize: 10,
                  fontWeight: "700",
                  color: mag().enabled ? theme.voidInk : theme.slate,
                }}
              >
                {mag().enabled ? "开" : "关"}
              </Text>
            </View>
          </View>

          <View style={{ flexDirection: "row", alignItems: "center", justifyContent: "space-between" }}>
            <Text testID="magnifier-size-label" style={{ fontSize: 15, fontWeight: "700", color: theme.ink }}>
              {mag().formattedSize}
            </Text>
            <View style={{ flexDirection: "row", gap: 4 }}>
              <MiniCircleButton label="−" onPress={() => void stepArea(-64, -40)} />
              <MiniCircleButton label="+" onPress={() => void stepArea(64, 40)} />
            </View>
          </View>

          <Text style={{ fontSize: 10, color: theme.slate, numberOfLines: 1 }}>
            {`${mag().pinned ? "已钉住" : "跟随中"} · ${mag().formattedZoom} · ${mag().targetFps}Hz`}
          </Text>
        </View>

        {/* Right: Voice Core Mode Card */}
        <View
          style={{
            flex: 1,
            padding: 10,
            borderRadius: 12,
            gap: 8,
            backgroundColor: theme.surfaceQuiet,
            borderWidth: 1,
            borderColor: theme.hairline,
          }}
        >
          <View style={{ flexDirection: "row", alignItems: "center", justifyContent: "space-between" }}>
            <Text style={{ fontSize: 11, fontWeight: "600", color: theme.slate }}>语音意图</Text>
            <Text style={{ fontSize: 10, color: theme.slate }}>{`${s().model.numCommands} 类`}</Text>
          </View>

          <View
            style={{
              flexDirection: "row",
              gap: 3,
              padding: 2,
              borderRadius: 8,
              backgroundColor: theme.surfaceRecessed,
            }}
          >
            <ModeChip
              label="实时"
              active={s().copilotEnabled && s().executionMode === "live"}
              tint={theme.cyanSoft}
              onPress={() => void patchConfig({ copilotEnabled: true, executionMode: "live" })}
            />
            <ModeChip
              label="预览"
              active={s().copilotEnabled && s().executionMode === "preview"}
              tint={theme.amberSoft}
              onPress={() => void patchConfig({ copilotEnabled: true, executionMode: "preview" })}
            />
            <ModeChip
              label="暂停"
              active={!s().copilotEnabled}
              tint={theme.surfaceRaised}
              onPress={() => void patchConfig({ copilotEnabled: false })}
            />
          </View>

          <Text style={{ fontSize: 10, color: theme.slate, numberOfLines: 1 }}>
            按住 Fn 或上侧键触发
          </Text>
        </View>
      </View>

      {/* Desktop Micro-Orb Policy */}
      <View style={{ gap: 6 }}>
        <View style={{ flexDirection: "row", alignItems: "center", justifyContent: "space-between" }}>
          <Text style={{ fontSize: 11, fontWeight: "600", color: theme.slate }}>桌面 46pt 微光球</Text>
          <Text testID="orb-mode-value" style={{ fontSize: 10, color: theme.cyan }}>
            {s().orbMode === "smartAuto" ? "按需浮现" : s().orbMode === "alwaysCompact" ? "极简常驻" : "纯菜单栏"}
          </Text>
        </View>
        <View style={{ flexDirection: "row", gap: 6 }}>
          <View
            style={{
              flex: 1,
              flexDirection: "row",
              gap: 3,
              padding: 3,
              borderRadius: 10,
              backgroundColor: theme.surfaceRecessed,
              borderWidth: 1,
              borderColor: theme.hairline,
            }}
          >
            {ORB_MODES.map((m) => {
              const active = () => s().orbMode === m.id;
              return (
                <View
                  testID={`orb-mode-${m.id}`}
                  role="button"
                  accessibilityLabel={m.label}
                  onPress={() => void setOrbMode(m.id)}
                  style={{
                    flex: 1,
                    height: 26,
                    borderRadius: 7,
                    alignItems: "center",
                    justifyContent: "center",
                    backgroundColor: active() ? theme.surfaceRaised : "transparent",
                  }}
                >
                  <Text
                    style={{
                      fontSize: 11,
                      fontWeight: active() ? "600" : "500",
                      color: active() ? theme.ink : theme.slate,
                    }}
                  >
                    {m.label}
                  </Text>
                </View>
              );
            })}
          </View>
          <View
            testID="preview-orb-btn"
            role="button"
            accessibilityLabel="预览微光球"
            onPress={() => void previewOrb()}
            style={{
              paddingHorizontal: 11,
              height: 34,
              borderRadius: 10,
              alignItems: "center",
              justifyContent: "center",
              backgroundColor: theme.surfaceQuiet,
              borderWidth: 1,
              borderColor: theme.hairline,
            }}
          >
            <Text style={{ fontSize: 11, fontWeight: "500", color: theme.inkSoft }}>预览</Text>
          </View>
        </View>
      </View>

      {/* Inline Instant VCM1 Sandbox */}
      <SandboxSection onFocusRequest={props.onFocusRequest} compact />

      {/* 6 Quick Actions Grid (2 rows x 3) */}
      <View style={{ gap: 6 }}>
        <Text style={{ fontSize: 11, fontWeight: "600", color: theme.slate }}>快捷动作</Text>
        <View style={{ flexDirection: "row", gap: 6 }}>
          <QuickTile
            testID="quick-pin"
            label={mag().pinned ? "取消钉住" : "钉在原地"}
            active={mag().pinned}
            onPress={() => void toggleMagnifierPin()}
          />
          <QuickTile
            testID="quick-large"
            label="半屏大窗"
            active={mag().activePreset === "large"}
            onPress={() => void applyPreset("large")}
          />
          <QuickTile
            testID="quick-crisp"
            label="文字锐化"
            active={mag().crispPixelMode}
            onPress={() => void patchMagnifier({ crispPixelMode: !mag().crispPixelMode })}
          />
        </View>
        <View style={{ flexDirection: "row", gap: 6 }}>
          <QuickTile label="调整画幅" active={false} onPress={() => activeTab.set("optics")} />
          <QuickTile label="意图矩阵" active={false} onPress={() => activeTab.set("intent")} />
          <QuickTile label="权限外设" active={false} onPress={() => activeTab.set("settings")} />
        </View>
      </View>
    </Scroll>
  );
}

function SandboxSection(props: { onFocusRequest: () => void; compact?: boolean }) {
  const res = () => playgroundResult();
  return (
    <View style={{ gap: 7 }}>
      <View style={{ flexDirection: "row", alignItems: "center", justifyContent: "space-between" }}>
        <Text style={{ fontSize: 11, fontWeight: "600", color: theme.slate }}>VCM1 实时试算台</Text>
        <Text style={{ fontSize: 10, color: theme.slateDim }}>纯模拟 · 零按键副作用</Text>
      </View>

      <View
        onPress={props.onFocusRequest}
        style={{
          flexDirection: "row",
          alignItems: "center",
          borderRadius: 10,
          backgroundColor: theme.surfaceRecessed,
          borderWidth: 1,
          borderColor: theme.hairline,
          paddingHorizontal: 10,
          height: 34,
          gap: 6,
        }}
      >
        <Input
          testID="sandbox-input"
          placeholder="输入口述短句，如「帮我贴一下」"
          value={playgroundText()}
          onChange={({ value }) => void runPlayground(value)}
          style={{ flex: 1, height: 30, fontSize: 12, color: theme.ink }}
        />
        {playgroundText().length > 0 ? (
          <View
            role="button"
            accessibilityLabel="清空输入"
            onPress={() => {
              playgroundText.set("");
              playgroundResult.set(null);
            }}
            style={{ paddingHorizontal: 6, height: 22, justifyContent: "center" }}
          >
            <Text style={{ fontSize: 11, color: theme.slate }}>清空</Text>
          </View>
        ) : null}
      </View>

      <View style={{ flexDirection: "row", gap: 6 }}>
        {QUICK_SAMPLES.map((phrase) => (
          <View
            testID={`sample-${phrase}`}
            role="button"
            accessibilityLabel={phrase}
            onPress={() => void runPlayground(phrase)}
            style={{
              paddingHorizontal: 9,
              height: 24,
              borderRadius: 12,
              alignItems: "center",
              justifyContent: "center",
              backgroundColor: theme.surfaceQuiet,
              borderWidth: 1,
              borderColor: theme.hairline,
            }}
          >
            <Text style={{ fontSize: 10.5, fontWeight: "500", color: theme.inkSoft }}>{phrase}</Text>
          </View>
        ))}
      </View>

      {res() ? (
        <View
          testID="sandbox-result-card"
          style={{
            padding: 10,
            borderRadius: 11,
            gap: 5,
            backgroundColor: res()!.wouldExecute
              ? res()!.isMagnifierIntent
                ? theme.cyanSoft
                : theme.amberSoft
              : theme.surfaceQuiet,
            borderWidth: 1,
            borderColor: res()!.wouldExecute
              ? res()!.isMagnifierIntent
                ? theme.rimCyan
                : theme.rimAmber
              : theme.hairline,
          }}
        >
          <View style={{ flexDirection: "row", alignItems: "center", justifyContent: "space-between" }}>
            <Text style={{ fontSize: 12.5, fontWeight: "700", color: theme.ink }}>
              {`${res()!.displayName}  ${res()!.shortcut}`}
            </Text>
            <Text
              style={{
                fontSize: 11,
                fontWeight: "600",
                color: res()!.wouldExecute
                  ? res()!.isMagnifierIntent
                    ? theme.cyan
                    : theme.amber
                  : theme.slate,
              }}
            >
              {`${Math.round(res()!.confidence * 100)}% · ${res()!.latencyMs.toFixed(2)}ms`}
            </Text>
          </View>
          <Text style={{ fontSize: 10, color: theme.slate, numberOfLines: 1 }}>
            {res()!.guardrailRejection
              ? `安全护栏已放行 (${res()!.guardrailRejection})`
              : res()!.phonemes.length > 0
                ? `音素: ${res()!.phonemes.join(" ")}`
                : "普通听写放行"}
          </Text>
        </View>
      ) : null}
    </View>
  );
}

function IntentPane(props: { onFocusRequest: () => void }) {
  const s = () => snapshot();
  return (
    <Scroll contentStyle={{ padding: 14, gap: 12 }}>
      <SandboxSection onFocusRequest={props.onFocusRequest} />

      <View style={{ gap: 6 }}>
        <View style={{ flexDirection: "row", justifyContent: "space-between", alignItems: "center" }}>
          <Text style={{ fontSize: 11, fontWeight: "600", color: theme.slate }}>语音快捷指令规则</Text>
          <Text style={{ fontSize: 10, color: theme.slateDim }}>{`${s().commandRules.length} 项`}</Text>
        </View>
        <View style={{ gap: 5 }}>
          {s().commandRules.map((rule) => (
            <View
              testID={`rule-${rule.canonicalName}`}
              role="button"
              accessibilityLabel={`切换 ${rule.displayName}`}
              onPress={() => void toggleCommandRule(rule.canonicalName)}
              style={{
                flexDirection: "row",
                alignItems: "center",
                justifyContent: "space-between",
                paddingHorizontal: 10,
                height: 34,
                borderRadius: 9,
                backgroundColor: theme.surfaceQuiet,
                borderWidth: 1,
                borderColor: rule.enabled ? theme.hairline : "transparent",
              }}
            >
              <View style={{ flexDirection: "row", alignItems: "center", gap: 8 }}>
                <Text
                  style={{
                    fontSize: 12,
                    fontWeight: "600",
                    color: rule.enabled ? theme.ink : theme.slateDim,
                  }}
                >
                  {rule.displayName}
                </Text>
                <Text style={{ fontSize: 10.5, color: theme.slate }}>{rule.shortcut}</Text>
              </View>
              <View
                style={{
                  paddingHorizontal: 8,
                  height: 20,
                  borderRadius: 10,
                  alignItems: "center",
                  justifyContent: "center",
                  backgroundColor: rule.enabled ? theme.cyanSoft : theme.surfaceRecessed,
                }}
              >
                <Text style={{ fontSize: 10, fontWeight: "600", color: rule.enabled ? theme.cyan : theme.slateDim }}>
                  {rule.enabled ? "启用" : "停用"}
                </Text>
              </View>
            </View>
          ))}
        </View>
      </View>

      {s().recentSessions.length > 0 ? (
        <View style={{ gap: 6 }}>
          <Text style={{ fontSize: 11, fontWeight: "600", color: theme.slate }}>最近会话摘要（脱敏）</Text>
          {s().recentSessions.slice(0, 5).map((rec) => (
            <View
              style={{
                padding: 9,
                borderRadius: 9,
                backgroundColor: theme.surfaceQuiet,
                borderWidth: 1,
                borderColor: theme.hairline,
                gap: 2,
              }}
            >
              <View style={{ flexDirection: "row", justifyContent: "space-between" }}>
                <Text style={{ fontSize: 11.5, fontWeight: "600", color: theme.ink }}>
                  {`${rec.finalLabel} ${rec.finalShortcut}`}
                </Text>
                <Text style={{ fontSize: 10, color: theme.slate }}>{`${rec.holdDurationMs}ms · ${rec.appName}`}</Text>
              </View>
              <Text style={{ fontSize: 10, color: theme.slateDim, numberOfLines: 1 }}>
                {rec.actionResult}
              </Text>
            </View>
          ))}
        </View>
      ) : null}
    </Scroll>
  );
}

function OpticsPane() {
  const mag = () => snapshot().magnifier;

  return (
    <Scroll contentStyle={{ padding: 14, gap: 12 }}>
      {/* Reading Pane Status Header */}
      <View
        style={{
          padding: 12,
          borderRadius: 12,
          backgroundColor: theme.surfaceQuiet,
          borderWidth: 1,
          borderColor: mag().enabled ? theme.rimCyan : theme.hairline,
          gap: 9,
        }}
      >
        <View style={{ flexDirection: "row", alignItems: "center", justifyContent: "space-between" }}>
          <View style={{ gap: 2 }}>
            <Text style={{ fontSize: 16, fontWeight: "700", color: theme.ink }}>
              {`${mag().formattedSize} · ${mag().formattedZoom}`}
            </Text>
            <Text style={{ fontSize: 10.5, color: theme.slate }}>
              {`${mag().refreshTier} · 零视差不动点 GPU 镜片`}
            </Text>
          </View>
          <View style={{ flexDirection: "row", gap: 6 }}>
            <PillAction
              label={mag().pinned ? "已钉住" : "钉住"}
              active={mag().pinned}
              tone="amber"
              onPress={() => void toggleMagnifierPin()}
            />
            <PillAction
              label={mag().enabled ? "关闭" : "开启"}
              active={mag().enabled}
              tone="cyan"
              onPress={() => void toggleMagnifier()}
            />
          </View>
        </View>

        <View style={{ flexDirection: "row", justifyContent: "space-between", alignItems: "center" }}>
          <Text style={{ fontSize: 11, color: theme.slate }}>画幅步进</Text>
          <View style={{ flexDirection: "row", gap: 6 }}>
            <PillAction label="缩小一档" active={false} tone="cyan" onPress={() => void stepArea(-96, -60)} />
            <PillAction label="扩大一档" active={false} tone="cyan" onPress={() => void stepArea(96, 60)} />
          </View>
        </View>

        <View style={{ flexDirection: "row", justifyContent: "space-between", alignItems: "center" }}>
          <Text style={{ fontSize: 11, color: theme.slate }}>{`轻倍率 (${mag().formattedZoom})`}</Text>
          <View style={{ flexDirection: "row", gap: 6 }}>
            <PillAction label="− 0.1×" active={false} tone="cyan" onPress={() => void stepZoom(-0.1)} />
            <PillAction label="+ 0.1×" active={false} tone="cyan" onPress={() => void stepZoom(0.1)} />
          </View>
        </View>
      </View>

      {/* Size Presets */}
      <View style={{ gap: 6 }}>
        <Text style={{ fontSize: 11, fontWeight: "600", color: theme.slate }}>画幅预设</Text>
        <View style={{ flexDirection: "row", gap: 6 }}>
          {PRESETS.map((p) => {
            const active = () => mag().activePreset === p.id;
            return (
              <View
                testID={`preset-${p.id}`}
                role="button"
                accessibilityLabel={p.label}
                onPress={() => void applyPreset(p.id)}
                style={{
                  flex: 1,
                  paddingVertical: 8,
                  borderRadius: 10,
                  alignItems: "center",
                  gap: 2,
                  backgroundColor: active() ? theme.cyanSoft : theme.surfaceQuiet,
                  borderWidth: 1,
                  borderColor: active() ? theme.rimCyan : theme.hairline,
                }}
              >
                <Text style={{ fontSize: 11.5, fontWeight: "600", color: active() ? theme.ink : theme.inkSoft }}>
                  {p.label}
                </Text>
                <Text style={{ fontSize: 9.5, color: theme.slate }}>{p.size}</Text>
              </View>
            );
          })}
        </View>
      </View>

      {/* Shape / Placement / Crosshair */}
      <OptionRow
        label="镜片形态"
        options={[
          { id: "roundedRect", label: "圆角视窗" },
          { id: "circle", label: "圆形镜片" },
        ]}
        current={mag().shape}
        onSelect={(id) => void patchMagnifier({ shape: id })}
      />

      <OptionRow
        label="跟随策略"
        options={[
          { id: "centered", label: "零视差居中" },
          { id: "smartOffset", label: "偏置避让" },
        ]}
        current={mag().placement}
        onSelect={(id) => void patchMagnifier({ placement: id })}
      />

      <OptionRow
        label="准星显示"
        options={[
          { id: "auto", label: "边缘自动" },
          { id: "always", label: "常显" },
          { id: "off", label: "隐藏" },
        ]}
        current={mag().crosshair}
        onSelect={(id) => void patchMagnifier({ crosshair: id })}
      />

      <View
        style={{
          flexDirection: "row",
          alignItems: "center",
          justifyContent: "space-between",
          padding: 10,
          borderRadius: 10,
          backgroundColor: theme.surfaceQuiet,
          borderWidth: 1,
          borderColor: theme.hairline,
        }}
      >
        <View style={{ gap: 2 }}>
          <Text style={{ fontSize: 12, fontWeight: "600", color: theme.ink }}>文字像素锐化</Text>
          <Text style={{ fontSize: 10, color: theme.slate }}>代码与小字号文档启用最近邻锐化</Text>
        </View>
        <PillAction
          label={mag().crispPixelMode ? "已开" : "关闭"}
          active={mag().crispPixelMode}
          tone="cyan"
          onPress={() => void patchMagnifier({ crispPixelMode: !mag().crispPixelMode })}
        />
      </View>

      <Text style={{ fontSize: 10, color: theme.slateDim }}>
        手势：按住 Fn 或鼠标上侧键 + 滚轮直开/调大/收起 · Fn + 右键 / ESC 秒关
      </Text>
    </Scroll>
  );
}

function SettingsPane() {
  const s = () => snapshot();

  return (
    <Scroll contentStyle={{ padding: 14, gap: 12 }}>
      {/* Permissions */}
      <View style={{ gap: 6 }}>
        <Text style={{ fontSize: 11, fontWeight: "600", color: theme.slate }}>系统权限</Text>
        <SettingRow
          title="辅助功能 (CGEventTap / AX)"
          status={s().permissions.accessibility ? "已授权" : "未授权"}
          ok={s().permissions.accessibility}
          actionLabel="设置"
          onAction={() => void requestPermission("accessibility")}
        />
        <SettingRow
          title="屏幕录制 (ScreenCaptureKit)"
          status={s().magnifier.permissionGranted ? "已授权" : "未授权"}
          ok={s().magnifier.permissionGranted}
          actionLabel="设置"
          onAction={() => void requestPermission("screen")}
        />
        <SettingRow
          title="微信输入法状态"
          status={s().weType.running ? "运行中" : s().weType.installed ? "已安装" : "未检测到"}
          ok={s().weType.running}
        />
      </View>

      {/* Mouse Side Buttons */}
      <View style={{ gap: 6 }}>
        <Text style={{ fontSize: 11, fontWeight: "600", color: theme.slate }}>外设与侧键</Text>
        <SettingRow
          title="滚轮中键 (Button 2)"
          status="物理直通锁定"
          ok={s().mouse.middleButtonPassthrough}
        />
        <SettingRow
          title="上/下侧键互换"
          status={s().mouse.swapButtons ? "已互换" : "默认 (▲4 / ▼3)"}
          ok={true}
          actionLabel="切换"
          onAction={() => void patchConfig({ swapButtons: !s().mouse.swapButtons })}
        />
      </View>

      {/* Engine Info (Zero Port / Single Process) */}
      <View
        style={{
          padding: 11,
          borderRadius: 11,
          backgroundColor: theme.surfaceQuiet,
          borderWidth: 1,
          borderColor: theme.hairline,
          gap: 5,
        }}
      >
        <Text style={{ fontSize: 11, fontWeight: "600", color: theme.slate }}>原生单进程引擎</Text>
        <InfoLine label="音素模型" value={`${s().model.format} · ${(s().model.sizeBytes / 1024).toFixed(1)} KiB`} />
        <InfoLine label="词表 / 类别" value={`${s().model.vocabSize} 音素 · ${s().model.numCommands} 类 · CRC32 ${s().model.crcVerified ? "OK" : "ERR"}`} />
        <InfoLine label="架构边界" value="NSH 单进程 · 零 Sidecar · 零本地端口" />
        <InfoLine label="窗口自排除" value={`已排除 ${s().magnifier.excludedWindowCount} 个宿主窗口`} />
      </View>
    </Scroll>
  );
}

function MiniCircleButton(props: { label: string; onPress: () => void }) {
  return (
    <View
      role="button"
      accessibilityLabel={props.label}
      onPress={props.onPress}
      style={{
        width: 22,
        height: 22,
        borderRadius: 11,
        alignItems: "center",
        justifyContent: "center",
        backgroundColor: theme.surfaceRaised,
      }}
    >
      <Text style={{ fontSize: 12, fontWeight: "700", color: theme.ink }}>{props.label}</Text>
    </View>
  );
}

function ModeChip(props: { label: string; active: boolean; tint: string; onPress: () => void }) {
  return (
    <View
      role="button"
      accessibilityLabel={props.label}
      onPress={props.onPress}
      style={{
        flex: 1,
        height: 24,
        borderRadius: 6,
        alignItems: "center",
        justifyContent: "center",
        backgroundColor: props.active ? props.tint : "transparent",
      }}
    >
      <Text
        style={{
          fontSize: 10.5,
          fontWeight: props.active ? "600" : "500",
          color: props.active ? theme.ink : theme.slate,
        }}
      >
        {props.label}
      </Text>
    </View>
  );
}

function QuickTile(props: { testID?: string; label: string; active: boolean; onPress: () => void }) {
  return (
    <View
      testID={props.testID}
      role="button"
      accessibilityLabel={props.label}
      onPress={props.onPress}
      style={{
        flex: 1,
        height: 33,
        borderRadius: 9,
        alignItems: "center",
        justifyContent: "center",
        backgroundColor: props.active ? theme.cyanSoft : theme.surfaceQuiet,
        borderWidth: 1,
        borderColor: props.active ? theme.rimCyan : theme.hairline,
      }}
    >
      <Text
        style={{
          fontSize: 11,
          fontWeight: props.active ? "600" : "500",
          color: props.active ? theme.cyan : theme.inkSoft,
        }}
      >
        {props.label}
      </Text>
    </View>
  );
}

function PillAction(props: { label: string; active: boolean; tone: "cyan" | "amber"; onPress: () => void }) {
  const accent = props.tone === "amber" ? theme.amber : theme.cyan;
  const soft = props.tone === "amber" ? theme.amberSoft : theme.cyanSoft;
  const rim = props.tone === "amber" ? theme.rimAmber : theme.rimCyan;
  return (
    <View
      role="button"
      accessibilityLabel={props.label}
      onPress={props.onPress}
      style={{
        paddingHorizontal: 10,
        height: 26,
        borderRadius: 13,
        alignItems: "center",
        justifyContent: "center",
        backgroundColor: props.active ? soft : theme.surfaceRaised,
        borderWidth: 1,
        borderColor: props.active ? rim : theme.hairline,
      }}
    >
      <Text style={{ fontSize: 11, fontWeight: "600", color: props.active ? accent : theme.inkSoft }}>
        {props.label}
      </Text>
    </View>
  );
}

function OptionRow(props: {
  label: string;
  options: { id: string; label: string }[];
  current: string;
  onSelect: (id: string) => void;
}) {
  return (
    <View style={{ gap: 5 }}>
      <Text style={{ fontSize: 11, fontWeight: "600", color: theme.slate }}>{props.label}</Text>
      <View
        style={{
          flexDirection: "row",
          gap: 3,
          padding: 3,
          borderRadius: 10,
          backgroundColor: theme.surfaceRecessed,
          borderWidth: 1,
          borderColor: theme.hairline,
        }}
      >
        {props.options.map((opt) => {
          const active = props.current === opt.id;
          return (
            <View
              role="button"
              accessibilityLabel={opt.label}
              onPress={() => props.onSelect(opt.id)}
              style={{
                flex: 1,
                height: 26,
                borderRadius: 7,
                alignItems: "center",
                justifyContent: "center",
                backgroundColor: active ? theme.surfaceRaised : "transparent",
              }}
            >
              <Text style={{ fontSize: 11, fontWeight: active ? "600" : "500", color: active ? theme.ink : theme.slate }}>
                {opt.label}
              </Text>
            </View>
          );
        })}
      </View>
    </View>
  );
}

function SettingRow(props: {
  title: string;
  status: string;
  ok: boolean;
  actionLabel?: string;
  onAction?: () => void;
}) {
  return (
    <View
      style={{
        flexDirection: "row",
        alignItems: "center",
        justifyContent: "space-between",
        paddingHorizontal: 10,
        height: 36,
        borderRadius: 9,
        backgroundColor: theme.surfaceQuiet,
        borderWidth: 1,
        borderColor: theme.hairline,
        gap: 8,
      }}
    >
      <Text style={{ flex: 1, fontSize: 11.5, fontWeight: "500", color: theme.ink, numberOfLines: 1 }}>
        {props.title}
      </Text>
      <Text style={{ fontSize: 10.5, fontWeight: "600", color: props.ok ? theme.jade : theme.amber }}>
        {props.status}
      </Text>
      {props.actionLabel && props.onAction ? (
        <View
          role="button"
          accessibilityLabel={props.actionLabel}
          onPress={props.onAction}
          style={{
            paddingHorizontal: 8,
            height: 22,
            borderRadius: 11,
            alignItems: "center",
            justifyContent: "center",
            backgroundColor: theme.surfaceRaised,
          }}
        >
          <Text style={{ fontSize: 10, fontWeight: "600", color: theme.inkSoft }}>{props.actionLabel}</Text>
        </View>
      ) : null}
    </View>
  );
}

function InfoLine(props: { label: string; value: string }) {
  return (
    <View style={{ flexDirection: "row", justifyContent: "space-between", alignItems: "center" }}>
      <Text style={{ fontSize: 10.5, color: theme.slate }}>{props.label}</Text>
      <Text style={{ fontSize: 10.5, fontWeight: "500", color: theme.inkSoft }}>{props.value}</Text>
    </View>
  );
}
