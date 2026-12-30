import { expect, open, test } from "nsh/test";
import { Cue, type CueSnapshot } from "cue-native";
import { INITIAL_SNAPSHOT } from "../src/state/defaults";
import {
  activeMissingPermissionKind,
  computeIslandSize,
  hasMissingPermission,
  isAlreadyRunningError,
  scopeSummaryLabel,
  shouldPinHubWindow,
  visibleVoicePacks,
} from "../src/state/selectors";
import {
  DARK_THEME,
  ISLAND_HEIGHTS,
  ISLAND_PADDING,
  ISLAND_RADIUS,
  ISLAND_WIDTH,
  LIGHT_THEME,
  TILE_RADIUS,
} from "../src/theme";

function makeSnapshot(overrides?: Partial<CueSnapshot>): CueSnapshot {
  return {
    ...INITIAL_SNAPSHOT,
    ...overrides,
    permissions: {
      ...INITIAL_SNAPSHOT.permissions,
      accessibility: true,
      screenRecording: true,
      eventTapActive: true,
      microphone: true,
      speechRecognition: true,
      ...overrides?.permissions,
    },
    magnifier: {
      ...INITIAL_SNAPSHOT.magnifier,
      permissionGranted: true,
      ...overrides?.magnifier,
    },
    voicePacks: overrides?.voicePacks ?? INITIAL_SNAPSHOT.voicePacks.map((p) => ({ ...p })),
  };
}

test("isAlreadyRunningError detects single-instance lock conflicts reliably", () => {
  expect(
    isAlreadyRunningError(
      new Error('{"code":"E_ALREADY_RUNNING","message":"Cue instance already active (/tmp/cue-app.lock)"}'),
    ),
  ).toBe(true);
  expect(isAlreadyRunningError("Cue instance already active (/tmp/cue-app.lock)")).toBe(true);
  expect(isAlreadyRunningError(new Error("generic transient failure"))).toBe(false);
});

