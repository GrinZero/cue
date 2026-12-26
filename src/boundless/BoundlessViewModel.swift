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
        case .intent: return "waveform"
        case .optics: return "viewfinder"
        case .core: return "slider.horizontal.3"
        }
    }
}

/// Tabs inside the expressive Menu Bar Hub popover.
public enum MenuBarHubTab: String, CaseIterable, Codable, Sendable {
    case hub
    case intent
    case optics
    case settings

    public var title: String {
        switch self {
        case .hub: return "总览"
        case .intent: return "意图"
        case .optics: return "视界"
        case .settings: return "设置"
        }
    }

    public var symbolName: String {
        switch self {
        case .hub: return "sparkles"
        case .intent: return "waveform"
        case .optics: return "viewfinder"
        case .settings: return "slider.horizontal.3"
        }
    }
}

/// Controls when the tiny floating desktop orb appears (default: on-demand, never cluttering the desk).
public enum OrbDisplayMode: String, CaseIterable, Codable, Sendable {
    case smartAuto
    case alwaysCompact
    case hidden

    public var title: String {
        switch self {
        case .smartAuto: return "按需浮现"
        case .alwaysCompact: return "极简常驻"
        case .hidden: return "纯菜单栏"
        }
    }

    public var shortTitle: String {
        switch self {
        case .smartAuto: return "按需"
        case .alwaysCompact: return "常驻"
        case .hidden: return "隐藏"
        }
    }

    public var detail: String {
        switch self {
        case .smartAuto: return "空闲自动退隐，仅在聆听或反馈时轻轻浮现"
        case .alwaysCompact: return "保留 46pt 极简光球驻留角落，点击直开面板"
        case .hidden: return "桌面零浮球，全部控制集中在顶部菜单栏"
        }
    }

    public var symbolName: String {
        switch self {
        case .smartAuto: return "circle.dotted"
        case .alwaysCompact: return "smallcircle.filled.circle"
        case .hidden: return "menubar.rectangle"
        }
    }
}

public struct BoundlessUIPreferences: Codable, Sendable {
    public var orbDisplayMode: OrbDisplayMode = .smartAuto

    public static func load(from path: String) -> BoundlessUIPreferences {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
              let decoded = try? JSONDecoder().decode(BoundlessUIPreferences.self, from: data) else {
            return BoundlessUIPreferences()
        }
        return decoded
    }

