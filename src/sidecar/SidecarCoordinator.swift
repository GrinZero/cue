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

/// Coordinates the full Fn-key Dual-Path Sidecar lifecycle:
/// - Pre-warms `AXManualAccessibility = true` on frontmost app switch (for Electron/Orca).
/// - Passively monitors global `Fn Down / Fn Up` via `.listenOnly` `CGEventTap` (keyCode 63)
///   with zero interference to live `m575-voice-helper` (PID 49284) or middle-click passthrough.
/// - Captures `t = 0ms` AX snapshot + launches right-path CoreAudio ASR on `Fn Down`.
/// - Waits for WeType commit stabilization on `Fn Up`, computes exact Prefix/Suffix Diff,
///   runs <1ms Swift Phoneme Conv-GRU neural classifier (+ optional L1 API), and triggers
///   `PostCommitRewriter` + 0.65s non-activating HUD pill only on high-confidence commands.
final class SidecarCoordinator: @unchecked Sendable {
    private let config: SidecarConfig
    private let model: PhonemeNeuralNet
    private let l1Client: L1DecisionClient
    private let rightPathASR: RightPathASR
    private let rewriter: PostCommitRewriter
    private let hud: HudOverlayController

    private let stateLock = NSLock()
    private let workQueue = DispatchQueue(label: "com.yuanxinsuo.VoiceCommandSidecar.worker", qos: .userInteractive)
    private let prewarmQueue = DispatchQueue(label: "com.yuanxinsuo.VoiceCommandSidecar.axprewarm", qos: .utility)

    private var fnIsDown = false
    private var sessionCounter: UInt64 = 0
    private var currentSession: ActiveSession?

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var workspaceObserver: NSObjectProtocol?

    init(config: SidecarConfig, model: PhonemeNeuralNet) {
        self.config = config
        self.model = model
        self.l1Client = L1DecisionClient(config: config.l1Decision)
        self.rightPathASR = RightPathASR()
        self.rewriter = PostCommitRewriter(
            backspaceDelayMs: config.backspaceDelayMs,
            postBackspaceSettleMs: config.postBackspaceSettleMs
        )
        self.hud = HudOverlayController()
    }

    func start() -> Bool {
        // 1. Pre-warm current frontmost application immediately
        if let front = NSWorkspace.shared.frontmostApplication {
            let pid = front.processIdentifier
            let name = front.localizedName ?? ""
            prewarmQueue.async {
                AXHelper.prewarmManualAccessibility(for: pid, appName: name)
            }
        }

        // 2. Subscribe to frontmost application switches to pre-warm Electron/Chromium apps silently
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

        // 3. Request optional right-path ASR permissions without blocking startup
        if config.enableRightPathASR {
            rightPathASR.requestPermissionsIfNeeded()
        }

        // 4. Install passive `.listenOnly` CGEventTap on `flagsChanged` (keyCode 63 = Fn).
        //    NEVER intercepts or delays mouse buttons or keyboard events!
        let mask: CGEventMask = (1 << CGEventType.flagsChanged.rawValue)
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
            place: .tailAppendEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: selfPtr
        ) else {
            SidecarLogger.shared.error("Failed to create .listenOnly CGEventTap. Ensure Accessibility / Input Monitoring permission is granted.")
            return false
        }

