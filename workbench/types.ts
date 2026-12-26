export type ExecutionMode = "preview" | "live";

export interface HardwareDeviceInfo {
  product: string;
  manufacturer: string;
  vendorId: number;
  productId: number;
  vendorIdHex: string;
  productIdHex: string;
  transport: string;
  batteryPercent?: number | null;
  isM575: boolean;
  connected: boolean;
}

export interface ModelMetadataInfo {
  ready: boolean;
  format: string;
  filePath: string;
  fileSizeBytes: number;
  vocabSize: number;
  dModel: number;
  numCommands: number;
  crcVerified: boolean;
}

export interface HealthSnapshot {
  timestampMs: number;
  sidecarPid: number;
  port: number;
  accessibilityGranted: boolean;
  eventTapActive: boolean;
  weTypeInstalled: boolean;
  weTypeRunning: boolean;
  weTypeOverlayVisible: boolean;
  model: ModelMetadataInfo;
  devices: HardwareDeviceInfo[];
  m575Online: boolean;
  legacyDaemonPid?: number | null;
  legacyDaemonRunning: boolean;
  copilotEnabled: boolean;
  executionMode: ExecutionMode;
}

export interface MouseButtonConfig {
  upHoldFnMs: number;
  downHoldDeleteMs: number;
  deleteRepeatMs: number;
  chordHoldEscMs: number;
  swapButtons: boolean;
  middleButtonPassthrough: boolean;
}

export interface CommandRuleConfig {
  enabled: boolean;
  confidenceThreshold: number;
  highRiskGuard: boolean;
}

export interface L1DecisionConfig {
  enabled: boolean;
  endpoint: string;
  model: string;
  apiKey: string;
  apiKeyEnv: string;
  timeoutMs: number;
  minProbToQuery: number;
  maxProbToQuery: number;
}

export interface SidecarConfig {
  copilotEnabled: boolean;
  executionMode: ExecutionMode;
  confidenceThreshold: number;
  marginOverPassThreshold: number;
  enableRightPathASR: boolean;
  enableHudPill: boolean;
  weTypeSettleStableMs: number;
  weTypeNoOverlayStableMs: number;
  weTypeNoOverlayFirstTextWaitMs: number;
  weTypeMaxWaitMs: number;
  weTypeOverlayGraceMs: number;
  backspaceDelayMs: number;
  postBackspaceSettleMs: number;
  maxFnHoldSec: number;
  axPermissionTimeoutSec: number;
  workbenchPort: number;
  mouse: MouseButtonConfig;
  commandRules: Record<string, CommandRuleConfig>;
  l1Decision: L1DecisionConfig;
}

export interface KeyTelemetryState {
  upPressed: boolean;
  upHoldMs: number;
  downPressed: boolean;
  downHoldMs: number;
  fnPressed: boolean;
  fnHoldMs: number;
  chordActive: boolean;
  lastEvent: string;
  timestampMs: number;
}

export interface ClassProbabilityItem {
  id: number;
  canonicalName: string;
  displayName: string;
  shortcut: string;
  prob: number;
}

export interface PlaygroundResult {
  text: string;
  phonemes: string[];
  decisionCommand: string;
  decisionLabel: string;
  decisionShortcut: string;
  rawTopCommand: string;
  rawTopLabel: string;
  rawTopProb: number;
  passProb: number;
  marginOverPass: number;
  thresholdUsed: number;
  probabilities: ClassProbabilityItem[];
  top3: ClassProbabilityItem[];
  latencyMs: number;
  guardrailRejection?: string | null;
  ruleDisabled: boolean;
  wouldExecute: boolean;
}

export interface SessionRecord {
  id: number;
  timestampMs: number;
  triggerSource: string;
  holdDurationMs: number;
  appName: string;
  bundleId: string;
  inTextField: boolean;
  beforeLength: number;
  beforeSelectionCount: number;
  insertedText: string;
  insertedCharCount: number;
  commitWaitMs: number;
  commitStatus: string;
  utteranceSource: string;
  phonemes: string[];
  top3: ClassProbabilityItem[];
  probabilities: ClassProbabilityItem[];
  neuralLatencyMs: number;
  guardrailRejection?: string | null;
  rawTopCommand: string;
  rawTopProb: number;
  passProb: number;
  finalCommand: string;
  finalLabel: string;
  finalShortcut: string;
  decisionSource: string;
  executionMode: string;
  actionKind: "pass" | "preview" | "executed" | "aborted" | "paused" | string;
  actionResult: string;
}

export interface GrayZoneEntry {
  id: string;
  timestampMs: number;
  text: string;
  phonemes: string[];
  rawTopCommand: string;
  rawTopLabel: string;
  rawTopProb: number;
  passProb: number;
  guardrailRejection?: string | null;
  addedToDataset: boolean;
}

export interface CommandDefinitionInfo {
  id: number;
  canonicalName: string;
  displayName: string;
  shortcut: string;
  sampleTriggers: string[];
  defaultHighRisk: boolean;
  isGlobalWithoutTextField: boolean;
}

export interface WorkbenchStateSnapshot {
  health: HealthSnapshot;
  config: SidecarConfig;
  keyState: KeyTelemetryState;
  sessions: SessionRecord[];
  grayZoneLog: GrayZoneEntry[];
  commands: CommandDefinitionInfo[];
}

export interface L1ConnectivityTestResult {
  ok: boolean;
  statusCode: number;
  latencyMs: number;
  message: string;
  replyPreview?: string | null;
}

export type WorkbenchTabId = "telemetry" | "mouse" | "commands";