    public func save(to path: String) {
        let url = URL(fileURLWithPath: path)
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(self) {
            try? data.write(to: url, options: .atomic)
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
    private let uiPrefsPath: String?
    private let panelDismissState = PanelDismissState()

    // Presentation State
    @Published public var isExpanded: Bool = false {
        didSet {
            panelDismissState.setExpandedDeck(isExpanded)
        }
    }
    @Published public var activeTab: BoundlessDeckTab = .intent
    @Published public var isHubOpen: Bool = false {
        didSet {
            panelDismissState.setHubOpen(isHubOpen)
        }
    }
    @Published public var hubTab: MenuBarHubTab = .hub
    @Published public var orbDisplayMode: OrbDisplayMode
    @Published public var isOrbPeekActive: Bool = false
    @Published public var isListeningFn: Bool = false
    @Published public var pulseBanner: String? = nil
    @Published public var isPulseAmber: Bool = true
    @Published public var orbRevealOnPulse: Bool = false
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

    // Callbacks wired by BoundlessWindowController & MenuBarHubController
    public var onExpansionChanged: ((Bool) -> Void)?
    public var onOrbPresentationChanged: (() -> Void)?
    public var onRequestKeyboardFocus: (() -> Void)?
    public var onRequestHubToggle: (() -> Void)?
    public var onRequestHubOpen: ((MenuBarHubTab?) -> Void)?
    public var onRequestHubClose: (() -> Void)?
    public var onQuitRequested: (() -> Void)?

    private var pulseClearWork: DispatchWorkItem?
    private var orbPeekClearWork: DispatchWorkItem?
    private var healthTimer: Timer?

    init(
        coordinator: SidecarCoordinator,
        magnifierEngine: BoundlessMagnifierEngine,
        port: Int,
        uiPrefsPath: String? = nil,
        initialOrbMode: OrbDisplayMode? = nil
    ) {
        self.coordinator = coordinator
        self.magnifierEngine = magnifierEngine
        self.port = port
        self.uiPrefsPath = uiPrefsPath

        let prefs = uiPrefsPath.map { BoundlessUIPreferences.load(from: $0) } ?? BoundlessUIPreferences()
        self.orbDisplayMode = initialOrbMode ?? prefs.orbDisplayMode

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

    // MARK: - Derived Floating Orb Visibility & Pill Expansion

    /// True when the floating desktop orb should be rendered on screen.
    public var shouldShowFloatingOrb: Bool {
        if isExpanded { return true }
        switch orbDisplayMode {
        case .alwaysCompact:
            return true
        case .smartAuto:
            return isListeningFn || isOrbPeekActive || (orbRevealOnPulse && pulseBanner != nil)
        case .hidden:
            return false
        }
    }

    /// When idle, the orb is a tiny 46×46 dot; when speaking or pulsing a revealed message, it widens into a slim pill.
    public var shouldExpandOrbToPill: Bool {
        guard !isExpanded else { return false }
        return isListeningFn || (orbRevealOnPulse && pulseBanner != nil && !(pulseBanner?.isEmpty ?? true))
    }

    private func wireSubsystems() {
        coordinator.onKeyStateChanged = { [weak self] state in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.keyState = state
                let wasListening = self.isListeningFn
                if state.fnPressed {
                    self.isListeningFn = true
                } else if !state.upPressed {
                    self.isListeningFn = false
                }
                if wasListening != self.isListeningFn {
                    self.onOrbPresentationChanged?()
                }
            }
        }

        coordinator.onVoiceActivityChanged = { [weak self] active, feedback in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isListeningFn = active
                if let msg = feedback, !msg.isEmpty {
                    self.triggerPulse(msg, amber: !msg.hasPrefix("◎"))
                } else {
                    self.onOrbPresentationChanged?()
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

        coordinator.onFnScrollWheel = { [weak self] steps in
            guard let self = self else { return }
            let snap = self.magnifierEngine.handleFnWheelStepsSync(steps)
            if self.magnifier != snap {
                self.magnifier = snap
            }
        }

        coordinator.isMagnifierEnabledProvider = { [weak self] in
            self?.magnifierEngine.isEnabledThreadSafe ?? false
        }

        coordinator.onQuickCancelMagnifier = { [weak self] reason in
            self?.magnifierEngine.quickCancelFromEventTap(reason: reason)
        }

        coordinator.isDismissiblePanelOpenProvider = { [weak self] in
            self?.panelDismissState.isAnyPanelOpen ?? false
        }

        coordinator.onQuickDismissPanel = { [weak self] reason in
            self?.quickDismissPanelFromEventTap(reason: reason)
        }

        coordinator.onCursorQuartzLocation = { [weak self] quartzPoint in
            self?.magnifierEngine.updateCursorFromQuartzEvent(quartzPoint)
        }

        magnifierEngine.onWheelFeedback = { [weak self] msg in
            DispatchQueue.main.async {
                self?.triggerPulse(msg, amber: false, duration: 1.6)
            }
        }

        magnifierEngine.onSnapshotChanged = { [weak self] snap in
            DispatchQueue.main.async {
                guard let self = self, self.magnifier != snap else { return }
                self.magnifier = snap
            }
        }

        magnifierEngine.onToggleDeckRequested = { [weak self] in
            DispatchQueue.main.async {
                self?.onRequestHubToggle?()
            }
        }
    }

    private var isRefreshingHealth: Bool = false

    private func startHealthRefreshTimer() {
        healthTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.refreshHealth()
            }
        }
    }

    public func refreshHealth() {
        guard !isRefreshingHealth else { return }
        isRefreshingHealth = true
        let coord = coordinator
        let p = port
        reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        // Run IORegistry + libproc process enumeration strictly off the main thread so magnifier frames never stutter!
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let nextHealth = coord.buildHealthSnapshot(port: p)
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isRefreshingHealth = false
                if self.health != nextHealth {
                    self.health = nextHealth
                }
            }
        }
    }

    // MARK: - Orb Display Mode & Peek

    public func setOrbDisplayMode(_ mode: OrbDisplayMode, persist: Bool = true) {
        orbDisplayMode = mode
        if persist, let path = uiPrefsPath {
            BoundlessUIPreferences(orbDisplayMode: mode).save(to: path)
        }
        onOrbPresentationChanged?()
        triggerPulse("光球 · \(mode.title)", amber: false, duration: 1.5, revealOrb: false)
    }

