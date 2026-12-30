import Foundation

enum ExecutionMode: String, Codable, Equatable, Sendable {
    case preview
    case live
}

struct MouseButtonConfig: Codable, Equatable, Sendable {
    var upHoldFnMs: Int = 190
    var downHoldDeleteMs: Int = 240
    var deleteRepeatMs: Int = 45
    var chordHoldEscMs: Int = 240
    var swapButtons: Bool = false
    /// Iron rule: middle button (buttonNumber == 2) is ALWAYS 100% passthrough.
    var middleButtonPassthrough: Bool = true

    enum CodingKeys: String, CodingKey {
        case upHoldFnMs
        case downHoldDeleteMs
        case deleteRepeatMs
        case chordHoldEscMs
        case swapButtons
        case middleButtonPassthrough
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        upHoldFnMs = min(350, max(120, try c.decodeIfPresent(Int.self, forKey: .upHoldFnMs) ?? 190))
        downHoldDeleteMs = min(400, max(150, try c.decodeIfPresent(Int.self, forKey: .downHoldDeleteMs) ?? 240))
        deleteRepeatMs = min(120, max(25, try c.decodeIfPresent(Int.self, forKey: .deleteRepeatMs) ?? 45))
        chordHoldEscMs = min(450, max(150, try c.decodeIfPresent(Int.self, forKey: .chordHoldEscMs) ?? 240))
        swapButtons = try c.decodeIfPresent(Bool.self, forKey: .swapButtons) ?? false
        // Always locked true regardless of file contents
        middleButtonPassthrough = true
    }

    mutating func clamp() {
        upHoldFnMs = min(350, max(120, upHoldFnMs))
        downHoldDeleteMs = min(400, max(150, downHoldDeleteMs))
        deleteRepeatMs = min(120, max(25, deleteRepeatMs))
        chordHoldEscMs = min(450, max(150, chordHoldEscMs))
        middleButtonPassthrough = true
    }
}

struct CommandRuleConfig: Codable, Equatable, Sendable {
    var enabled: Bool = true
    var confidenceThreshold: Float = 0.88
    var highRiskGuard: Bool = false

    enum CodingKeys: String, CodingKey {
        case enabled, confidenceThreshold, highRiskGuard
    }

    init(enabled: Bool = true, confidenceThreshold: Float = 0.88, highRiskGuard: Bool = false) {
        self.enabled = enabled
        self.confidenceThreshold = min(0.99, max(0.55, confidenceThreshold))
        self.highRiskGuard = highRiskGuard
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        confidenceThreshold = min(0.99, max(0.55, try c.decodeIfPresent(Float.self, forKey: .confidenceThreshold) ?? 0.88))
        highRiskGuard = try c.decodeIfPresent(Bool.self, forKey: .highRiskGuard) ?? false
    }

    static func defaultRules() -> [String: CommandRuleConfig] {
        var map: [String: CommandRuleConfig] = [:]
        for cmd in VoiceCommand.allCases where cmd != .passDictation {
            map[cmd.canonicalName] = CommandRuleConfig(
                enabled: true,
                confidenceThreshold: 0.88,
                highRiskGuard: cmd.defaultHighRisk
            )
        }
        return map
    }
}

struct L1DecisionConfig: Codable, Equatable, Sendable {
    var enabled: Bool = false
    var endpoint: String = "https://api.openai.com/v1/chat/completions"
    var model: String = "gpt-4o-mini"
    var apiKey: String = ""
    var apiKeyEnv: String = "CUE_L1_API_KEY"
    var timeoutMs: Int = 550
    var minProbToQuery: Float = 0.35
    var maxProbToQuery: Float = 0.88

    enum CodingKeys: String, CodingKey {
        case enabled, endpoint, model, apiKey, apiKeyEnv, timeoutMs, minProbToQuery, maxProbToQuery
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        endpoint = try c.decodeIfPresent(String.self, forKey: .endpoint) ?? "https://api.openai.com/v1/chat/completions"
        model = try c.decodeIfPresent(String.self, forKey: .model) ?? "gpt-4o-mini"
        apiKey = try c.decodeIfPresent(String.self, forKey: .apiKey) ?? ""
        apiKeyEnv = try c.decodeIfPresent(String.self, forKey: .apiKeyEnv) ?? "CUE_L1_API_KEY"
        timeoutMs = try c.decodeIfPresent(Int.self, forKey: .timeoutMs) ?? 550
        minProbToQuery = try c.decodeIfPresent(Float.self, forKey: .minProbToQuery) ?? 0.35
        maxProbToQuery = try c.decodeIfPresent(Float.self, forKey: .maxProbToQuery) ?? 0.88
    }

    func resolvedApiKey() -> String? {
        let direct = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !direct.isEmpty { return direct }
        if let envKey = ProcessInfo.processInfo.environment[apiKeyEnv]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !envKey.isEmpty {
            return envKey
        }
        if apiKeyEnv == "CUE_L1_API_KEY",
           let legacyKey = ProcessInfo.processInfo.environment["VOICE_MOUSE_L1_API_KEY"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !legacyKey.isEmpty {
            return legacyKey
        }
        return nil
    }
}

struct SidecarConfig: Codable, Equatable, Sendable {
    var copilotEnabled: Bool = true
    var executionMode: ExecutionMode = .preview
    var confidenceThreshold: Float = 0.88
    var marginOverPassThreshold: Float = 0.15
    var enableRightPathASR: Bool = false
    var enableContextCommandRouter: Bool = false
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
    var workbenchPort: Int = 18765
    var mouse: MouseButtonConfig = MouseButtonConfig()
    var commandRules: [String: CommandRuleConfig] = CommandRuleConfig.defaultRules()
    var voicePacks: [String: Bool] = VoiceIntentPack.defaultEnabledMap()
    var l1Decision: L1DecisionConfig = L1DecisionConfig()

