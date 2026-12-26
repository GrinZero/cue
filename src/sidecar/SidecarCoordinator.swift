import Cocoa
import CoreGraphics

private final class ActiveSession: @unchecked Sendable {
    let id: UInt64
    let startTime: TimeInterval
    let snapshot: AXTextSnapshot

    init(id: UInt64, startTime: TimeInterval, snapshot: AXTextSnapshot) {
        self.id = id
        self.startTime = startTime
        self.snapshot = snapshot
    }
}

/// Abstract audio capture interface so Fn lifecycle & watchdog/tapDisabled cleanup can be unit-tested.
protocol RightPathASRControlling: AnyObject, Sendable {
    func requestPermissionsIfNeeded()
    func startSession(sessionId: UInt64)
    func stopAudioCaptureImmediately(sessionId: UInt64)
    func finishAndCollect(sessionId: UInt64, maxWaitMs: Int) -> String
    func cancelSession(sessionId: UInt64)
    func cancelAllSessions()
}

extension RightPathASR: RightPathASRControlling {}

/// Pure state-machine tracker for Fn key edges, immediate stop on Fn Up, max-hold watchdog,
/// and `tapDisabled` reset (P1-2). Easily unit-testable without real CGEventTap or microphone.
final class FnSessionWatchdogState: @unchecked Sendable {
    private let lock = NSLock()
    private let maxHoldSeconds: TimeInterval
    private let onImmediateStopAudio: (UInt64) -> Void
    private let onCancelAllAudio: () -> Void
    private let onWatchdogExpired: (UInt64) -> Void

    private var fnIsDown = false
    private var sessionCounter: UInt64 = 0
    private var activeSessionId: UInt64?
    private var watchdogTimer: DispatchSourceTimer?

    init(
        maxHoldSeconds: TimeInterval = 30.0,
        onImmediateStopAudio: @escaping (UInt64) -> Void,
        onCancelAllAudio: @escaping () -> Void,
        onWatchdogExpired: @escaping (UInt64) -> Void = { _ in }
    ) {
        self.maxHoldSeconds = maxHoldSeconds
        self.onImmediateStopAudio = onImmediateStopAudio
        self.onCancelAllAudio = onCancelAllAudio
        self.onWatchdogExpired = onWatchdogExpired
    }

    var isFnDown: Bool {
        lock.lock()
        defer { lock.unlock() }
        return fnIsDown
    }

    var currentSessionId: UInt64 {
        lock.lock()
        defer { lock.unlock() }
        return sessionCounter
    }

    func isSessionStillCurrent(_ sessionId: UInt64) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return sessionCounter == sessionId
    }

    /// Returns new `sessionId` if this is a fresh `Fn Down` edge, or `nil` if already down.
    func handleFnDown() -> UInt64? {
        lock.lock()
        guard !fnIsDown else {
            lock.unlock()
            return nil
        }
        fnIsDown = true
        sessionCounter &+= 1
        let newId = sessionCounter
        activeSessionId = newId
        armWatchdogLocked(for: newId)
        lock.unlock()
        return newId
    }

    /// Returns ended `sessionId` if `Fn` was down, immediately invoking `onImmediateStopAudio(sessionId)`.
    func handleFnUp() -> UInt64? {
        lock.lock()
        guard fnIsDown else {
            lock.unlock()
            return nil
        }
        fnIsDown = false
        let endedId = activeSessionId
        activeSessionId = nil
        cancelWatchdogLocked()
        lock.unlock()

        if let sid = endedId {
            onImmediateStopAudio(sid)
        }
        return endedId
    }

    /// Idempotent reset called on `tapDisabled`, watchdog timeout, or coordinator shutdown.
    /// Clears `fnIsDown`, invalidates any in-flight session, cancels watchdog, and stops mic!
    func resetAll(reason: String) {
        lock.lock()
        let wasDown = fnIsDown
        fnIsDown = false
        activeSessionId = nil
        sessionCounter &+= 1
        cancelWatchdogLocked()
        lock.unlock()

        onCancelAllAudio()
        if wasDown {
            SidecarLogger.shared.warn("Reset active Fn session (\(reason)): cleared fnIsDown and stopped microphone.")
        }
    }

    private func armWatchdogLocked(for sessionId: UInt64) {
        cancelWatchdogLocked()
        guard maxHoldSeconds > 0 else { return }
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
        timer.schedule(deadline: .now() + maxHoldSeconds)
        timer.setEventHandler { [weak self] in
            guard let self = self else { return }
            var expired = false
            self.lock.lock()
            if self.fnIsDown && self.activeSessionId == sessionId {
                self.fnIsDown = false
                self.activeSessionId = nil
                self.sessionCounter &+= 1
                self.watchdogTimer = nil
                expired = true
            }
            self.lock.unlock()
            if expired {
                SidecarLogger.shared.warn("Max Fn hold watchdog (\(self.maxHoldSeconds)s) fired for session #\(sessionId); stopping microphone.")
                self.onCancelAllAudio()
                self.onWatchdogExpired(sessionId)
            }
        }
        watchdogTimer = timer
        timer.resume()
    }

    private func cancelWatchdogLocked() {
        watchdogTimer?.cancel()
        watchdogTimer = nil
    }
}

