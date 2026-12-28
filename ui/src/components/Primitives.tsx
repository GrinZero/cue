import { Text, View } from "nsh";
import { INTERACTIVE_TRANSITION, TILE_RADIUS, theme } from "../theme";

export function SubViewNav(props: { title: string; backLabel: string; onBack: () => void }) {
  return (
    <View
      style={{
        height: 24,
        paddingHorizontal: 2,
        flexDirection: "row",
        alignItems: "center",
        justifyContent: "space-between",
      }}
    >
      <View
        testID="subview-back-btn"
        role="button"
        accessibilityLabel={props.backLabel}
        onPress={props.onBack}
        style={{
          ...INTERACTIVE_TRANSITION,
          height: 24,
          paddingHorizontal: 6,
          marginLeft: -6,
          borderRadius: 7,
          flexDirection: "row",
          alignItems: "center",
        }}
        hoverStyle={{ backgroundColor: theme.mintHover }}
        activeStyle={{ backgroundColor: theme.mintPress, transform: [{ scale: 0.94 }] }}
      >
        <Text style={{ fontSize: 12, fontWeight: "600", color: theme.mint }}>{`‹ ${props.backLabel}`}</Text>
      </View>
      <Text style={{ fontSize: 12.5, fontWeight: "600", color: theme.ink }}>{props.title}</Text>
      <View style={{ width: 42 }} />
    </View>
  );
}

export function GroupedBox(props: { children?: unknown }) {
  return (
    <View
      style={{
        borderRadius: TILE_RADIUS,
        backgroundColor: theme.groupBg,
        borderWidth: 1,
        borderColor: theme.groupRim,
        overflow: "hidden",
      }}
    >
      {props.children as any}
    </View>
  );
}

export function Hairline() {
  return <View style={{ height: 1, backgroundColor: theme.hairline }} />;
}

export function ToggleRow(props: {
  testID?: string;
  label: string;
  desc?: string;
  on: boolean;
  tone?: "mint" | "cyan";
  onToggle: () => void;
}) {
  const activeBg = () => (props.tone === "cyan" ? theme.cyan : theme.mint);
  return (
    <View
      testID={props.testID}
      role="button"
      accessibilityLabel={props.label}
      onPress={props.onToggle}
      style={{
        ...INTERACTIVE_TRANSITION,
        flexDirection: "row",
        alignItems: "center",
        justifyContent: "space-between",
        paddingHorizontal: 11,
        paddingVertical: 7.5,
        gap: 8,
      }}
      hoverStyle={{ backgroundColor: theme.rowHover }}
      activeStyle={{ backgroundColor: theme.rowPress }}
    >
      <View style={{ flex: 1, gap: 1.5 }}>
        <Text style={{ fontSize: 12, fontWeight: "500", color: theme.ink }}>{props.label}</Text>
        {props.desc ? (
          <Text style={{ fontSize: 9.5, color: theme.slate, numberOfLines: 1 }}>{props.desc}</Text>
        ) : null}
      </View>
      <View
        style={{
          width: 30,
          height: 17,
          borderRadius: 9,
          padding: 2,
          flexDirection: "row",
          alignItems: "center",
          justifyContent: props.on ? "flex-end" : "flex-start",
          backgroundColor: props.on ? activeBg() : theme.switchOff,
          transitionProperty: "background-color",
          transitionDuration: 120,
        }}
      >
        <View
          style={{
            width: 13,
            height: 13,
            borderRadius: 7,
            backgroundColor: "#FFFFFF",
          }}
        />
      </View>
    </View>
  );
}

export function SegmentedRow(props: {
  label: string;
  options: { id: string; label: string }[];
  current: string;
  testPrefix?: string;
  onSelect: (id: string) => void;
}) {
  return (
    <View style={{ paddingHorizontal: 11, paddingTop: 7, paddingBottom: 8, gap: 5 }}>
      <Text style={{ fontSize: 11.5, fontWeight: "500", color: theme.ink }}>{props.label}</Text>
      <View
        style={{
          flexDirection: "row",
          gap: 2,
          padding: 2,
          borderRadius: 8.5,
          backgroundColor: theme.well,
        }}
      >
        {props.options.map((opt) => {
          const active = props.current === opt.id;
          return (
            <View
              testID={props.testPrefix ? `${props.testPrefix}-${opt.id}` : undefined}
              role="button"
              accessibilityLabel={opt.label}
              onPress={() => props.onSelect(opt.id)}
              style={{
                ...INTERACTIVE_TRANSITION,
                flex: 1,
                height: 22,
                borderRadius: 6.5,
                alignItems: "center",
                justifyContent: "center",
                backgroundColor: active ? theme.thumb : "transparent",
                borderWidth: active ? 1 : 0,
                borderColor: active ? theme.thumbBorder : "transparent",
              }}
              hoverStyle={active ? undefined : { backgroundColor: theme.rowHover }}
              activeStyle={{ transform: [{ scale: 0.94 }], opacity: 0.85 }}
            >
              <Text
                style={{
                  fontSize: 10.5,
                  fontWeight: active ? "600" : "500",
                  color: active ? theme.ink : theme.slate,
                }}
              >
                {opt.label}
              </Text>
            </View>
          );
        })}
      </View>
    </View>
  );
}

export function HealthRow(props: {
  title: string;
  ok: boolean;
  readyText: string;
  onAction?: () => void;
}) {
  return (
    <View
      style={{
        flexDirection: "row",
        alignItems: "center",
        justifyContent: "space-between",
        paddingHorizontal: 11,
        paddingVertical: 8,
        gap: 8,
      }}
    >
      <View style={{ flexDirection: "row", alignItems: "center", gap: 8 }}>
        <View
          style={{
            width: 6,
            height: 6,
            borderRadius: 3,
            backgroundColor: props.ok ? theme.jade : theme.amber,
          }}
        />
        <Text style={{ fontSize: 11.5, fontWeight: "500", color: theme.ink }}>{props.title}</Text>
      </View>
      {props.ok ? (
        <Text style={{ fontSize: 10.5, color: theme.slateDim }}>{props.readyText}</Text>
      ) : props.onAction ? (
        <View
          role="button"
          accessibilityLabel={`设置 ${props.title}`}
          onPress={props.onAction}
          style={{
            ...INTERACTIVE_TRANSITION,
            paddingHorizontal: 8,
            height: 20,
            borderRadius: 10,
            alignItems: "center",
            justifyContent: "center",
            backgroundColor: theme.amberSoft,
          }}
          hoverStyle={{ backgroundColor: theme.amberSoftHover }}
          activeStyle={{ transform: [{ scale: 0.94 }], opacity: 0.84 }}
        >
          <Text style={{ fontSize: 10, fontWeight: "600", color: theme.amber }}>打开设置</Text>
        </View>
      ) : (
        <Text style={{ fontSize: 10.5, color: theme.amber }}>未运行</Text>
      )}
    </View>
  );
}
