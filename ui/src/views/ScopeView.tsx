import { View } from "nsh";
import { GroupedBox, Hairline, SubViewNav, ToggleRow } from "../components/Primitives";
import { toggleVoicePack } from "../state/actions";
import { panelView, snapshot } from "../state/runtime";

/**
 * In-Place Scope Sub-View — Quietly toggles the 4 capability domains without bragging numbers
 */
export function ScopeView() {
  const s = () => snapshot();

  return (
    <View style={{ flex: 1, gap: 10 }}>
      <SubViewNav title="指令范围" backLabel="偏好" onBack={() => panelView.set("prefs")} />

      <GroupedBox>
        {s().voicePacks.map((pack, idx) => (
          <View>
            {idx > 0 ? <Hairline /> : null}
            <ToggleRow
              testID={`pack-${pack.id}`}
              label={pack.displayName}
              desc={pack.summary}
              on={pack.enabled}
              onToggle={() => void toggleVoicePack(pack.id)}
            />
          </View>
        ))}
      </GroupedBox>
    </View>
  );
}
