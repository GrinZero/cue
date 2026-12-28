import { Scroll, View } from "nsh";
import { GroupedBox, Hairline, SubViewNav, ToggleRow } from "../components/Primitives";
import { toggleVoicePack } from "../state/actions";
import { panelView, snapshot } from "../state/runtime";
import { visibleVoicePacks } from "../state/selectors";

/**
 * In-Place Scope Sub-View — Quietly toggles active capability domains without bragging numbers
 */
export function ScopeView() {
  const s = () => snapshot();
  const packs = () => visibleVoicePacks(s());

  return (
    <View style={{ flex: 1, minHeight: 0, gap: 9 }}>
      <SubViewNav title="指令范围" backLabel="偏好" onBack={() => panelView.set("prefs")} />

      <Scroll
        testID="scope-scroll"
        smoothWheel={true}
        style={{ flex: 1, minHeight: 0 }}
        contentStyle={{ paddingBottom: 2 }}
      >
        <GroupedBox>
          {packs().map((pack, idx) => (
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
      </Scroll>
    </View>
  );
}
