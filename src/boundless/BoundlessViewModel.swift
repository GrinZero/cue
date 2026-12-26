import Cocoa
import Combine
import Foundation
import SwiftUI

public enum BoundlessDeckTab: String, CaseIterable, Codable, Sendable {
    case intent
    case optics
    case core

    public var title: String {
        switch self {
        case .intent: return "意图"
        case .optics: return "视界"
        case .core: return "灵枢"
        }
    }

    public var symbolName: String {
        switch self {
        case .intent: return "waveform.circle"
        case .optics: return "viewfinder.circle"
        case .core: return "slider.horizontal.3"
        }
    }
}

public struct UnifiedPlaygroundEvaluation: Equatable {
    public let inputText: String
    public let isMagnifierIntent: Bool
    public let magnifierIntent: MagnifierVoiceIntent?
    public let canonicalName: String
    public let displayName: String
    public let shortcut: String
    public let confidence: Float
    public let phonemes: [String]
    public let latencyMs: Double
    public let guardrailRejection: String?
    public let wouldExecute: Bool
}

@MainActor
final class BoundlessViewModel: ObservableObject {
    private let coordinator: SidecarCoordinator
    private let magnifierEngine: BoundlessMagnifierEngine
    private let port: Int

    // Presentation State
    @Published public var isExpanded: Bool = false
    @Published public var activeTab: BoundlessDeckTab = .intent
    @Published public var isListeningFn: Bool = false
    @Published public var pulseBanner: String? = nil
    @Published public var isPulseAmber: Bool = true
    @Published public var reduceMotion: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

    // Live Subsystem Snapshots
    @Published var sidecarConfig: SidecarConfig
    @Published var health: HealthSnapshot
    @Published var keyState: KeyTelemetryState
    @Published var sessions: [SessionRecord]
    @Published var magnifier: MagnifierRuntimeSnapshot

    // Intent Playground State
    @Published var playgroundText: String = ""
    @Published var playgroundResult: UnifiedPlaygroundEvaluation? = nil

    // L1 AI Decision Connectivity State
    @Published var l1Testing: Bool = false
    @Published var l1TestResult: L1ConnectivityTestResult? = nil

    // Callbacks wired by BoundlessWindowController
    public var onExpansionChanged: ((Bool) -> Void)?
    public var onRequestKeyboardFocus: (() -> Void)?

    private var pulseClearWork: DispatchWorkItem?
    private var healthTimer: Timer?

    init(coordinator: SidecarCoordinator, magnifierEngine: BoundlessMagnifierEngine, port: Int) {
        self.coordinator = coordinator
        self.magnifierEngine = magnifierEngine
        self.port = port
        self.sidecarConfig = coordinator.currentConfig()
        self.health = coordinator.buildHealthSnapshot(port: port)
        self.keyState = coordinator.currentKeyState()
        self.sessions = coordinator.recentSessions()
        self.magnifier = magnifierEngine.buildSnapshot()

        wireSubsystems()
        startHealthRefreshTimer()
    }

    deinit {
        healthTimer?.invalidate()
    }

    private func wireSubsystems() {
        coordinator.onKeyStateChanged = { [weak self] state in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.keyState = state
                if state.fnPressed {
                    self.isListeningFn = true
                } else if !state.upPressed {
                    self.isListeningFn = false
                }
            }
        }

