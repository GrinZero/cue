import { Scroll, Text, View } from "nsh";
import {
  clearSessions,
  config,
  keyState,
  playgroundBusy,
  playgroundError,
  playgroundHadSelection,
  playgroundInTextField,
  playgroundInput,
  playgroundResult,
  runPlaygroundPredict,
  sessions,
} from "../store";
import type { ClassProbabilityItem, SessionRecord } from "../types";
import { UiButton } from "../ui/Button";
import { TextField, ToggleSwitch } from "../ui/Field";
import { UiIcon } from "../ui/Icon";
import { Badge, Card, Divider, SectionHeader, StatusDot } from "../ui/Surface";

const PLAYGROUND_PRESETS = [
  "帮我贴一下",
  "贴图",
  "粘贴后发送失败",
  "把这段复制下来",
  "全选",
  "撤销",
  "不要粘贴",
  "截图",
];

function KeySignalPad(props: {
  title: string;
  subtitle: string;
  active: boolean;
  holdMs: number;
  badgeText: string;
  testID: string;
}) {
  return (
    <View
      testID={props.testID}
      class={`flex-1 min-w-0 rounded-lg border px-3 py-2.5 flex-row items-center justify-between gap-2 transition-colors duration-100 motion-reduce:transition-none ${
        props.active
          ? "bg-hardware-pad-active border-signal"
          : "bg-hardware-pad border-border"
      }`}
    >
      <View class="gap-0.5 flex-1 min-w-0">
        <View class="flex-row items-center gap-1.5">
          <View
            class={`w-2 h-2 rounded-full ${
              props.active ? "bg-hardware-pad-active-fg" : "bg-muted-foreground"
            }`}
          />
          <Text
            class={`text-xs font-semibold ${
              props.active ? "text-hardware-pad-active-fg" : "text-foreground"
            }`}
          >
            {props.title}
          </Text>
        </View>
        <Text
          class={`text-[11px] ${
            props.active ? "text-hardware-pad-active-fg" : "text-muted-foreground"
          }`}
        >
          {props.subtitle}
        </Text>
      </View>

      <View class="items-end gap-0.5 shrink-0">
        <Text
          class={`text-base font-mono font-semibold ${
            props.active ? "text-hardware-pad-active-fg" : "text-foreground"
          }`}
        >
          {props.holdMs} ms
        </Text>
        <Text
          class={`text-[10px] font-mono ${
            props.active ? "text-hardware-pad-active-fg" : "text-muted-foreground"
          }`}
        >
          {props.active ? "PRESSING" : props.badgeText}
        </Text>
      </View>
    </View>
  );
}

function ProbabilityBarRow(props: {
  item: ClassProbabilityItem;
  highlight: boolean;
  isPass: boolean;
}) {
  const pct = () => Math.max(0, Math.min(100, props.item.prob * 100));
  const barWidth = (): `${number}%` =>
    `${Number(Math.max(pct(), pct() > 0.2 ? 1.5 : 0).toFixed(1))}%`;

  return (
    <View class="flex-row items-center gap-2 py-[1px]">
      <View class="w-28 flex-row items-center justify-between gap-1 shrink-0">
        <Text
          class={`text-[11px] ${
            props.highlight ? "font-semibold text-foreground" : "text-muted-foreground"
          }`}
          style={{ numberOfLines: 1 }}
        >
          {props.item.displayName}
        </Text>
        <Text class="text-[10px] font-mono text-muted-foreground">
          {props.item.shortcut}
        </Text>
      </View>

      <View class="flex-1 h-2 rounded-full bg-chart-bar-track overflow-hidden">
        <View
          class={`h-full rounded-full ${
            props.highlight
              ? props.isPass
                ? "bg-chart-bar-pass"
                : "bg-chart-bar-fill"
              : "bg-chart-bar-muted"
          }`}
          style={{ width: barWidth() }}
        />
      </View>

      <Text
        class={`w-11 text-right text-[11px] font-mono shrink-0 ${
          props.highlight ? "font-semibold text-foreground" : "text-muted-foreground"
        }`}
      >
        {pct().toFixed(1)}%
      </Text>
    </View>
  );
}

