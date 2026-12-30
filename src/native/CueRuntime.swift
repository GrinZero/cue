import Cocoa
import CoreGraphics
import Darwin
import Foundation

// MARK: - Versioned Native Bridge DTOs (Zero TCP Port / Zero Sensitive Raw Text)

public struct CueStartOptions: Codable, Sendable {
    public var configDir: String?
    public var lockPath: String?
    public var noTap: Bool?
    public var noPrompt: Bool?
    public var shouldReplace: Bool?
    public var modelResourceName: String?

    public init(
        configDir: String? = nil,
        lockPath: String? = nil,
        noTap: Bool? = nil,
        noPrompt: Bool? = nil,
        shouldReplace: Bool? = nil,
        modelResourceName: String? = nil
    ) {
        self.configDir = configDir
        self.lockPath = lockPath
        self.noTap = noTap
        self.noPrompt = noPrompt
        self.shouldReplace = shouldReplace
        self.modelResourceName = modelResourceName
    }
}

public struct CuePermissionsDTO: Codable, Equatable, Sendable {
    public let accessibility: Bool
    public let screenRecording: Bool
    public let eventTapActive: Bool
    public let microphone: Bool
    public let speechRecognition: Bool
}

public struct CueWeTypeDTO: Codable, Equatable, Sendable {
    public let installed: Bool
    public let running: Bool
    public let overlayVisible: Bool
}

public struct CueModelInfoDTO: Codable, Equatable, Sendable {
    public let ready: Bool
    public let format: String
    public let resourceName: String
    public let sizeBytes: Int
    public let vocabSize: Int
    public let dModel: Int
    public let numCommands: Int
    public let crcVerified: Bool
    public let errorMessage: String?
}

public struct CueMagnifierDTO: Codable, Equatable, Sendable {
    public let featureEnabled: Bool
    public let enabled: Bool
    public let pinned: Bool
    public let lensWidth: Double
    public let lensHeight: Double
    public let zoomFactor: Double
    public let formattedSize: String
    public let formattedZoom: String
    public let shape: String
    public let placement: String
    public let trackingMode: String
    public let deadzoneRatio: Double
    public let crosshair: String
    public let crispPixelMode: Bool
    public let activePreset: String?
    public let areaScaleProgress: Double
    public let permissionGranted: Bool
    public let permissionState: String
    public let refreshTier: String
    public let targetFps: Int
    public let lensVisible: Bool
    public let excludedWindowCount: Int
}

public struct CueMouseConfigDTO: Codable, Equatable, Sendable {
    public let upHoldFnMs: Int
    public let downHoldDeleteMs: Int
    public let deleteRepeatMs: Int
    public let chordHoldEscMs: Int
    public let swapButtons: Bool
    public let middleButtonPassthrough: Bool
}

public struct CueCommandRuleDTO: Codable, Equatable, Sendable {
    public let canonicalName: String
    public let displayName: String
    public let shortcut: String
    public let enabled: Bool
    public let confidenceThreshold: Double
    public let highRiskGuard: Bool
}

public struct CueVoicePackDTO: Codable, Equatable, Sendable {
    public let id: String
    public let displayName: String
    public let summary: String
    public let commandCount: Int
    public let enabled: Bool
}

/// Privacy-safe session summary pushed across the NSH bridge.
/// Deliberately omits raw dictated text, AX text values, clipboard contents, and API keys.
public struct CueSessionSummaryDTO: Codable, Equatable, Sendable {
    public let id: UInt64
    public let timestampMs: Int64
    public let triggerSource: String
    public let holdDurationMs: Int
    public let appName: String
    public let inTextField: Bool
    public let insertedCharCount: Int
    public let commitWaitMs: Int
    public let commitStatus: String
    public let finalCommand: String
    public let finalLabel: String
    public let finalShortcut: String
    public let decisionSource: String
    public let executionMode: String
    public let actionKind: String
    public let actionResult: String
}

public struct CueRuntimeSnapshotDTO: Codable, Equatable, Sendable {
    public let generation: UInt64
    public let seq: UInt64
    public let running: Bool
    public let noTapMode: Bool
    public let copilotEnabled: Bool
    public let executionMode: String
    public let enableRightPathASR: Bool
    public let enableContextCommandRouter: Bool
    public let totalVoiceCapabilities: Int
    public let isListening: Bool
    public let pulseBanner: String?
    public let isPulseAmber: Bool
    public let orbMode: String
    public let m575Online: Bool
    public let devicesCount: Int
    public let permissions: CuePermissionsDTO
    public let weType: CueWeTypeDTO
    public let model: CueModelInfoDTO
    public let magnifier: CueMagnifierDTO
    public let mouse: CueMouseConfigDTO
    public let voicePacks: [CueVoicePackDTO]
    public let commandRules: [CueCommandRuleDTO]
    public let recentSessions: [CueSessionSummaryDTO]
}

public struct CuePredictInputDTO: Codable, Sendable {
    public let text: String
    public let durationMs: Double?
    public let hadSelection: Bool?
    public let inTextField: Bool?
}

public struct CueTopProbDTO: Codable, Equatable, Sendable {
    public let canonicalName: String
    public let displayName: String
    public let shortcut: String
    public let prob: Double
}

public struct CuePredictResultDTO: Codable, Equatable, Sendable {
    public let inputText: String
    public let isMagnifierIntent: Bool
    public let canonicalName: String
    public let displayName: String
    public let shortcut: String
    public let confidence: Double
    public let passProb: Double
    public let phonemes: [String]
    public let latencyMs: Double
    public let guardrailRejection: String?
    public let ruleDisabled: Bool
    public let wouldExecute: Bool
    public let top3: [CueTopProbDTO]
}

public struct CueConfigPatchDTO: Codable, Sendable {
    public let copilotEnabled: Bool?
    public let executionMode: String?
    public let enableRightPathASR: Bool?
    public let enableContextCommandRouter: Bool?
    public let confidenceThreshold: Double?
    public let swapButtons: Bool?
    public let upHoldFnMs: Int?
    public let downHoldDeleteMs: Int?
    public let deleteRepeatMs: Int?
    public let chordHoldEscMs: Int?
}

public struct CueEventDTO: Codable, Sendable {
    public let kind: String
    public let generation: UInt64
    public let seq: UInt64
    public let snapshot: CueRuntimeSnapshotDTO?
    public let message: String?
    public let amber: Bool?
}

public enum CueRuntimeStartError: LocalizedError, Equatable, Sendable {
    case alreadyRunning(holder: String)

    public var errorDescription: String? {
        switch self {
        case .alreadyRunning(let holder):
            return "Cue instance already active (\(holder))"
        }
    }
}

/// Process-wide native singleton owned by the single-process NSH host.
/// Owns CGEventTap, WeType AX diff + clipboard guard, VCM1 neural net, 120Hz magnifier, and 46pt orb.
/// Contains ZERO TCP listeners, ZERO HTTP/WS servers, and ZERO secondary child processes.
public final class CueRuntime: @unchecked Sendable {
    public static let shared = CueRuntime()

    private let stateLock = NSLock()
    private var generation: UInt64 = 0
    private var seq: UInt64 = 0
    private var started: Bool = false
    private var noTapMode: Bool = false
    private var lockFD: Int32 = -1
    private var uiPrefsPath: String?

    private var coordinator: SidecarCoordinator?
    private var magnifierEngine: BoundlessMagnifierEngine?
    private var orbController: OrbController?
    private let panelDismissState = PanelDismissState()

    // Track real NSH Hub CGWindowID reported by the macOS native window probe view
    private let hubWindowLock = NSLock()
    private var hubWindowID: CGWindowID = 0
    private var hubWindowVisible: Bool = false

