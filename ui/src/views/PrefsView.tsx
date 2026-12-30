import { Scroll, Text, View } from "nsh";
import { GroupedBox, Hairline, SegmentedRow, SubViewNav, ToggleRow } from "../components/Primitives";
import { applyPreset, patchConfig, patchMagnifier, requestPermission, setOrbMode } from "../state/actions";
import { panelView, snapshot } from "../state/runtime";
import { scopeSummaryLabel } from "../state/selectors";
import { INTERACTIVE_TRANSITION, useTheme } from "../theme";

const FOOTPRINT_PRESETS = [
  { id: "compact", label: "小窗" },
  { id: "balanced", label: "整段" },
  { id: "large", label: "大屏" },
  { id: "codeStrip", label: "宽幅" },
];

const ORB_MODES = [
  { id: "smartAuto", label: "按需" },
  { id: "alwaysCompact", label: "常驻" },
  { id: "hidden", label: "隐藏" },
];

/**
 * In-Place Preferences View (Same 248px width, zero Tabs, zero pixel numbers, zero health spam)
 */
export function PrefsView() {
  const s = () => snapshot();
  const t = () => useTheme();
  const mag = () => s().magnifier;
  const audioReady = () => s().permissions.microphone && s().permissions.speechRecognition;

  return (
    <View style={{ flex: 1, minHeight: 0, gap: 8 }}>
      <SubViewNav title="偏好" backLabel="返回" onBack={() => panelView.set("main")} />

      <Scroll
        testID="prefs-scroll"
        smoothWheel={true}
        style={{ flex: 1, minHeight: 0 }}
        contentStyle={{ gap: 8, paddingBottom: 4 }}
      >
        {/* Group 1: Voice */}
        <GroupedBox>
          <ToggleRow
            testID="context-router-toggle"
            label="上下文指令路由"
            desc="按当前应用将语音转为斜杠指令"
            on={s().enableContextCommandRouter}
            onToggle={() =>
              void patchConfig({ enableContextCommandRouter: !s().enableContextCommandRouter })
            }
          />
          <Hairline />
          <ToggleRow
            testID="global-asr-toggle"
            label="全局语音指令"
            desc="无需输入框也能触发"
            on={s().enableRightPathAsr}
            onToggle={() => void patchConfig({ enableRightPathAsr: !s().enableRightPathAsr })}
          />
          {s().enableRightPathAsr && !audioReady() && !s().noTapMode ? (
            <View
              style={{
                flexDirection: "row",
                alignItems: "center",
                justifyContent: "space-between",
                paddingHorizontal: 11,
                paddingVertical: 6,
                backgroundColor: t().amberSoft,
                borderTopWidth: 1,
                borderTopColor: t().hairline,
              }}
            >
              <Text style={{ fontSize: 10, color: t().amberText }}>需授麦克风与语音识别</Text>
              <View
                testID="global-asr-auth-btn"
                role="button"
                accessibilityLabel="授权全局语音"
                onPress={() => void requestPermission(!s().permissions.microphone ? "microphone" : "speech")}
                style={{
                  ...INTERACTIVE_TRANSITION,
                  paddingHorizontal: 8,
                  height: 19,
                  borderRadius: 9.5,
                  alignItems: "center",
                  justifyContent: "center",
                  backgroundColor: t().amber,
                }}
                hoverStyle={{ opacity: 0.92 }}
                activeStyle={{ transform: [{ scale: 0.94 }], opacity: 0.80 }}
              >
                <Text style={{ fontSize: 9.5, fontWeight: "700", color: t().voidInk }}>授权</Text>
              </View>
            </View>
          ) : null}
          <Hairline />
          <ToggleRow
            testID="preview-mode-toggle"
            label="仅预览不执行"
            desc="只提示命中，不发送按键"
            on={s().executionMode === "preview"}
            onToggle={() =>
              void patchConfig({
                executionMode: s().executionMode === "preview" ? "live" : "preview",
              })
            }
          />
          <Hairline />
          <View
            testID="open-scope-btn"
            role="button"
            accessibilityLabel="指令范围"
            onPress={() => panelView.set("scope")}
            style={{
              ...INTERACTIVE_TRANSITION,
              flexDirection: "row",
              alignItems: "center",
              justifyContent: "space-between",
              paddingHorizontal: 11,
              paddingVertical: 9,
            }}
            hoverStyle={{ backgroundColor: t().rowHover }}
            activeStyle={{ backgroundColor: t().rowPress }}
          >
            <Text style={{ fontSize: 12, fontWeight: "500", color: t().ink }}>指令范围</Text>
            <Text testID="scope-summary-label" style={{ fontSize: 11, color: t().slate }}>
              {`${scopeSummaryLabel(s())} ›`}
            </Text>
          </View>
        </GroupedBox>

        {/* Group 2: Optics (Master Switch + Progressive Disclosure) */}
        <GroupedBox>
          <ToggleRow
            testID="magnifier-feature-toggle"
            label="屏幕放大"
            desc={mag().featureEnabled ? "Fn+滚轮或 ⌥⌘Z 呼出视窗" : "已关闭，零追踪与截帧"}
            on={mag().featureEnabled}
            tone="cyan"
            onToggle={() => void patchMagnifier({ featureEnabled: !mag().featureEnabled })}
          />
          {mag().featureEnabled ? (
            <View testID="magnifier-options-group">
              <Hairline />
              <SegmentedRow
                label="默认画幅"
                options={FOOTPRINT_PRESETS}
                current={mag().activePreset ?? "balanced"}
                testPrefix="preset"
                onSelect={(id) => void applyPreset(id)}
              />
              <Hairline />
              <SegmentedRow
                label="跟随手感"
                options={[
                  { id: "deadzonePush", label: "稳锚防抖" },
                  { id: "continuousFollow", label: "实时跟随" },
                ]}
                current={mag().trackingMode}
                onSelect={(id) => void patchMagnifier({ trackingMode: id, pinned: false })}
              />
              <Hairline />
              <SegmentedRow
                label="镜片形态"
                options={[
                  { id: "roundedRect", label: "圆角" },
                  { id: "circle", label: "圆形" },
                ]}
                current={mag().shape}
                onSelect={(id) => void patchMagnifier({ shape: id })}
              />
              <Hairline />
              <ToggleRow
                testID="crisp-pixel-toggle"
                label="文字锐化"
                on={mag().crispPixelMode}
                tone="cyan"
                onToggle={() => void patchMagnifier({ crispPixelMode: !mag().crispPixelMode })}
              />
            </View>
          ) : null}
        </GroupedBox>

        {/* Group 3: Desktop Orb */}
        <GroupedBox>
          <SegmentedRow
            label="桌面光球"
            options={ORB_MODES}
            current={s().orbMode}
            testPrefix="orb-mode"
            onSelect={(id) => void setOrbMode(id)}
          />
        </GroupedBox>

        {/* Deepest Diagnostic Drawer Link */}
        <View
          testID="open-diag-btn"
          role="button"
          accessibilityLabel="试说与诊断"
          onPress={() => panelView.set("diag")}
          style={{
            ...INTERACTIVE_TRANSITION,
            flexDirection: "row",
            alignItems: "center",
            justifyContent: "space-between",
            paddingHorizontal: 11,
            paddingVertical: 8,
            borderRadius: 11,
            backgroundColor: t().diagLinkBg,
            borderWidth: 1,
            borderColor: t().groupRim,
          }}
          hoverStyle={{ backgroundColor: t().rowHover }}
          activeStyle={{ backgroundColor: t().rowPress, transform: [{ scale: 0.98 }] }}
        >
          <Text style={{ fontSize: 11, fontWeight: "500", color: t().slate }}>试说与诊断</Text>
          <Text style={{ fontSize: 11, color: t().slateDim }}>›</Text>
        </View>
      </Scroll>
    </View>
  );
}
