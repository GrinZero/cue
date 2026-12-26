import Foundation

struct L1DecisionConfig: Codable, Equatable, Sendable {
    var enabled: Bool = false
    var endpoint: String = "https://api.openai.com/v1/chat/completions"
    var model: String = "gpt-4o-mini"
    var apiKeyEnv: String = "VOICE_MOUSE_L1_API_KEY"
    var timeoutMs: Int = 550
    var minProbToQuery: Float = 0.35
    var maxProbToQuery: Float = 0.88

    enum CodingKeys: String, CodingKey {
        case enabled, endpoint, model, apiKeyEnv, timeoutMs, minProbToQuery, maxProbToQuery
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        endpoint = try c.decodeIfPresent(String.self, forKey: .endpoint) ?? "https://api.openai.com/v1/chat/completions"
        model = try c.decodeIfPresent(String.self, forKey: .model) ?? "gpt-4o-mini"
        apiKeyEnv = try c.decodeIfPresent(String.self, forKey: .apiKeyEnv) ?? "VOICE_MOUSE_L1_API_KEY"
        timeoutMs = try c.decodeIfPresent(Int.self, forKey: .timeoutMs) ?? 550
        minProbToQuery = try c.decodeIfPresent(Float.self, forKey: .minProbToQuery) ?? 0.35
        maxProbToQuery = try c.decodeIfPresent(Float.self, forKey: .maxProbToQuery) ?? 0.88
    }
}

struct SidecarConfig: Codable, Equatable, Sendable {
    var confidenceThreshold: Float = 0.88
    var marginOverPassThreshold: Float = 0.15
    var enableRightPathASR: Bool = true
    var enableHudPill: Bool = true
    var weTypeSettleStableMs: Int = 80
    var weTypeNoOverlayStableMs: Int = 520
    var weTypeNoOverlayFirstTextWaitMs: Int = 600
    var weTypeMaxWaitMs: Int = 1400
    var weTypeOverlayGraceMs: Int = 240
    var backspaceDelayMs: Int = 12
    var postBackspaceSettleMs: Int = 35
    var maxFnHoldSec: Int = 30
    var axPermissionTimeoutSec: Int = 300
    var l1Decision: L1DecisionConfig = L1DecisionConfig()

    enum CodingKeys: String, CodingKey {
        case confidenceThreshold
        case marginOverPassThreshold
        case enableRightPathASR
        case enableHudPill
        case weTypeSettleStableMs
        case weTypeNoOverlayStableMs
        case weTypeNoOverlayFirstTextWaitMs
        case weTypeMaxWaitMs
        case weTypeOverlayGraceMs
        case backspaceDelayMs
        case postBackspaceSettleMs
        case maxFnHoldSec
        case axPermissionTimeoutSec
        case l1Decision
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        confidenceThreshold = try c.decodeIfPresent(Float.self, forKey: .confidenceThreshold) ?? 0.88
        marginOverPassThreshold = try c.decodeIfPresent(Float.self, forKey: .marginOverPassThreshold) ?? 0.15
        enableRightPathASR = try c.decodeIfPresent(Bool.self, forKey: .enableRightPathASR) ?? true
        enableHudPill = try c.decodeIfPresent(Bool.self, forKey: .enableHudPill) ?? true
        weTypeSettleStableMs = try c.decodeIfPresent(Int.self, forKey: .weTypeSettleStableMs) ?? 80
        weTypeNoOverlayStableMs = try c.decodeIfPresent(Int.self, forKey: .weTypeNoOverlayStableMs) ?? 520
        weTypeNoOverlayFirstTextWaitMs = try c.decodeIfPresent(Int.self, forKey: .weTypeNoOverlayFirstTextWaitMs) ?? 600
        weTypeMaxWaitMs = try c.decodeIfPresent(Int.self, forKey: .weTypeMaxWaitMs) ?? 1400
        weTypeOverlayGraceMs = try c.decodeIfPresent(Int.self, forKey: .weTypeOverlayGraceMs) ?? 240
        backspaceDelayMs = try c.decodeIfPresent(Int.self, forKey: .backspaceDelayMs) ?? 12
        postBackspaceSettleMs = try c.decodeIfPresent(Int.self, forKey: .postBackspaceSettleMs) ?? 35
        maxFnHoldSec = try c.decodeIfPresent(Int.self, forKey: .maxFnHoldSec) ?? 30
        axPermissionTimeoutSec = try c.decodeIfPresent(Int.self, forKey: .axPermissionTimeoutSec) ?? 300
        l1Decision = try c.decodeIfPresent(L1DecisionConfig.self, forKey: .l1Decision) ?? L1DecisionConfig()
    }

    static var defaultPath: String {
        NSHomeDirectory() + "/.config/voice-mouse/config.json"
    }

    static func load(from path: String = SidecarConfig.defaultPath) -> SidecarConfig {
        let url = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return SidecarConfig()
        }
        do {
            let data = try Data(contentsOf: url)
            let cfg = try JSONDecoder().decode(SidecarConfig.self, from: data)
            SidecarLogger.shared.info("Loaded config from \(path) (threshold=\(cfg.confidenceThreshold), L1.enabled=\(cfg.l1Decision.enabled))")
            return cfg
        } catch {
            SidecarLogger.shared.warn("Failed to parse config at \(path): \(error.localizedDescription). Using defaults.")
            return SidecarConfig()
        }
    }
}