/// Coordinates the full Fn-key Dual-Path Sidecar lifecycle with all P0 & P1 safety guarantees.
final class SidecarCoordinator: @unchecked Sendable {
    private let config: SidecarConfig
    private let model: PhonemeNeuralNet
    private let l1Client: L1DecisionClient
    private let rightPathASR: RightPathASRControlling
    private let rewriter: PostCommitRewriter
    private let hud: HudOverlayController

    private let sessionLock = NSLock()
    private let workQueue = DispatchQueue(label: "com.yuanxinsuo.VoiceCommandSidecar.worker", qos: .userInteractive)
    private let prewarmQueue = DispatchQueue(label: "com.yuanxinsuo.VoiceCommandSidecar.axprewarm", qos: .utility)

    private var activeSessions: [UInt64: ActiveSession] = [:]
    private lazy var fnState = FnSessionWatchdogState(
        maxHoldSeconds: TimeInterval(config.maxFnHoldSec),
        onImmediateStopAudio: { [weak self] sid in
            self?.rightPathASR.stopAudioCaptureImmediately(sessionId: sid)
        },
        onCancelAllAudio: { [weak self] in
            self?.clearActiveSessions()
            self?.rightPathASR.cancelAllSessions()
        }
    )

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var workspaceObserver: NSObjectProtocol?

    init(
        config: SidecarConfig,
        model: PhonemeNeuralNet,
        rightPathASR: RightPathASRControlling = RightPathASR()
    ) {
        self.config = config
        self.model = model
        self.l1Client = L1DecisionClient(config: config.l1Decision)
        self.rightPathASR = rightPathASR
        self.rewriter = PostCommitRewriter(
            backspaceDelayMs: config.backspaceDelayMs,
            postBackspaceSettleMs: config.postBackspaceSettleMs
        )
        self.hud = HudOverlayController()
    }