test("selectors compute island sizes accurately across main, permission, lens, prefs, scope, and diag states", () => {
  const ready = makeSnapshot();
  expect(hasMissingPermission(ready)).toBe(false);
  expect(computeIslandSize(ready, "main")).toEqual({
    width: ISLAND_WIDTH,
    height: ISLAND_HEIGHTS.mainIdle,
  });

  // Missing accessibility or screen permission adds permissionExtra unless noTapMode is set
  const missingAx = makeSnapshot({
    permissions: { ...ready.permissions, accessibility: false },
  });
  expect(hasMissingPermission(missingAx)).toBe(true);
  expect(computeIslandSize(missingAx, "main")).toEqual({
    width: ISLAND_WIDTH,
    height: ISLAND_HEIGHTS.mainIdle + ISLAND_HEIGHTS.permissionExtra,
  });
  expect(computeIslandSize({ ...missingAx, noTapMode: true }, "main")).toEqual({
    width: ISLAND_WIDTH,
    height: ISLAND_HEIGHTS.mainIdle,
  });

  // Lens active expands to mainLensActive (and still stacks permissionExtra if missing screen perm)
  const lensOn = makeSnapshot({
    magnifier: { ...ready.magnifier, enabled: true },
  });
  expect(computeIslandSize(lensOn, "main")).toEqual({
    width: ISLAND_WIDTH,
    height: ISLAND_HEIGHTS.mainLensActive,
  });
  const lensOnMissingScreen = makeSnapshot({
    magnifier: { ...ready.magnifier, enabled: true, permissionGranted: false },
  });
  expect(hasMissingPermission(lensOnMissingScreen)).toBe(true);
  expect(computeIslandSize(lensOnMissingScreen, "main")).toEqual({
    width: ISLAND_WIDTH,
    height: ISLAND_HEIGHTS.mainLensActive + ISLAND_HEIGHTS.permissionExtra,
  });

  // Geometric concentricity & zero-overflow vertical pixel budget invariants
  expect(ISLAND_RADIUS - ISLAND_PADDING).toBe(TILE_RADIUS);
  expect(ISLAND_HEIGHTS.mainIdle).toBe(ISLAND_PADDING * 2 + 2 + 24 + 10 + 98);
  expect(ISLAND_HEIGHTS.mainLensActive).toBe(ISLAND_HEIGHTS.mainIdle + 10 + 34 + 6 + 14);
  expect(ISLAND_HEIGHTS.permissionExtra).toBe(76 + 10);

  // Hub pinning & active missing permission kind invariants
  expect(activeMissingPermissionKind(ready)).toBe(null);
  expect(activeMissingPermissionKind(missingAx)).toBe("accessibility");
  expect(activeMissingPermissionKind(lensOnMissingScreen)).toBe("screen");
  expect(shouldPinHubWindow(ready)).toBe(false);
  expect(shouldPinHubWindow(missingAx)).toBe(true);
  expect(shouldPinHubWindow({ ...missingAx, noTapMode: true })).toBe(false);

  // Prefs adds prefsAudioAuthExtra only when global ASR is enabled, not in noTapMode, and mic or speech auth is missing
  expect(computeIslandSize(ready, "prefs")).toEqual({
    width: ISLAND_WIDTH,
    height: ISLAND_HEIGHTS.prefs,
  });
  const prefsNeedsMic = makeSnapshot({
    enableRightPathAsr: true,
    permissions: { ...ready.permissions, microphone: false },
  });
  expect(computeIslandSize(prefsNeedsMic, "prefs")).toEqual({
    width: ISLAND_WIDTH,
    height: ISLAND_HEIGHTS.prefs + ISLAND_HEIGHTS.prefsAudioAuthExtra,
  });
  expect(computeIslandSize({ ...prefsNeedsMic, noTapMode: true }, "prefs")).toEqual({
    width: ISLAND_WIDTH,
    height: ISLAND_HEIGHTS.prefs,
  });
  const prefsAudioReady = makeSnapshot({ enableRightPathAsr: true });
  expect(computeIslandSize(prefsAudioReady, "prefs")).toEqual({
    width: ISLAND_WIDTH,
    height: ISLAND_HEIGHTS.prefs,
  });

  // Scope & Diagnostics fixed heights
  expect(computeIslandSize(ready, "scope")).toEqual({
    width: ISLAND_WIDTH,
    height: ISLAND_HEIGHTS.scope,
  });
  expect(computeIslandSize(ready, "diag")).toEqual({
    width: ISLAND_WIDTH,
    height: ISLAND_HEIGHTS.diag,
  });

  // When Screen Magnification feature is disabled: serene single-voice island, collapsed prefs, zero screen-recording nag
  const magFeatureOff = makeSnapshot({
    magnifier: { ...ready.magnifier, featureEnabled: false, enabled: false, permissionGranted: false },
  });
  expect(hasMissingPermission(magFeatureOff)).toBe(false);
  expect(activeMissingPermissionKind(magFeatureOff)).toBe(null);
  expect(shouldPinHubWindow(magFeatureOff)).toBe(false);
  expect(computeIslandSize(magFeatureOff, "main")).toEqual({
    width: ISLAND_WIDTH,
    height: ISLAND_HEIGHTS.mainVoiceOnly,
  });
  expect(computeIslandSize(magFeatureOff, "prefs")).toEqual({
    width: ISLAND_WIDTH,
    height: ISLAND_HEIGHTS.prefsNoMagnifier,
  });
  expect(computeIslandSize(magFeatureOff, "scope")).toEqual({
    width: ISLAND_WIDTH,
    height: ISLAND_HEIGHTS.scopeNoMagnifier,
  });
  expect(visibleVoicePacks(magFeatureOff).map((p) => p.id)).toEqual(["editing", "window", "system"]);
  expect(scopeSummaryLabel(magFeatureOff)).toBe("全部");
  expect(ISLAND_HEIGHTS.mainVoiceOnly).toBe(ISLAND_PADDING * 2 + 2 + 24 + 10 + 68);

  // Dual-mode visual theme tokens maintain distinct obsidian-dark & optical-ceramic-light palettes
  expect(DARK_THEME.canvas).not.toBe(LIGHT_THEME.canvas);
  expect(DARK_THEME.ink).not.toBe(LIGHT_THEME.ink);
  expect(DARK_THEME.mint).not.toBe(LIGHT_THEME.mint);
  expect(DARK_THEME.cyan).not.toBe(LIGHT_THEME.cyan);
});

test("scopeSummaryLabel formats empty, full, partial, and disabled voice pack states", () => {
  const ready = makeSnapshot();
  expect(scopeSummaryLabel(ready)).toBe("全部");
  expect(scopeSummaryLabel(makeSnapshot({ voicePacks: [] }))).toBe("全部");

  const partial = makeSnapshot({
    voicePacks: ready.voicePacks.map((p) => (p.id === "window" ? { ...p, enabled: false } : p)),
  });
  expect(scopeSummaryLabel(partial)).toBe("3 / 4");

  const allOff = makeSnapshot({
    voicePacks: ready.voicePacks.map((p) => ({ ...p, enabled: false })),
  });
  expect(scopeSummaryLabel(allOff)).toBe("已关");
});