        coordinator.onVoiceActivityChanged = { [weak self] active, feedback in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isListeningFn = active
                if let msg = feedback, !msg.isEmpty {
                    self.triggerPulse(msg, amber: !msg.hasPrefix("◎"))
                }
            }
        }

        coordinator.onSessionRecorded = { [weak self] record in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.sessions = self.coordinator.recentSessions()
                if record.actionKind == "executed" || record.actionKind == "preview" {
                    let prefix = record.actionKind == "executed" ? "⚡" : "◎"
                    self.triggerPulse("\(prefix) \(record.finalLabel) \(record.finalShortcut)", amber: record.decisionSource != "magnifier_intent")
                }
            }
        }

        coordinator.onConfigChanged = { [weak self] cfg in
            DispatchQueue.main.async {
                self?.sidecarConfig = cfg
            }
        }

        coordinator.onMagnifierIntent = { [weak self] intent in
            guard let self = self else { return "◎ 放大镜指令已接收" }
            return self.magnifierEngine.handleVoiceIntent(intent)
        }

        magnifierEngine.onSnapshotChanged = { [weak self] snap in
            DispatchQueue.main.async {
                self?.magnifier = snap
            }
        }

        magnifierEngine.onToggleDeckRequested = { [weak self] in
            DispatchQueue.main.async {
                self?.toggleExpanded()
            }
        }
    }

    private func startHealthRefreshTimer() {
        healthTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.refreshHealth()
            }
        }
    }

    public func refreshHealth() {
        health = coordinator.buildHealthSnapshot(port: port)
        reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    // MARK: - Progressive Disclosure & Optimistic Actions

    public func setExpanded(_ expanded: Bool, tab: BoundlessDeckTab? = nil) {
        if let tab = tab {
            activeTab = tab
        }
        guard isExpanded != expanded else { return }
        isExpanded = expanded
        onExpansionChanged?(expanded)
    }

    public func toggleExpanded() {
        setExpanded(!isExpanded)
    }

    public func triggerPulse(_ message: String, amber: Bool = true, duration: TimeInterval = 2.0) {
        pulseClearWork?.cancel()
        isPulseAmber = amber
        pulseBanner = message
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                self?.pulseBanner = nil
            }
        }
        pulseClearWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    /// Cycles Fn core mode directly from the ambient capsule: Live -> Preview -> Paused -> Live.
    public func cycleCoreMode() {
        var next = sidecarConfig
        if !next.copilotEnabled {
            next.copilotEnabled = true
            next.executionMode = .live
            triggerPulse("⚡ 超级 Fn · 实时执行已就绪", amber: true)
        } else if next.executionMode == .live {
            next.executionMode = .preview
            triggerPulse("◎ 预览模式 · 仅识别不改写", amber: false)
        } else {
            next.copilotEnabled = false
            triggerPulse("⏸ 超级 Fn 已静默暂停", amber: false)
        }
        sidecarConfig = next
        _ = coordinator.updateConfig(next, persist: true)
        refreshHealth()
    }

    func setExecutionMode(_ mode: ExecutionMode) {
        var next = sidecarConfig
        next.copilotEnabled = true
        next.executionMode = mode
        sidecarConfig = next
        _ = coordinator.updateConfig(next, persist: true)
        triggerPulse(mode == .live ? "⚡ 实时执行模式" : "◎ 仅预览模式", amber: mode == .live)
        refreshHealth()
    }

    public func toggleCopilotEnabled() {
        var next = sidecarConfig
        next.copilotEnabled.toggle()
        sidecarConfig = next
        _ = coordinator.updateConfig(next, persist: true)
        triggerPulse(next.copilotEnabled ? "⚡ 超级 Fn 已启用" : "⏸ 超级 Fn 已暂停", amber: next.copilotEnabled)
        refreshHealth()
    }

    func toggleCommandRule(_ command: VoiceCommand) {
        var next = sidecarConfig
        var rule = next.rule(for: command)
        rule.enabled.toggle()
        next.commandRules[command.canonicalName] = rule
        sidecarConfig = next
        _ = coordinator.updateConfig(next, persist: true)
        triggerPulse(rule.enabled ? "已启用 · \(command.displayName)" : "已停用 · \(command.displayName)", amber: rule.enabled)
    }

    func updateMouseConfig(_ mutate: (inout MouseButtonConfig) -> Void) {
        var next = sidecarConfig
        mutate(&next.mouse)
        next.mouse.clamp()
        sidecarConfig = next
        _ = coordinator.updateConfig(next, persist: true)
    }

    func updateL1Config(_ mutate: (inout L1DecisionConfig) -> Void) {
        var next = sidecarConfig
        mutate(&next.l1Decision)
        sidecarConfig = next
        _ = coordinator.updateConfig(next, persist: true)
    }

    public func runL1ConnectivityTest() {
        guard !l1Testing else { return }
        l1Testing = true
        l1TestResult = nil
        let cfg = sidecarConfig.l1Decision
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let res = L1DecisionClient.testConnectivity(config: cfg)
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.l1Testing = false
                self.l1TestResult = res
                self.triggerPulse(res.ok ? "✓ AI Decision 连通" : "✕ \(res.message)", amber: !res.ok)
            }
        }
    }

    // MARK: - Unified Intent Playground (Real PhonemeNeuralNet + Magnifier Voice Intents)

    public func evaluatePlayground(_ raw: String) {
        playgroundText = raw
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            playgroundResult = nil
            return
        }

        if let magMatch = MagnifierVoiceIntentMatcher.match(trimmed) {
            playgroundResult = UnifiedPlaygroundEvaluation(
                inputText: trimmed,
                isMagnifierIntent: true,
                magnifierIntent: magMatch.intent,
                canonicalName: magMatch.intent.canonicalName,
                displayName: magMatch.intent.displayName,
                shortcut: magMatch.intent.shortcutBadge,
                confidence: magMatch.confidence,
                phonemes: coordinator.model.tokenizer.textToPhonemeSymbols(trimmed),
                latencyMs: 0.12,
                guardrailRejection: nil,
                wouldExecute: true
            )
            return
        }

        let res = coordinator.predictPlayground(
            text: trimmed,
            durationMs: 620,
            hadSelection: false,
            inTextField: true
        )
        playgroundResult = UnifiedPlaygroundEvaluation(
            inputText: trimmed,
            isMagnifierIntent: false,
            magnifierIntent: nil,
            canonicalName: res.decisionCommand,
            displayName: res.decisionLabel,
            shortcut: res.decisionShortcut,
            confidence: res.wouldExecute ? res.rawTopProb : res.passProb,
            phonemes: res.phonemes,
            latencyMs: res.latencyMs,
            guardrailRejection: res.guardrailRejection,
            wouldExecute: res.wouldExecute
        )
    }

    /// Fires the currently evaluated playground intent (real execution for magnifier intents; simulated telemetry/preview for system shortcuts so we never accidentally disrupt the user's current workspace).
    public func executePlaygroundIntent() {
        guard let eval = playgroundResult else { return }
        if eval.isMagnifierIntent, let intent = eval.magnifierIntent {
            let feedback = magnifierEngine.handleVoiceIntent(intent)
            triggerPulse(feedback, amber: false)
        } else if eval.wouldExecute {
            triggerPulse("⚡ 试炼命中 · \(eval.displayName) \(eval.shortcut)", amber: true)
        } else {
            triggerPulse("静默放行 · 保持原样打字", amber: false)
        }
    }

    // MARK: - Magnifier Optimistic Controls

    public func toggleMagnifier() {
        let snap = magnifierEngine.toggleEnabledSync()
        magnifier = snap
        triggerPulse(
            snap.config.enabled ? "◎ 阅读窗开启 · \(snap.config.formattedSize)" : "◎ 阅读窗已关闭",
            amber: false
        )
    }

    public func toggleMagnifierPinned() {
        let snap = magnifierEngine.togglePinnedSync()
        magnifier = snap
        triggerPulse(
            snap.config.pinned ? "◎ 已钉在原地 · \(snap.config.formattedSize)" : "◎ 已恢复跟随鼠标",
            amber: snap.config.pinned
        )
    }

    public func stepMagnifierArea(deltaWidth: Double, deltaHeight: Double) {
        let snap = magnifierEngine.stepAreaSync(deltaWidth: deltaWidth, deltaHeight: deltaHeight)
        magnifier = snap
    }

    public func setMagnifierAreaScale(_ progress: Double) {
        var next = magnifier.config
        next.setAreaScale(progress)
        let snap = magnifierEngine.applyPatchSync(
            MagnifierConfigPatch(enabled: true, lensWidth: next.lensWidth, lensHeight: next.lensHeight),
            flashLens: true
        )
        magnifier = snap
    }

    public func stepMagnifierZoom(_ delta: Double) {
        let snap = magnifierEngine.stepZoomSync(delta: delta)
        magnifier = snap
    }

    public func patchMagnifier(_ patch: MagnifierConfigPatch, flash: Bool = true) {
        let snap = magnifierEngine.applyPatchSync(patch, flashLens: flash)
        magnifier = snap
    }

    public func applyMagnifierPreset(_ preset: LensSizePreset) {
        let snap = magnifierEngine.applyPresetSync(preset)
        magnifier = snap
        triggerPulse("◎ 画幅预设 · \(preset.shortLabel) \(snap.config.formattedSize)", amber: false)
    }

    public func openSystemSettings(pane: String) {
        let urlStr: String
        switch pane {
        case "screen":
            magnifierEngine.requestScreenPermission()
            return
        case "microphone":
            urlStr = "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone"
        default:
            urlStr = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        }
        if let url = URL(string: urlStr) {
            NSWorkspace.shared.open(url)
        }
    }

    public func setDemoListeningState(_ active: Bool, banner: String? = nil) {
        isListeningFn = active
        if let banner = banner {
            triggerPulse(banner, amber: true, duration: 8.0)
        } else if !active {
            pulseBanner = nil
        }
    }

    // MARK: - Derived Readable Status Copy (Self-Explaining, Plain Verbs)

    public var primaryStatusHeadline: String {
        if let pulse = pulseBanner, !pulse.isEmpty {
            return pulse
        }
        if isListeningFn {
            return "聆听中 · 说出指令"
        }
        if !health.accessibilityGranted {
            return "需开启辅助功能权限"
        }
        if !sidecarConfig.copilotEnabled {
            return "超级 Fn · 已静默暂停"
        }
        if let latest = sessions.first, latest.actionKind == "executed" {
            return "⚡ \(latest.finalLabel) \(latest.finalShortcut)"
        }
        return "按住 Fn · 开口即达"
    }

    public var secondaryStatusLine: String {
        if isListeningFn {
            return "松手即执行 · 普通话原样输入"
        }
        if !health.accessibilityGranted {
            return "展开一键前往系统设置"
        }
        if !sidecarConfig.copilotEnabled {
            return "单击左侧灵核随时恢复"
        }
        let modeText = sidecarConfig.executionMode == .live ? "实时就绪" : "仅预览"
        if magnifier.config.enabled {
            let stateText = magnifier.config.pinned ? "已钉住" : "跟随中"
            return "\(modeText) · \(stateText) · \(magnifier.config.formattedZoom)"
        }
        return "\(modeText) · 本地音素引擎"
    }

    public var hasMissingPermission: Bool {
        !health.accessibilityGranted || !magnifier.permissionGranted
    }
}
