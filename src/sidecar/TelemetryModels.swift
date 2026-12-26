import Foundation

struct HardwareDeviceInfo: Codable, Equatable, Sendable {
    let product: String
    let manufacturer: String
    let vendorId: Int
    let productId: Int
    let vendorIdHex: String
    let productIdHex: String
    let transport: String
    let batteryPercent: Int?
    let isM575: Bool
    let connected: Bool
}

struct ModelMetadataInfo: Codable, Equatable, Sendable {
    let ready: Bool
    let format: String
    let filePath: String
    let fileSizeBytes: Int
    let vocabSize: Int
    let dModel: Int
    let numCommands: Int
    let crcVerified: Bool
}

struct HealthSnapshot: Codable, Equatable, Sendable {
    let timestampMs: Int64
    let sidecarPid: Int
    let port: Int
    let accessibilityGranted: Bool
    let eventTapActive: Bool
    let weTypeInstalled: Bool
    let weTypeRunning: Bool
    let weTypeOverlayVisible: Bool
    let model: ModelMetadataInfo
    let devices: [HardwareDeviceInfo]
    let m575Online: Bool
    let legacyDaemonPid: Int?
    let legacyDaemonRunning: Bool
    let copilotEnabled: Bool
    let executionMode: ExecutionMode

    /// Operational equality ignoring `timestampMs` so periodic health polls never trigger
    /// spurious JSON serialization / C-FFI / NSH Tray rebuilds when nothing actually changed.
    func hasSameOperationalState(as other: HealthSnapshot) -> Bool {
        sidecarPid == other.sidecarPid
            && port == other.port
            && accessibilityGranted == other.accessibilityGranted
            && eventTapActive == other.eventTapActive
            && weTypeInstalled == other.weTypeInstalled
            && weTypeRunning == other.weTypeRunning
            && weTypeOverlayVisible == other.weTypeOverlayVisible
            && model == other.model
            && devices == other.devices
            && m575Online == other.m575Online
            && legacyDaemonPid == other.legacyDaemonPid
            && legacyDaemonRunning == other.legacyDaemonRunning
            && copilotEnabled == other.copilotEnabled
            && executionMode == other.executionMode
    }
}

struct KeyTelemetryState: Codable, Equatable, Sendable {
    var upPressed: Bool = false
    var upHoldMs: Int = 0
    var downPressed: Bool = false
    var downHoldMs: Int = 0
    var fnPressed: Bool = false
    var fnHoldMs: Int = 0
    var chordActive: Bool = false
    var lastEvent: String = "等待按键信号..."
    var timestampMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
}

struct ClassProbabilityItem: Codable, Equatable, Sendable {
    let id: Int
    let canonicalName: String
    let displayName: String
    let shortcut: String
    let prob: Float
}

struct PlaygroundRequest: Codable, Sendable {
    let text: String
    let durationMs: Double?
    let hadSelection: Bool?
    let inTextField: Bool?
}

struct PlaygroundResult: Codable, Equatable, Sendable {
    let text: String
    let phonemes: [String]
    let decisionCommand: String
    let decisionLabel: String
    let decisionShortcut: String
    let rawTopCommand: String
    let rawTopLabel: String
    let rawTopProb: Float
    let passProb: Float
    let marginOverPass: Float
    let thresholdUsed: Float
    let probabilities: [ClassProbabilityItem]
    let top3: [ClassProbabilityItem]
    let latencyMs: Double
    let guardrailRejection: String?
    let ruleDisabled: Bool
    let wouldExecute: Bool
}

struct SessionRecord: Codable, Equatable, Sendable {
    let id: UInt64
    let timestampMs: Int64
    let triggerSource: String
    let holdDurationMs: Int
    // Stage 1: Snapshot t=0ms
    let appName: String
    let bundleId: String
    let inTextField: Bool
    let beforeLength: Int
    let beforeSelectionCount: Int
    // Stage 2: WeType AX diff
    let insertedText: String
    let insertedCharCount: Int
    let commitWaitMs: Int
    let commitStatus: String
    let utteranceSource: String
    // Stage 3: VCM1 Phoneme Neural Net
    let phonemes: [String]
    let top3: [ClassProbabilityItem]
    let probabilities: [ClassProbabilityItem]
    let neuralLatencyMs: Double
    let guardrailRejection: String?
    let rawTopCommand: String
    let rawTopProb: Float
    let passProb: Float
    let finalCommand: String
    let finalLabel: String
    let finalShortcut: String
    let decisionSource: String
    // Stage 4: Action Outcome
    let executionMode: String
    let actionKind: String // "pass" | "preview" | "executed" | "aborted" | "paused"
    let actionResult: String
}

struct GrayZoneEntry: Codable, Equatable, Sendable {
    let id: String
    let timestampMs: Int64
    let text: String
    let phonemes: [String]
    let rawTopCommand: String
    let rawTopLabel: String
    let rawTopProb: Float
    let passProb: Float
    let guardrailRejection: String?
    var addedToDataset: Bool
}

struct CommandDefinitionInfo: Codable, Equatable, Sendable {
    let id: Int
    let canonicalName: String
    let displayName: String
    let shortcut: String
    let sampleTriggers: [String]
    let defaultHighRisk: Bool
    let isGlobalWithoutTextField: Bool
}

struct WorkbenchStateSnapshot: Codable, Sendable {
    let health: HealthSnapshot
    let config: SidecarConfig
    let keyState: KeyTelemetryState
    let sessions: [SessionRecord]
    let grayZoneLog: [GrayZoneEntry]
    let commands: [CommandDefinitionInfo]
}

struct WSEnvelope<T: Codable>: Codable {
    let type: String
    let payload: T
}

struct AddSampleRequest: Codable {
    let id: String
    let text: String
    let targetCommand: String
}

struct OpenSettingsRequest: Codable {
    let pane: String?
}
