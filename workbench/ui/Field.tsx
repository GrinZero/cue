import { signal, Text, View } from "nsh";
import { Button, Input, Slider, Switch } from "nsh/base";
import { UiIcon } from "./Icon";

export function ToggleSwitch(props: {
  checked: boolean;
  disabled?: boolean;
  testID?: string;
  accessibilityLabel: string;
  onChange: (checked: boolean) => void;
}) {
  return (
    <Switch
      testID={props.testID}
      accessibilityLabel={props.accessibilityLabel}
      checked={props.checked}
      disabled={props.disabled}
      hitSlop={{ top: 6, bottom: 6, left: 4, right: 4 }}
      onChange={(ev) => props.onChange(ev.checked)}
      class="h-7 flex-row items-center justify-center rounded-full disabled:opacity-40 focus-visible:ring-2 focus-visible:ring-ring"
      trackClass="w-10 h-5.5 rounded-full bg-input p-0.5 justify-center checked:bg-verified transition-colors duration-150 motion-reduce:transition-none"
      thumbClass="w-4.5 h-4.5 rounded-full bg-switch-thumb checked:translate-x-4.5 transition-transform duration-150 motion-reduce:transition-none"
    />
  );
}

export function HorizontalSlider(props: {
  value: number;
  min: number;
  max: number;
  step: number;
  disabled?: boolean;
  accessibilityLabel: string;
  testID?: string;
  onChange: (value: number) => void;
  onChangeEnd?: (value: number) => void;
}) {
  return (
    <Slider
      testID={props.testID}
      axis="horizontal"
      min={props.min}
      max={props.max}
      step={props.step}
      value={props.value}
      disabled={props.disabled}
      accessibilityLabel={props.accessibilityLabel}
      onChange={(ev) => {
        if (typeof ev.value === "number") {
          props.onChange(ev.value);
        }
      }}
      onChangeEnd={(ev) => {
        if (typeof ev.value === "number") {
          props.onChangeEnd?.(ev.value);
        }
      }}
      class="w-full h-7 items-center justify-center disabled:opacity-40"
      trackClass="w-full h-7 justify-center"
      indicatorClass="w-full h-1.5 rounded-full bg-chart-bar-track justify-center"
      rangeClass="h-1.5 rounded-full bg-signal"
      thumbClass="w-4 h-4 rounded-full bg-card border-2 border-signal active:scale-110 motion-reduce:active:scale-100 focus:border-ring"
    />
  );
}

export function TextField(props: {
  label?: string;
  description?: string;
  value: string;
  onChange: (value: string) => void;
  placeholder?: string;
  masked?: boolean;
  revealable?: boolean;
  mono?: boolean;
  disabled?: boolean;
  onSubmit?: () => void;
  testID?: string;
  accessibilityLabel?: string;
}) {
  const revealed = signal(false);
  const effectiveMasked = () => Boolean(props.masked && !revealed());
  const showReveal = () => Boolean(props.masked && props.revealable);

  return (
    <View class="gap-1">
      <If when={Boolean(props.label)}>
        <Text class="text-xs font-medium text-muted-foreground">{props.label}</Text>
      </If>
      <View class="relative flex-row items-center">
        <Input
          testID={props.testID}
          accessibilityLabel={props.accessibilityLabel ?? props.label ?? props.placeholder ?? ""}
          value={props.value}
          disabled={props.disabled}
          masked={effectiveMasked()}
          placeholder={props.placeholder}
          autoCorrect={false}
          autoCapitalize="none"
          onChange={(e) => props.onChange(e.value)}
          onSubmit={() => props.onSubmit?.()}
          class={`flex-1 min-w-0 h-8.5 rounded-lg border border-input bg-background px-3 text-xs text-foreground focus:border-ring focus-visible:ring-2 focus-visible:ring-ring disabled:opacity-45 ${props.mono ? "font-mono" : ""} ${showReveal() ? "pr-9" : ""}`}
        />
        <If when={showReveal()}>
          <Button
            testID={props.testID ? `${props.testID}-reveal` : undefined}
            accessibilityLabel={revealed() ? "隐藏密钥" : "显示密钥"}
            onPress={() => revealed.update((v) => !v)}
            class="absolute right-1 w-7 h-7 rounded-md items-center justify-center hover:bg-muted focus-visible:ring-2 focus-visible:ring-ring"
          >
            <UiIcon name={revealed() ? "eyeOff" : "eye"} size={14} tone="muted" />
          </Button>
        </If>
      </View>
      <If when={Boolean(props.description)}>
        <Text class="text-[11px] text-muted-foreground">{props.description}</Text>
      </If>
    </View>
  );
}