    enum CodingKeys: String, CodingKey {
        case copilotEnabled
        case executionMode
        case confidenceThreshold
        case marginOverPassThreshold
        case enableRightPathASR
        case enableContextCommandRouter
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
        case workbenchPort
        case mouse
        case commandRules
        case voicePacks
        case l1Decision
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        copilotEnabled = try c.decodeIfPresent(Bool.self, forKey: .copilotEnabled) ?? true
        executionMode = try c.decodeIfPresent(ExecutionMode.self, forKey: .executionMode) ?? .preview
        confidenceThreshold = try c.decodeIfPresent(Float.self, forKey: .confidenceThreshold) ?? 0.88
        marginOverPassThreshold = try c.decodeIfPresent(Float.self, forKey: .marginOverPassThreshold) ?? 0.15
        enableRightPathASR = try c.decodeIfPresent(Bool.self, forKey: .enableRightPathASR) ?? false
        enableContextCommandRouter = try c.decodeIfPresent(Bool.self, forKey: .enableContextCommandRouter) ?? false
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
        workbenchPort = try c.decodeIfPresent(Int.self, forKey: .workbenchPort) ?? 18765
        mouse = try c.decodeIfPresent(MouseButtonConfig.self, forKey: .mouse) ?? MouseButtonConfig()
        var mergedRules = CommandRuleConfig.defaultRules()
        if let loaded = try c.decodeIfPresent([String: CommandRuleConfig].self, forKey: .commandRules) {
            for (k, v) in loaded {
                mergedRules[k] = v
            }
        }
        commandRules = mergedRules
        var mergedPacks = VoiceIntentPack.defaultEnabledMap()
        if let loadedPacks = try c.decodeIfPresent([String: Bool].self, forKey: .voicePacks) {
            for (k, v) in loadedPacks {
                mergedPacks[k] = v
            }
        }
        voicePacks = mergedPacks
        l1Decision = try c.decodeIfPresent(L1DecisionConfig.self, forKey: .l1Decision) ?? L1DecisionConfig()
    }

    func rule(for command: VoiceCommand) -> CommandRuleConfig {
        commandRules[command.canonicalName] ?? CommandRuleConfig(
            enabled: true,
            confidenceThreshold: confidenceThreshold,
            highRiskGuard: command.defaultHighRisk
        )
    }

    func isPackEnabled(_ pack: VoiceIntentPack) -> Bool {
        voicePacks[pack.rawValue] ?? true
    }

    mutating func sanitize() {
        mouse.clamp()
        confidenceThreshold = min(0.99, max(0.55, confidenceThreshold))
        marginOverPassThreshold = min(0.50, max(0.0, marginOverPassThreshold))
        l1Decision.minProbToQuery = min(0.95, max(0.05, l1Decision.minProbToQuery))
        l1Decision.maxProbToQuery = min(0.99, max(l1Decision.minProbToQuery, l1Decision.maxProbToQuery))
        l1Decision.timeoutMs = min(10000, max(150, l1Decision.timeoutMs))
        var defaults = CommandRuleConfig.defaultRules()
        for (k, v) in commandRules {
            defaults[k] = CommandRuleConfig(
                enabled: v.enabled,
                confidenceThreshold: min(0.99, max(0.55, v.confidenceThreshold)),
                highRiskGuard: v.highRiskGuard
            )
        }
        commandRules = defaults
        var defaultPacks = VoiceIntentPack.defaultEnabledMap()
        for (k, v) in voicePacks {
            defaultPacks[k] = v
        }
        voicePacks = defaultPacks
    }

    static var defaultPath: String {
        NSHomeDirectory() + "/.config/cue/config.json"
    }

    static var grayZoneLogPath: String {
        NSHomeDirectory() + "/.config/cue/gray_zone_log.json"
    }

    static var trainingCandidatesPath: String {
        NSHomeDirectory() + "/.config/cue/training_candidates.jsonl"
    }

    static func load(from path: String = SidecarConfig.defaultPath) -> SidecarConfig {
        let url = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return SidecarConfig()
        }
        do {
            let data = try Data(contentsOf: url)
            var cfg = try JSONDecoder().decode(SidecarConfig.self, from: data)
            cfg.sanitize()
            SidecarLogger.shared.info(
                "Loaded config from \(path) (mode=\(cfg.executionMode.rawValue), threshold=\(cfg.confidenceThreshold), L1.enabled=\(cfg.l1Decision.enabled))"
            )
            return cfg
        } catch {
            SidecarLogger.shared.warn("Failed to parse config at \(path): \(error.localizedDescription). Using defaults.")
            return SidecarConfig()
        }
    }

    @discardableResult
    func save(to path: String = SidecarConfig.defaultPath) -> Bool {
        let url = URL(fileURLWithPath: path)
        let dir = url.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(self)
            try data.write(to: url, options: .atomic)
            SidecarLogger.shared.info("Saved config to \(path)")
            return true
        } catch {
            SidecarLogger.shared.error("Failed to save config to \(path): \(error.localizedDescription)")
            return false
        }
    }
}
