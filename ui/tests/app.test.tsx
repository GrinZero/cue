import { expect, open, test } from "nsh/test";
import { Cue } from "cue-native";
import { isAlreadyRunningError } from "../src/store";

test("isAlreadyRunningError detects single-instance lock conflicts reliably", () => {
  expect(isAlreadyRunningError(new Error('{"code":"E_ALREADY_RUNNING","message":"Cue instance already active (/tmp/cue-app.lock)"}'))).toBe(true);
  expect(isAlreadyRunningError("Cue instance already active (/tmp/cue-app.lock)")).toBe(true);
  expect(isAlreadyRunningError(new Error("generic transient failure"))).toBe(false);
});

test("Cue native bridge boots cleanly, predicts intents, and toggles magnifier & orb modes", async () => {
  const snap = await Cue.start({ fake: true });
  expect(snap.running).toBe(true);
  expect(snap.model.ready).toBe(true);
  expect(snap.model.numCommands).toBe(13);
  expect(snap.mouse.middleButtonPassthrough).toBe(true);
  expect(snap.magnifier.lensWidth).toBe(960);
  expect(snap.magnifier.lensHeight).toBe(600);
  expect(snap.magnifier.zoomFactor).toBe(1.25);
  expect(snap.magnifier.trackingMode).toBe("deadzonePush");
  expect(snap.magnifier.deadzoneRatio).toBe(0.78);

  const zoomed25 = await Cue.patchMagnifier({ zoomFactor: 2.5 });
  expect(zoomed25.magnifier.zoomFactor).toBe(2.5);
  const zoomedReset = await Cue.patchMagnifier({ zoomFactor: 1.25 });
  expect(zoomedReset.magnifier.zoomFactor).toBe(1.25);

  const follow = await Cue.patchMagnifier({ trackingMode: "continuousFollow" });
  expect(follow.magnifier.trackingMode).toBe("continuousFollow");
  const backDeadzone = await Cue.patchMagnifier({ trackingMode: "deadzonePush" });
  expect(backDeadzone.magnifier.trackingMode).toBe("deadzonePush");

  const paste = await Cue.predict({ text: "帮我贴一下" });
  expect(paste.canonicalName).toBe("PASTE");
  expect(paste.wouldExecute).toBe(true);

  const chat = await Cue.predict({ text: "今天晚上一起吃火锅" });
  expect(chat.canonicalName).toBe("PASS_DICTATION");
  expect(chat.wouldExecute).toBe(false);

  const magOn = await Cue.toggleMagnifier();
  expect(magOn.magnifier.enabled).toBe(true);

  const large = await Cue.applyMagnifierPreset("large");
  expect(large.magnifier.lensWidth).toBe(1360);
  expect(large.magnifier.lensHeight).toBe(850);

  const orb = await Cue.setOrbMode("hidden");
  expect(orb.orbMode).toBe("hidden");

  await Cue.shutdown();
});

test("HubPanel renders all four tabs, runs instant sandbox, and never exposes TCP ports or VCM1 jargon", async () => {
  const app = await open("./hub-harness.tsx");

  await app.waitFor("即时试算");
  expect(app.shows("Cue")).toBe(true);
  expect(app.shows("阅读视窗")).toBe(true);
  const allText = app.texts().join(" ");
  expect(allText).not.toContain("18775");
  expect(allText).not.toContain("18765");
  expect(allText).not.toContain("VCM1");

  // Trigger quick sample in instant sandbox
  await app.press("帮我贴一下");
  await app.waitFor("粘贴  ⌘V");

  // Switch to Optics tab
  await app.press("视界");
  await app.waitFor("画幅预设");
  await app.waitFor("交互模式");
  expect(app.shows("定锚推墙")).toBe(true);
  expect(app.shows("实时跟随")).toBe(true);
  expect(app.shows("1.25×")).toBe(true);
  expect(app.shows("2.0×")).toBe(true);
  expect(app.shows("3.0×")).toBe(true);
  await app.press("2.0×");
  await app.waitFor("放大倍率 (2.0×)");
  await app.press("1.25×");
  await app.waitFor("放大倍率 (1.25×)");
  await app.press("实时跟随");
  await app.waitFor("实时就绪 · 实时跟随 · 1.25×");
  expect(app.texts().join(" ")).toContain("零视差实时跟随");
  await app.press("定锚推墙");
  await app.waitFor("实时就绪 · 定锚推墙 · 1.25×");
  expect(app.texts().join(" ")).toContain("安全区静止 · 顶边推墙");
  await app.press("大屏");
  await app.waitFor("1360×850 · 1.25×");

  // Switch to Settings tab
  await app.press("设置");
  await app.waitFor("NSH 单进程 · 零 Sidecar · 零本地端口");
  expect(app.shows("中键 100% 物理直通")).toBe(true);

  await Cue.shutdown();
});
