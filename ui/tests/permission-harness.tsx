import { mount, signal, Text, View } from "nsh";
import { HubPanel } from "../src/HubPanel";
import {
  applySnapshot,
  INITIAL_SNAPSHOT,
  panelView,
  previewMissingPermission,
  snapshot,
} from "../src/store";

const step = signal<"missingAx" | "missingScreen" | "allReady">("missingAx");

function pushState(next: "missingAx" | "missingScreen" | "allReady") {
  step.set(next);
  const prev = snapshot();
  const base = {
    ...INITIAL_SNAPSHOT,
    running: true,
    noTapMode: false,
    generation: Math.max(1, prev.generation),
    seq: prev.seq + 1,
    model: { ...INITIAL_SNAPSHOT.model, ready: true, crcVerified: true },
    weType: { installed: true, running: true, overlayVisible: false },
    permissions: {
      accessibility: next !== "missingAx",
      screenRecording: next === "allReady",
      eventTapActive: next !== "missingAx",
      microphone: true,
      speechRecognition: true,
    },
    magnifier: {
      ...INITIAL_SNAPSHOT.magnifier,
      permissionGranted: next === "allReady",
      permissionState: next === "allReady" ? "granted" : "deniedWaiting",
    },
  };
  applySnapshot(base);
}

function PermissionHarness() {
  previewMissingPermission.set(null);
  panelView.set("main");
  pushState("missingAx");

  return (
    <View style={{ gap: 8 }}>
      <HubPanel onFocusRequest={() => {}} onQuit={() => {}} />
      <View style={{ flexDirection: "row", gap: 4 }}>
        <View testID="sim-grant-ax" role="button" onPress={() => pushState("missingScreen")}>
          <Text>sim-grant-ax</Text>
        </View>
        <View testID="sim-grant-all" role="button" onPress={() => pushState("allReady")}>
          <Text>sim-grant-all</Text>
        </View>
      </View>
    </View>
  );
}

mount(PermissionHarness);