        self.eventTap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        self.runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        SidecarLogger.shared.info(
            "SidecarCoordinator active (listenOnly flagsChanged tap, threshold=\(config.confidenceThreshold), " +
            "rightPathASR=\(config.enableRightPathASR), L1=\(l1Client.isEnabled))"
        )
        return true
    }

    func stop() {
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

    // MARK: - Passive Event Tap Callback

    private func handleTapEvent(type: CGEventType, event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            SidecarLogger.shared.warn("Passive CGEventTap disabled (\(type.rawValue)); re-enabling...")
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return
        }

        guard type == .flagsChanged else { return }
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        guard keyCode == 63 else { return } // kVK_Function

        let hasFn = event.flags.contains(.maskSecondaryFn)

        stateLock.lock()
        let wasDown = fnIsDown
        if hasFn && !wasDown {
            fnIsDown = true
            sessionCounter &+= 1
            let newId = sessionCounter
            let prevSessionId = currentSession?.id
            stateLock.unlock()

            if let prevId = prevSessionId {
                rightPathASR.cancelSession(sessionId: prevId)
            }
            onFnDown(sessionId: newId)
        } else if !hasFn && wasDown {
            fnIsDown = false
            let finished = currentSession
            currentSession = nil
            stateLock.unlock()

            if let session = finished {
                onFnUp(session: session)
            }
        } else {
            stateLock.unlock()
        }
    }

    private func isSessionStillCurrent(_ sessionId: UInt64) -> Bool {
        stateLock.lock()
        let latest = sessionCounter
        stateLock.unlock()
        return latest == sessionId
    }

    // MARK: - Fn Down / Fn Up Dual-Path Lifecycle

    private func onFnDown(sessionId: UInt64) {
        let now = ProcessInfo.processInfo.systemUptime
        // Capture AX snapshot synchronously right away on worker queue (or immediately before WeType streams)
        workQueue.async { [weak self] in
            guard let self = self, self.isSessionStillCurrent(sessionId) else { return }
            let snapshot = AXHelper.captureSnapshot()
            let session = ActiveSession(id: sessionId, startTime: now, snapshot: snapshot)

            self.stateLock.lock()
            if self.sessionCounter == sessionId && self.fnIsDown {
                self.currentSession = session
                self.stateLock.unlock()
            } else {
                // Fn was already released before snapshot finished; process immediately!
                let alreadyUp = !self.fnIsDown
                self.stateLock.unlock()
                if alreadyUp && self.sessionCounter == sessionId {
                    self.onFnUp(session: session)
                }
                return
            }

            if self.config.enableRightPathASR {
                self.rightPathASR.startSession(sessionId: sessionId)
            }

            SidecarLogger.shared.info(
                "[Session #\(sessionId)] Fn DOWN app='\(snapshot.appName)'(\(snapshot.appPid)) " +
                "role=\(snapshot.role ?? "nil") inTextField=\(snapshot.inTextField) " +
                "hadSel=\(snapshot.hadSelection) valLen=\(snapshot.beforeValue?.count ?? -1)"
            )
        }
    }

    private func onFnUp(session: ActiveSession) {
        let upTime = ProcessInfo.processInfo.systemUptime
        let durationMs = max(0.0, (upTime - session.startTime) * 1000.0)
        let sid = session.id

        workQueue.async { [weak self] in
            guard let self = self else { return }
            guard self.isSessionStillCurrent(sid) else {
                self.rightPathASR.cancelSession(sessionId: sid)
                return
            }

            // 1. Wait for WeType floating window dismissal + AXValue stabilization (if in text field)
            let stabilized = AXHelper.waitForWeTypeCommit(
                snapshot: session.snapshot,
                stableMs: self.config.weTypeSettleStableMs,
                overlayGraceMs: self.config.weTypeOverlayGraceMs,
                maxWaitMs: self.config.weTypeMaxWaitMs,
                isCancelled: { !self.isSessionStillCurrent(sid) }
            )

            guard self.isSessionStillCurrent(sid) else {
                self.rightPathASR.cancelSession(sessionId: sid)
                return
            }

            // 2. Collect right-path ASR transcript (primary when not in a text field, cross-check otherwise)
            let rightPathText: String
            if self.config.enableRightPathASR {
                let waitMs = session.snapshot.inTextField ? 120 : 550
                rightPathText = self.rightPathASR.finishAndCollect(sessionId: sid, maxWaitMs: waitMs)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                rightPathText = ""
            }

            // 3. Determine primary utterance and exact characters to erase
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
                    "[Session #\(sid)] Fn UP (\(Int(durationMs))ms, wait=\(stabilized.waitMs)ms): no inserted text & no non-field ASR; passing."
                )
                return
            }

            // 4. Run pure-Swift Phoneme Conv-GRU Neural Classifier (< 1ms)
            var decision = self.model.predict(
                text: utterance,
                durationMs: durationMs,
                hadSelection: session.snapshot.hadSelection,
                inTextField: session.snapshot.inTextField,
                confidenceThreshold: self.config.confidenceThreshold,
                marginOverPassThreshold: self.config.marginOverPassThreshold
            )

            // 5. Optional L1 AI Decision API consultation (disabled by default)
            if self.l1Client.shouldConsult(for: decision) {
                if let (l1Cmd, l1Conf) = self.l1Client.decideSync(
                    utterance: utterance,
                    durationMs: durationMs,
                    hadSelection: session.snapshot.hadSelection,
                    inTextField: session.snapshot.inTextField
                ), self.isSessionStillCurrent(sid) {
                    decision = CommandDecision(
                        command: l1Cmd,
                        rawTopCommand: l1Cmd,
                        rawTopProb: l1Conf,
                        passProb: l1Cmd == .passDictation ? l1Conf : (1.0 - l1Conf),
                        probabilities: decision.probabilities,
                        source: .l1API,
                        latencyMs: decision.latencyMs
                    )
                }
            }

            SidecarLogger.shared.info(
                String(
                    format: "[Session #%llu] src=%@ text='%@' (delN=%d) rightASR='%@' dur=%dms wait=%dms -> %@ (raw=%@ p=%.3f pass=%.3f nn=%.2fms)",
                    sid, utteranceSource, utterance, insertedText.count, rightPathText,
                    Int(durationMs), stabilized.waitMs,
                    decision.command.canonicalName, decision.rawTopCommand.canonicalName,
                    decision.rawTopProb, decision.passProb, decision.latencyMs
                )
            )

            // 6. If PASS_DICTATION -> stay 100% silent! Leave WeType text untouched.
            guard decision.command != .passDictation else { return }

            // Non-text-field safety: only execute commands that make sense outside a text field
            if !session.snapshot.inTextField && !decision.command.isGlobalWithoutTextField {
                SidecarLogger.shared.info("[Session #\(sid)] Skipping text-only command \(decision.command.canonicalName) outside text field.")
                return
            }

            guard self.isSessionStillCurrent(sid) else { return }

            // 7. Execute Post-Commit Rewrite (N × ⌫ + Shortcut / Selection Restore)
            let outcome = self.rewriter.execute(
                command: decision.command,
                snapshotPid: session.snapshot.appPid,
                beforeSelectedText: session.snapshot.beforeSelectedText,
                insertedText: insertedText
            )

            if outcome.executed {
                SidecarLogger.shared.info(
                    "[Session #\(sid)] REWRITTEN -> \(outcome.command.canonicalName) " +
                    "(bs=\(outcome.backspacesSent), restoredSel=\(outcome.restoredSelection))"
                )
                if self.config.enableHudPill, let msg = outcome.hudMessage, !msg.isEmpty {
                    self.hud.show(message: msg, duration: 0.65)
                }
            } else if let reason = outcome.abortReason {
                SidecarLogger.shared.warn("[Session #\(sid)] Rewrite aborted: \(reason)")
            }
        }
    }
}
