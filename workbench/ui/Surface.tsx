import { type JSX, Text, View } from "nsh";

export type BadgeTone = "neutral" | "verified" | "warning" | "destructive" | "signal" | "neural";

export function Badge(props: {
  label: string;
  tone?: BadgeTone;
  mono?: boolean;
  class?: string;
}) {
  const toneClasses = () => {
    switch (props.tone ?? "neutral") {
      case "verified":
        return "bg-verified-bg border-verified-border";
      case "warning":
        return "bg-warning-bg border-warning-border";
      case "destructive":
        return "bg-destructive-bg border-destructive-border";
      case "signal":
        return "bg-signal-bg border-signal-border";
      case "neural":
        return "bg-neural-bg border-neural-border";
      default:
        return "bg-muted border-border";
    }
  };

  const textTone = () => {
    switch (props.tone ?? "neutral") {
      case "verified":
        return "text-verified";
      case "warning":
        return "text-warning";
      case "destructive":
        return "text-destructive";
      case "signal":
        return "text-signal";
      case "neural":
        return "text-neural";
      default:
        return "text-muted-foreground";
    }
  };

  return (
    <View class={`px-2 py-0.5 rounded-md border flex-row items-center ${toneClasses()} ${props.class ?? ""}`}>
      <Text class={`text-[11px] font-medium ${props.mono ? "font-mono" : ""} ${textTone()}`}>
        {props.label}
      </Text>
    </View>
  );
}

export function StatusDot(props: { tone: "verified" | "warning" | "destructive" | "signal" | "muted" }) {
  const dotClass = () => {
    switch (props.tone) {
      case "verified":
        return "bg-verified";
      case "warning":
        return "bg-warning";
      case "destructive":
        return "bg-destructive";
      case "signal":
        return "bg-signal";
      default:
        return "bg-muted-foreground";
    }
  };
  return <View class={`w-2 h-2 rounded-full shrink-0 ${dotClass()}`} />;
}

export function Card(props: { children?: JSX.Element; class?: string; testID?: string }) {
  return (
    <View
      testID={props.testID}
      class={`rounded-(--radius) border border-border bg-card ${props.class ?? ""}`}
    >
      {props.children}
    </View>
  );
}

export function SectionHeader(props: {
  title: string;
  subtitle?: string;
  right?: JSX.Element;
}) {
  return (
    <View class="flex-row items-center justify-between gap-2">
      <View class="gap-0.5 flex-1 min-w-0">
        <Text role="header" class="text-sm font-semibold text-foreground">
          {props.title}
        </Text>
        <If when={Boolean(props.subtitle)}>
          <Text class="text-[11px] text-muted-foreground">{props.subtitle}</Text>
        </If>
      </View>
      <If when={Boolean(props.right)}>{props.right}</If>
    </View>
  );
}

export function Divider(props: { vertical?: boolean; class?: string }) {
  return (
    <View
      class={
        props.vertical
          ? `w-[1px] self-stretch bg-border ${props.class ?? ""}`
          : `h-[1px] w-full bg-border ${props.class ?? ""}`
      }
    />
  );
}
