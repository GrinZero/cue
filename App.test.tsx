import { open, test } from "nsh/test";

const MOCK_STATE = {
  health: {
    timestampMs: 1700000000000,
    sidecarPid: 55100,
    port: 18765,
    accessibilityGranted: true,
    eventTapActive: true,
    weTypeInstalled: true,
    weTypeRunning: true,
    weTypeOverlayVisible: false,
    model: {
      ready: true,
      format: "VCM1-INT8",
      filePath: "resources/voice_command_model.bin",
      fileSizeBytes: 140300,
      vocabSize: 263,
      dModel: 64,
      numCommands: 13,
      crcVerified: true,
    },
    devices: [
      {
        product: "ERGO M575",
        manufacturer: "Logitech",
        vendorId: 1133,
        productId: 45095,
        vendorIdHex: "046D",
        productIdHex: "B027",
        transport: "Bluetooth Low Energy",
        batteryPercent: 95,
        isM575: true,
        connected: true,
      },
    ],
    m575Online: true,
    legacyDaemonPid: 49284,
    legacyDaemonRunning: true,
    copilotEnabled: true,
    executionMode: "preview",
  },
  config: {
    copilotEnabled: true,
    executionMode: "preview",
    confidenceThreshold: 0.88,
    marginOverPassThreshold: 0.15,
    enableRightPathASR: false,
    enableHudPill: true,
    weTypeSettleStableMs: 80,
    weTypeNoOverlayStableMs: 520,
    weTypeNoOverlayFirstTextWaitMs: 600,
    weTypeMaxWaitMs: 1400,
    weTypeOverlayGraceMs: 240,
    backspaceDelayMs: 12,
    postBackspaceSettleMs: 35,
    maxFnHoldSec: 30,
    axPermissionTimeoutSec: 300,
    workbenchPort: 18765,
    mouse: {
      upHoldFnMs: 190,
      downHoldDeleteMs: 240,
      deleteRepeatMs: 45,
      chordHoldEscMs: 240,
      swapButtons: false,
      middleButtonPassthrough: true,
    },
    commandRules: {},
    l1Decision: {
      enabled: false,
      endpoint: "https://api.openai.com/v1/chat/completions",
      model: "gpt-4o-mini",
      apiKey: "",
      apiKeyEnv: "VOICE_MOUSE_L1_API_KEY",
      timeoutMs: 550,
      minProbToQuery: 0.35,
      maxProbToQuery: 0.88,
    },
  },
  keyState: {
    upPressed: false,
    upHoldMs: 0,
    downPressed: false,
    downHoldMs: 0,
    fnPressed: false,
    fnHoldMs: 0,
    chordActive: false,
    lastEvent: "等待按键信号...",
    timestampMs: 1700000000000,
  },
  sessions: [],
  grayZoneLog: [],
  commands: [],
};

const MOCK_PREDICT = {
  text: "帮我贴一下",
  phonemes: ["b", "āng", "w", "ǒ", "t", "iē", "y", "ī", "x", "ià"],
  decisionCommand: "PASTE",
  decisionLabel: "粘贴",
  decisionShortcut: "⌘V",
  rawTopCommand: "PASTE",
  rawTopLabel: "粘贴",
  rawTopProb: 0.992,
  passProb: 0.005,
  marginOverPass: 0.987,
  thresholdUsed: 0.88,
  probabilities: [
    { id: 0, canonicalName: "PASS_DICTATION", displayName: "静默放行 (普通口述)", shortcut: "—", prob: 0.005 },
    { id: 1, canonicalName: "PASTE", displayName: "粘贴", shortcut: "⌘V", prob: 0.992 },
  ],
  top3: [
    { id: 1, canonicalName: "PASTE", displayName: "粘贴", shortcut: "⌘V", prob: 0.992 },
    { id: 0, canonicalName: "PASS_DICTATION", displayName: "静默放行 (普通口述)", shortcut: "—", prob: 0.005 },
  ],
  latencyMs: 0.27,
  guardrailRejection: null,
  ruleDisabled: false,
  wouldExecute: true,
};

test("VoiceMouse Workbench renders all tabs, controls, and playground cleanly", async () => {
  const app = await open("./App.tsx", {
    width: 1360,
    height: 860,
    network: {
      "GET http://127.0.0.1:18765/api/state": {
        status: 200,
        headers: { "content-type": "application/json" },
        body: JSON.stringify(MOCK_STATE),
      },
      "POST http://127.0.0.1:18765/api/config": (req) => ({
        status: 200,
        headers: { "content-type": "application/json" },
        body: req.body ?? JSON.stringify(MOCK_STATE.config),
      }),
      "POST http://127.0.0.1:18765/api/playground/predict": {
        status: 200,
        headers: { "content-type": "application/json" },
        body: JSON.stringify(MOCK_PREDICT),
      },
    },
  });

  // 1. Header & Telemetry Tab + Initial Playground result
  await app.waitFor("VoiceMouse Workbench");
  await app.waitFor("ERGO M575 (046D:B027)");
  await app.waitFor("基础守护 PID 49284 安全并存");
  await app.waitFor("裁决：粘贴 (⌘V)");

  // Toggle Preview <-> Live mode
  await app.press("mode-live-btn");
  await app.waitFor("已切换为「实弹改写执行」：命中口令将自动退格并触发快捷键");
  await app.press("mode-preview-btn");
  await app.waitFor("已切换为「仅预览观测」：不退格、不发快捷键");

  // Toggle Dark / Light theme
  await app.press("theme-toggle-btn");

  // 2. Button Matrix Tab
  await app.press("tab-mouse");
  await app.waitFor("ERGO M575 俯视键位图");
  await app.waitFor("按键手势与时间阈值矩阵");
  await app.waitFor("DPI 只读保护");

  // 3. Command Rules & L1 AI Decision Tab
  await app.press("tab-commands");
  await app.waitFor("12 类语音口令动作管理表 (12)");
  await app.waitFor("L1 AI Decision 大模型兜底配置");
  await app.waitFor("一键连通性测试");
  await app.waitFor("历史未命中 / 灰区语句记录 (0)");

  // Return to Telemetry tab
  await app.press("tab-telemetry");
  await app.waitFor("实时会话透视流 (0)");
});