test("Cue native bridge boots cleanly, supports 47 grouped voice capabilities, global ASR toggle, and magnifier controls", async () => {
  const snap = await Cue.start({ fake: true });
  expect(snap.running).toBe(true);
  expect(snap.model.ready).toBe(true);
  expect(snap.model.numCommands).toBe(13);
  expect(snap.totalVoiceCapabilities).toBe(47);
  expect(snap.voicePacks.length).toBe(4);
  expect(snap.enableRightPathAsr).toBe(false);
  expect(snap.enableContextCommandRouter).toBe(false);
  expect(snap.mouse.middleButtonPassthrough).toBe(true);
  expect(snap.magnifier.lensWidth).toBe(960);
  expect(snap.magnifier.lensHeight).toBe(600);
  expect(snap.magnifier.zoomFactor).toBe(1.25);
  expect(snap.magnifier.trackingMode).toBe("deadzonePush");
  expect(snap.magnifier.deadzoneRatio).toBe(0.78);

  // Extended local voice intents (browser/window/system/compound editing)
  const newTab = await Cue.predict({ text: "新建标签" });
  expect(newTab.canonicalName).toBe("NEW_TAB");
  expect(newTab.shortcut).toBe("⌘T");
  expect(newTab.wouldExecute).toBe(true);

  const copyAll = await Cue.predict({ text: "全选复制" });
  expect(copyAll.canonicalName).toBe("COPY_ALL");
  expect(copyAll.shortcut).toBe("⌘A+⌘C");
  expect(copyAll.wouldExecute).toBe(true);

  const spotlight = await Cue.predict({ text: "聚焦搜索" });
  expect(spotlight.canonicalName).toBe("SPOTLIGHT");
  expect(spotlight.wouldExecute).toBe(true);

  // Disabling a capability pack blocks its commands cleanly
  const packOff = await Cue.toggleVoicePack("window");
  const windowPack = packOff.voicePacks.find((p) => p.id === "window");
  expect(windowPack?.enabled).toBe(false);
  const blockedTab = await Cue.predict({ text: "新建标签" });
  expect(blockedTab.wouldExecute).toBe(false);
  expect(blockedTab.ruleDisabled).toBe(true);
  const packOn = await Cue.toggleVoicePack("window");
  expect(packOn.voicePacks.find((p) => p.id === "window")?.enabled).toBe(true);

  // Toggle global offline ASR & Context Command Router config cleanly
  const asrOn = await Cue.patchConfig({ enableRightPathAsr: true });
  expect(asrOn.enableRightPathAsr).toBe(true);
  const asrOff = await Cue.patchConfig({ enableRightPathAsr: false });
  expect(asrOff.enableRightPathAsr).toBe(false);
  const ctxOn = await Cue.patchConfig({ enableContextCommandRouter: true });
  expect(ctxOn.enableContextCommandRouter).toBe(true);
  const ctxOff = await Cue.patchConfig({ enableContextCommandRouter: false });
  expect(ctxOff.enableContextCommandRouter).toBe(false);

  // Existing neural & magnifier regression checks
  const paste = await Cue.predict({ text: "帮我贴一下" });
  expect(paste.canonicalName).toBe("PASTE");
  expect(paste.wouldExecute).toBe(true);

  const chat = await Cue.predict({ text: "今天晚上一起吃火锅" });
  expect(chat.canonicalName).toBe("PASS_DICTATION");
  expect(chat.wouldExecute).toBe(false);

  const zoomed25 = await Cue.patchMagnifier({ zoomFactor: 2.5 });
  expect(zoomed25.magnifier.zoomFactor).toBe(2.5);
  const zoomedReset = await Cue.patchMagnifier({ zoomFactor: 1.25 });
  expect(zoomedReset.magnifier.zoomFactor).toBe(1.25);

  const magOn = await Cue.toggleMagnifier();
  expect(magOn.magnifier.enabled).toBe(true);

  const large = await Cue.applyMagnifierPreset("large");
  expect(large.magnifier.lensWidth).toBe(1360);
  expect(large.magnifier.lensHeight).toBe(850);

  const orb = await Cue.setOrbMode("hidden");
  expect(orb.orbMode).toBe("hidden");

  // Restore singleton fake backend state so subsequent UI harness tests start clean
  const restoredPreset = await Cue.applyMagnifierPreset("balanced");
  expect(restoredPreset.magnifier.lensWidth).toBe(960);
  const restoredOrb = await Cue.setOrbMode("smartAuto");
  expect(restoredOrb.orbMode).toBe("smartAuto");
  const magOff = await Cue.toggleMagnifier();
  expect(magOff.magnifier.enabled).toBe(false);

  await Cue.shutdown();
});