    // Live UI projection fields (updated on main queue, read under stateLock)
    private var isListeningFn: Bool = false
    private var pulseBanner: String? = nil
    private var isPulseAmber: Bool = true
    private var orbMode: OrbDisplayMode = .smartAuto
    private var cachedHealth: HealthSnapshot?
    private var cachedMagnifier: MagnifierRuntimeSnapshot?

    private var pulseClearWork: DispatchWorkItem?
    private var permissionRetryTimer: DispatchSourceTimer?
    private var healthRefreshTimer: DispatchSourceTimer?
    private var signalSources: [DispatchSourceSignal] = []
    private var isRefreshingHealth: Bool = false
    private var lastHealthRefreshUptime: TimeInterval = 0
    private var permissionBoostUntil: TimeInterval = 0
    private var lastReportedMicAuth: Bool = false
    private var lastReportedSpeechAuth: Bool = false
    private var permissionBoostTimer: DispatchSourceTimer?

    /// Native -> Rust event sink (receives owned JSON UTF-8 data).
    public var onEventJSON: ((Data) -> Void)?

    private let inferQueue = DispatchQueue(label: "io.pocketlake.cue.native.infer", qos: .userInitiated)
    private let healthQueue = DispatchQueue(label: "io.pocketlake.cue.native.health", qos: .utility)

    private init() {}

    // MARK: - Lifecycle

    public func start(options: CueStartOptions, modelData: Data?) throws -> CueRuntimeSnapshotDTO {
        let work = { () throws -> CueRuntimeSnapshotDTO in
            if self.isStartedLocked() {
                return self.buildSnapshotDTO()
            }
            return try self.startOnMain(options: options, modelData: modelData)
        }
        if Thread.isMainThread {
            return try work()
        }
        return try DispatchQueue.main.sync(execute: work)
    }