function SessionDiagnosticCard(props: { record: SessionRecord; isLatest: boolean }) {
  const actionBadgeTone = () => {
    switch (props.record.actionKind) {
      case "executed":
        return "verified" as const;
      case "preview":
        return "warning" as const;
      case "aborted":
        return "destructive" as const;
      default:
        return "neutral" as const;
    }
  };

  const timeLabel = () => {
    const d = new Date(props.record.timestampMs);
    const pad = (n: number) => String(n).padStart(2, "0");
    return `${pad(d.getHours())}:${pad(d.getMinutes())}:${pad(d.getSeconds())}`;
  };

  return (
    <Card
      class={`p-3 gap-2.5 ${
        props.isLatest ? "border-signal-border bg-card" : "border-border bg-card"
      }`}
    >
      {/* Card Header */}
      <View class="flex-row items-center justify-between gap-2">
        <View class="flex-row items-center gap-2">
          <Badge label={`#${props.record.id}`} tone={props.isLatest ? "signal" : "neutral"} mono />
          <Text class="text-xs font-semibold text-foreground">{props.record.appName}</Text>
          <Text class="text-[11px] font-mono text-muted-foreground">
            {timeLabel()} · 按住 {props.record.holdDurationMs}ms · {props.record.triggerSource}
          </Text>
        </View>
        <Badge label={props.record.actionResult} tone={actionBadgeTone()} />
      </View>

      {/* 4-Stage Pipeline Grid */}
      <View class="flex-row gap-2">
        {/* Stage 1: Snapshot */}
        <View class="flex-1 rounded-lg bg-muted border border-border p-2 gap-1">
          <Text class="text-[10px] font-semibold text-muted-foreground">1. 现场快照 (t=0ms)</Text>
          <Text class="text-xs text-foreground">
            {props.record.inTextField ? "输入框聚焦" : "非输入框 / 桌面"}
          </Text>
          <Text class="text-[11px] font-mono text-muted-foreground">
            原字数 {props.record.beforeLength} · 框选 {props.record.beforeSelectionCount} 字
          </Text>
        </View>

        {/* Stage 2: WeType AX Diff */}
        <View class="flex-1 rounded-lg bg-muted border border-border p-2 gap-1">
          <Text class="text-[10px] font-semibold text-muted-foreground">2. 微信上屏差分</Text>
          <Text class="text-xs font-medium text-foreground" style={{ numberOfLines: 1 }}>
            {props.record.insertedText ? `「${props.record.insertedText}」` : "(无新增文本)"}
          </Text>
          <Text class="text-[11px] font-mono text-muted-foreground">
            {props.record.insertedCharCount} 字 · 定稿 {props.record.commitWaitMs}ms ({props.record.commitStatus})
          </Text>
        </View>
      </View>

      {/* Stage 3: VCM1 Phoneme Neural Net */}
      <If when={props.record.phonemes.length > 0 || props.record.top3.length > 0}>
        <View class="rounded-lg bg-muted border border-border p-2.5 gap-2">
          <View class="flex-row items-center justify-between gap-2">
            <Text class="text-[10px] font-semibold text-muted-foreground">
              3. VCM1 音素神经网络透视
            </Text>
            <View class="flex-row items-center gap-1.5">
              <Badge
                label={`Swift ${props.record.neuralLatencyMs.toFixed(2)} ms`}
                tone="neural"
                mono
              />
              <Badge
                label={
                  props.record.guardrailRejection
                    ? `护栏拦截: ${props.record.guardrailRejection}`
                    : "护栏通过"
                }
                tone={props.record.guardrailRejection ? "warning" : "verified"}
              />
            </View>
          </View>

          <View class="flex-row flex-wrap gap-1">
            <Each of={props.record.phonemes}>
              {(ph) => (
                <View class="px-1.5 py-0.5 rounded bg-neural-bg border border-neural-border">
                  <Text class="text-[10px] font-mono font-medium text-neural">{ph()}</Text>
                </View>
              )}
            </Each>
          </View>

          <View class="gap-0.5">
            <Each of={props.record.top3} key={(item) => item.canonicalName}>
              {(item, idx) => (
                <ProbabilityBarRow
                  item={item()}
                  highlight={idx() === 0}
                  isPass={item().canonicalName === "PASS_DICTATION"}
                />
              )}
            </Each>
          </View>
        </View>
      </If>
    </Card>
  );
}

