import { Text } from "nsh";
import { Tab, Tabs, Toggle, ToggleGroup } from "nsh/base";
import { UiIcon, type IconName } from "./Icon";

export interface TabOption<T extends string> {
  id: T;
  label: string;
  icon: IconName;
  testID: string;
}

export function WorkbenchTabs<T extends string>(props: {
  options: TabOption<T>[];
  activeId: T;
  onSelect: (id: T) => void;
}) {
  return (
    <Tabs
      orientation="horizontal"
      accessibilityLabel="工作台导航"
      class="flex-row items-center gap-1 rounded-lg bg-muted p-1 border border-border"
      indicatorClass="inset-y-1 rounded-md bg-card border border-border"
    >
      <Each of={props.options} key={(o) => o.id}>
        {(opt) => {
          const isSelected = () => props.activeId === opt().id;
          return (
            <Tab
              testID={opt().testID}
              selected={isSelected()}
              onPress={() => props.onSelect(opt().id)}
              class="h-7.5 px-3 rounded-md flex-row items-center gap-1.5 focus-visible:ring-2 focus-visible:ring-ring"
            >
              <UiIcon
                name={opt().icon}
                size={14}
                tone={isSelected() ? "signal" : "muted"}
              />
              <Text
                class={
                  isSelected()
                    ? "text-xs font-semibold text-foreground"
                    : "text-xs font-medium text-muted-foreground"
                }
              >
                {opt().label}
              </Text>
            </Tab>
          );
        }}
      </Each>
    </Tabs>
  );
}

export function ModeSegmentedControl(props: {
  mode: "preview" | "live";
  disabled?: boolean;
  onChange: (mode: "preview" | "live") => void;
}) {
  return (
    <ToggleGroup
      axis="horizontal"
      disabled={props.disabled}
      class="flex-row items-center rounded-lg border border-border bg-muted p-0.5 gap-0.5"
    >
      <Toggle
        testID="mode-preview-btn"
        pressed={props.mode === "preview"}
        accessibilityLabel="仅预览观测模式"
        onChange={() => props.onChange("preview")}
        class={`h-7 px-2.5 rounded-md flex-row items-center gap-1.5 transition-colors duration-150 motion-reduce:transition-none focus-visible:ring-2 focus-visible:ring-ring ${
          props.mode === "preview"
            ? "bg-warning-bg border border-warning-border"
            : "bg-transparent border border-transparent hover:bg-accent"
        }`}
      >
        <UiIcon name="eye" size={13} tone={props.mode === "preview" ? "warning" : "muted"} />
        <Text
          class={
            props.mode === "preview"
              ? "text-xs font-semibold text-warning"
              : "text-xs font-medium text-muted-foreground"
          }
        >
          仅预览观测
        </Text>
      </Toggle>

      <Toggle
        testID="mode-live-btn"
        pressed={props.mode === "live"}
        accessibilityLabel="实弹改写执行模式"
        onChange={() => props.onChange("live")}
        class={`h-7 px-2.5 rounded-md flex-row items-center gap-1.5 transition-colors duration-150 motion-reduce:transition-none focus-visible:ring-2 focus-visible:ring-ring ${
          props.mode === "live"
            ? "bg-destructive-bg border border-destructive-border"
            : "bg-transparent border border-transparent hover:bg-accent"
        }`}
      >
        <UiIcon name="zap" size={13} tone={props.mode === "live" ? "destructive" : "muted"} />
        <Text
          class={
            props.mode === "live"
              ? "text-xs font-semibold text-destructive"
              : "text-xs font-medium text-muted-foreground"
          }
        >
          实弹改写执行
        </Text>
      </Toggle>
    </ToggleGroup>
  );
}