    func start() -> Bool {
        // Guard against duplicate start
        if eventTap != nil { return true }

        // Install `.defaultTap` CGEventTap with lossless pass-through (`return Unmanaged.passUnretained(event)`)
        // so granted Accessibility permission (AXIsProcessTrusted) works directly without requiring Input Monitoring.
        // Subscribes ONLY to flagsChanged + keyDown + keyUp (strictly filtered to keyCode == 63 in callback)
        // so both physical Fn (flagsChanged) and PID 49284's synthetic Fn posted to .cghidEventTap are captured
        // with zero interference to mouse buttons or middle-click passthrough.
        let mask: CGEventMask =
            (1 << CGEventType.flagsChanged.rawValue) |
            (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.keyUp.rawValue)
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()

        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            guard let userInfo = userInfo else {
                return Unmanaged.passUnretained(event)
            }
            let coord = Unmanaged<SidecarCoordinator>.fromOpaque(userInfo).takeUnretainedValue()
            coord.handleTapEvent(type: type, event: event)
            return Unmanaged.passUnretained(event)
        }

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: selfPtr
        ) else {
            return false
        }

        // Pre-warm current frontmost application immediately
        if let front = NSWorkspace.shared.frontmostApplication {
            let pid = front.processIdentifier
            let name = front.localizedName ?? ""
            prewarmQueue.async {
                AXHelper.prewarmManualAccessibility(for: pid, appName: name)
            }
        }

        // Subscribe to frontmost application switches to pre-warm Electron/Chromium apps silently
        if workspaceObserver == nil {
            workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification,
                object: nil,
                queue: nil
            ) { [weak self] note in
                guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
                let pid = app.processIdentifier
                let name = app.localizedName ?? ""
                self?.prewarmQueue.async {
                    AXHelper.prewarmManualAccessibility(for: pid, appName: name)
                }
            }
        }

        if config.enableRightPathASR {
            rightPathASR.requestPermissionsIfNeeded()
        }

        self.eventTap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        self.runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        SidecarLogger.shared.info(
            "SidecarCoordinator active (defaultTap passthrough on cgSessionEventTap keyCode=63, threshold=\(config.confidenceThreshold), " +
            "rightPathASR=\(config.enableRightPathASR), L1=\(l1Client.isEnabled), watchdog=\(config.maxFnHoldSec)s)"
        )
        return true
    }

    func stop() {
        fnState.resetAll(reason: "coordinator_stop")
        if let obs = workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            workspaceObserver = nil
        }
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let src = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .commonModes)
            runLoopSource = nil
        }
        eventTap = nil
    }

    private func clearActiveSessions() {
        sessionLock.lock()
        activeSessions.removeAll()
        sessionLock.unlock()
    }

    // MARK: - Passive Event Tap Callback

    private func handleTapEvent(type: CGEventType, event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            SidecarLogger.shared.warn("Passive CGEventTap disabled (\(type.rawValue)); resetting Fn/ASR state and re-enabling...")
            fnState.resetAll(reason: "tap_disabled_\(type.rawValue)")
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return
        }

        guard type == .flagsChanged || type == .keyDown || type == .keyUp else { return }
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        // Strictly recognize only Fn (keyCode == 63); never triggers on F1(122)/F3(99) or other keys.
        guard keyCode == 63 else { return }

        let isDownEdge: Bool
        switch type {
        case .flagsChanged:
            isDownEdge = event.flags.contains(.maskSecondaryFn)
        case .keyDown:
            isDownEdge = true
        case .keyUp:
            isDownEdge = false
        default:
            return
        }

        if isDownEdge {
            if let newId = fnState.handleFnDown() {
                SidecarLogger.shared.info(
                    String(format: "[Session #%llu] Captured Fn DOWN (type=%u keyCode=63 flags=0x%llx)", newId, type.rawValue, event.flags.rawValue)
                )
                onFnDown(sessionId: newId)
            }
        } else {
            // P1-2: `fnState.handleFnUp()` IMMEDIATELY stops right-path microphone capture!
            if let endedId = fnState.handleFnUp() {
                SidecarLogger.shared.info(
                    String(format: "[Session #%llu] Captured Fn UP (type=%u keyCode=63 flags=0x%llx)", endedId, type.rawValue, event.flags.rawValue)
                )
                onFnUp(sessionId: endedId)
            }
        }
    }

    // MARK: - Fn Down / Fn Up Dual-Path Lifecycle

    private func onFnDown(sessionId: UInt64) {
        let now = ProcessInfo.processInfo.systemUptime
        workQueue.async { [weak self] in
            guard let self = self, self.fnState.isSessionStillCurrent(sessionId) else { return }
            let snapshot = AXHelper.captureSnapshot()
            let session = ActiveSession(id: sessionId, startTime: now, snapshot: snapshot)

            self.sessionLock.lock()
            self.activeSessions[sessionId] = session
            self.sessionLock.unlock()

            // Only start microphone capture if Fn is still held down
            if self.fnState.isFnDown && self.fnState.isSessionStillCurrent(sessionId) {
                if self.config.enableRightPathASR {
                    self.rightPathASR.startSession(sessionId: sessionId)
                }
            }

            SidecarLogger.shared.info(
                "[Session #\(sessionId)] Fn DOWN app='\(snapshot.appName)'(\(snapshot.appPid)) " +
                "role=\(snapshot.role ?? "nil") inTextField=\(snapshot.inTextField) " +
                "hadSel=\(snapshot.hadSelection) valLen=\(snapshot.beforeValue?.count ?? -1)"
            )
        }
    }

    private func onFnUp(sessionId: UInt64) {
        let upTime = ProcessInfo.processInfo.systemUptime

        workQueue.async { [weak self] in
            guard let self = self else { return }
            guard self.fnState.isSessionStillCurrent(sessionId) else {
                self.rightPathASR.cancelSession(sessionId: sessionId)
                return
            }

            self.sessionLock.lock()
            let session = self.activeSessions.removeValue(forKey: sessionId)
            self.sessionLock.unlock()

            guard let session = session else {
                self.rightPathASR.cancelSession(sessionId: sessionId)
                return
            }

            let durationMs = max(0.0, (upTime - session.startTime) * 1000.0)

            // 1. Wait for WeType floating window dismissal + AXValue stabilization (P1-1 explicit confirmation!)
            let stabilized = AXHelper.waitForWeTypeCommit(
                snapshot: session.snapshot,
                stableMs: self.config.weTypeSettleStableMs,
                overlayGraceMs: self.config.weTypeOverlayGraceMs,
                noOverlayStableMs: self.config.weTypeNoOverlayStableMs,
                noOverlayFirstTextWaitMs: self.config.weTypeNoOverlayFirstTextWaitMs,
                maxWaitMs: self.config.weTypeMaxWaitMs,
                isCancelled: { !self.fnState.isSessionStillCurrent(sessionId) }
            )

            guard self.fnState.isSessionStillCurrent(sessionId) else {
                self.rightPathASR.cancelSession(sessionId: sessionId)
                return
            }

            // P1-1 Gate: In a text field, NEVER rewrite unless WeType commit is explicitly `.confirmed`!
            if session.snapshot.inTextField && stabilized.status != .confirmed {
                self.rightPathASR.cancelSession(sessionId: sessionId)
                SidecarLogger.shared.info(
                    "[Session #\(sessionId)] Fn UP (\(Int(durationMs))ms, wait=\(stabilized.waitMs)ms): " +
                    "commit status=\(stabilized.status) (overlaySeen=\(stabilized.overlayWasSeen), dismissed=\(stabilized.overlayDismissed)); skipping rewrite."
                )
                return
            }

            // P0-2 Gate: Abort immediately if diff detected surrounding-text or caret mismatch!
            if session.snapshot.inTextField && !stabilized.diff.isIntegrityValid {
                self.rightPathASR.cancelSession(sessionId: sessionId)
                SidecarLogger.shared.warn(
                    "[Session #\(sessionId)] Aborting: diff integrity invalid (\(stabilized.diff.integrityFailureReason ?? "unknown"))."
                )
                return
            }

            // 2. Collect already-stopped right-path ASR transcript
            let rightPathText: String
            if self.config.enableRightPathASR {
                let waitMs = session.snapshot.inTextField ? 100 : 550
                rightPathText = self.rightPathASR.finishAndCollect(sessionId: sessionId, maxWaitMs: waitMs)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                rightPathText = ""
            }

            // 3. Determine primary utterance
            let insertedText = stabilized.diff.insertedText
            let utterance: String
            let utteranceSource: String
            if !insertedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                utterance = insertedText
                utteranceSource = "wetype_ax_diff"
            } else if !session.snapshot.inTextField && !rightPathText.isEmpty {
                utterance = rightPathText
                utteranceSource = "right_path_asr"
            } else {
                SidecarLogger.shared.debug(
                    "[Session #\(sessionId)] Fn UP (\(Int(durationMs))ms, wait=\(stabilized.waitMs)ms): no utterance; passing."
                )
                return
            }

            // 4. Run pure-Swift Phoneme Conv-GRU Neural Classifier + P0-1 Structural Guardrail (< 1ms)
            var decision = self.model.predict(
                text: utterance,
                durationMs: durationMs,
                hadSelection: session.snapshot.hadSelection,
                inTextField: session.snapshot.inTextField,
                confidenceThreshold: self.config.confidenceThreshold,
                marginOverPassThreshold: self.config.marginOverPassThreshold
            )

            // 5. Optional L1 AI Decision API consultation (disabled by default; ALSO subject to P0-1 guardrail!)
            if decision.guardrailRejection == nil && self.l1Client.shouldConsult(for: decision) {
                if let (l1Cmd, l1Conf) = self.l1Client.decideSync(
                    utterance: utterance,
                    durationMs: durationMs,
                    hadSelection: session.snapshot.hadSelection,
                    inTextField: session.snapshot.inTextField
                ), self.fnState.isSessionStillCurrent(sessionId) {
                    let rejection = CommandGuardrail.rejectionReason(for: utterance, candidate: l1Cmd)
                    let finalCmd: VoiceCommand = (rejection == nil) ? l1Cmd : .passDictation
                    decision = CommandDecision(
                        command: finalCmd,
                        rawTopCommand: l1Cmd,
                        rawTopProb: l1Conf,
                        passProb: finalCmd == .passDictation ? l1Conf : (1.0 - l1Conf),
                        probabilities: decision.probabilities,
                        source: .l1API,
                        latencyMs: decision.latencyMs,
                        guardrailRejection: rejection
                    )
                }
            }

            SidecarLogger.shared.info(
                String(
                    format: "[Session #%llu] src=%@ text='%@' (delN=%d) rightASR='%@' dur=%dms wait=%dms -> %@ (raw=%@ p=%.3f pass=%.3f guard=%@ nn=%.2fms)",
                    sessionId, utteranceSource, utterance, insertedText.count, rightPathText,
                    Int(durationMs), stabilized.waitMs,
                    decision.command.canonicalName, decision.rawTopCommand.canonicalName,
                    decision.rawTopProb, decision.passProb, decision.guardrailRejection ?? "ok", decision.latencyMs
                )
            )

            // 6. If PASS_DICTATION -> stay 100% silent! Leave WeType text untouched.
            guard decision.command != .passDictation else { return }

            if !session.snapshot.inTextField && !decision.command.isGlobalWithoutTextField {
                SidecarLogger.shared.info("[Session #\(sessionId)] Skipping text-only command \(decision.command.canonicalName) outside text field.")
                return
            }

            guard self.fnState.isSessionStillCurrent(sessionId) else { return }

            // 7. Execute Post-Commit Rewrite (P0-2 live target re-check + P0-3 selection restore & read-back!)
            let outcome = self.rewriter.execute(
                command: decision.command,
                snapshot: session.snapshot,
                diff: stabilized.diff,
                expectedAfterValue: stabilized.afterValue
            )

            if outcome.executed {
                SidecarLogger.shared.info(
                    "[Session #\(sessionId)] REWRITTEN -> \(outcome.command.canonicalName) " +
                    "(bs=\(outcome.backspacesSent), restoredSel=\(outcome.restoredSelection))"
                )
                if self.config.enableHudPill, let msg = outcome.hudMessage, !msg.isEmpty {
                    self.hud.show(message: msg, duration: 0.65)
                }
            } else if let reason = outcome.abortReason {
                SidecarLogger.shared.warn("[Session #\(sessionId)] Rewrite aborted safely: \(reason)")
            }
        }
    }
}
