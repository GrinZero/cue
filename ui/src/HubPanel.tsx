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
 * `ScreenCaptureKit` excludes it (zero mirror recursion), elevates the popup to
 * `.popUpMenu` above all regular windows, and notifies `CGEventTap` ESC dismiss.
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
  { id: "compact", label: "卡片", size: "560×350" },
  { id: "balanced", label: "整段", size: "960×600" },
  { id: "large", label: "大屏", size: "1360×850" },
  { id: "codeStrip", label: "宽幅", size: "1520×520" },
];

const ZOOM_PRESETS = [
  { value: 1.25, label: "1.25×" },
  { value: 1.5, label: "1.5×" },
  { value: 2.0, label: "2.0×" },
  { value: 2.5, label: "2.5×" },
  { value: 3.0, label: "3.0×" },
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
        backgroundColor: theme.canvas,
        borderWidth: 1,
        borderColor: s().isListening ? theme.rimListening : theme.shellRim,
      }}
    >
      {/* Hidden 0x0 native NSView probe: binds CGWindowID & enforces topmost popup level */}
      <CueWindowProbe active={true} style={{ position: "absolute", width: 0, height: 0 }} />

      {/* 1. Ambient Hero — soft luminance card, zero wireframe border */}
      <View style={{ paddingHorizontal: 14, paddingTop: 13, paddingBottom: 6 }}>
        <OpticalHero
          onToggleMagnifier={() => void toggleMagnifier()}
          onCycleMode={() => void cycleCoreMode()}
        />
      </View>

      {/* 2. Borderless Underline Tab Bar (matches reference crop-reg-optics-minimal) */}
      <View style={{ paddingHorizontal: 14 }}>
        <View style={{ flexDirection: "row", alignItems: "center" }}>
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
                  height: 36,
                  alignItems: "center",
                  justifyContent: "center",
                }}
              >
                <View style={{ flexDirection: "row", alignItems: "center", gap: 4 }}>
                  <Text
                    style={{
                      fontSize: 12.5,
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
                <View
                  style={{
                    position: "absolute",
                    bottom: 0,
                    width: 24,
                    height: 2.5,
                    borderRadius: 2,
                    backgroundColor: selected() ? theme.cyan : "transparent",
                  }}
                />
              </View>
            );
          })}
        </View>
        <View style={{ height: 1, backgroundColor: theme.whisperLine }} />
      </View>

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

      {/* 4. Quiet Borderless Utility Footer (no full-width chalk rule) */}
      <View
        style={{
          flexDirection: "row",
          alignItems: "center",
          justifyContent: "space-between",
          paddingHorizontal: 16,
          paddingTop: 6,
          paddingBottom: 11,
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
          <Text style={{ fontSize: 11, color: theme.slate }}>
            {!s().model.ready
              ? "模型降级 · 普通听写已保护"
              : missingPerm()
                ? "部分系统权限待开启"
                : s().noTapMode
                  ? "隔离预览 · 单进程原生"
                  : "已就绪 · 单进程原生"}
          </Text>
        </View>

        <View
          testID="quit-cue-btn"
          role="button"
          accessibilityLabel="退出 Cue"
          onPress={props.onQuit}
          style={{
            paddingHorizontal: 11,
            height: 24,
            borderRadius: 12,
            alignItems: "center",
            justifyContent: "center",
            backgroundColor: theme.card,
          }}
        >
          <Text style={{ fontSize: 11, fontWeight: "500", color: theme.slate }}>退出</Text>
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
    if (!s().copilotEnabled) return { label: "暂停", color: theme.slate, bg: theme.card };
    return s().executionMode === "live"
      ? { label: "实时", color: theme.cyan, bg: theme.cyanSoft }
      : { label: "预览", color: theme.amber, bg: theme.amberSoft };
  };

  return (
    <View
      style={{
        height: 76,
        borderRadius: 15,
        paddingHorizontal: 13,
        flexDirection: "row",
        alignItems: "center",
        gap: 12,
        backgroundColor: theme.heroBase,
        backgroundImage: s().isListening ? theme.heroListeningGlow : theme.heroGlow,
      }}
    >
      {/* G1-Mint Brand Mark (borderless, click cycles Live / Preview / Paused) */}
      <View
        testID="hero-aperture-btn"
        role="button"
        accessibilityLabel="切换核心模式"
        onPress={props.onCycleMode}
        style={{
          width: 44,
          height: 44,
          borderRadius: 12,
          alignItems: "center",
          justifyContent: "center",
          backgroundColor: s().isListening ? theme.amberSoft : "transparent",
        }}
      >
        <Image
          src={appIcon}
          style={{
            width: 42,
            height: 42,
            borderRadius: 11,
            opacity: s().copilotEnabled ? 1 : 0.45,
          }}
        />
      </View>

      {/* Title + Live Status Line */}
      <View style={{ flex: 1, gap: 4 }}>
        <View style={{ flexDirection: "row", alignItems: "center", gap: 7 }}>
          <Text style={{ fontSize: 16.5, fontWeight: "700", color: theme.ink }}>Cue</Text>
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
            fontSize: 11.5,
            fontWeight: "500",
            numberOfLines: 1,
            color: s().pulseBanner
              ? s().isPulseAmber
                ? theme.amber
                : theme.cyan
              : theme.cyan,
            opacity: s().pulseBanner ? 1 : 0.78,
          }}
        >
          {secondaryStatusCopy(s())}
        </Text>
      </View>

      {/* Borderless Quick Reading Pane Toggle */}
      <View
        testID="hero-magnifier-toggle"
        role="button"
        accessibilityLabel="开关阅读视窗"
        onPress={props.onToggleMagnifier}
        style={{
          width: 56,
          height: 46,
          borderRadius: 12,
          alignItems: "center",
          justifyContent: "center",
          gap: 2,
          backgroundColor: mag().enabled
            ? mag().pinned
              ? theme.amberSoft
              : theme.cyanSoft
            : "rgba(255, 255, 255, 0.08)",
        }}
      >
        <Text
          style={{
            fontSize: 12,
            fontWeight: "600",
            color: mag().enabled ? (mag().pinned ? theme.amber : theme.cyan) : theme.ink,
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
    <Scroll contentStyle={{ paddingHorizontal: 14, paddingTop: 12, paddingBottom: 10, gap: 12 }}>
      {missingPerm() ? (
        <View
          style={{
            flexDirection: "row",
            alignItems: "center",
            justifyContent: "space-between",
            paddingHorizontal: 11,
            paddingVertical: 8,
            borderRadius: 11,
            backgroundColor: theme.amberSoft,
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

      {/* Dual Borderless Luminance Cards */}
      <View style={{ flexDirection: "row", gap: 9 }}>
        {/* Left: Magnifier Card */}
        <View
          style={{
            flex: 1,
            padding: 11,
            borderRadius: 13,
            gap: 9,
            backgroundColor: mag().enabled
              ? mag().pinned
                ? "rgba(242, 180, 77, 0.10)"
                : "rgba(79, 217, 223, 0.10)"
              : theme.card,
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
                backgroundColor: mag().enabled ? theme.cyan : theme.cardRaised,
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
            <View style={{ flexDirection: "row", gap: 5 }}>
              <MiniCircleButton label="缩小画幅" glyph="−" onPress={() => void stepArea(-128, -80)} />
              <MiniCircleButton label="放大画幅" glyph="+" onPress={() => void stepArea(128, 80)} />
            </View>
          </View>

          <View style={{ flexDirection: "row", alignItems: "center", justifyContent: "space-between" }}>
            <Text testID="magnifier-zoom-label" style={{ fontSize: 12, fontWeight: "600", color: theme.cyan }}>
              {`倍率 ${mag().formattedZoom}`}
            </Text>
            <View style={{ flexDirection: "row", gap: 5 }}>
              <MiniCircleButton label="减小倍率" glyph="−" onPress={() => void stepZoom(-0.1)} />
              <MiniCircleButton label="增大倍率" glyph="+" onPress={() => void stepZoom(0.1)} />
            </View>
          </View>

          <Text style={{ fontSize: 10, color: theme.slate, numberOfLines: 1 }}>
            {`${mag().pinned ? "已钉住" : mag().trackingMode === "deadzonePush" ? "定锚推墙" : "实时跟随"} · ${mag().targetFps}Hz`}
          </Text>
        </View>

        {/* Right: Voice Core Mode Card */}
        <View
          style={{
            flex: 1,
            padding: 11,
            borderRadius: 13,
            gap: 9,
            backgroundColor: theme.card,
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
              padding: 3,
              borderRadius: 9,
              backgroundColor: theme.well,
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
              tint={theme.thumb}
              onPress={() => void patchConfig({ copilotEnabled: false })}
            />
          </View>

          <Text style={{ fontSize: 10, color: theme.slate, numberOfLines: 1 }}>
            按住 Fn 或上侧键触发
          </Text>
        </View>
      </View>

      {/* Desktop Micro-Orb Policy (borderless recessed well) */}
      <View style={{ gap: 7 }}>
        <View style={{ flexDirection: "row", alignItems: "center", justifyContent: "space-between" }}>
          <Text style={{ fontSize: 11.5, fontWeight: "600", color: theme.inkSoft }}>桌面小光球</Text>
          <Text testID="orb-mode-value" style={{ fontSize: 10.5, fontWeight: "500", color: theme.cyan }}>
            {s().orbMode === "smartAuto" ? "按需浮现" : s().orbMode === "alwaysCompact" ? "极简常驻" : "纯菜单栏"}
          </Text>
        </View>
        <View style={{ flexDirection: "row", gap: 7 }}>
          <View
            style={{
              flex: 1,
              flexDirection: "row",
              gap: 3,
              padding: 3,
              borderRadius: 11,
              backgroundColor: theme.well,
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
                    height: 28,
                    borderRadius: 8,
                    alignItems: "center",
                    justifyContent: "center",
                    backgroundColor: active() ? theme.thumb : "transparent",
                  }}
                >
                  <Text
                    style={{
                      fontSize: 11.5,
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
              paddingHorizontal: 13,
              height: 34,
              borderRadius: 11,
              alignItems: "center",
              justifyContent: "center",
              backgroundColor: theme.cyanTile,
            }}
          >
            <Text style={{ fontSize: 11.5, fontWeight: "600", color: theme.cyan }}>预览</Text>
          </View>
        </View>
      </View>

      {/* Inline Instant Sandbox (zero jargon, zero wireframes) */}
      <SandboxSection onFocusRequest={props.onFocusRequest} />

      {/* 6 Borderless Quick Action Tiles (2 rows x 3) */}
      <View style={{ gap: 7 }}>
        <Text style={{ fontSize: 11.5, fontWeight: "600", color: theme.inkSoft }}>快捷动作</Text>
        <View style={{ flexDirection: "row", gap: 7 }}>
          <QuickTile
            testID="quick-pin"
            label={mag().pinned ? "取消钉住" : "钉在原地"}
            active={mag().pinned}
            onPress={() => void toggleMagnifierPin()}
          />
          <QuickTile
            testID="quick-large"
            label="大屏视窗"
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
        <View style={{ flexDirection: "row", gap: 7 }}>
          <QuickTile label="调整画幅" active={false} onPress={() => activeTab.set("optics")} />
          <QuickTile label="意图矩阵" active={false} onPress={() => activeTab.set("intent")} />
          <QuickTile label="权限外设" active={false} onPress={() => activeTab.set("settings")} />
        </View>
      </View>
    </Scroll>
  );
}

function SandboxSection(props: { onFocusRequest: () => void }) {
  const res = () => playgroundResult();
  return (
    <View style={{ gap: 8 }}>
      <View style={{ flexDirection: "row", alignItems: "center", justifyContent: "space-between" }}>
        <Text style={{ fontSize: 11.5, fontWeight: "600", color: theme.inkSoft }}>即时试算</Text>
        <Text style={{ fontSize: 10, color: theme.slateDim }}>纯模拟 · 零按键副作用</Text>
      </View>

      <View
        onPress={props.onFocusRequest}
        style={{
          flexDirection: "row",
          alignItems: "center",
          borderRadius: 11,
          backgroundColor: theme.well,
          paddingHorizontal: 11,
          height: 36,
          gap: 6,
        }}
      >
        <Input
          testID="sandbox-input"
          placeholder="试算口语，如「帮我贴一下」「打开放大镜」"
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

      <View style={{ flexDirection: "row", gap: 7 }}>
        {QUICK_SAMPLES.map((phrase) => (
          <View
            testID={`sample-${phrase}`}
            role="button"
            accessibilityLabel={phrase}
            onPress={() => void runPlayground(phrase)}
            style={{
              paddingHorizontal: 10,
              height: 25,
              borderRadius: 12.5,
              alignItems: "center",
              justifyContent: "center",
              backgroundColor: theme.card,
            }}
          >
            <Text style={{ fontSize: 11, fontWeight: "500", color: theme.inkSoft }}>{phrase}</Text>
          </View>
        ))}
      </View>

      {res() ? (
        <View
          testID="sandbox-result-card"
          style={{
            padding: 11,
            borderRadius: 12,
            gap: 5,
            backgroundColor: res()!.wouldExecute
              ? res()!.isMagnifierIntent
                ? theme.cyanSoft
                : theme.amberSoft
              : theme.card,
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
    <Scroll contentStyle={{ paddingHorizontal: 14, paddingTop: 12, paddingBottom: 10, gap: 13 }}>
      <SandboxSection onFocusRequest={props.onFocusRequest} />

      <View style={{ gap: 7 }}>
        <View style={{ flexDirection: "row", justifyContent: "space-between", alignItems: "center" }}>
          <Text style={{ fontSize: 11.5, fontWeight: "600", color: theme.inkSoft }}>语音快捷指令规则</Text>
          <Text style={{ fontSize: 10.5, color: theme.slateDim }}>{`${s().commandRules.length} 项`}</Text>
        </View>
        <View style={{ gap: 6 }}>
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
                paddingHorizontal: 12,
                height: 36,
                borderRadius: 11,
                backgroundColor: theme.card,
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
                  paddingHorizontal: 9,
                  height: 21,
                  borderRadius: 10.5,
                  alignItems: "center",
                  justifyContent: "center",
                  backgroundColor: rule.enabled ? theme.cyanSoft : theme.well,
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
        <View style={{ gap: 7 }}>
          <Text style={{ fontSize: 11.5, fontWeight: "600", color: theme.inkSoft }}>最近会话摘要（脱敏）</Text>
          {s().recentSessions.slice(0, 5).map((rec) => (
            <View
              style={{
                padding: 10,
                borderRadius: 11,
                backgroundColor: theme.card,
                gap: 3,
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

function formatRefreshTier(raw: string): string {
  switch (raw.toLowerCase()) {
    case "paused":
      return "待机 0Hz";
    case "idle":
      return "休眠 0Hz";
    case "active":
      return "高刷运行";
    default:
      return raw;
  }
}

function OpticsPane() {
  const mag = () => snapshot().magnifier;

  return (
    <Scroll contentStyle={{ paddingHorizontal: 14, paddingTop: 12, paddingBottom: 10, gap: 12 }}>
      {/* Borderless Reading Pane Status Card */}
      <View
        style={{
          padding: 13,
          borderRadius: 13,
          backgroundColor: mag().enabled ? "rgba(79, 217, 223, 0.08)" : theme.card,
          gap: 10,
        }}
      >
        <View style={{ flexDirection: "row", alignItems: "center", justifyContent: "space-between" }}>
          <View style={{ gap: 2 }}>
            <Text style={{ fontSize: 16, fontWeight: "700", color: theme.ink }}>
              {`${mag().formattedSize} · ${mag().formattedZoom}`}
            </Text>
            <Text style={{ fontSize: 10.5, color: theme.slate }}>
              {`${formatRefreshTier(mag().refreshTier)} · ${mag().trackingMode === "deadzonePush" ? "安全区静止 · 顶边推墙" : "零视差实时跟随"}`}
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
          <Text style={{ fontSize: 11.5, color: theme.inkSoft }}>区域画幅</Text>
          <View style={{ flexDirection: "row", gap: 6 }}>
            <PillAction label="缩小一档" active={false} tone="cyan" onPress={() => void stepArea(-128, -80)} />
            <PillAction label="扩大一档" active={false} tone="cyan" onPress={() => void stepArea(128, 80)} />
          </View>
        </View>

        <View style={{ gap: 7 }}>
          <View style={{ flexDirection: "row", justifyContent: "space-between", alignItems: "center" }}>
            <Text style={{ fontSize: 11.5, color: theme.inkSoft }}>{`放大倍率 (${mag().formattedZoom})`}</Text>
            <View style={{ flexDirection: "row", gap: 6 }}>
              <PillAction label="− 0.1×" active={false} tone="cyan" onPress={() => void stepZoom(-0.1)} />
              <PillAction label="+ 0.1×" active={false} tone="cyan" onPress={() => void stepZoom(0.1)} />
            </View>
          </View>
          <View
            style={{
              flexDirection: "row",
              gap: 3,
              padding: 3,
              borderRadius: 10,
              backgroundColor: theme.well,
            }}
          >
            {ZOOM_PRESETS.map((z) => {
              const active = () => Math.abs(mag().zoomFactor - z.value) < 0.03;
              return (
                <View
                  testID={`zoom-preset-${z.label}`}
                  role="button"
                  accessibilityLabel={z.label}
                  onPress={() => void patchMagnifier({ zoomFactor: z.value })}
                  style={{
                    flex: 1,
                    height: 26,
                    borderRadius: 7.5,
                    alignItems: "center",
                    justifyContent: "center",
                    backgroundColor: active() ? theme.cyanSoft : "transparent",
                  }}
                >
                  <Text
                    style={{
                      fontSize: 11,
                      fontWeight: active() ? "700" : "500",
                      color: active() ? theme.cyan : theme.slate,
                    }}
                  >
                    {z.label}
                  </Text>
                </View>
              );
            })}
          </View>
        </View>
      </View>

      {/* Size Presets — borderless quiet tiles, delicate cyan rim ONLY on active preset */}
      <View style={{ gap: 7 }}>
        <Text style={{ fontSize: 11.5, fontWeight: "600", color: theme.inkSoft }}>画幅预设</Text>
        <View style={{ flexDirection: "row", gap: 7 }}>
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
                  paddingVertical: 9,
                  borderRadius: 11,
                  alignItems: "center",
                  gap: 3,
                  backgroundColor: active() ? theme.cyanTile : theme.card,
                  borderWidth: active() ? 1 : 0,
                  borderColor: active() ? theme.rimCyan : "transparent",
                }}
              >
                <Text style={{ fontSize: 12, fontWeight: "600", color: active() ? theme.ink : theme.inkSoft }}>
                  {p.label}
                </Text>
                <Text style={{ fontSize: 9.5, color: active() ? theme.cyan : theme.slate }}>{p.size}</Text>
              </View>
            );
          })}
        </View>
      </View>

      {/* Borderless Option Rows */}
      <OptionRow
        label="交互模式"
        options={[
          { id: "deadzonePush", label: "定锚推墙" },
          { id: "continuousFollow", label: "实时跟随" },
        ]}
        current={mag().trackingMode}
        onSelect={(id) => void patchMagnifier({ trackingMode: id, pinned: false })}
      />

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
          padding: 12,
          borderRadius: 12,
          backgroundColor: theme.card,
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
        手势：Fn / 上侧键 + 滚轮调画幅 · 加按 ⌥ + 滚轮调倍率 · ⌥⌘=/−/0 调倍率 · ESC 秒关
      </Text>
    </Scroll>
  );
}

function SettingsPane() {
  const s = () => snapshot();

  return (
    <Scroll contentStyle={{ paddingHorizontal: 14, paddingTop: 10, paddingBottom: 10, gap: 10 }}>
      {/* Permissions (borderless obsidian strips with semantic status dot) */}
      <View style={{ gap: 5 }}>
        <Text style={{ fontSize: 11.5, fontWeight: "600", color: theme.inkSoft }}>权限与引擎</Text>
        <SettingRow
          title="辅助功能（全局 Fn 与文本改写）"
          subtitle={s().permissions.accessibility ? "已授权 · EventTap 活跃" : "未授权 · 点击前往系统设置"}
          ok={s().permissions.accessibility}
          actionLabel="设置"
          onAction={() => void requestPermission("accessibility")}
        />
        <SettingRow
          title="屏幕录制（ScreenCaptureKit）"
          subtitle={s().magnifier.permissionGranted ? "权限就绪" : "未授权 · 开启后可用阅读视窗"}
          ok={s().magnifier.permissionGranted}
          actionLabel="设置"
          onAction={() => void requestPermission("screen")}
        />
        <SettingRow
          title="微信输入法状态"
          subtitle={s().weType.running ? "运行中 · 空框占位符识别就绪" : s().weType.installed ? "已安装 · 未运行" : "未检测到"}
          ok={s().weType.running}
        />
      </View>

      {/* Mouse Side Buttons */}
      <View style={{ gap: 5 }}>
        <View style={{ flexDirection: "row", alignItems: "center", justifyContent: "space-between" }}>
          <Text style={{ fontSize: 11.5, fontWeight: "600", color: theme.inkSoft }}>外设触发</Text>
          <Text style={{ fontSize: 10.5, fontWeight: "600", color: theme.jade }}>中键 100% 物理直通</Text>
        </View>
        <SettingRow
          title="滚轮中键 (Button 2)"
          subtitle="物理直通锁定 · 零拦截延迟"
          ok={s().mouse.middleButtonPassthrough}
        />
        <SettingRow
          title="上/下侧键互换"
          subtitle={s().mouse.swapButtons ? "已互换侧键映射" : "默认映射（上侧键 4 / 下侧键 3）"}
          ok={true}
          actionLabel="切换"
          onAction={() => void patchConfig({ swapButtons: !s().mouse.swapButtons })}
        />
      </View>

      {/* Engine Info (Borderless Single-Process Card) */}
      <View
        style={{
          padding: 10,
          borderRadius: 12,
          backgroundColor: theme.card,
          gap: 4.5,
        }}
      >
        <Text style={{ fontSize: 11.5, fontWeight: "600", color: theme.inkSoft }}>本地音素引擎</Text>
        <InfoLine label="模型规格" value={`${s().model.numCommands} 类意图 · ${(s().model.sizeBytes / 1024).toFixed(1)} KiB`} />
        <InfoLine label="完整性校验" value={`${s().model.vocabSize} 音素 · CRC32 ${s().model.crcVerified ? "通过" : "异常"}`} />
        <InfoLine label="架构边界" value="NSH 单进程 · 零 Sidecar · 零本地端口" />
        <InfoLine label="窗口自排除" value={`已排除 ${s().magnifier.excludedWindowCount} 个宿主窗口`} />
      </View>
    </Scroll>
  );
}

function MiniCircleButton(props: { label: string; glyph?: string; onPress: () => void }) {
  return (
    <View
      role="button"
      accessibilityLabel={props.label}
      onPress={props.onPress}
      style={{
        width: 24,
        height: 24,
        borderRadius: 12,
        alignItems: "center",
        justifyContent: "center",
        backgroundColor: theme.cardRaised,
      }}
    >
      <Text style={{ fontSize: 12.5, fontWeight: "700", color: theme.ink }}>{props.glyph ?? props.label}</Text>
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
        borderRadius: 6.5,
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
        height: 36,
        borderRadius: 11,
        alignItems: "center",
        justifyContent: "center",
        backgroundColor: props.active ? theme.cyanSoft : theme.card,
      }}
    >
      <Text
        style={{
          fontSize: 11.5,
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
  return (
    <View
      role="button"
      accessibilityLabel={props.label}
      onPress={props.onPress}
      style={{
        paddingHorizontal: 11,
        height: 26,
        borderRadius: 13,
        alignItems: "center",
        justifyContent: "center",
        backgroundColor: props.active ? soft : theme.cardRaised,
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
    <View style={{ gap: 6 }}>
      <Text style={{ fontSize: 11.5, fontWeight: "600", color: theme.inkSoft }}>{props.label}</Text>
      <View
        style={{
          flexDirection: "row",
          gap: 3,
          padding: 3,
          borderRadius: 11,
          backgroundColor: theme.well,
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
                height: 28,
                borderRadius: 8,
                alignItems: "center",
                justifyContent: "center",
                backgroundColor: active ? theme.thumb : "transparent",
              }}
            >
              <Text style={{ fontSize: 11.5, fontWeight: active ? "600" : "500", color: active ? theme.ink : theme.slate }}>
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
  subtitle: string;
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
        paddingHorizontal: 11,
        paddingVertical: 7,
        borderRadius: 11,
        backgroundColor: theme.card,
        gap: 10,
      }}
    >
      <View
        style={{
          width: 7,
          height: 7,
          borderRadius: 4,
          backgroundColor: props.ok ? theme.jade : theme.amber,
        }}
      />
      <View style={{ flex: 1, gap: 2 }}>
        <Text style={{ fontSize: 12, fontWeight: "600", color: theme.ink, numberOfLines: 1 }}>
          {props.title}
        </Text>
        <Text style={{ fontSize: 10, color: theme.slate, numberOfLines: 1 }}>
          {props.subtitle}
        </Text>
      </View>
      {props.actionLabel && props.onAction ? (
        <View
          role="button"
          accessibilityLabel={props.actionLabel}
          onPress={props.onAction}
          style={{
            paddingHorizontal: 10,
            height: 24,
            borderRadius: 12,
            alignItems: "center",
            justifyContent: "center",
            backgroundColor: theme.cardRaised,
          }}
        >
          <Text style={{ fontSize: 10.5, fontWeight: "600", color: theme.inkSoft }}>{props.actionLabel}</Text>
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