    private func isStartedLocked() -> Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return started
    }

    private func startOnMain(options: CueStartOptions, modelData: Data?) throws -> CueRuntimeSnapshotDTO {
        dispatchPrecondition(condition: .onQueue(.main))

        let env = ProcessInfo.processInfo.environment
        let envNoTap = (env["CUE_NO_TAP"] == "1" || env["CUE_TEST_MODE"] == "1")
        let effectiveNoTap = options.noTap ?? envNoTap
        let effectiveNoPrompt = options.noPrompt ?? (envNoTap || env["CUE_NO_PROMPT"] == "1")
        let envReplace = (env["CUE_REPLACE"] == "1" || CommandLine.arguments.contains("--replace"))
        let effectiveShouldReplace = options.shouldReplace ?? (!effectiveNoTap && envReplace)

        let resolvedConfigDir: String
        if let dir = options.configDir, !dir.isEmpty {
            resolvedConfigDir = dir
        } else if let envDir = env["CUE_CONFIG_DIR"], !envDir.isEmpty {
            resolvedConfigDir = envDir
        } else {
            resolvedConfigDir = CueAppPaths.defaultConfigDir
        }

        let resolvedLockPath: String
        if let lp = options.lockPath, !lp.isEmpty {
            resolvedLockPath = lp
        } else if let envLock = env["CUE_LOCK_PATH"], !envLock.isEmpty {
            resolvedLockPath = envLock
        } else if effectiveNoTap {
            resolvedLockPath = NSTemporaryDirectory() + "cue-isolated-\(getpid()).lock"
        } else {
            resolvedLockPath = CueAppPaths.defaultLockPath
        }

        // Single-instance lock: NEVER touches /tmp/m575-voice-helper.lock.
        // In isolated no-tap mode, never attempts to touch or signal /tmp/cue-app.lock or legacy locks.
        let legacyLocks = (!effectiveNoTap && resolvedLockPath == CueAppPaths.defaultLockPath)
            ? [CueAppPaths.legacyLockPath]
            : []
        let lockResult = CueLockManager.acquireSingleInstanceLock(
            lockPath: resolvedLockPath,
            legacyLockPaths: legacyLocks,
            shouldReplace: effectiveShouldReplace
        )
        guard lockResult.acquired else {
            let holder = lockResult.blockingLockPath ?? resolvedLockPath
            SidecarLogger.shared.info("Cue single-instance guard: another instance holds \(holder); refusing duplicate start.")
            throw CueRuntimeStartError.alreadyRunning(holder: holder)
        }

        if !effectiveNoTap && resolvedConfigDir == CueAppPaths.defaultConfigDir {
            _ = CueConfigMigrator.migrateLegacyConfigIfNeeded(
                newConfigDir: resolvedConfigDir,
                legacyConfigDir: CueAppPaths.legacyConfigDir
            )
        }

        let sidecarConfigPath = resolvedConfigDir + "/config.json"
        let magnifierConfigPath = resolvedConfigDir + "/magnifier.json"
        let uiPrefsPath = resolvedConfigDir + "/ui.json"

        var sidecarConfig = SidecarConfig.load(from: sidecarConfigPath)
        // Enforce v1 local-only policy: disable optional external L1 HTTPS calls.
        sidecarConfig.l1Decision.enabled = false
        if !FileManager.default.fileExists(atPath: sidecarConfigPath) {
            sidecarConfig.executionMode = .live
            sidecarConfig.enableHudPill = false
            sidecarConfig.save(to: sidecarConfigPath)
        }

        var magConfig = MagnifierConfig.load(from: magnifierConfigPath)
        if !FileManager.default.fileExists(atPath: magnifierConfigPath) {
            magConfig.enabled = false
            magConfig.lensWidth = MagnifierConfig.defaultWidth
            magConfig.lensHeight = MagnifierConfig.defaultHeight
            magConfig.zoomFactor = MagnifierConfig.defaultZoom
            magConfig.shape = .roundedRect
            magConfig.pinned = false
            magConfig.save(to: magnifierConfigPath)
        }

        let uiPrefs = CueUIPreferences.load(from: uiPrefsPath)

        // Load VCM1 neural network from embedded bytes (preferred) or Bundle resource fallback.
        // Fail-closed: if weights are corrupted, keep dictation + magnifier alive with auto-rewrite disabled.
        var loadedModel: PhonemeNeuralNet? = nil
        var modelByteCount: Int = 0
        var modelResourceName = options.modelResourceName ?? "embedded://voice_command_model.bin"
        var modelError: String? = nil

        if let data = modelData, !data.isEmpty {
            modelByteCount = data.count
            do {
                loadedModel = try PhonemeNeuralNet(data: data)
                SidecarLogger.shared.info("CueRuntime loaded embedded VCM1 model (\(data.count) bytes, CRC32 ok)")
            } catch {
                modelError = error.localizedDescription
                SidecarLogger.shared.error("CueRuntime embedded VCM1 load failed (fail-closed): \(error.localizedDescription)")
            }
        } else if let bundledURL = Bundle.main.url(forResource: "voice_command_model", withExtension: "bin"),
                  let diskData = try? Data(contentsOf: bundledURL) {
            modelResourceName = "bundle://voice_command_model.bin"
            modelByteCount = diskData.count
            do {
                loadedModel = try PhonemeNeuralNet(data: diskData)
            } catch {
                modelError = error.localizedDescription
            }
        } else {
            modelError = "missing_model_weights"
        }

        let coord = SidecarCoordinator(
            config: sidecarConfig,
            model: loadedModel,
            modelPath: modelResourceName,
            modelByteCount: modelByteCount,
            modelError: modelError,
            configPath: sidecarConfigPath,
            enforceL1Disabled: true
        )

        let magEngine = BoundlessMagnifierEngine(
            config: magConfig,
            configPath: magnifierConfigPath,
            lockPath: resolvedLockPath,
            port: 0
        )

        let orb = MainActor.assumeIsolated {
            OrbController(initialMode: uiPrefs.orbDisplayMode)
        }

        stateLock.lock()
        self.generation += 1
        self.seq = 0
        self.started = true
        self.noTapMode = effectiveNoTap
        self.lockFD = lockResult.fd
        self.uiPrefsPath = uiPrefsPath
        self.orbMode = uiPrefs.orbDisplayMode
        self.coordinator = coord
        self.magnifierEngine = magEngine
        self.orbController = orb
        self.cachedHealth = coord.buildHealthSnapshot(port: 0)
        self.cachedMagnifier = magEngine.buildSnapshot()
        stateLock.unlock()

        wireSubsystemsOnMain(coord: coord, magEngine: magEngine, orb: orb, noTap: effectiveNoTap, noPrompt: effectiveNoPrompt)
        if !effectiveNoTap {
            installLifecycleDiagnosticsOnMain()
        }
        SidecarLogger.shared.info(
            "CueRuntime started (pid=\(getpid()), ppid=\(getppid()), pgid=\(getpgrp()), lock=\(resolvedLockPath), noTap=\(effectiveNoTap))"
        )

        let snap = buildSnapshotDTO()
        emitEvent(kind: "snapshot", snapshot: snap)

        // Isolated screenshot/QA helper: only activates when explicitly requested via env in noTap mode.
        if effectiveNoTap && (env["CUE_OPEN_HUB"] == "1" || env["CUE_APPEARANCE"] != nil || env["CUE_OPEN_VIEW"] != nil) {
            let qaAppearance = env["CUE_APPEARANCE"] ?? ""
            let qaView = env["CUE_OPEN_VIEW"] ?? ""
            let shouldOpenHub = env["CUE_OPEN_HUB"] == "1"
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
                if !qaAppearance.isEmpty || !qaView.isEmpty {
                    self?.emitEvent(kind: "qa_state", snapshot: nil, message: "\(qaAppearance)|\(qaView)")
                }
                if shouldOpenHub {
                    self?.emitEvent(kind: "hub_toggle", snapshot: nil)
                }
            }
        }

        return snap
    }

    private func wireSubsystemsOnMain(
        coord: SidecarCoordinator,
        magEngine: BoundlessMagnifierEngine,
        orb: OrbController,
        noTap: Bool,
        noPrompt: Bool
    ) {
        MainActor.assumeIsolated {
            orb.onOrbClicked = { [weak self] in
                self?.emitEvent(kind: "orb_clicked", snapshot: nil)
            }
            orb.onWheelAreaDelta = { [weak self] dw, dh in
                guard let self = self, let mag = self.magnifierEngine else { return }
                guard mag.isFeatureEnabledThreadSafe else { return }
                let cur = mag.buildSnapshot()
                if !cur.config.enabled {
                    _ = mag.applyPatchSync(MagnifierConfigPatch(enabled: true), flashLens: false)
                }
                let next = mag.stepAreaSync(deltaWidth: dw, deltaHeight: dh)
                self.updateMagnifierCacheAndEmit(next)
            }
            orb.syncInitial()
        }

        magEngine.hostPanelFrameProvider = { [weak self, weak orb] in
            let resolveFrame: () -> CGRect? = {
                if let self = self {
                    self.hubWindowLock.lock()
                    let hubVisible = self.hubWindowVisible
                    let hubID = self.hubWindowID
                    self.hubWindowLock.unlock()
                    if hubVisible && hubID > 0,
                       let hubWin = NSApp.window(withWindowNumber: Int(hubID)),
                       hubWin.isVisible {
                        return hubWin.frame
                    }
                    // Fast path: skip MainActor hop completely when orb is in smartAuto/hidden standby!
                    self.stateLock.lock()
                    let currentOrbMode = self.orbMode
                    self.stateLock.unlock()
                    if currentOrbMode == .hidden {
                        return nil
                    }
                }
                guard let orb = orb else { return nil }
                return MainActor.assumeIsolated { orb.interactivePanelFrame }
            }
            if Thread.isMainThread {
                return resolveFrame()
            }
            return DispatchQueue.main.sync(execute: resolveFrame)
        }

        magEngine.additionalExcludedWindowIDsProvider = { [weak self] in
            guard let self = self else { return [] }
            var ids = Set<CGWindowID>()
            if let orb = self.orbController {
                let orbID: CGWindowID = Thread.isMainThread
                    ? MainActor.assumeIsolated { orb.windowID }
                    : DispatchQueue.main.sync { MainActor.assumeIsolated { orb.windowID } }
                if orbID > 0 { ids.insert(orbID) }
            }
            self.hubWindowLock.lock()
            let hubID = self.hubWindowID
            self.hubWindowLock.unlock()
            if hubID > 0 { ids.insert(hubID) }
            if let ghostID = self.coordinator?.ghostPillWindowID, ghostID > 0 {
                ids.insert(ghostID)
            }
            return ids
        }

        coord.contextVisualEye.excludedWindowIDsProvider = { [weak self] in
            self?.magnifierEngine?.additionalExcludedWindowIDsProvider?() ?? []
        }

        coord.onKeyStateChanged = { [weak self] state in
            DispatchQueue.main.async {
                guard let self = self else { return }
                let listening = state.fnPressed || state.upPressed
                self.setListeningOnMain(listening)
            }
        }

        coord.onVoiceActivityChanged = { [weak self] active, feedback in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.setListeningOnMain(active)
                if let msg = feedback, !msg.isEmpty {
                    self.triggerPulseOnMain(msg, amber: !msg.hasPrefix("◎"), duration: 2.0, revealOrb: true)
                }
            }
        }

        coord.onSessionRecorded = { [weak self] record in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if record.actionKind == "executed" || record.actionKind == "preview" {
                    let prefix = record.actionKind == "executed" ? "⚡" : "◎"
                    self.triggerPulseOnMain(
                        "\(prefix) \(record.finalLabel) \(record.finalShortcut)",
                        amber: record.decisionSource != "magnifier_intent",
                        duration: 2.0,
                        revealOrb: true
                    )
                } else {
                    self.emitSnapshotNow()
                }
            }
        }

        coord.onConfigChanged = { [weak self] _ in
            DispatchQueue.main.async {
                self?.syncOrbWithStateOnMain()
                self?.emitSnapshotNow()
            }
        }

        coord.onMagnifierIntent = { [weak self] intent in
            guard let self = self, let mag = self.magnifierEngine else { return "◎ 放大镜指令已接收" }
            let feedback = mag.handleVoiceIntent(intent)
            let snap = mag.buildSnapshot()
            DispatchQueue.main.async {
                self.updateMagnifierCacheAndEmit(snap)
            }
            return feedback
        }

        coord.onFnScrollWheel = { [weak self] steps in
            guard let self = self, let mag = self.magnifierEngine else { return }
            let snap = mag.handleFnWheelStepsSync(steps)
            self.updateMagnifierCacheAndEmit(snap)
        }

        coord.onFnOptionScrollWheel = { [weak self] steps in
            guard let self = self, let mag = self.magnifierEngine else { return }
            let snap = mag.handleFnOptionWheelZoomStepsSync(steps)
            self.updateMagnifierCacheAndEmit(snap)
        }

        coord.isMagnifierFeatureEnabledProvider = { [weak self] in
            self?.magnifierEngine?.isFeatureEnabledThreadSafe ?? true
        }

        coord.isMagnifierEnabledProvider = { [weak self] in
            self?.magnifierEngine?.isEnabledThreadSafe ?? false
        }

        coord.onQuickCancelMagnifier = { [weak self] reason in
            self?.magnifierEngine?.quickCancelFromEventTap(reason: reason)
        }

        coord.isDismissiblePanelOpenProvider = { [weak self] in
            self?.panelDismissState.isAnyPanelOpen ?? false
        }

        coord.onQuickDismissPanel = { [weak self] _ in
            guard let self = self else { return }
            let target = self.panelDismissState.claimDismissTarget()
            guard target != .none else { return }
            self.emitEvent(kind: "hub_close", snapshot: nil)
        }

        coord.onCursorQuartzLocation = { [weak self] pt in
            self?.magnifierEngine?.updateCursorFromQuartzEvent(pt)
        }

        coord.onUserInteractionWhileMagnifierOpen = { [weak self] pt in
            self?.magnifierEngine?.noteUserInteractionFromEventTap(quartzPoint: pt)
        }

        magEngine.onWheelFeedback = { [weak self] msg in
            DispatchQueue.main.async {
                self?.triggerPulseOnMain(msg, amber: false, duration: 1.6, revealOrb: true)
            }
        }

        magEngine.onSnapshotChanged = { [weak self] snap in
            DispatchQueue.main.async {
                self?.updateMagnifierCacheAndEmit(snap)
            }
        }

        magEngine.onToggleDeckRequested = { [weak self] in
            DispatchQueue.main.async {
                self?.emitEvent(kind: "hub_toggle", snapshot: nil)
            }
        }

        if !noTap {
            magEngine.start()

            if AXIsProcessTrusted() && coord.start() {
                SidecarLogger.shared.info("CueRuntime native CGEventTap active (single-process NSH host, 0 TCP ports).")
            } else {
                if !AXIsProcessTrusted() && !noPrompt {
                    let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
                    _ = AXIsProcessTrustedWithOptions(opts)
                }
                let timer = DispatchSource.makeTimerSource(queue: .main)
                timer.schedule(deadline: .now() + 1.5, repeating: 1.5)
                timer.setEventHandler { [weak self] in
                    guard let self = self, let c = self.coordinator else { return }
                    if AXIsProcessTrusted() && c.start() {
                        SidecarLogger.shared.info("Accessibility granted; CueRuntime CGEventTap now active.")
                        self.permissionRetryTimer?.cancel()
                        self.permissionRetryTimer = nil
                        self.refreshHealthAsync()
                    }
                }
                permissionRetryTimer = timer
                timer.resume()
            }
        } else {
            SidecarLogger.shared.info("CueRuntime started in isolated NO-TAP mode (zero EventTap, zero hotkeys, zero TCP ports).")
        }

        // Demand-driven health cadence: 5s tick checks whether refresh is actually needed
        // (fast 5s when Hub is open or permissions are missing; quiet 30s lazy check while Hub is closed!).
        let healthTimer = DispatchSource.makeTimerSource(queue: .main)
        healthTimer.schedule(deadline: .now() + 5.0, repeating: 5.0, leeway: .milliseconds(500))
        healthTimer.setEventHandler { [weak self] in
            self?.refreshHealthAsync(force: false)
        }
        healthRefreshTimer = healthTimer
        healthTimer.resume()
        syncOrbWithStateOnMain()
    }

    public func shutdown() {
        let cleanup: () -> Void = {
            self.stateLock.lock()
            let wasStarted = self.started
            self.started = false
            self.generation += 1
            let fd = self.lockFD
            self.lockFD = -1
            let coord = self.coordinator
            let mag = self.magnifierEngine
            let orb = self.orbController
            self.coordinator = nil
            self.magnifierEngine = nil
            self.orbController = nil
            self.stateLock.unlock()

            guard wasStarted else { return }
            self.permissionRetryTimer?.cancel()
            self.permissionRetryTimer = nil
            self.permissionBoostTimer?.cancel()
            self.permissionBoostTimer = nil
            self.healthRefreshTimer?.cancel()
            self.healthRefreshTimer = nil
            for src in self.signalSources {
                src.cancel()
            }
            self.signalSources.removeAll()
            self.pulseClearWork?.cancel()
            self.pulseClearWork = nil

            self.hubWindowLock.lock()
            self.hubWindowID = 0
            self.hubWindowVisible = false
            self.hubWindowLock.unlock()
            self.panelDismissState.setHubOpen(false)

            mag?.stop()
            coord?.stop()
            if let orb = orb {
                MainActor.assumeIsolated { orb.shutdown() }
            }
            if fd >= 0 {
                _ = flock(fd, LOCK_UN)
                close(fd)
            }
            SidecarLogger.shared.logSync("INFO", "CueRuntime shut down cleanly (pid=\(getpid())).")
        }

        if Thread.isMainThread {
            cleanup()
        } else {
            DispatchQueue.main.sync(execute: cleanup)
        }
    }

    private func installLifecycleDiagnosticsOnMain() {
        guard signalSources.isEmpty else { return }

        NSSetUncaughtExceptionHandler { exception in
            let stack = exception.callStackSymbols.prefix(12).joined(separator: " | ")
            SidecarLogger.shared.logSync(
                "ERROR",
                "Uncaught NSException: \(exception.name.rawValue) — \(exception.reason ?? "<no reason>") [\(stack)]"
            )
            CueRuntime.shared.magnifierEngine?.stop()
        }

        for sig in [SIGTERM, SIGINT] {
            Darwin.signal(sig, SIG_IGN)
            let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            src.setEventHandler { [weak self] in
                let sigName = (sig == SIGTERM) ? "SIGTERM" : "SIGINT"
                SidecarLogger.shared.logSync(
                    "INFO",
                    "CueRuntime received \(sigName) (pid=\(getpid()), ppid=\(getppid())); shutting down cleanly and restoring hardware cursor."
                )
                self?.shutdown()
                // After synchronous Swift cleanup (cursor restore, EventTap/SCStream stop, flock unlock, logSync),
                // use _exit(0) to avoid Rust/NSH thread-local destructor ordering panics during C atexit teardown.
                Darwin._exit(0)
            }
            src.resume()
            signalSources.append(src)
        }
    }

    // MARK: - NSH Hub Window Probe (Real CGWindowID Self-Exclusion + Synchronous ESC State)

    public func registerHubWindow(windowNumber: UInt32, visible: Bool) {
        hubWindowLock.lock()
        let prevID = hubWindowID
        let prevVisible = hubWindowVisible
        if visible && windowNumber > 0 {
            hubWindowID = CGWindowID(windowNumber)
            hubWindowVisible = true
        } else if !visible {
            hubWindowVisible = false
            if windowNumber == 0 || CGWindowID(windowNumber) == hubWindowID {
                hubWindowID = 0
            }
        }
        let changed = (hubWindowID != prevID) || (hubWindowVisible != prevVisible)
        hubWindowLock.unlock()

        panelDismissState.setHubOpen(visible)

        if changed {
            DispatchQueue.main.async { [weak self] in
                self?.magnifierEngine?.refreshExclusionNow()
                if visible {
                    // Refresh live hardware/permission snapshot immediately whenever the user opens the Hub!
                    self?.refreshHealthAsync(force: true)
                }
            }
        }
    }

    // MARK: - Unified Request Router (Called synchronously/asynchronously via C ABI)

    public func handleRequest(op: String, payload: Data) throws -> Data {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        switch op {
        case "snapshot":
            return try encoder.encode(buildSnapshotDTO())

        case "predict":
            let req = try decoder.decode(CuePredictInputDTO.self, from: payload)
            let res = predict(input: req)
            return try encoder.encode(res)

        case "toggle_magnifier":
            let snap = runOnMainSync { () -> CueRuntimeSnapshotDTO in
                if let mag = self.magnifierEngine {
                    guard mag.isFeatureEnabledThreadSafe else {
                        self.cachedMagnifier = mag.buildSnapshot()
                        return self.buildSnapshotDTO()
                    }
                    let next = mag.toggleEnabledSync()
                    self.cachedMagnifier = next
                    self.syncOrbWithStateOnMain()
                    self.triggerPulseOnMain(
                        next.config.enabled ? "◎ 阅读窗开启 · \(next.config.formattedSize)" : "◎ 阅读窗已关闭",
                        amber: false,
                        duration: 1.8,
                        revealOrb: true
                    )
                }
                return self.buildSnapshotDTO()
            }
            emitEvent(kind: "snapshot", snapshot: snap)
            return try encoder.encode(snap)

        case "toggle_magnifier_pin":
            let snap = runOnMainSync { () -> CueRuntimeSnapshotDTO in
                if let mag = self.magnifierEngine {
                    guard mag.isFeatureEnabledThreadSafe else {
                        self.cachedMagnifier = mag.buildSnapshot()
                        return self.buildSnapshotDTO()
                    }
                    let next = mag.togglePinnedSync()
                    self.cachedMagnifier = next
                    self.syncOrbWithStateOnMain()
                    self.triggerPulseOnMain(
                        next.config.pinned ? "◎ 已钉在原地 · \(next.config.formattedSize)" : "◎ 已恢复\(next.config.trackingMode.displayName)",
                        amber: next.config.pinned,
                        duration: 1.8,
                        revealOrb: true
                    )
                }
                return self.buildSnapshotDTO()
            }
            emitEvent(kind: "snapshot", snapshot: snap)
            return try encoder.encode(snap)

        case "patch_magnifier":
            let patch = try decoder.decode(MagnifierConfigPatch.self, from: payload)
            let snap = runOnMainSync { () -> CueRuntimeSnapshotDTO in
                if let mag = self.magnifierEngine {
                    let prevCfg = mag.buildSnapshot().config
                    let next = mag.applyPatchSync(patch, flashLens: patch.featureEnabled == nil)
                    self.cachedMagnifier = next
                    self.syncOrbWithStateOnMain()
                    if let requestedFeature = patch.featureEnabled, requestedFeature != prevCfg.featureEnabled {
                        self.triggerPulseOnMain(
                            requestedFeature ? "◎ 屏幕放大已开启" : "◎ 屏幕放大已关闭",
                            amber: false,
                            duration: 1.6,
                            revealOrb: false
                        )
                    } else if let requestedMode = patch.trackingMode, requestedMode != prevCfg.trackingMode {
                        self.triggerPulseOnMain(
                            requestedMode == .deadzonePush ? "◎ 已切换定锚推墙 · 安全区静止操作" : "◎ 已切换实时跟随",
                            amber: false,
                            duration: 1.6,
                            revealOrb: true
                        )
                    }
                }
                return self.buildSnapshotDTO()
            }
            emitEvent(kind: "snapshot", snapshot: snap)
            return try encoder.encode(snap)

        case "apply_magnifier_preset":
            struct PresetReq: Codable { let preset: String }
            let req = try decoder.decode(PresetReq.self, from: payload)
            guard let preset = LensSizePreset(rawValue: req.preset) else {
                throw NSError(domain: "io.pocketlake.cue", code: 400, userInfo: [NSLocalizedDescriptionKey: "Unknown preset \(req.preset)"])
            }
            let snap = runOnMainSync { () -> CueRuntimeSnapshotDTO in
                if let mag = self.magnifierEngine {
                    let next = mag.applyPresetSync(preset)
                    self.cachedMagnifier = next
                    self.syncOrbWithStateOnMain()
                    self.triggerPulseOnMain("◎ 画幅预设 · \(preset.shortLabel) \(next.config.formattedSize)", amber: false, duration: 1.6, revealOrb: true)
                }
                return self.buildSnapshotDTO()
            }
            emitEvent(kind: "snapshot", snapshot: snap)
            return try encoder.encode(snap)

        case "step_magnifier_area":
            struct StepAreaReq: Codable { let deltaWidth: Double; let deltaHeight: Double }
            let req = try decoder.decode(StepAreaReq.self, from: payload)
            let snap = runOnMainSync { () -> CueRuntimeSnapshotDTO in
                if let mag = self.magnifierEngine {
                    let next = mag.stepAreaSync(deltaWidth: req.deltaWidth, deltaHeight: req.deltaHeight)
                    self.cachedMagnifier = next
                    self.syncOrbWithStateOnMain()
                }
                return self.buildSnapshotDTO()
            }
            emitEvent(kind: "snapshot", snapshot: snap)
            return try encoder.encode(snap)

        case "set_magnifier_area_scale":
            struct ScaleReq: Codable { let progress: Double }
            let req = try decoder.decode(ScaleReq.self, from: payload)
            let snap = runOnMainSync { () -> CueRuntimeSnapshotDTO in
                if let mag = self.magnifierEngine {
                    guard mag.isFeatureEnabledThreadSafe else {
                        self.cachedMagnifier = mag.buildSnapshot()
                        return self.buildSnapshotDTO()
                    }
                    var cfg = mag.buildSnapshot().config
                    cfg.setAreaScale(req.progress)
                    let next = mag.applyPatchSync(
                        MagnifierConfigPatch(enabled: true, lensWidth: cfg.lensWidth, lensHeight: cfg.lensHeight),
                        flashLens: true
                    )
                    self.cachedMagnifier = next
                    self.syncOrbWithStateOnMain()
                }
                return self.buildSnapshotDTO()
            }
            emitEvent(kind: "snapshot", snapshot: snap)
            return try encoder.encode(snap)

        case "step_magnifier_zoom":
            struct StepZoomReq: Codable { let delta: Double }
            let req = try decoder.decode(StepZoomReq.self, from: payload)
            let snap = runOnMainSync { () -> CueRuntimeSnapshotDTO in
                if let mag = self.magnifierEngine {
                    let next = mag.stepZoomSync(delta: req.delta)
                    self.cachedMagnifier = next
                    self.syncOrbWithStateOnMain()
                }
                return self.buildSnapshotDTO()
            }
            emitEvent(kind: "snapshot", snapshot: snap)
            return try encoder.encode(snap)

        case "set_orb_mode":
            struct OrbReq: Codable { let mode: String }
            let req = try decoder.decode(OrbReq.self, from: payload)
            guard let mode = OrbDisplayMode(rawValue: req.mode) else {
                throw NSError(domain: "io.pocketlake.cue", code: 400, userInfo: [NSLocalizedDescriptionKey: "Unknown orb mode \(req.mode)"])
            }
            let snap = runOnMainSync { () -> CueRuntimeSnapshotDTO in
                self.stateLock.lock()
                self.orbMode = mode
                let prefsPath = self.uiPrefsPath
                self.stateLock.unlock()
                if let p = prefsPath {
                    CueUIPreferences(orbDisplayMode: mode).save(to: p)
                }
                if let orb = self.orbController {
                    MainActor.assumeIsolated { orb.setDisplayMode(mode) }
                }
                self.triggerPulseOnMain("光球 · \(mode.title)", amber: false, duration: 1.5, revealOrb: false)
                return self.buildSnapshotDTO()
            }
            emitEvent(kind: "snapshot", snapshot: snap)
            return try encoder.encode(snap)

        case "preview_orb":
            let snap = runOnMainSync { () -> CueRuntimeSnapshotDTO in
                if let orb = self.orbController {
                    MainActor.assumeIsolated { orb.previewBriefly(duration: 4.0) }
                }
                return self.buildSnapshotDTO()
            }
            return try encoder.encode(snap)

        case "cycle_core_mode":
            let snap = runOnMainSync { () -> CueRuntimeSnapshotDTO in
                if let coord = self.coordinator {
                    var next = coord.currentConfig()
                    let msg: String
                    let amber: Bool
                    if !next.copilotEnabled {
                        next.copilotEnabled = true
                        next.executionMode = .live
                        msg = "⚡ 实时执行已就绪"
                        amber = true
                    } else if next.executionMode == .live {
                        next.executionMode = .preview
                        msg = "◎ 预览模式 · 仅识别"
                        amber = false
                    } else {
                        next.copilotEnabled = false
                        msg = "⏸ 已静默暂停"
                        amber = false
                    }
                    _ = coord.updateConfig(next, persist: true)
                    self.cachedHealth = coord.buildHealthSnapshot(port: 0)
                    self.syncOrbWithStateOnMain()
                    self.triggerPulseOnMain(msg, amber: amber, duration: 1.8, revealOrb: false)
                }
                return self.buildSnapshotDTO()
            }
            emitEvent(kind: "snapshot", snapshot: snap)
            return try encoder.encode(snap)

        case "patch_config":
            let patch = try decoder.decode(CueConfigPatchDTO.self, from: payload)
            let snap = runOnMainSync { () -> CueRuntimeSnapshotDTO in
                if let coord = self.coordinator {
                    var next = coord.currentConfig()
                    if let v = patch.copilotEnabled { next.copilotEnabled = v }
                    if let rawMode = patch.executionMode, let mode = ExecutionMode(rawValue: rawMode) {
                        next.executionMode = mode
                    }
                    if let v = patch.enableRightPathASR {
                        next.enableRightPathASR = v
                        if v && !self.noTapMode {
                            coord.requestRightPathPermissions()
                        }
                    }
                    if let v = patch.enableContextCommandRouter {
                        next.enableContextCommandRouter = v
                    }
                    if let th = patch.confidenceThreshold { next.confidenceThreshold = Float(th) }
                    if let v = patch.swapButtons { next.mouse.swapButtons = v }
                    if let v = patch.upHoldFnMs { next.mouse.upHoldFnMs = v }
                    if let v = patch.downHoldDeleteMs { next.mouse.downHoldDeleteMs = v }
                    if let v = patch.deleteRepeatMs { next.mouse.deleteRepeatMs = v }
                    if let v = patch.chordHoldEscMs { next.mouse.chordHoldEscMs = v }
                    next.l1Decision.enabled = false
                    _ = coord.updateConfig(next, persist: true)
                    self.cachedHealth = coord.buildHealthSnapshot(port: 0)
                    self.syncOrbWithStateOnMain()
                }
                return self.buildSnapshotDTO()
            }
            emitEvent(kind: "snapshot", snapshot: snap)
            return try encoder.encode(snap)

        case "toggle_voice_pack":
            struct PackReq: Codable { let packId: String }
            let req = try decoder.decode(PackReq.self, from: payload)
            guard let pack = VoiceIntentPack(rawValue: req.packId) else {
                throw NSError(domain: "io.pocketlake.cue", code: 400, userInfo: [NSLocalizedDescriptionKey: "Unknown voice pack \(req.packId)"])
            }
            let snap = runOnMainSync { () -> CueRuntimeSnapshotDTO in
                if let coord = self.coordinator {
                    var next = coord.currentConfig()
                    let enabled = !next.isPackEnabled(pack)
                    next.voicePacks[pack.rawValue] = enabled
                    _ = coord.updateConfig(next, persist: true)
                    self.triggerPulseOnMain(
                        enabled ? "已开启 · \(pack.displayName)" : "已关闭 · \(pack.displayName)",
                        amber: enabled,
                        duration: 1.6,
                        revealOrb: false
                    )
                }
                return self.buildSnapshotDTO()
            }
            emitEvent(kind: "snapshot", snapshot: snap)
            return try encoder.encode(snap)

        case "toggle_command_rule":
            struct RuleReq: Codable { let canonicalName: String }
            let req = try decoder.decode(RuleReq.self, from: payload)
            guard let cmd = VoiceCommand.fromCanonicalName(req.canonicalName), cmd != .passDictation else {
                throw NSError(domain: "io.pocketlake.cue", code: 400, userInfo: [NSLocalizedDescriptionKey: "Unknown command \(req.canonicalName)"])
            }
            let snap = runOnMainSync { () -> CueRuntimeSnapshotDTO in
                if let coord = self.coordinator {
                    var next = coord.currentConfig()
                    var rule = next.rule(for: cmd)
                    rule.enabled.toggle()
                    next.commandRules[cmd.canonicalName] = rule
                    _ = coord.updateConfig(next, persist: true)
                    self.triggerPulseOnMain(
                        rule.enabled ? "已启用 · \(cmd.displayName)" : "已停用 · \(cmd.displayName)",
                        amber: rule.enabled,
                        duration: 1.6,
                        revealOrb: false
                    )
                }
                return self.buildSnapshotDTO()
            }
            emitEvent(kind: "snapshot", snapshot: snap)
            return try encoder.encode(snap)

        case "request_permission":
            struct PermReq: Codable { let kind: String }
            let req = try decoder.decode(PermReq.self, from: payload)
            let snap = runOnMainSync { () -> CueRuntimeSnapshotDTO in
                let plan = CuePermissionRequestPlan.resolve(for: req.kind)
                if !self.noTapMode {
                    self.notePermissionInteractionStarted()
                    switch plan.kind {
                    case .screen:
                        self.magnifierEngine?.requestScreenPermission()
                    case .microphone:
                        let prompted = RightPathASR.requestMicrophoneAccessAndNotify { [weak self] granted in
                            DispatchQueue.main.async {
                                self?.refreshHealthAsync(force: true)
                                if !granted, let url = URL(string: plan.settingsURLString) {
                                    NSWorkspace.shared.open(url)
                                }
                            }
                        }
                        if !prompted, let url = URL(string: plan.settingsURLString) {
                            NSWorkspace.shared.open(url)
                        }
                    case .speech:
                        let prompted = RightPathASR.requestSpeechAccessAndNotify { [weak self] granted in
                            DispatchQueue.main.async {
                                self?.refreshHealthAsync(force: true)
                                if !granted, let url = URL(string: plan.settingsURLString) {
                                    NSWorkspace.shared.open(url)
                                }
                            }
                        }
                        if !prompted, let url = URL(string: plan.settingsURLString) {
                            NSWorkspace.shared.open(url)
                        }
                    case .accessibility:
                        if !AXIsProcessTrusted() {
                            let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
                            _ = AXIsProcessTrustedWithOptions(opts)
                        }
                        if let url = URL(string: plan.settingsURLString) {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
                return self.buildSnapshotDTO()
            }
            return try encoder.encode(snap)

        default:
            throw NSError(domain: "io.pocketlake.cue", code: 404, userInfo: [NSLocalizedDescriptionKey: "Unknown op: \(op)"])
        }
    }

    // MARK: - Inference (Pure Simulation, Zero Side Effects)

    public func predict(input: CuePredictInputDTO) -> CuePredictResultDTO {
        let trimmed = input.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return CuePredictResultDTO(
                inputText: "",
                isMagnifierIntent: false,
                canonicalName: VoiceCommand.passDictation.canonicalName,
                displayName: VoiceCommand.passDictation.displayName,
                shortcut: "—",
                confidence: 1.0,
                passProb: 1.0,
                phonemes: [],
                latencyMs: 0,
                guardrailRejection: nil,
                ruleDisabled: false,
                wouldExecute: false,
                top3: []
            )
        }

        stateLock.lock()
        let coord = coordinator
        let magFeatureEnabled = cachedMagnifier?.config.featureEnabled ?? true
        let magEnabled = magFeatureEnabled && (cachedMagnifier?.config.enabled ?? false)
        stateLock.unlock()

        let opticsEnabled = magFeatureEnabled && (coord?.currentConfig().isPackEnabled(.optics) ?? true)
        if let magMatch = MagnifierVoiceIntentMatcher.match(trimmed, magnifierEnabled: magEnabled) {
            let phonemes = coord?.model?.tokenizer.textToPhonemeSymbols(trimmed) ?? []
            let disabledReason = !magFeatureEnabled ? "magnifier_feature_disabled" : "pack_disabled:optics"
            return CuePredictResultDTO(
                inputText: trimmed,
                isMagnifierIntent: true,
                canonicalName: opticsEnabled ? magMatch.intent.canonicalName : VoiceCommand.passDictation.canonicalName,
                displayName: opticsEnabled ? magMatch.intent.displayName : VoiceCommand.passDictation.displayName,
                shortcut: opticsEnabled ? magMatch.intent.shortcutBadge : "—",
                confidence: Double(magMatch.confidence),
                passProb: Double(1.0 - magMatch.confidence),
                phonemes: phonemes,
                latencyMs: 0.12,
                guardrailRejection: opticsEnabled ? nil : disabledReason,
                ruleDisabled: !opticsEnabled,
                wouldExecute: opticsEnabled,
                top3: [
                    CueTopProbDTO(
                        canonicalName: magMatch.intent.canonicalName,
                        displayName: magMatch.intent.displayName,
                        shortcut: magMatch.intent.shortcutBadge,
                        prob: Double(magMatch.confidence)
                    ),
                ]
            )
        }

        guard let coord = coord else {
            return CuePredictResultDTO(
                inputText: trimmed,
                isMagnifierIntent: false,
                canonicalName: VoiceCommand.passDictation.canonicalName,
                displayName: VoiceCommand.passDictation.displayName,
                shortcut: "—",
                confidence: 1.0,
                passProb: 1.0,
                phonemes: [],
                latencyMs: 0,
                guardrailRejection: "runtime_not_started",
                ruleDisabled: false,
                wouldExecute: false,
                top3: []
            )
        }

        let res = coord.predictPlayground(
            text: trimmed,
            durationMs: input.durationMs ?? 620,
            hadSelection: input.hadSelection ?? false,
            inTextField: input.inTextField ?? true
        )
        return CuePredictResultDTO(
            inputText: res.text,
            isMagnifierIntent: false,
            canonicalName: res.decisionCommand,
            displayName: res.decisionLabel,
            shortcut: res.decisionShortcut,
            confidence: Double(res.wouldExecute ? res.rawTopProb : res.passProb),
            passProb: Double(res.passProb),
            phonemes: res.phonemes,
            latencyMs: res.latencyMs,
            guardrailRejection: res.guardrailRejection,
            ruleDisabled: res.ruleDisabled,
            wouldExecute: res.wouldExecute,
            top3: res.top3.map {
                CueTopProbDTO(
                    canonicalName: $0.canonicalName,
                    displayName: $0.displayName,
                    shortcut: $0.shortcut,
                    prob: Double($0.prob)
                )
            }
        )
    }

    // MARK: - Snapshot & Event Projection

    public func buildSnapshotDTO() -> CueRuntimeSnapshotDTO {
        stateLock.lock()
        let gen = generation
        seq += 1
        let curSeq = seq
        let isRunning = started
        let isNoTap = noTapMode
        let listening = isListeningFn
        let banner = pulseBanner
        let amber = isPulseAmber
        let orbM = orbMode
        let coord = coordinator
        let health = cachedHealth
        let magSnap = cachedMagnifier
        stateLock.unlock()

        let cfg = coord?.currentConfig() ?? SidecarConfig()
        let modelMeta = coord?.modelMetadata ?? ModelMetadataInfo(
            ready: false,
            format: "VCM1-INT8",
            filePath: "",
            fileSizeBytes: 0,
            vocabSize: 0,
            dModel: 0,
            numCommands: 0,
            crcVerified: false
        )
        let magCfg = magSnap?.config ?? MagnifierConfig()
        let rules = VoiceCommand.allCases
            .filter { $0 != .passDictation }
            .map { cmd -> CueCommandRuleDTO in
                let r = cfg.rule(for: cmd)
                return CueCommandRuleDTO(
                    canonicalName: cmd.canonicalName,
                    displayName: cmd.displayName,
                    shortcut: cmd.shortcutDisplay,
                    enabled: r.enabled,
                    confidenceThreshold: Double(r.confidenceThreshold),
                    highRiskGuard: r.highRiskGuard
                )
            }

        let packs = VoiceIntentPack.allCases.map { pack in
            CueVoicePackDTO(
                id: pack.rawValue,
                displayName: pack.displayName,
                summary: pack.summary,
                commandCount: pack.commandCount,
                enabled: cfg.isPackEnabled(pack)
            )
        }

        let sessions = (coord?.recentSessions() ?? []).prefix(12).map { s in
            CueSessionSummaryDTO(
                id: s.id,
                timestampMs: s.timestampMs,
                triggerSource: s.triggerSource,
                holdDurationMs: s.holdDurationMs,
                appName: s.appName,
                inTextField: s.inTextField,
                insertedCharCount: s.insertedCharCount,
                commitWaitMs: s.commitWaitMs,
                commitStatus: s.commitStatus,
                finalCommand: s.finalCommand,
                finalLabel: s.finalLabel,
                finalShortcut: s.finalShortcut,
                decisionSource: s.decisionSource,
                executionMode: s.executionMode,
                actionKind: s.actionKind,
                actionResult: s.actionResult
            )
        }

        return CueRuntimeSnapshotDTO(
            generation: gen,
            seq: curSeq,
            running: isRunning,
            noTapMode: isNoTap,
            copilotEnabled: cfg.copilotEnabled,
            executionMode: cfg.executionMode.rawValue,
            enableRightPathASR: cfg.enableRightPathASR,
            enableContextCommandRouter: cfg.enableContextCommandRouter,
            totalVoiceCapabilities: VoiceIntentPack.totalVoiceCapabilityCount,
            isListening: listening,
            pulseBanner: banner,
            isPulseAmber: amber,
            orbMode: orbM.rawValue,
            m575Online: health?.m575Online ?? false,
            devicesCount: health?.devices.count ?? 0,
            permissions: CuePermissionsDTO(
                accessibility: health?.accessibilityGranted ?? AXIsProcessTrusted(),
                screenRecording: magSnap?.permissionGranted ?? ScreenCaptureEngine.isPermissionGranted(),
                eventTapActive: health?.eventTapActive ?? (coord?.isEventTapActive ?? false),
                microphone: RightPathASR.isMicrophoneAuthorized,
                speechRecognition: RightPathASR.isSpeechAuthorized
            ),
            weType: CueWeTypeDTO(
                installed: health?.weTypeInstalled ?? false,
                running: health?.weTypeRunning ?? false,
                overlayVisible: health?.weTypeOverlayVisible ?? false
            ),
            model: CueModelInfoDTO(
                ready: modelMeta.ready,
                format: modelMeta.format,
                resourceName: modelMeta.filePath,
                sizeBytes: modelMeta.fileSizeBytes,
                vocabSize: modelMeta.vocabSize,
                dModel: modelMeta.dModel,
                numCommands: modelMeta.numCommands,
                crcVerified: modelMeta.crcVerified,
                errorMessage: coord?.modelError
            ),
            magnifier: CueMagnifierDTO(
                featureEnabled: magCfg.featureEnabled,
                enabled: magCfg.featureEnabled && magCfg.enabled,
                pinned: magCfg.featureEnabled && magCfg.pinned,
                lensWidth: magCfg.lensWidth,
                lensHeight: magCfg.lensHeight,
                zoomFactor: magCfg.zoomFactor,
                formattedSize: magCfg.formattedSize,
                formattedZoom: magCfg.formattedZoom,
                shape: magCfg.shape.rawValue,
                placement: magCfg.placement.rawValue,
                trackingMode: magCfg.trackingMode.rawValue,
                deadzoneRatio: magCfg.deadzoneRatio,
                crosshair: magCfg.crosshair.rawValue,
                crispPixelMode: magCfg.crispPixelMode,
                activePreset: magCfg.activePreset?.rawValue,
                areaScaleProgress: magCfg.areaScaleProgress,
                permissionGranted: magSnap?.permissionGranted ?? ScreenCaptureEngine.isPermissionGranted(),
                permissionState: magSnap?.permissionState.rawValue ?? CapturePermissionState.granted.rawValue,
                refreshTier: magSnap?.refreshTier ?? "休眠 0Hz",
                targetFps: magSnap?.targetFPS ?? 0,
                lensVisible: magSnap?.lensVisible ?? false,
                excludedWindowCount: magSnap?.excludedWindowCount ?? 0
            ),
            mouse: CueMouseConfigDTO(
                upHoldFnMs: cfg.mouse.upHoldFnMs,
                downHoldDeleteMs: cfg.mouse.downHoldDeleteMs,
                deleteRepeatMs: cfg.mouse.deleteRepeatMs,
                chordHoldEscMs: cfg.mouse.chordHoldEscMs,
                swapButtons: cfg.mouse.swapButtons,
                middleButtonPassthrough: true
            ),
            voicePacks: packs,
            commandRules: rules,
            recentSessions: sessions
        )
    }

    // MARK: - Private Helpers

    private func setListeningOnMain(_ active: Bool) {
        stateLock.lock()
        let changed = (isListeningFn != active)
        isListeningFn = active
        stateLock.unlock()
        if changed {
            syncOrbWithStateOnMain()
            emitSnapshotNow()
        }
    }

    private func triggerPulseOnMain(_ message: String, amber: Bool, duration: TimeInterval, revealOrb: Bool) {
        pulseClearWork?.cancel()
        stateLock.lock()
        pulseBanner = message
        isPulseAmber = amber
        stateLock.unlock()

        if let orb = orbController {
            MainActor.assumeIsolated {
                orb.triggerPulse(message, amber: amber, duration: duration, revealOrb: revealOrb)
            }
        }
        emitSnapshotNow()

        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.stateLock.lock()
            self.pulseBanner = nil
            self.stateLock.unlock()
            self.emitSnapshotNow()
        }
        pulseClearWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    private func updateMagnifierCacheAndEmit(_ snap: MagnifierRuntimeSnapshot) {
        stateLock.lock()
        let changed = (cachedMagnifier != snap)
        cachedMagnifier = snap
        stateLock.unlock()
        guard changed else { return }
        syncOrbWithStateOnMain()
        emitSnapshotNow()
    }

    private func syncOrbWithStateOnMain() {
        guard let orb = orbController else { return }
        stateLock.lock()
        let listening = isListeningFn
        let cfg = coordinator?.currentConfig() ?? SidecarConfig()
        let magCfg = cachedMagnifier?.config ?? MagnifierConfig()
        stateLock.unlock()

        MainActor.assumeIsolated {
            orb.updateCoreState(
                isListening: listening,
                isEnabled: cfg.copilotEnabled,
                isLiveMode: cfg.executionMode == .live,
                isMagnifierActive: magCfg.enabled,
                isMagnifierPinned: magCfg.pinned,
                magnifierZoomLabel: magCfg.formattedZoom
            )
        }
    }

    /// Boosts permission detection responsiveness for 45 seconds after a permission click or app drag,
    /// so granting permission in System Settings causes Cue's permission dock to disappear almost instantly.
    public func notePermissionInteractionStarted() {
        let work = { [weak self] in
            guard let self = self else { return }
            let now = ProcessInfo.processInfo.systemUptime
            self.stateLock.lock()
            let running = self.started
            let isNoTap = self.noTapMode
            self.permissionBoostUntil = max(self.permissionBoostUntil, now + 45.0)
            self.stateLock.unlock()

            guard running, !isNoTap else { return }
            self.startPermissionBoostPollingOnMain()
        }
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }

    private func startPermissionBoostPollingOnMain() {
        dispatchPrecondition(condition: .onQueue(.main))
        if permissionBoostTimer != nil { return }
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + 0.9, repeating: 0.9, leeway: .milliseconds(120))
        timer.setEventHandler { [weak self] in
            guard let self = self else { return }
            let now = ProcessInfo.processInfo.systemUptime
            self.stateLock.lock()
            let running = self.started
            let boostUntil = self.permissionBoostUntil
            let coord = self.coordinator
            self.stateLock.unlock()

            guard running else {
                self.permissionBoostTimer?.cancel()
                self.permissionBoostTimer = nil
                return
            }

            if let c = coord, AXIsProcessTrusted(), !c.isEventTapActive {
                if c.start() {
                    SidecarLogger.shared.info("Accessibility granted during permission boost; CueRuntime CGEventTap now active.")
                    self.permissionRetryTimer?.cancel()
                    self.permissionRetryTimer = nil
                }
            }

            self.refreshHealthAsync(force: true)

            self.stateLock.lock()
            let allReady = (self.cachedHealth?.accessibilityGranted ?? false)
                && (self.cachedMagnifier?.permissionGranted ?? false)
            self.stateLock.unlock()

            if now >= boostUntil || allReady {
                self.permissionBoostTimer?.cancel()
                self.permissionBoostTimer = nil
            }
        }
        permissionBoostTimer = timer
        timer.resume()
    }

    private func refreshHealthAsync(force: Bool = false) {
        let now = ProcessInfo.processInfo.systemUptime
        hubWindowLock.lock()
        let hubOpen = hubWindowVisible
        hubWindowLock.unlock()

        stateLock.lock()
        guard started, !isRefreshingHealth, let coord = coordinator else {
            stateLock.unlock()
            return
        }
        let mag = magnifierEngine
        let isNoTap = noTapMode
        let magFeatureOn = cachedMagnifier?.config.featureEnabled ?? true
        let missingPerm = !(cachedHealth?.accessibilityGranted ?? false) || (magFeatureOn && !(cachedMagnifier?.permissionGranted ?? false))
        let inBoost = now < permissionBoostUntil
        let minInterval: TimeInterval = inBoost ? 0.8 : ((hubOpen || missingPerm) ? 4.5 : 30.0)
        if !force && (now - lastHealthRefreshUptime) < minInterval {
            stateLock.unlock()
            return
        }
        isRefreshingHealth = true
        lastHealthRefreshUptime = now
        stateLock.unlock()

        healthQueue.async { [weak self] in
            let nextHealth = coord.buildHealthSnapshot(port: 0)
            let screenGranted = (!isNoTap) ? (mag?.refreshPermissionStateFromBackground() ?? ScreenCaptureEngine.isPermissionGranted()) : true
            let micAuth = RightPathASR.isMicrophoneAuthorized
            let speechAuth = RightPathASR.isSpeechAuthorized
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.stateLock.lock()
                self.isRefreshingHealth = false
                let healthChanged: Bool
                if let prev = self.cachedHealth {
                    healthChanged = !prev.hasSameOperationalState(as: nextHealth)
                } else {
                    healthChanged = true
                }
                let audioAuthChanged = (self.lastReportedMicAuth != micAuth) || (self.lastReportedSpeechAuth != speechAuth)
                let screenChanged = (self.cachedMagnifier?.permissionGranted != screenGranted)
                self.cachedHealth = nextHealth
                self.lastReportedMicAuth = micAuth
                self.lastReportedSpeechAuth = speechAuth
                if screenChanged, let mag = self.magnifierEngine {
                    self.cachedMagnifier = mag.buildSnapshot()
                }
                let stillRunning = self.started
                self.stateLock.unlock()
                if stillRunning && (healthChanged || audioAuthChanged || screenChanged) {
                    self.emitSnapshotNow()
                }
            }
        }
    }

    private func emitSnapshotNow() {
        let snap = buildSnapshotDTO()
        emitEvent(kind: "snapshot", snapshot: snap)
    }

    private func emitEvent(kind: String, snapshot: CueRuntimeSnapshotDTO?, message: String? = nil, amber: Bool? = nil) {
        stateLock.lock()
        let gen = generation
        seq += 1
        let curSeq = seq
        let sink = onEventJSON
        stateLock.unlock()

        guard let sink = sink else { return }
        let payload = CueEventDTO(
            kind: kind,
            generation: gen,
            seq: curSeq,
            snapshot: snapshot,
            message: message,
            amber: amber
        )
        if let data = try? JSONEncoder().encode(payload) {
            sink(data)
        }
    }

    private func runOnMainSync<T>(_ body: () -> T) -> T {
        if Thread.isMainThread {
            return body()
        }
        return DispatchQueue.main.sync(execute: body)
    }
}
