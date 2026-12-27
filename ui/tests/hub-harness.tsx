import { mount } from "nsh";
import { HubPanel } from "../src/HubPanel";
import { bootRuntime, panelView, playgroundResult, playgroundText } from "../src/store";

function Harness() {
  panelView.set("main");
  playgroundText.set("");
  playgroundResult.set(null);
  void bootRuntime({ fake: true });
  return <HubPanel onFocusRequest={() => {}} onQuit={() => {}} />;
}

mount(Harness);