    /// Briefly reveals the tiny 46pt floating orb (e.g. so the user can preview it from the Menu Bar Hub).
    public func previewOrbBriefly(duration: TimeInterval = 4.0) {
        orbPeekClearWork?.cancel()
        isOrbPeekActive = true
        onOrbPresentationChanged?()
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.isOrbPeekActive = false
                self.onOrbPresentationChanged?()
            }
        }
        orbPeekClearWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    // MARK: - Progressive Disclosure & Menu Bar Hub

    public func setExpanded(_ expanded: Bool, tab: BoundlessDeckTab? = nil) {
        if let tab = tab {
            activeTab = tab
        }
        if expanded && isHubOpen {
            onRequestHubClose?()
        }
        guard isExpanded != expanded else {
            onOrbPresentationChanged?()
            return
        }
        isExpanded = expanded
        onExpansionChanged?(expanded)
        onOrbPresentationChanged?()
    }

    public func toggleExpanded() {
        setExpanded(!isExpanded)
    }

    public func openHub(tab: MenuBarHubTab? = nil) {
        if let tab = tab {
            hubTab = tab
        }
        onRequestHubOpen?(tab)
    }

    public func toggleHub() {
        onRequestHubToggle?()
    }

    public func closeHub() {
        onRequestHubClose?()
    }

    /// Immediate thread-safe panel dismiss triggered from `CGEventTap` (`ESC`).
    /// Clears open state synchronously so a subsequent `ESC` passes straight through to underlying apps.
    nonisolated public func quickDismissPanelFromEventTap(reason: String) {
        let target = panelDismissState.claimDismissTarget()
        guard target != .none else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            switch target {
            case .menuBarHub:
                self.closeHub()
            case .standaloneDeck:
                self.setExpanded(false)
            case .none:
                break
            }
        }
        _ = reason
    }

    public func triggerPulse(_ message: String, amber: Bool = true, duration: TimeInterval = 2.0, revealOrb: Bool = true) {
        pulseClearWork?.cancel()
        isPulseAmber = amber
        pulseBanner = message
        orbRevealOnPulse = revealOrb
        if revealOrb {
            onOrbPresentationChanged?()
        }
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.pulseBanner = nil
                self.orbRevealOnPulse = false
                self.onOrbPresentationChanged?()
            }
        }
        pulseClearWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    /// Cycles Fn core mode: Live -> Preview -> Paused -> Live.
    public func cycleCoreMode() {
        var next = sidecarConfig
        if !next.copilotEnabled {
            next.copilotEnabled = true
            next.executionMode = .live
            triggerPulse("⚡ 实时执行已就绪", amber: true)
        } else if next.executionMode == .live {
            next.executionMode = .preview
            triggerPulse("◎ 预览模式 · 仅识别", amber: false)
        } else {
            next.copilotEnabled = false
            triggerPulse("⏸ 已静默暂停", amber: false)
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
        triggerPulse(mode == .live ? "⚡ 实时执行" : "◎ 仅预览", amber: mode == .live)
        refreshHealth()
    }

    public func toggleCopilotEnabled() {
        var next = sidecarConfig
        next.copilotEnabled.toggle()
        sidecarConfig = next
        _ = coordinator.updateConfig(next, persist: true)
        triggerPulse(next.copilotEnabled ? "⚡ 已启用" : "⏸ 已暂停", amber: next.copilotEnabled)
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

        if let magMatch = MagnifierVoiceIntentMatcher.match(trimmed, magnifierEnabled: magnifier.config.enabled) {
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

    public func triggerQuickSample(_ phrase: String) {
        evaluatePlayground(phrase)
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
            snap.config.pinned ? "◎ 已钉在原地 · \(snap.config.formattedSize)" : "◎ 已恢复\(snap.config.trackingMode.displayName)",
            amber: snap.config.pinned
        )
    }

    public func toggleMagnifierTrackingMode() {
        let nextMode: LensTrackingMode = (magnifier.config.trackingMode == .deadzonePush) ? .continuousFollow : .deadzonePush
        let snap = magnifierEngine.applyPatchSync(
            MagnifierConfigPatch(trackingMode: nextMode, pinned: false),
            flashLens: true
        )
        magnifier = snap
        triggerPulse(
            nextMode == .deadzonePush ? "◎ 已切换定锚推墙 · 安全区静止操作" : "◎ 已切换实时跟随",
            amber: false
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
        onOrbPresentationChanged?()
    }

    public func requestQuit() {
        onQuitRequested?()
    }

    // MARK: - Derived Readable Status Copy

    public var primaryStatusHeadline: String {
        if let pulse = pulseBanner, !pulse.isEmpty {
            return pulse
        }
        if isListeningFn {
            return "聆听中 · 说出指令"
        }
        if !health.accessibilityGranted {
            return "需辅助功能权限"
        }
        if !sidecarConfig.copilotEnabled {
            return "已静默暂停"
        }
        if let latest = sessions.first, latest.actionKind == "executed" {
            return "⚡ \(latest.finalLabel) \(latest.finalShortcut)"
        }
        return "按住 Fn · 开口即达"
    }

    public var secondaryStatusLine: String {
        if isListeningFn {
            return "松手执行 · 普通话原样输入"
        }
        if !health.accessibilityGranted {
            return "打开设置授权后启用全局 Fn"
        }
        if !sidecarConfig.copilotEnabled {
            return "点击左侧徽标随时恢复"
        }
        let modeText = sidecarConfig.executionMode == .live ? "实时就绪" : "仅预览"
        if magnifier.config.enabled {
            let stateText = magnifier.config.pinned
                ? "已钉住"
                : magnifier.config.trackingMode.displayName
            return "\(modeText) · \(stateText) · \(magnifier.config.formattedZoom)"
        }
        return "\(modeText) · 本地音素引擎"
    }

    public var hasMissingPermission: Bool {
        !health.accessibilityGranted || !magnifier.permissionGranted
    }

    public var statusLabelText: String {
        if !sidecarConfig.copilotEnabled { return "暂停" }
        return sidecarConfig.executionMode == .live ? "实时" : "预览"
    }
}
