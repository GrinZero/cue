import { Text } from "nsh";
import { Button } from "nsh/base";
import { UiIcon, type IconName, type IconTone } from "./Icon";

export type ButtonVariant = "primary" | "secondary" | "outline" | "ghost" | "danger" | "signal";
export type ButtonSize = "xs" | "sm" | "md";

export function UiButton(props: {
  label: string;
  onPress: () => void;
  variant?: ButtonVariant;
  size?: ButtonSize;
  icon?: IconName;
  disabled?: boolean;
  testID?: string;
  accessibilityLabel?: string;
  class?: string;
}) {
  const sizeClass = () => {
    switch (props.size ?? "sm") {
      case "xs":
        return "h-7 px-2.5 rounded-lg gap-1";
      case "md":
        return "h-9 px-3.5 rounded-(--radius) gap-2";
      default:
        return "h-8 px-3 rounded-lg gap-1.5";
    }
  };

  const variantClass = () => {
    switch (props.variant ?? "outline") {
      case "primary":
        return "bg-primary border border-transparent hover:opacity-90";
      case "signal":
        return "bg-signal border border-transparent hover:opacity-90";
      case "secondary":
        return "bg-secondary border border-border hover:bg-accent";
      case "ghost":
        return "bg-transparent border border-transparent hover:bg-accent";
      case "danger":
        return "bg-destructive-bg border border-destructive-border hover:opacity-90";
      default:
        return "bg-card border border-border hover:bg-muted";
    }
  };

  const textClass = () => {
    const textSize = (props.size ?? "sm") === "xs" ? "text-xs" : "text-xs font-medium";
    switch (props.variant ?? "outline") {
      case "primary":
        return `${textSize} text-primary-foreground`;
      case "signal":
        return `${textSize} text-hardware-pad-active-fg`;
      case "danger":
        return `${textSize} text-destructive`;
      default:
        return `${textSize} text-foreground`;
    }
  };

  const iconTone = (): IconTone => {
    switch (props.variant ?? "outline") {
      case "primary":
        return "primaryFg";
      case "signal":
        return "activePadFg";
      case "danger":
        return "destructive";
      default:
        return "foreground";
    }
  };

  return (
    <Button
      testID={props.testID}
      accessibilityLabel={props.accessibilityLabel ?? props.label}
      disabled={props.disabled}
      onPress={() => props.onPress()}
      class={`flex-row items-center justify-center transition duration-150 motion-reduce:transition-none active:scale-[0.98] motion-reduce:active:scale-100 disabled:opacity-40 focus-visible:ring-2 focus-visible:ring-ring ${sizeClass()} ${variantClass()} ${props.class ?? ""}`}
    >
      <If when={Boolean(props.icon)}>
        <UiIcon name={props.icon!} size={(props.size ?? "sm") === "xs" ? 13 : 14} tone={iconTone()} />
      </If>
      <Text class={textClass()}>{props.label}</Text>
    </Button>
  );
}
