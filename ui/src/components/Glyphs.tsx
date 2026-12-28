import { View } from "nsh";
import { useTheme } from "../theme";

// Geometric pure-View glyphs (zero font dependency, reactive Dark/Light tokens).

export function WaveformGlyph(props: { active: boolean }) {
  const t = () => useTheme();
  const heights = [4, 9, 14, 9, 4];
  return (
    <View style={{ flexDirection: "row", alignItems: "center", gap: 2.2 }}>
      {heights.map((h) => (
        <View
          style={{
            width: 2,
            height: h,
            borderRadius: 1,
            backgroundColor: props.active ? t().mint : t().slate,
          }}
        />
      ))}
    </View>
  );
}

export function LensGlyph(props: { active: boolean }) {
  const t = () => useTheme();
  return (
    <View
      style={{
        width: 15,
        height: 12,
        borderRadius: 3.5,
        borderWidth: 1.6,
        borderColor: props.active ? t().cyan : t().slate,
        alignItems: "center",
        justifyContent: "center",
      }}
    >
      <View
        style={{
          width: 4,
          height: 4,
          borderRadius: 2,
          backgroundColor: props.active ? t().cyan : t().slate,
        }}
      />
    </View>
  );
}

export function SlidersGlyph() {
  const t = () => useTheme();
  return (
    <View style={{ width: 14, height: 13, justifyContent: "space-between", paddingVertical: 2 }}>
      <View style={{ height: 1.5, borderRadius: 1, backgroundColor: t().slate, justifyContent: "center" }}>
        <View
          style={{
            position: "absolute",
            right: 2,
            width: 4,
            height: 4,
            borderRadius: 2,
            backgroundColor: t().inkSoft,
          }}
        />
      </View>
      <View style={{ height: 1.5, borderRadius: 1, backgroundColor: t().slate, justifyContent: "center" }}>
        <View
          style={{
            position: "absolute",
            left: 2,
            width: 4,
            height: 4,
            borderRadius: 2,
            backgroundColor: t().inkSoft,
          }}
        />
      </View>
    </View>
  );
}

export function PowerGlyph() {
  const t = () => useTheme();
  return (
    <View style={{ width: 13, height: 13, alignItems: "center", justifyContent: "center" }}>
      <View
        style={{
          width: 10.5,
          height: 10.5,
          borderRadius: 5.25,
          borderWidth: 1.5,
          borderColor: t().slate,
          marginTop: 1.5,
        }}
      />
      {/* Top gap cutout so the vertical power stem cleanly breaks the ring */}
      <View
        style={{
          position: "absolute",
          top: 0,
          width: 4.5,
          height: 5,
          backgroundColor: t().canvas,
        }}
      />
      <View
        style={{
          position: "absolute",
          top: 0.5,
          width: 1.7,
          height: 5.5,
          borderRadius: 0.85,
          backgroundColor: t().slate,
        }}
      />
    </View>
  );
}
