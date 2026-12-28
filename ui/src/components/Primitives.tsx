import { Text, View } from "nsh";
import { INTERACTIVE_TRANSITION, TILE_RADIUS, useTheme } from "../theme";

export function SubViewNav(props: { title: string; backLabel: string; onBack: () => void }) {
  const t = () => useTheme();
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
        hoverStyle={{ backgroundColor: t().mintHover }}
        activeStyle={{ backgroundColor: t().mintPress, transform: [{ scale: 0.94 }] }}
      >
        <Text style={{ fontSize: 12, fontWeight: "600", color: t().mint }}>{`‹ ${props.backLabel}`}</Text>
      </View>
      <Text style={{ fontSize: 12.5, fontWeight: "600", color: t().ink }}>{props.title}</Text>
      <View style={{ width: 42 }} />
    </View>
  );
}

export function GroupedBox(props: { children?: unknown }) {
  const t = () => useTheme();
  return (
    <View
      style={{
        borderRadius: TILE_RADIUS,
        backgroundColor: t().groupBg,
        borderWidth: 1,
        borderColor: t().groupRim,
        overflow: "hidden",
      }}
    >
      {props.children as any}
    </View>
  );
}

export function Hairline() {
  const t = () => useTheme();
  return <View style={{ height: 1, backgroundColor: t().hairline }} />;
}

export function ToggleRow(props: {
  testID?: string;
  label: string;
  desc?: string;
  on: boolean;
  tone?: "mint" | "cyan";
  onToggle: () => void;
}) {
  const t = () => useTheme();
  const activeBg = () => (props.tone === "cyan" ? t().cyan : t().mint);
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
      hoverStyle={{ backgroundColor: t().rowHover }}
      activeStyle={{ backgroundColor: t().rowPress }}
    >
      <View style={{ flex: 1, gap: 1.5 }}>
        <Text style={{ fontSize: 12, fontWeight: "500", color: t().ink }}>{props.label}</Text>
        {props.desc ? (
          <Text style={{ fontSize: 9.5, color: t().slate, numberOfLines: 1 }}>{props.desc}</Text>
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
          backgroundColor: props.on ? activeBg() : t().switchOff,
          transitionProperty: "background-color",
          transitionDuration: 120,
        }}
      >
        <View
          style={{
            width: 13,
            height: 13,
            borderRadius: 7,
            backgroundColor: t().switchThumb,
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
  const t = () => useTheme();
  return (
    <View style={{ paddingHorizontal: 11, paddingTop: 7, paddingBottom: 8, gap: 5 }}>
      <Text style={{ fontSize: 11.5, fontWeight: "500", color: t().ink }}>{props.label}</Text>
      <View
        style={{
          flexDirection: "row",
          gap: 2,
          padding: 2,
          borderRadius: 8.5,
          backgroundColor: t().well,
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
                backgroundColor: active ? t().thumb : "transparent",
                borderWidth: active ? 1 : 0,
                borderColor: active ? t().thumbBorder : "transparent",
              }}
              hoverStyle={active ? undefined : { backgroundColor: t().rowHover }}
              activeStyle={{ transform: [{ scale: 0.94 }], opacity: 0.85 }}
            >
              <Text
                style={{
                  fontSize: 10.5,
                  fontWeight: active ? "600" : "500",
                  color: active ? t().ink : t().slate,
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
  const t = () => useTheme();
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
            backgroundColor: props.ok ? t().jade : t().amber,
          }}
        />
        <Text style={{ fontSize: 11.5, fontWeight: "500", color: t().ink }}>{props.title}</Text>
      </View>
      {props.ok ? (
        <Text style={{ fontSize: 10.5, color: t().slateDim }}>{props.readyText}</Text>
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
            backgroundColor: t().amberSoft,
          }}
          hoverStyle={{ backgroundColor: t().amberSoftHover }}
          activeStyle={{ transform: [{ scale: 0.94 }], opacity: 0.84 }}
        >
          <Text style={{ fontSize: 10, fontWeight: "600", color: t().amber }}>打开设置</Text>
        </View>
      ) : (
        <Text style={{ fontSize: 10.5, color: t().amber }}>未运行</Text>
      )}
    </View>
  );
}