test("Twin Tactile Island enforces true Less-is-Most: 2 tactile tiles, zero tabs, contextual lens controls, and quiet preferences", async () => {
  const app = await open("./hub-harness.tsx");

  await app.waitFor("语音");
  expect(app.shows("Cue")).toBe(true);
  expect(app.shows("视窗")).toBe(true);
  expect(app.shows("按住 Fn")).toBe(true);
  expect(app.shows("待机")).toBe(true);

  // Silence is Golden: NO tabs, NO 47-count bragging, NO pixel numbers, NO idle pin button, NO dev jargon
  const idleText = app.texts().join(" ");
  expect(idleText).not.toContain("控制");
  expect(idleText).not.toContain("总览");
  expect(idleText).not.toContain("47");
  expect(idleText).not.toContain("960×600");
  expect(idleText).not.toContain("钉住");
  expect(idleText).not.toContain("试说一句");
  expect(idleText).not.toContain("VCM1");
  expect(idleText).not.toContain("18765");

  // Toggle Voice tile -> Paused & back
  await app.press("id:tile-voice");
  await app.waitFor("已暂停");
  await app.press("id:tile-voice");
  await app.waitFor("按住 Fn");

  // Toggle Lens tile -> contextual Pin + compact Zoom stepper appear!
  await app.press("id:tile-lens");
  await app.waitFor("1.25× · 开启");
  expect(app.shows("钉住")).toBe(true);
  await app.press("id:zoom-plus-btn");
  await app.waitFor("1.5× · 开启");
  await app.press("id:lens-pin-btn");
  await app.waitFor("已钉住");
  // Turn Lens off -> contextual strip vanishes completely
  await app.press("id:tile-lens");
  await app.waitFor("待机");
  expect(app.texts().join(" ")).not.toContain("已钉住");

  // Enter in-place Preferences (no tabs!)
  await app.press("id:open-prefs-btn");
  await app.waitFor("上下文指令路由");
  expect(app.shows("按当前应用将语音转为斜杠指令")).toBe(true);
  await app.press("id:context-router-toggle");
  await app.press("id:context-router-toggle");
  await app.waitFor("全局语音指令");
  expect(app.shows("仅预览不执行")).toBe(true);
  expect(app.shows("指令范围")).toBe(true);
  expect(app.shows("默认画幅")).toBe(true);
  expect(app.shows("小窗")).toBe(true);
  expect(app.shows("稳锚防抖")).toBe(true);
  expect(app.shows("桌面光球")).toBe(true);
  expect(app.shows("试说与诊断")).toBe(true);

  // Ensure zero pixel dimensions, zero legacy/broken toggles, zero dev jargon in Preferences
  const prefsText = app.texts().join(" ");
  expect(prefsText).not.toContain("560×350");
  expect(prefsText).not.toContain("偏置避让");
  expect(prefsText).not.toContain("准星显示");
  expect(prefsText).not.toContain("上/下侧键互换");
  expect(prefsText).not.toContain("CRC32");

  // Navigate to Scope sub-view -> toggle window pack -> return and check summary
  await app.press("id:open-scope-btn");
  await app.waitFor("浏览与窗口");
  await app.press("id:pack-window");
  await app.press("id:subview-back-btn");
  await app.waitFor("3 / 4 ›");
  // Restore window pack
  await app.press("id:open-scope-btn");
  await app.press("id:pack-window");
  await app.press("id:subview-back-btn");
  await app.waitFor("全部 ›");

  // Verify Prefs scroll container actually scrolls cleanly to reveal bottom diagnostics entry
  await app.scroll("id:prefs-scroll", 120);

  // Navigate to deepest Diagnostics drawer -> test both neural and extended voice intents
  await app.press("id:open-diag-btn");
  await app.waitFor("帮我贴一下");
  await app.press("新建标签");
  await app.waitFor("将执行：新建标签 ⌘T");
  expect(app.shows("辅助功能")).toBe(true);
  expect(app.shows("屏幕录制")).toBe(true);

  // Return to Prefs and turn OFF Screen Magnification master switch (Less-is-More progressive collapse)
  await app.press("id:subview-back-btn");
  await app.waitFor("屏幕放大");
  await app.press("id:magnifier-feature-toggle");
  await app.waitFor("已关闭，零追踪与截帧");
  const collapsedPrefsText = app.texts().join(" ");
  expect(collapsedPrefsText).not.toContain("默认画幅");
  expect(collapsedPrefsText).not.toContain("稳锚防抖");
  expect(collapsedPrefsText).not.toContain("文字锐化");

  // Scope sub-view hides optics voice pack when screen magnification is disabled
  await app.press("id:open-scope-btn");
  await app.waitFor("编辑与文本");
  expect(app.texts().join(" ")).not.toContain("阅读视窗");
  await app.press("id:subview-back-btn");

  // Diagnostics hides Screen Recording health row when screen magnification is disabled
  await app.press("id:open-diag-btn");
  await app.waitFor("辅助功能");
  expect(app.texts().join(" ")).not.toContain("屏幕录制");
  await app.press("id:subview-back-btn");

  // Main Island morphs into a serene Single Voice Island with zero dead Lens tile
  await app.press("id:subview-back-btn");
  await app.waitFor("按住 Fn");
  const singleVoiceText = app.texts().join(" ");
  expect(singleVoiceText).toContain("语音");
  expect(singleVoiceText).not.toContain("视窗");
  expect(singleVoiceText).not.toContain("待机");

  // Re-enable Screen Magnification from Prefs -> Twin Island & options return cleanly
  await app.press("id:open-prefs-btn");
  await app.waitFor("屏幕放大");
  await app.press("id:magnifier-feature-toggle");
  await app.waitFor("默认画幅");
  await app.press("id:subview-back-btn");
  await app.waitFor("视窗");

  await Cue.shutdown();
});

