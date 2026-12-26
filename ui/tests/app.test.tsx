import { expect, open, test } from "nsh/test";
import { Cue } from "cue-native";

test("Cue native bridge boots cleanly, predicts intents, and toggles magnifier & orb modes", async () => {
  const snap = await Cue.start({ fake: true });
  expect(snap.running).toBe(true);
  expect(snap.model.ready).toBe(true);
  expect(snap.model.numCommands).toBe(13);
  expect(snap.mouse.middleButtonPassthrough).toBe(true);
  expect(snap.magnifier.lensWidth).toBe(820);
  expect(snap.magnifier.lensHeight).toBe(520);
  expect(snap.magnifier.zoomFactor).toBe(1.25);

  const paste = await Cue.predict({ text: "帮我贴一下" });
  expect(paste.canonicalName).toBe("PASTE");
  expect(paste.wouldExecute).toBe(true);

  const chat = await Cue.predict({ text: "今天晚上一起吃火锅" });
  expect(chat.canonicalName).toBe("PASS_DICTATION");
  expect(chat.wouldExecute).toBe(false);

  const magOn = await Cue.toggleMagnifier();
  expect(magOn.magnifier.enabled).toBe(true);

  const large = await Cue.applyMagnifierPreset("large");
  expect(large.magnifier.lensWidth).toBe(1120);
  expect(large.magnifier.lensHeight).toBe(700);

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
  await app.press("半屏");
  await app.waitFor("1120×700 · 1.25×");

  // Switch to Settings tab
  await app.press("设置");
  await app.waitFor("NSH 单进程 · 零 Sidecar · 零本地端口");
  expect(app.shows("中键 100% 物理直通")).toBe(true);

  await Cue.shutdown();
});
