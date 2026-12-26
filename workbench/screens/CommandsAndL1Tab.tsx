import { Scroll, Text, View } from "nsh";
import {
  addGrayZoneSample,
  commands,
  config,
  grayZoneLog,
  l1TestBusy,
  l1TestResult,
  testL1Connectivity,
  updateCommandRule,
  updateL1Config,
} from "../store";
import type { CommandDefinitionInfo, GrayZoneEntry } from "../types";
import { UiButton } from "../ui/Button";
import { HorizontalSlider, TextField, ToggleSwitch } from "../ui/Field";
import { UiIcon } from "../ui/Icon";
import { Badge, Card, Divider, SectionHeader } from "../ui/Surface";

function CommandRuleRow(props: { def: CommandDefinitionInfo }) {
  const rule = () =>
    config().commandRules[props.def.canonicalName] ?? {
      enabled: true,
      confidenceThreshold: 0.88,
      highRiskGuard: props.def.defaultHighRisk,
    };

  const pct = () => Math.round(rule().confidenceThreshold * 100);

  return (
    <View
      testID={`cmd-row-${props.def.canonicalName}`}
      class={`rounded-lg border px-3 py-2.5 gap-2 ${
        rule().enabled ? "bg-card border-border" : "bg-muted border-border opacity-65"
      }`}
    >
      <View class="flex-row items-center justify-between gap-2">
        <View class="flex-row items-center gap-2 flex-1 min-w-0">
          <ToggleSwitch
            testID={`cmd-enable-${props.def.canonicalName}`}
            accessibilityLabel={`启用 ${props.def.displayName}`}
            checked={rule().enabled}
            onChange={(checked) => updateCommandRule(props.def.canonicalName, { enabled: checked })}
          />
          <Text class="text-xs font-semibold text-foreground">{props.def.displayName}</Text>
          <Badge label={props.def.shortcut} tone="signal" mono />
          <Text class="text-[11px] text-muted-foreground flex-1" style={{ numberOfLines: 1 }}>
            示例：{props.def.sampleTriggers.join(" / ")}
          </Text>
        </View>

        <View class="flex-row items-center gap-2 shrink-0">
          <Text class="text-[11px] text-muted-foreground">高危保护</Text>
          <ToggleSwitch
            testID={`cmd-risk-${props.def.canonicalName}`}
            accessibilityLabel={`${props.def.displayName} 高危动作保护`}
            checked={rule().highRiskGuard}
            disabled={!rule().enabled}
            onChange={(checked) =>
              updateCommandRule(props.def.canonicalName, { highRiskGuard: checked })
            }
          />
        </View>
      </View>

      <View class="flex-row items-center gap-3 pl-1">
        <Text class="text-[11px] text-muted-foreground w-24 shrink-0">
          置信度阈值
        </Text>
        <View class="flex-1">
          <HorizontalSlider
            testID={`cmd-thresh-${props.def.canonicalName}`}
            accessibilityLabel={`${props.def.displayName} 置信度阈值`}
            value={rule().confidenceThreshold}
            min={0.6}
            max={0.99}
            step={0.01}
            disabled={!rule().enabled}
            onChange={(v) =>
              updateCommandRule(props.def.canonicalName, {
                confidenceThreshold: Number(v.toFixed(2)),
              })
            }
          />
        </View>
        <Text class="text-xs font-mono font-semibold text-foreground w-11 text-right shrink-0">
          {pct()}%
        </Text>
      </View>
    </View>
  );
}

function GrayZoneRow(props: { entry: GrayZoneEntry }) {
  return (
    <View class="rounded-lg border border-border bg-muted p-2.5 gap-1.5">
      <View class="flex-row items-center justify-between gap-2">
        <Text class="text-xs font-semibold text-foreground flex-1" style={{ numberOfLines: 1 }}>
          「{props.entry.text}」
        </Text>
        <UiButton
          testID={`grayzone-add-${props.entry.id}`}
          label={props.entry.addedToDataset ? "已加入样本库" : "加入重训样本"}
          icon={props.entry.addedToDataset ? "check" : "plus"}
          size="xs"
          variant={props.entry.addedToDataset ? "secondary" : "outline"}
          disabled={props.entry.addedToDataset}
          onPress={() => void addGrayZoneSample(props.entry)}
        />
      </View>
      <View class="flex-row items-center flex-wrap gap-1.5">
        <Badge
          label={`候选: ${props.entry.rawTopLabel} ${(props.entry.rawTopProb * 100).toFixed(1)}%`}
          tone="warning"
          mono
        />
        <If when={Boolean(props.entry.guardrailRejection)}>
          <Badge label={`护栏: ${props.entry.guardrailRejection}`} tone="neutral" />
        </If>
      </View>
    </View>
  );
}