export function TelemetryInspectorTab() {
  const ks = () => keyState();
  const cfg = () => config();
  const res = () => playgroundResult();

  return (
    <View class="flex-1 min-h-0 p-4 gap-3.5">
      {/* Top Strip: ERGO M575 Live Hardware Key Signal Lights */}
      <Card testID="hardware-signal-panel" class="p-3 gap-2.5">
        <View class="flex-row items-center justify-between gap-2">
          <View class="flex-row items-center gap-2">
            <UiIcon name="activity" size={15} tone="signal" />
            <Text role="header" class="text-xs font-semibold text-foreground">
              ERGO M575 实时硬件按键信号灯（.defaultTap 无损双路监听）
            </Text>
            <If when={ks().chordActive}>
              <Badge label="▲+▼ 骑缝激活中" tone="warning" />
            </If>
          </View>
          <View class="flex-row items-center gap-2">
            <Badge label="滚轮中键 btn2 · 100% 直通" tone="verified" mono />
            <Text class="text-[11px] font-mono text-muted-foreground">{ks().lastEvent}</Text>
          </View>
        </View>

        <View class="flex-row gap-2.5">
          <KeySignalPad
            testID="signal-pad-up"
            title="▲ 上侧键 (btn 4)"
            subtitle={`轻点 Enter · 按住 ≥${cfg().mouse.upHoldFnMs}ms 语音`}
            active={ks().upPressed}
            holdMs={ks().upHoldMs}
            badgeText="READY"
          />
          <KeySignalPad
            testID="signal-pad-down"
            title="▼ 下侧键 (btn 3)"
            subtitle={`轻点 Delete · 按住 ≥${cfg().mouse.downHoldDeleteMs}ms 连删`}
            active={ks().downPressed}
            holdMs={ks().downHoldMs}
            badgeText="READY"
          />
          <KeySignalPad
            testID="signal-pad-fn"
            title="Fn 语音触发 (keyCode 63)"
            subtitle="捕获键盘物理 Fn 与 PID 49284 合成 Fn"
            active={ks().fnPressed}
            holdMs={ks().fnHoldMs}
            badgeText="LISTENING"
          />
        </View>
      </Card>

      {/* Main Split Workspace: Left = Live Session Stream, Right = Instant Neural Playground */}
      <View class="flex-1 min-h-0 flex-row gap-3.5">
        {/* Left Column: Live Session Stream */}
        <Card class="flex-1 min-w-0 min-h-0 p-3.5 gap-3">
          <SectionHeader
            title={`实时会话透视流 (${sessions().length})`}
            subtitle="每次按住 ▲ 或 Fn 说话至松手定稿，实时透视快照 → 微信差分 → 音素神经网络 → 执行结果"
            right={
              <UiButton
                testID="clear-sessions-btn"
                label="清空"
                icon="trash"
                size="xs"
                variant="ghost"
                disabled={sessions().length === 0}
                onPress={() => void clearSessions()}
              />
            }
          />

          <Scroll class="flex-1 min-h-0">
            <View class="gap-2.5 pr-1">
              <If
                when={sessions().length > 0}
                else={
                  <View class="rounded-lg border border-border bg-muted p-6 items-center gap-2.5">
                    <View class="w-10 h-10 rounded-full bg-signal-bg border border-signal-border items-center justify-center">
                      <UiIcon name="mic" size={18} tone="signal" />
                    </View>
                    <Text class="text-xs font-semibold text-foreground">
                      等待你的下一次语音指令会话
                    </Text>
                    <Text class="text-[11px] text-muted-foreground text-center">
                      在任意输入框按住鼠标 ▲ 上侧键（或键盘 Fn）说一句“粘贴”或普通聊天，松手后这里将毫秒级展示全链路 4 阶段诊断卡片。当前模式：
                      {cfg().executionMode === "preview" ? "仅预览观测（安全不改写）" : "实弹改写执行"}。
                    </Text>
                    <View class="flex-row items-center gap-2 pt-1">
                      <StatusDot tone="verified" />
                      <Text class="text-[11px] text-muted-foreground">
                        实时 WebSocket 通道已就绪 · 也可直接在右侧沙盒即时试算任意语句
                      </Text>
                    </View>
                  </View>
                }
              >
                <Each of={sessions()} key={(s) => s.id}>
                  {(rec, idx) => <SessionDiagnosticCard record={rec()} isLatest={idx() === 0} />}
                </Each>
              </If>
            </View>
          </Scroll>
        </Card>

        {/* Right Column: Instant Neural Playground */}
        <Card testID="neural-playground-card" class="w-[475px] shrink-0 min-h-0 p-3 gap-2">
          <SectionHeader
            title="神经网络沙盒即时试算器 (Instant Playground)"
            subtitle="实时调用本地 Swift PhonemeNeuralNet (137KB VCM1)，输出真实音素与 13 类概率"
          />

          {/* Input + Run */}
          <View class="flex-row items-end gap-2">
            <View class="flex-1 min-w-0">
              <TextField
                testID="playground-input"
                accessibilityLabel="测试短语输入框"
                value={playgroundInput()}
                placeholder="输入任意短语，如：帮我贴一下、粘贴后发送失败..."
                onChange={(v) => playgroundInput.set(v)}
                onSubmit={() => void runPlaygroundPredict()}
              />
            </View>
            <UiButton
              testID="playground-run-btn"
              label={playgroundBusy() ? "推理中" : "即时推理"}
              icon="play"
              variant="signal"
              size="sm"
              disabled={playgroundBusy()}
              onPress={() => void runPlaygroundPredict()}
            />
          </View>

          {/* Preset Test Chips */}
          <View class="flex-row flex-wrap gap-1.5">
            <Each of={PLAYGROUND_PRESETS} key={(p) => p}>
              {(preset) => (
                <UiButton
                  testID={`preset-${preset()}`}
                  label={preset()}
                  size="xs"
                  variant={playgroundInput() === preset() ? "primary" : "secondary"}
                  onPress={() => void runPlaygroundPredict(preset())}
                />
              )}
            </Each>
          </View>

          {/* Context Flags */}
          <View class="flex-row items-center justify-between px-2.5 py-1.5 rounded-lg bg-muted border border-border">
            <View class="flex-row items-center gap-2">
              <Text class="text-[11px] text-muted-foreground">输入框内</Text>
              <ToggleSwitch
                testID="playground-in-field-switch"
                accessibilityLabel="模拟在输入框内"
                checked={playgroundInTextField()}
                onChange={(v) => {
                  playgroundInTextField.set(v);
                  void runPlaygroundPredict();
                }}
              />
            </View>
            <View class="flex-row items-center gap-2">
              <Text class="text-[11px] text-muted-foreground">按下前有框选</Text>
              <ToggleSwitch
                testID="playground-had-sel-switch"
                accessibilityLabel="模拟按下前有框选"
                checked={playgroundHadSelection()}
                onChange={(v) => {
                  playgroundHadSelection.set(v);
                  void runPlaygroundPredict();
                }}
              />
            </View>
          </View>

          <If when={Boolean(playgroundError())}>
            <View class="p-2 rounded-lg bg-destructive-bg border border-destructive-border">
              <Text class="text-xs text-destructive">推理失败：{playgroundError()}</Text>
            </View>
          </If>

          {/* Real Swift Neural Result */}
          <Scroll class="flex-1 min-h-0">
            <If when={Boolean(res())}>
              {() => {
                const r = () => res()!;
                return (
                  <View class="gap-2.5 pr-1">
                    {/* Decision Summary Banner */}
                    <View
                      testID="playground-decision-banner"
                      class={`rounded-lg border p-2.5 gap-1.5 ${
                        r().wouldExecute
                          ? "bg-verified-bg border-verified-border"
                          : "bg-muted border-border"
                      }`}
                    >
                      <View class="flex-row items-center justify-between gap-2">
                        <View class="flex-row items-center gap-1.5">
                          <UiIcon
                            name={r().wouldExecute ? "zap" : "shield"}
                            size={14}
                            tone={r().wouldExecute ? "verified" : "muted"}
                          />
                          <Text class="text-xs font-semibold text-foreground">
                            裁决：{r().decisionLabel} ({r().decisionShortcut})
                          </Text>
                        </View>
                        <Badge
                          label={`${r().latencyMs.toFixed(2)} ms`}
                          tone="neural"
                          mono
                        />
                      </View>
                      <View class="flex-row items-center flex-wrap gap-1.5">
                        <Badge
                          label={`Top-1: ${r().rawTopLabel} ${(r().rawTopProb * 100).toFixed(1)}%`}
                          tone={r().wouldExecute ? "verified" : "signal"}
                          mono
                        />
                        <Badge
                          label={`阈值 ${(r().thresholdUsed * 100).toFixed(0)}%`}
                          tone="neutral"
                          mono
                        />
                        <If when={Boolean(r().guardrailRejection)}>
                          <Badge label={`护栏拦截: ${r().guardrailRejection}`} tone="warning" />
                        </If>
                        <If when={r().ruleDisabled}>
                          <Badge label="口令表已禁用此指令" tone="warning" />
                        </If>
                      </View>
                    </View>

                    {/* Phoneme Sequence */}
                    <View class="gap-1.5">
                      <Text class="text-[11px] font-medium text-muted-foreground">
                        VCM1 音素切分序列 ({r().phonemes.length} tokens)
                      </Text>
                      <View class="flex-row flex-wrap gap-1">
                        <Each of={r().phonemes}>
                          {(ph) => (
                            <View class="px-1.5 py-0.5 rounded bg-neural-bg border border-neural-border">
                              <Text class="text-[11px] font-mono font-medium text-neural">
                                {ph()}
                              </Text>
                            </View>
                          )}
                        </Each>
                      </View>
                    </View>

                    <Divider />

                    {/* Complete 13-Class Probability Distribution */}
                    <View class="gap-1">
                      <Text class="text-[11px] font-medium text-muted-foreground">
                        13 类完整 Softmax 概率分布（按实时推理打分）
                      </Text>
                      <Each of={r().probabilities} key={(item) => item.canonicalName}>
                        {(item) => (
                          <ProbabilityBarRow
                            item={item()}
                            highlight={item().canonicalName === r().rawTopCommand}
                            isPass={item().canonicalName === "PASS_DICTATION"}
                          />
                        )}
                      </Each>
                    </View>
                  </View>
                );
              }}
            </If>
          </Scroll>
        </Card>
      </View>
    </View>
  );
}