test("PermissionDock shows native Cue.app drag capsule, supports dark/light schemes, auto-vanishes when granted, and contains zero legacy VoiceMouse copy", async () => {
  const app = await open("./permission-harness.tsx", { colorScheme: "dark" });

  // 1. Missing Accessibility -> PermissionDock shows concise title, Open Settings CTA, and tactile Cue.app drag capsule
  await app.waitFor("开启辅助功能");
  expect(app.shows("打开设置")).toBe(true);
  expect(app.shows("Cue.app")).toBe(true);
  expect(app.shows("拖入列表 ↗")).toBe(true);

  const axTexts = app.texts().join(" ");
  expect(axTexts).not.toContain("VoiceMouse");
  expect(axTexts).not.toContain("SuperFn");

  // 2. Switch dynamically between Light and Dark modes (dual-mode theme reactivity)
  await app.setColorScheme("light");
  expect(app.shows("Cue.app")).toBe(true);
  expect(app.shows("开启辅助功能")).toBe(true);
  await app.setColorScheme("dark");
  expect(app.shows("Cue.app")).toBe(true);

  // 3. Grant Accessibility -> smoothly advances to Screen Recording (still offering Cue.app drag capsule)
  await app.press("id:sim-grant-ax");
  await app.waitFor("开启屏幕录制");
  expect(app.shows("Cue.app")).toBe(true);

  // Check Diagnostics drawer also provides the drag capsule while permission is missing
  await app.press("id:open-prefs-btn");
  await app.waitFor("试说与诊断");
  await app.press("id:open-diag-btn");
  await app.waitFor("屏幕录制");
  expect(app.shows("Cue.app")).toBe(true);
  await app.press("id:subview-back-btn");
  await app.waitFor("偏好");
  await app.press("id:subview-back-btn");
  await app.waitFor("开启屏幕录制");

  // 4. Grant all permissions -> PermissionDock & drag capsule vanish automatically (Silence is Golden)
  await app.press("id:sim-grant-all");
  await app.waitFor("按住 Fn");
  const readyTexts = app.texts().join(" ");
  expect(readyTexts).not.toContain("开启辅助功能");
  expect(readyTexts).not.toContain("开启屏幕录制");
  expect(readyTexts).not.toContain("Cue.app");
  expect(readyTexts).not.toContain("拖入列表");
});
