import { Scroll, Text, View } from "nsh";
import { Input } from "nsh/base";
import { CueAppDragCapsule } from "../components/PermissionDock";
import { GroupedBox, Hairline, HealthRow, SubViewNav } from "../components/Primitives";
import { requestPermission, runPlayground } from "../state/actions";
import { panelView, playgroundResult, playgroundText, snapshot } from "../state/runtime";
import { activeMissingPermissionKind, shouldShowPermissionDock } from "../state/selectors";
import { INTERACTIVE_TRANSITION, useTheme } from "../theme";

/**
 * Deepest Drawer — Sandbox + Permissions Health + Desensitized Sessions (Completely hidden from main screen)
 */
export function DiagnosticsView(props: { onFocusRequest: () => void }) {
  const s = () => snapshot();
  const t = () => useTheme();
  const mag = () => s().magnifier;
  const res = () => playgroundResult();
  const quickSamples = () =>
    mag().featureEnabled
      ? ["帮我贴一下", "新建标签", "打开放大镜"]
      : ["帮我贴一下", "新建标签", "全选复制"];

  return (
    <View style={{ flex: 1, minHeight: 0, gap: 8 }}>
      <SubViewNav title="试说与诊断" backLabel="偏好" onBack={() => panelView.set("prefs")} />

      <Scroll
        testID="diag-scroll"
        smoothWheel={true}
        style={{ flex: 1, minHeight: 0 }}
        contentStyle={{ gap: 8, paddingBottom: 4 }}
      >
        {/* Clean Voice Simulation */}
        <View style={{ gap: 6 }}>
          <View
            onPress={props.onFocusRequest}
            style={{
              flexDirection: "row",
              alignItems: "center",
              borderRadius: 10,
              backgroundColor: t().well,
              borderWidth: 1,
              borderColor: t().groupRim,
              paddingHorizontal: 9,
              height: 32,
              gap: 5,
            }}
          >
            <Input
              testID="sandbox-input"
              placeholder="输入口语试测，如「新建标签」"
              value={playgroundText()}
              onChange={({ value }) => void runPlayground(value)}
              style={{ flex: 1, height: 26, fontSize: 11, color: t().ink }}
            />
            {playgroundText().length > 0 ? (
              <View
                role="button"
                accessibilityLabel="清空输入"
                onPress={() => {
                  playgroundText.set("");
                  playgroundResult.set(null);
                }}
                style={{ ...INTERACTIVE_TRANSITION, paddingHorizontal: 5, height: 20, borderRadius: 5, justifyContent: "center" }}
                hoverStyle={{ backgroundColor: t().btnHover }}
                activeStyle={{ backgroundColor: t().btnPress, transform: [{ scale: 0.94 }] }}
              >
                <Text style={{ fontSize: 10, color: t().slate }}>清空</Text>
              </View>
            ) : null}
          </View>

          <View style={{ flexDirection: "row", gap: 5 }}>
            {quickSamples().map((phrase) => (
              <View
                testID={`sample-${phrase}`}
                role="button"
                accessibilityLabel={phrase}
                onPress={() => void runPlayground(phrase)}
                style={{
                  ...INTERACTIVE_TRANSITION,
                  flex: 1,
                  height: 22,
                  borderRadius: 11,
                  alignItems: "center",
                  justifyContent: "center",
                  backgroundColor: t().subtleBtn,
                }}
                hoverStyle={{ backgroundColor: t().btnHover }}
                activeStyle={{ backgroundColor: t().btnPress, transform: [{ scale: 0.95 }] }}
              >
                <Text style={{ fontSize: 10, fontWeight: "500", color: t().inkSoft }}>{phrase}</Text>
              </View>
            ))}
          </View>

          {res() ? (
            <View
              testID="sandbox-result-card"
              style={{
                paddingHorizontal: 10,
                paddingVertical: 8,
                borderRadius: 10,
                backgroundColor: res()!.wouldExecute
                  ? res()!.isMagnifierIntent
                    ? t().cyanSoft
                    : t().amberSoft
                  : t().groupBg,
                borderWidth: 1,
                borderColor: t().groupRim,
                gap: 2,
              }}
            >
              <Text style={{ fontSize: 11.5, fontWeight: "600", color: t().ink }}>
                {res()!.wouldExecute
                  ? `将执行：${res()!.displayName} ${res()!.shortcut}`
                  : "原样保留文字"}
              </Text>
              {res()!.guardrailRejection ? (
                <Text style={{ fontSize: 9.5, color: t().slate }}>
                  {res()!.guardrailRejection === "magnifier_feature_disabled"
                    ? "屏幕放大功能已关闭"
                    : res()!.ruleDisabled
                      ? "所在指令范围已关闭"
                      : "安全护栏已拦截"}
                </Text>
              ) : null}
            </View>
          ) : null}
        </View>

        {/* System Health */}
        <GroupedBox>
          <HealthRow
            title="辅助功能"
            ok={s().permissions.accessibility}
            readyText="正常"
            onAction={() => void requestPermission("accessibility")}
          />
          {mag().featureEnabled ? (
            <View>
              <Hairline />
              <HealthRow
                title="屏幕录制"
                ok={mag().permissionGranted}
                readyText="正常"
                onAction={() => void requestPermission("screen")}
              />
            </View>
          ) : null}
          <Hairline />
          <HealthRow
            title="微信输入法"
            ok={s().weType.running}
            readyText="运行中"
          />
        </GroupedBox>

        {/* Tactile Cue.app drag capsule appears inside Diagnostics whenever Accessibility or Screen Recording needs attention */}
        {shouldShowPermissionDock(s()) ? (
          <CueAppDragCapsule
            testID="diag-permission-drag-capsule"
            onTap={() => {
              const kind = activeMissingPermissionKind(s());
              if (kind) void requestPermission(kind);
            }}
          />
        ) : null}

        {/* Desensitized Recent Sessions */}
        {s().recentSessions.length > 0 ? (
          <GroupedBox>
            {s().recentSessions.slice(0, 3).map((rec, idx) => (
              <View>
                {idx > 0 ? <Hairline /> : null}
                <View
                  style={{
                    flexDirection: "row",
                    alignItems: "center",
                    justifyContent: "space-between",
                    paddingHorizontal: 11,
                    paddingVertical: 7,
                  }}
                >
                  <Text style={{ fontSize: 11, fontWeight: "500", color: t().inkSoft }}>
                    {`${rec.finalLabel} ${rec.finalShortcut}`}
                  </Text>
                  <Text style={{ fontSize: 9.5, color: t().slateDim }}>{rec.appName}</Text>
                </View>
              </View>
            ))}
          </GroupedBox>
        ) : null}
      </Scroll>
    </View>
  );
}
