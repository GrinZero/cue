import { mount } from "nsh";
import { HubPanel } from "../src/HubPanel";
import { activeTab, bootRuntime, playgroundResult, playgroundText } from "../src/store";

function Harness() {
  activeTab.set("hub");
  playgroundText.set("");
  playgroundResult.set(null);
  void bootRuntime({ fake: true });
  return <HubPanel onFocusRequest={() => {}} onQuit={() => {}} />;
}

mount(Harness);