export function CommandsAndL1Tab() {
  const l1 = () => config().l1Decision;
  const testRes = () => l1TestResult();

  return (
    <View class="flex-1 min-h-0 p-4 flex-row gap-4">
      {/* Left Main Pane: 12 Command Rules Table */}
      <Card testID="command-rules-card" class="flex-1 min-w-0 min-h-0 p-3.5 gap-3">
        <SectionHeader
          title={`12 类语音口令动作管理表 (${commands().length})`}
          subtitle="独立控制每类指令的启停、触发置信度阈值（默认 88%）与高危防误触护栏，实时写入配置"
        />
        <Scroll class="flex-1 min-h-0">
          <View class="gap-2 pr-1">
            <Each of={commands()} key={(c) => c.canonicalName}>
              {(def) => <CommandRuleRow def={def()} />}
            </Each>
          </View>
        </Scroll>
      </Card>

      {/* Right Column: L1 AI Decision API + Gray-Zone / Unmatched History */}
      <View class="w-[440px] shrink-0 min-h-0 gap-3.5">
        {/* L1 AI Decision API Config Card */}
        <Card testID="l1-config-card" class="p-3.5 gap-3">
          <SectionHeader
            title="L1 AI Decision 大模型兜底配置"
            subtitle="仅当本地 137KB 模型处于灰区概率带时触发；默认关闭（0 网络开销）"
            right={
              <ToggleSwitch
                testID="l1-enable-switch"
                accessibilityLabel="启用 L1 灰区大模型兜底"
                checked={l1().enabled}
                onChange={(checked) => updateL1Config({ enabled: checked })}
              />
            }
          />

          <View class="gap-2.5">
            <TextField
              testID="l1-endpoint-input"
              label="API Base URL（OpenAI / Gemini 兼容）"
              value={l1().endpoint}
              placeholder="https://api.openai.com/v1/chat/completions"
              mono
              onChange={(endpoint) => updateL1Config({ endpoint })}
            />
            <TextField
              testID="l1-apikey-input"
              label="API Key（留空时自动读取环境变量 VOICE_MOUSE_L1_API_KEY）"
              value={l1().apiKey}
              placeholder="sk-... 或留空使用环境变量"
              masked
              revealable
              mono
              onChange={(apiKey) => updateL1Config({ apiKey })}
            />
            <TextField
              testID="l1-model-input"
              label="Model 名称"
              value={l1().model}
              placeholder="gpt-4o-mini / gemini-2.5-flash"
              mono
              onChange={(model) => updateL1Config({ model })}
            />
          </View>

          <View class="rounded-lg bg-muted border border-border p-2.5 gap-2">
            <View class="flex-row items-center justify-between">
              <Text class="text-[11px] font-medium text-muted-foreground">灰区触发概率下限</Text>
              <Text class="text-xs font-mono font-semibold text-foreground">
                {Math.round(l1().minProbToQuery * 100)}% ~ {Math.round(l1().maxProbToQuery * 100)}%
              </Text>
            </View>
            <HorizontalSlider
              testID="l1-min-prob-slider"
              accessibilityLabel="L1 灰区触发概率下限"
              value={l1().minProbToQuery}
              min={0.15}
              max={0.75}
              step={0.05}
              onChange={(v) => updateL1Config({ minProbToQuery: Number(v.toFixed(2)) })}
            />
          </View>

          <View class="flex-row items-center justify-between gap-2">
            <Text class="text-[11px] text-muted-foreground">
              严格白名单校验 · 超时 {l1().timeoutMs}ms 自动降级放行
            </Text>
            <UiButton
              testID="l1-test-btn"
              label={l1TestBusy() ? "测试中..." : "一键连通性测试"}
              icon="sparkles"
              variant="signal"
              size="sm"
              disabled={l1TestBusy()}
              onPress={() => void testL1Connectivity()}
            />
          </View>

          <If when={Boolean(testRes())}>
            {() => {
              const r = () => testRes()!;
              return (
                <View
                  testID="l1-test-result"
                  class={`rounded-lg border p-2.5 gap-1 ${
                    r().ok
                      ? "bg-verified-bg border-verified-border"
                      : "bg-destructive-bg border-destructive-border"
                  }`}
                >
                  <View class="flex-row items-center justify-between">
                    <View class="flex-row items-center gap-1.5">
                      <UiIcon
                        name={r().ok ? "check" : "alert"}
                        size={13}
                        tone={r().ok ? "verified" : "destructive"}
                      />
                      <Text
                        class={`text-xs font-semibold ${
                          r().ok ? "text-verified" : "text-destructive"
                        }`}
                      >
                        {r().message}
                      </Text>
                    </View>
                    <Text class="text-[11px] font-mono text-muted-foreground">
                      {r().latencyMs.toFixed(0)} ms
                    </Text>
                  </View>
                  <If when={Boolean(r().replyPreview)}>
                    <Text class="text-[11px] font-mono text-foreground" style={{ numberOfLines: 2 }}>
                      返回：{r().replyPreview}
                    </Text>
                  </If>
                </View>
              );
            }}
          </If>
        </Card>

        {/* Gray-Zone / Unmatched History Table */}
        <Card testID="grayzone-card" class="flex-1 min-h-0 p-3.5 gap-2.5">
          <SectionHeader
            title={`历史未命中 / 灰区语句记录 (${grayZoneLog().length})`}
            subtitle="自动沉淀置信度处于灰区或被护栏拦截的真实口述，可一键加入增量训练样本"
          />
          <Divider />
          <Scroll class="flex-1 min-h-0">
            <View class="gap-2 pr-1">
              <If
                when={grayZoneLog().length > 0}
                else={
                  <View class="rounded-lg bg-muted border border-border p-4 items-center gap-1.5">
                    <Text class="text-xs font-medium text-foreground">暂无灰区 / 未命中记录</Text>
                    <Text class="text-[11px] text-muted-foreground text-center">
                      当真实语音会话出现模糊表达或护栏拦截时，会自动记录在此，点击即可追加至 ~/.config/voice-mouse/training_candidates.jsonl。
                    </Text>
                  </View>
                }
              >
                <Each of={grayZoneLog()} key={(e) => e.id}>
                  {(entry) => <GrayZoneRow entry={entry()} />}
                </Each>
              </If>
            </View>
          </Scroll>
        </Card>
      </View>
    </View>
  );
}
