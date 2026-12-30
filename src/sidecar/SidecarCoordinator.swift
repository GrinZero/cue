import Cocoa
import CoreGraphics

private final class ActiveSession: @unchecked Sendable {
    let id: UInt64
    let startTime: TimeInterval
    let triggerSource: String
    let snapshot: AXTextSnapshot
    let clipboardSnapshot: PasteboardSnapshot
    var wheelGestureUsed: Bool = false

    init(
        id: UInt64,
        startTime: TimeInterval,
        triggerSource: String,
        snapshot: AXTextSnapshot,
        clipboardSnapshot: PasteboardSnapshot,
        wheelGestureUsed: Bool = false
    ) {
        self.id = id
        self.startTime = startTime
        self.triggerSource = triggerSource
        self.snapshot = snapshot
        self.clipboardSnapshot = clipboardSnapshot
        self.wheelGestureUsed = wheelGestureUsed
    }
}

/// Output of evaluating a `.scrollWheel` event against the Fn / mouse `btn 4` hold gesture state.
struct FnWheelScrollDecision: Equatable, Sendable {
    let consumeEvent: Bool
    /// Positive = open/enlarge reading area, negative = shrink/close reading area, 0 = consume without stepping.
    let steps: Int
    /// True on the first wheel event seen during the current hold gesture.
    let triggeredFirstWheelInHold: Bool
}

/// Output of evaluating `.rightMouseDown` / `.rightMouseUp` for `Fn / btn 4 + right-click` instant magnifier dismiss.
struct FnRightClickCancelDecision: Equatable, Sendable {
    let consumeEvent: Bool
    let shouldCancelMagnifier: Bool
    let triggeredFirstGestureInHold: Bool
}

/// Target surface dismissed by a conditional `ESC` (`keyCode 53`) press.
enum EscapeDismissTarget: Equatable, Sendable {
    case none
    case magnifier
    case panel
}

/// Output of evaluating `ESC` (`keyCode 53`) across magnifier (following or pinned) and expanded UI panels.
struct EscapeCancelDecision: Equatable, Sendable {
    let consumeEvent: Bool
    let target: EscapeDismissTarget

    var shouldCancelMagnifier: Bool { target == .magnifier }
    var shouldDismissPanel: Bool { target == .panel }

    init(consumeEvent: Bool, target: EscapeDismissTarget = .none) {
        self.consumeEvent = consumeEvent
        self.target = target
    }
}

/// Lock-protected snapshot of open Cue UI panels (`MenuBarHubPanel` & standalone floating deck)
/// so `CGEventTap` can synchronously decide conditional `ESC` interception without blocking or deadlocking MainActor.
final class PanelDismissState: @unchecked Sendable {
    enum Target: Equatable, Sendable {
        case none
        case menuBarHub
        case standaloneDeck
    }

    private let lock = NSLock()
    private var hubOpen: Bool = false
    private var expandedDeck: Bool = false

    var isAnyPanelOpen: Bool {
        lock.lock()
        defer { lock.unlock() }
        return hubOpen || expandedDeck
    }

    func setHubOpen(_ open: Bool) {
        lock.lock()
        hubOpen = open
        lock.unlock()
    }

    func setExpandedDeck(_ expanded: Bool) {
        lock.lock()
        expandedDeck = expanded
        lock.unlock()
    }

    /// Synchronously claims and clears the highest-priority open panel so a follow-up `ESC` passes straight
    /// through to underlying apps even while the 120ms close fade-out animation is still finishing.
    func claimDismissTarget() -> Target {
        lock.lock()
        defer { lock.unlock() }
        if hubOpen {
            hubOpen = false
            return .menuBarHub
        }
        if expandedDeck {
            expandedDeck = false
            return .standaloneDeck
        }
        return .none
    }
}

/// Pure, unit-testable state machine for zero-click `Fn` (physical `keyCode 63 / .maskSecondaryFn` OR mouse `btn 4`)
/// + scroll wheel control of the reading magnifier, with Natural/Traditional scroll normalization,
/// trackpad momentum filtering, and synthetic `Tap Enter` suppression after quick `btn 4 + wheel`.
final class FnWheelGestureState: @unchecked Sendable {
    static let continuousPointsPerStep: Double = 28.0
    static let tapEnterSuppressionWindowSec: TimeInterval = 0.35

    private let lock = NSLock()
    private var fnKeyDown = false
    private var fnImplicitFromFlag = false
    private var upButtonDown = false
    private var chordActive = false
    private var wheelUsedDuringHold = false
    private var continuousAccumulator: Double = 0.0
    private var suppressTapEnterUntil: TimeInterval = 0.0
    private var pendingSuppressedReturnKeyUp = false
    private var pendingSuppressedRightMouseUp = false
    private var pendingSuppressedEscapeKeyUp = false
    private var upDownAt: TimeInterval?

    var isHoldActive: Bool {
        lock.lock()
        defer { lock.unlock() }
        return (fnKeyDown || upButtonDown) && !chordActive
    }

    var wasWheelUsedInCurrentHold: Bool {
        lock.lock()
        defer { lock.unlock() }
        return wheelUsedDuringHold
    }

    func setFnKeyDown(_ down: Bool) {
        lock.lock()
        defer { lock.unlock() }
        if down {
            let wasInactive = !fnKeyDown && !upButtonDown
            fnKeyDown = true
            fnImplicitFromFlag = false
            if wasInactive {
                wheelUsedDuringHold = false
                continuousAccumulator = 0.0
            }
        } else {
            fnKeyDown = false
            fnImplicitFromFlag = false
            if !upButtonDown {
                wheelUsedDuringHold = false
                continuousAccumulator = 0.0
            }
        }
    }

    func syncFnFlagIfImplicit(_ hasFnFlag: Bool) {
        lock.lock()
        defer { lock.unlock() }
        if fnImplicitFromFlag && !hasFnFlag {
            fnKeyDown = false
            fnImplicitFromFlag = false
            if !upButtonDown {
                wheelUsedDuringHold = false
                continuousAccumulator = 0.0
            }
        }
    }

    func setUpButtonDown(_ down: Bool, now: TimeInterval, upHoldFnMs: Int) {
        lock.lock()
        defer { lock.unlock() }
        if down {
            if !upButtonDown {
                upButtonDown = true
                upDownAt = now
                if !fnKeyDown {
                    wheelUsedDuringHold = false
                    continuousAccumulator = 0.0
                }
            }
        } else {
            let heldMs = upDownAt.map { max(0.0, (now - $0) * 1000.0) } ?? 0.0
            let hadWheel = wheelUsedDuringHold
            upButtonDown = false
            upDownAt = nil
            if hadWheel && !chordActive && heldMs < Double(upHoldFnMs + 120) {
                suppressTapEnterUntil = now + Self.tapEnterSuppressionWindowSec
                pendingSuppressedReturnKeyUp = false
            }
            if !fnKeyDown {
                wheelUsedDuringHold = false
                continuousAccumulator = 0.0
            }
        }
    }

    func setChordActive(_ active: Bool) {
        lock.lock()
        defer { lock.unlock() }
        chordActive = active
        if active {
            continuousAccumulator = 0.0
        }
    }

    func handleScrollWheel(
        rawDeltaAxis1: Int64,
        rawPointDeltaAxis1: Double,
        isContinuous: Bool,
        isDirectionInvertedFromDevice: Bool,
        isMomentum: Bool,
        hasSecondaryFnFlag: Bool
    ) -> FnWheelScrollDecision {
        lock.lock()
        defer { lock.unlock() }

        // If Fn was only inferred implicitly from a previous scroll event's flag and is now gone, release cleanly.
        if fnImplicitFromFlag && !hasSecondaryFnFlag {
            fnKeyDown = false
            fnImplicitFromFlag = false
            if !upButtonDown {
                wheelUsedDuringHold = false
                continuousAccumulator = 0.0
            }
        }

        let active = (fnKeyDown || upButtonDown || hasSecondaryFnFlag) && !chordActive
        guard active else {
            return FnWheelScrollDecision(consumeEvent: false, steps: 0, triggeredFirstWheelInHold: false)
        }

        if hasSecondaryFnFlag && !fnKeyDown {
            fnKeyDown = true
            fnImplicitFromFlag = true
        }

        let isFirst = !wheelUsedDuringHold
        wheelUsedDuringHold = true

        // Always swallow momentum events while Fn is held so underlying page never scrolls
        // and lens doesn't keep resizing after fingers lift off the trackpad.
        if isMomentum {
            return FnWheelScrollDecision(consumeEvent: true, steps: 0, triggeredFirstWheelInHold: isFirst)
        }

        if isContinuous {
            let physicalPointDelta = isDirectionInvertedFromDevice ? -rawPointDeltaAxis1 : rawPointDeltaAxis1
            guard abs(physicalPointDelta) > 0.01 else {
                return FnWheelScrollDecision(consumeEvent: true, steps: 0, triggeredFirstWheelInHold: isFirst)
            }
            if (continuousAccumulator > 0 && physicalPointDelta < 0) ||
                (continuousAccumulator < 0 && physicalPointDelta > 0) {
                continuousAccumulator = 0.0
            }
            continuousAccumulator += physicalPointDelta
            var steps = 0
            while continuousAccumulator >= Self.continuousPointsPerStep {
                steps += 1
                continuousAccumulator -= Self.continuousPointsPerStep
            }
            while continuousAccumulator <= -Self.continuousPointsPerStep {
                steps -= 1
                continuousAccumulator += Self.continuousPointsPerStep
            }
            steps = max(-3, min(3, steps))
            return FnWheelScrollDecision(consumeEvent: true, steps: steps, triggeredFirstWheelInHold: isFirst)
        } else {
            let physicalDelta = isDirectionInvertedFromDevice ? -rawDeltaAxis1 : rawDeltaAxis1
            guard physicalDelta != 0 else {
                return FnWheelScrollDecision(consumeEvent: true, steps: 0, triggeredFirstWheelInHold: isFirst)
            }
            continuousAccumulator = 0.0
            let steps = Int(max(-3, min(3, physicalDelta)))
            return FnWheelScrollDecision(consumeEvent: true, steps: steps, triggeredFirstWheelInHold: isFirst)
        }
    }

    func shouldSuppressReturnKey(isKeyDown: Bool, now: TimeInterval) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if now > suppressTapEnterUntil {
            pendingSuppressedReturnKeyUp = false
            return false
        }
        if isKeyDown {
            pendingSuppressedReturnKeyUp = true
            return true
        } else if pendingSuppressedReturnKeyUp {
            pendingSuppressedReturnKeyUp = false
            suppressTapEnterUntil = 0.0
            return true
        }
        return false
    }

    func clearReturnSuppression() {
        lock.lock()
        defer { lock.unlock() }
        suppressTapEnterUntil = 0.0
        pendingSuppressedReturnKeyUp = false
    }

    /// Handles `Fn / mouse btn 4 + right-click` instant magnifier dismiss.
    /// Swallows BOTH `.rightMouseDown` and matching `.rightMouseUp` when active so no context menu pops up,
    /// and marks the hold gesture used so releasing `Fn / btn 4` neither starts voice dictation nor leaks Tap Enter.
    func handleRightMouseButton(
        isDown: Bool,
        hasSecondaryFnFlag: Bool,
        isMagnifierEnabled: Bool
    ) -> FnRightClickCancelDecision {
        lock.lock()
        defer { lock.unlock() }

        if fnImplicitFromFlag && !hasSecondaryFnFlag {
            fnKeyDown = false
            fnImplicitFromFlag = false
            if !upButtonDown {
                wheelUsedDuringHold = false
                continuousAccumulator = 0.0
            }
        }

        if isDown {
            let holdActive = (fnKeyDown || upButtonDown || hasSecondaryFnFlag) && !chordActive
            guard isMagnifierEnabled && holdActive else {
                return FnRightClickCancelDecision(
                    consumeEvent: false,
                    shouldCancelMagnifier: false,
                    triggeredFirstGestureInHold: false
                )
            }
            if hasSecondaryFnFlag && !fnKeyDown {
                fnKeyDown = true
                fnImplicitFromFlag = true
            }
            let isFirst = !wheelUsedDuringHold
            wheelUsedDuringHold = true
            pendingSuppressedRightMouseUp = true
            return FnRightClickCancelDecision(
                consumeEvent: true,
                shouldCancelMagnifier: true,
                triggeredFirstGestureInHold: isFirst
            )
        } else {
            if pendingSuppressedRightMouseUp {
                pendingSuppressedRightMouseUp = false
                return FnRightClickCancelDecision(
                    consumeEvent: true,
                    shouldCancelMagnifier: false,
                    triggeredFirstGestureInHold: false
                )
            }
            return FnRightClickCancelDecision(
                consumeEvent: false,
                shouldCancelMagnifier: false,
                triggeredFirstGestureInHold: false
            )
        }
    }

    /// Handles `ESC` (`keyCode 53`) strictly when a Cue surface is active:
    /// 1. Optical magnifier open (following OR pinned) -> immediately dismisses magnifier.
    /// 2. MenuBarHubPanel or standalone floating deck expanded -> cleanly dismisses panel.
    /// 3. Neither open -> passes `keyDown` & `keyUp` through 100% untouched.
    ///
    /// Consumes `keyDown`, any `auto-repeat` while still held, and the paired `keyUp` (even if
    /// modifier flags change before release) so no orphan `keyUp 53` leaks to foreground apps.
    func handleEscapeKey(
        isKeyDown: Bool,
        isAutoRepeat: Bool,
        hasSystemModifiers: Bool = false,
        isMagnifierEnabled: Bool,
        isPanelOpen: Bool = false
    ) -> EscapeCancelDecision {
        lock.lock()
        defer { lock.unlock() }

        if isKeyDown {
            if isAutoRepeat && pendingSuppressedEscapeKeyUp {
                return EscapeCancelDecision(consumeEvent: true, target: .none)
            }
            if hasSystemModifiers {
                if !isAutoRepeat {
                    pendingSuppressedEscapeKeyUp = false
                }
                return EscapeCancelDecision(consumeEvent: false, target: .none)
            }
            if isMagnifierEnabled {
                pendingSuppressedEscapeKeyUp = true
                return EscapeCancelDecision(consumeEvent: true, target: .magnifier)
            }
            if isPanelOpen {
                pendingSuppressedEscapeKeyUp = true
                return EscapeCancelDecision(consumeEvent: true, target: .panel)
            }
            if !isAutoRepeat {
                pendingSuppressedEscapeKeyUp = false
            }
            return EscapeCancelDecision(consumeEvent: false, target: .none)
        } else {
            if pendingSuppressedEscapeKeyUp {
                pendingSuppressedEscapeKeyUp = false
                return EscapeCancelDecision(consumeEvent: true, target: .none)
            }
            return EscapeCancelDecision(consumeEvent: false, target: .none)
        }
    }

    func resetAll() {
        lock.lock()
        defer { lock.unlock() }
        fnKeyDown = false
        fnImplicitFromFlag = false
        upButtonDown = false
        chordActive = false
        wheelUsedDuringHold = false
        continuousAccumulator = 0.0
        suppressTapEnterUntil = 0.0
        pendingSuppressedReturnKeyUp = false
        pendingSuppressedRightMouseUp = false
        pendingSuppressedEscapeKeyUp = false
        upDownAt = nil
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

/// Magic `eventSourceUserData` tag attached to Cue's own synthetic `Fn` (`keyCode 63`) events.
/// WeType 3.0.5 only bypasses its own `"WTYPE..."` replay tag, so WeType accepts Cue's synthetic
/// `Fn` events normally while Cue's own `CGEventTap` skips self-echo without double-triggering `fnState`.
let cueSyntheticFnEventTag: Int64 = 0x4355_455F_5359_4E54 // "CUE_SYNT"

/// Injectable key-synthesis sink for the built-in ERGO M575 3×2 side-button engine.
protocol MouseButtonActionSink: AnyObject, Sendable {
    func postKeyTap(keyCode: CGKeyCode, preserveModifiers: Bool, isFunctionKey: Bool, isAutorepeat: Bool)
    func postFnState(down isDown: Bool)
}

/// Production macOS HID key-synthesis sink (mirrors proven `m575-voice-helper` / `VoiceMouse --legacy-fn` behavior).
final class SystemMouseButtonActionSink: MouseButtonActionSink, @unchecked Sendable {
    private let eventSource = CGEventSource(stateID: .hidSystemState)
    private let keyCodeFunction: CGKeyCode = 63

    private func currentUserModifiers() -> CGEventFlags {
        let raw = CGEventSource.flagsState(.combinedSessionState)
        return raw.intersection([.maskShift, .maskControl, .maskAlternate, .maskCommand])
    }

    func postKeyTap(keyCode: CGKeyCode, preserveModifiers: Bool, isFunctionKey: Bool, isAutorepeat: Bool) {
        guard let down = CGEvent(keyboardEventSource: eventSource, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: eventSource, virtualKey: keyCode, keyDown: false) else {
            return
        }
        var flags: CGEventFlags = preserveModifiers ? currentUserModifiers() : []
        if isFunctionKey {
            flags.insert(.maskSecondaryFn)
        }
        down.flags = flags
        up.flags = flags
        if isAutorepeat {
            down.setIntegerValueField(.keyboardEventAutorepeat, value: 1)
        }
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    func postFnState(down isDown: Bool) {
        guard let ev = CGEvent(keyboardEventSource: eventSource, virtualKey: keyCodeFunction, keyDown: isDown) else {
            return
        }
        var flags = currentUserModifiers()
        if isDown {
            flags.insert(.maskSecondaryFn)
        } else {
            flags.remove(.maskSecondaryFn)
        }
        ev.flags = flags
        ev.setIntegerValueField(.eventSourceUserData, value: cueSyntheticFnEventTag)
        ev.post(tap: .cghidEventTap)
    }
}

/// Built-in ERGO M575 3×2 side-button synthesis engine for standalone `Cue.app`.
/// - ▲ (`btn 4`): Tap -> Return (36), Hold >= `upHoldFnMs` -> Fn DOWN/UP (63) for WeType + Cue voice commands
/// - ▼ (`btn 3`): Tap -> Delete (51), Hold >= `downHoldDeleteMs` -> Fast Delete repeat (`deleteRepeatMs`)
/// - ▲ + ▼ Chord: Tap -> F1 (122), Hold >= `chordHoldEscMs` -> ESC (53)
/// - Integrates cleanly with `btn 4 + wheel/right-click` magnifier gestures so zero stray Fn or Enter leaks.
/// - Middle button (`buttonNumber == 2`) NEVER enters this controller.
final class MouseSideButtonController: @unchecked Sendable {
    private static let keyCodeReturn: CGKeyCode = 36
    private static let keyCodeDelete: CGKeyCode = 51
    private static let keyCodeEscape: CGKeyCode = 53
    private static let keyCodeF1: CGKeyCode = 122

    private let lock = NSLock()
    private let timerQueue: DispatchQueue
    private let actionSink: MouseButtonActionSink
    private let configProvider: () -> MouseButtonConfig

    var onFnHoldStarted: (() -> Void)?
    var onFnHoldEnded: ((_ cancelledByGesture: Bool) -> Void)?

    private var isUpPressed = false
    private var isDownPressed = false
    private var fnIsActive = false
    private var deleteRepeatActive = false
    private var chordActive = false
    private var chordActionFired = false
    private var gestureConsumedHold = false
    private var cycleGeneration: UInt64 = 0

    private var upHoldTimer: DispatchSourceTimer?
    private var downHoldTimer: DispatchSourceTimer?
    private var deleteRepeatTimer: DispatchSourceTimer?
    private var chordHoldTimer: DispatchSourceTimer?

    init(
        actionSink: MouseButtonActionSink = SystemMouseButtonActionSink(),
        timerQueue: DispatchQueue = .main,
        configProvider: @escaping () -> MouseButtonConfig
    ) {
        self.actionSink = actionSink
        self.timerQueue = timerQueue
        self.configProvider = configProvider
    }

    var isAnyButtonPressed: Bool {
        lock.lock()
        defer { lock.unlock() }
        return isUpPressed || isDownPressed
    }

    var isFnHoldActive: Bool {
        lock.lock()
        defer { lock.unlock() }
        return fnIsActive
    }

    func handleMouseDown(isUpButton: Bool) {
        let cfg = configProvider()
        var startChord = false
        var armUpDelayMs: Int?
        var armDownDelayMs: Int?
        var gen: UInt64 = 0

        lock.lock()
        if isUpButton {
            guard !isUpPressed else {
                lock.unlock()
                return
            }
            isUpPressed = true
            if !isDownPressed {
                gestureConsumedHold = false
            }
            if isDownPressed && !deleteRepeatActive && !fnIsActive && !chordActive {
                enterChordLocked()
                startChord = true
                gen = cycleGeneration
            } else if !chordActive {
                cancelUpTimerLocked()
                armUpDelayMs = max(80, cfg.upHoldFnMs)
                gen = cycleGeneration
            }
        } else {
            guard !isDownPressed else {
                lock.unlock()
                return
            }
            isDownPressed = true
            if isUpPressed && !fnIsActive && !deleteRepeatActive && !chordActive {
                enterChordLocked()
                startChord = true
                gen = cycleGeneration
            } else if !chordActive && !fnIsActive {
                cancelDownTimersLocked()
                armDownDelayMs = max(100, cfg.downHoldDeleteMs)
                gen = cycleGeneration
            }
        }

        if startChord {
            scheduleChordTimerLocked(delayMs: max(120, cfg.chordHoldEscMs), expectedGen: gen)
        } else if let ms = armUpDelayMs {
            scheduleUpHoldTimerLocked(delayMs: ms, expectedGen: gen)
        } else if let ms = armDownDelayMs {
            scheduleDownHoldTimerLocked(delayMs: ms, repeatMs: max(25, cfg.deleteRepeatMs), expectedGen: gen)
        }
        lock.unlock()
    }

    func handleMouseUp(isUpButton: Bool) {
        enum ReleaseAction {
            case none
            case tapReturn
            case tapDelete
            case tapF1
            case releaseFn
        }

        var action: ReleaseAction = .none

        lock.lock()
        if isUpButton {
            guard isUpPressed else {
                lock.unlock()
                return
            }
            isUpPressed = false
            cancelUpTimerLocked()

            if chordActive {
                cancelChordTimerLocked()
                if !chordActionFired {
                    chordActionFired = true
                    action = .tapF1
                }
            } else if fnIsActive {
                fnIsActive = false
                action = .releaseFn
            } else if !gestureConsumedHold {
                action = .tapReturn
            }

            if !isUpPressed && !isDownPressed {
                chordActive = false
                chordActionFired = false
                gestureConsumedHold = false
            }
        } else {
            guard isDownPressed else {
                lock.unlock()
                return
            }
            isDownPressed = false
            let wasRepeating = deleteRepeatActive
            cancelDownTimersLocked()

            if chordActive {
                cancelChordTimerLocked()
                if !chordActionFired {
                    chordActionFired = true
                    action = .tapF1
                }
            } else if wasRepeating {
                action = .none
            } else if !fnIsActive {
                action = .tapDelete
            }

            if !isUpPressed && !isDownPressed {
                chordActive = false
                chordActionFired = false
                gestureConsumedHold = false
            }
        }
        lock.unlock()

        switch action {
        case .none:
            break
        case .tapReturn:
            actionSink.postKeyTap(keyCode: Self.keyCodeReturn, preserveModifiers: true, isFunctionKey: false, isAutorepeat: false)
        case .tapDelete:
            actionSink.postKeyTap(keyCode: Self.keyCodeDelete, preserveModifiers: true, isFunctionKey: false, isAutorepeat: false)
        case .tapF1:
            actionSink.postKeyTap(keyCode: Self.keyCodeF1, preserveModifiers: true, isFunctionKey: true, isAutorepeat: false)
        case .releaseFn:
            actionSink.postFnState(down: false)
            onFnHoldEnded?(false)
        }
    }

    /// Cancels a pending `btn 4 -> Fn` hold (or releases an active synthetic `Fn`) when the user pivots
    /// into a `btn 4 + scrollWheel` or `btn 4 + rightClick` magnifier gesture, and suppresses Tap Enter on release.
    func cancelActiveHoldForGesture() {
        var shouldReleaseFn = false
        lock.lock()
        if isUpPressed {
            gestureConsumedHold = true
            cancelUpTimerLocked()
            if fnIsActive {
                fnIsActive = false
                shouldReleaseFn = true
            }
        }
        lock.unlock()

        if shouldReleaseFn {
            actionSink.postFnState(down: false)
            onFnHoldEnded?(true)
        }
    }

    func resetAll(reason: String) {
        var shouldReleaseFn = false
        lock.lock()
        cycleGeneration &+= 1
        cancelUpTimerLocked()
        cancelDownTimersLocked()
        cancelChordTimerLocked()
        if fnIsActive {
            fnIsActive = false
            shouldReleaseFn = true
        }
        isUpPressed = false
        isDownPressed = false
        chordActive = false
        chordActionFired = false
        gestureConsumedHold = false
        lock.unlock()

        if shouldReleaseFn {
            actionSink.postFnState(down: false)
            onFnHoldEnded?(true)
            SidecarLogger.shared.warn("Released active synthetic Fn on MouseSideButtonController reset (\(reason))")
        }
    }

    // MARK: - Private Timers (must be called under `lock`)

    private func enterChordLocked() {
        cancelUpTimerLocked()
        cancelDownTimersLocked()
        cancelChordTimerLocked()
        chordActive = true
        chordActionFired = false
    }

    private func cancelUpTimerLocked() {
        upHoldTimer?.cancel()
        upHoldTimer = nil
    }

    private func cancelDownTimersLocked() {
        downHoldTimer?.cancel()
        downHoldTimer = nil
        deleteRepeatTimer?.cancel()
        deleteRepeatTimer = nil
        deleteRepeatActive = false
    }

    private func cancelChordTimerLocked() {
        chordHoldTimer?.cancel()
        chordHoldTimer = nil
    }

    private func scheduleUpHoldTimerLocked(delayMs: Int, expectedGen: UInt64) {
        cancelUpTimerLocked()
        let timer = DispatchSource.makeTimerSource(queue: timerQueue)
        timer.schedule(deadline: .now() + .milliseconds(delayMs))
        timer.setEventHandler { [weak self] in
            guard let self = self else { return }
            var shouldFireFn = false
            self.lock.lock()
            self.upHoldTimer = nil
            if self.cycleGeneration == expectedGen
                && self.isUpPressed
                && !self.isDownPressed
                && !self.chordActive
                && !self.gestureConsumedHold
                && !self.fnIsActive {
                self.fnIsActive = true
                shouldFireFn = true
            }
            self.lock.unlock()

            if shouldFireFn {
                self.onFnHoldStarted?()
                self.actionSink.postFnState(down: true)
            }
        }
        upHoldTimer = timer
        timer.resume()
    }

    private func scheduleDownHoldTimerLocked(delayMs: Int, repeatMs: Int, expectedGen: UInt64) {
        cancelDownTimersLocked()
        let timer = DispatchSource.makeTimerSource(queue: timerQueue)
        timer.schedule(deadline: .now() + .milliseconds(delayMs))
        timer.setEventHandler { [weak self] in
            guard let self = self else { return }
            var shouldStart = false
            self.lock.lock()
            self.downHoldTimer = nil
            if self.cycleGeneration == expectedGen
                && self.isDownPressed
                && !self.isUpPressed
                && !self.chordActive {
                self.deleteRepeatActive = true
                shouldStart = true
                let rep = DispatchSource.makeTimerSource(queue: self.timerQueue)
                rep.schedule(deadline: .now() + .milliseconds(repeatMs), repeating: .milliseconds(repeatMs))
                rep.setEventHandler { [weak self] in
                    guard let self = self else { return }
                    self.lock.lock()
                    let active = (self.cycleGeneration == expectedGen) && self.isDownPressed && self.deleteRepeatActive
                    self.lock.unlock()
                    if active {
                        self.actionSink.postKeyTap(keyCode: Self.keyCodeDelete, preserveModifiers: true, isFunctionKey: false, isAutorepeat: true)
                    }
                }
                self.deleteRepeatTimer = rep
                rep.resume()
            }
            self.lock.unlock()

            if shouldStart {
                self.actionSink.postKeyTap(keyCode: Self.keyCodeDelete, preserveModifiers: true, isFunctionKey: false, isAutorepeat: false)
            }
        }
        downHoldTimer = timer
        timer.resume()
    }

    private func scheduleChordTimerLocked(delayMs: Int, expectedGen: UInt64) {
        cancelChordTimerLocked()
        let timer = DispatchSource.makeTimerSource(queue: timerQueue)
        timer.schedule(deadline: .now() + .milliseconds(delayMs))
        timer.setEventHandler { [weak self] in
            guard let self = self else { return }
            var shouldFireEsc = false
            self.lock.lock()
            self.chordHoldTimer = nil
            if self.cycleGeneration == expectedGen
                && self.chordActive
                && !self.chordActionFired
                && self.isUpPressed
                && self.isDownPressed {
                self.chordActionFired = true
                shouldFireEsc = true
            }
            self.lock.unlock()

            if shouldFireEsc {
                self.actionSink.postKeyTap(keyCode: Self.keyCodeEscape, preserveModifiers: true, isFunctionKey: false, isAutorepeat: false)
            }
        }
        chordHoldTimer = timer
        timer.resume()
    }
}

/// Coordinates the full Dual-Signal (Mouse btn 3/4 + Fn keyCode 63) observation & built-in 3×2 synthesis,
/// neural classification, preview/live execution, and real-time telemetry streaming to the NSH Workbench.
final class SidecarCoordinator: @unchecked Sendable {
    /// Event types subscribed by Cue's `CGEventTap`.
    /// CRITICAL (WeType 3.0.5 coexistence): MUST NOT include `.flagsChanged` (`1 << 12 = 0x1000`)!
    /// WeType's `ShortcutKeyMonitor.checkForFlagsChangedCompetitors` scans `CGGetEventTapList()` for any
    /// non-WeType EventTap containing `.flagsChanged` and triggers competitor priority wars & conflict UI.
    static let eventTapEventTypes: [CGEventType] = [
        .keyDown,
        .keyUp,
        .leftMouseDown,
        .leftMouseUp,
        .mouseMoved,
        .leftMouseDragged,
        .rightMouseDragged,
        .otherMouseDragged,
        .rightMouseDown,
        .rightMouseUp,
        .otherMouseDown,
        .otherMouseUp,
        .scrollWheel,
    ]

    static let eventTapMask: CGEventMask = eventTapEventTypes.reduce(0) { acc, eventType in
        acc | (CGEventMask(1) << CGEventMask(eventType.rawValue))
    }

    private let configLock = NSLock()
    private var config: SidecarConfig
    private let configPath: String

    let model: PhonemeNeuralNet?
    let modelMetadata: ModelMetadataInfo
    let modelError: String?
    private let l1Client: L1DecisionClient
    private let rightPathASR: RightPathASRControlling
    private let clipboard: PasteboardControlling
    private let rewriter: PostCommitRewriter
    private let hud: HudOverlayController
    let contextProfileStore: LazyProfileStore
    let contextVisualEye: VisualContextEye
    let contextRouter: ContextVoiceRouter
    let ghostTransformController: GhostTransformController
    private let isExternalMouseDaemonActiveProvider: () -> Bool
    private let hidFnFlagProvider: () -> Bool
    private lazy var mouseButtonController = MouseSideButtonController(
        actionSink: mouseActionSink,
        configProvider: { [weak self] in self?.currentConfig().mouse ?? MouseButtonConfig() }
    )
    private let mouseActionSink: MouseButtonActionSink
    private var owningSideButtonCycle = false
    private var flagsGlobalMonitor: Any?

    private let sessionLock = NSLock()
    private let workQueue = DispatchQueue(label: "io.pocketlake.cue.sidecar.worker", qos: .userInteractive)
    private let prewarmQueue = DispatchQueue(label: "io.pocketlake.cue.sidecar.axprewarm", qos: .utility)

    private var activeSessions: [UInt64: ActiveSession] = [:]
    private let wheelGestureState = FnWheelGestureState()
    private lazy var fnState = FnSessionWatchdogState(
        maxHoldSeconds: TimeInterval(currentConfig().maxFnHoldSec),
        onImmediateStopAudio: { [weak self] sid in
            self?.rightPathASR.stopAudioCaptureImmediately(sessionId: sid)
        },
        onCancelAllAudio: { [weak self] in
            self?.clearActiveSessions()
            self?.rightPathASR.cancelAllSessions()
        }
    )

    // Telemetry & History state
    private let telemetryLock = NSLock()
    private var keyState = KeyTelemetryState()
    private var upDownAt: TimeInterval?
    private var downDownAt: TimeInterval?
    private var fnDownAt: TimeInterval?
    private var upHoldSessionTimer: DispatchSourceTimer?
    private var keyTickerTimer: DispatchSourceTimer?
    private var sessionsHistory: [SessionRecord] = []
    private var grayZoneEntries: [GrayZoneEntry] = []

    // Real-time event hooks for WorkbenchServer WebSocket broadcast & Boundless UI
    var onKeyStateChanged: ((KeyTelemetryState) -> Void)?
    var onSessionRecorded: ((SessionRecord) -> Void)?
    var onGrayZoneRecorded: ((GrayZoneEntry) -> Void)?
    var onConfigChanged: ((SidecarConfig) -> Void)?
    /// Optional in-app magnifier intent handler (returns human-readable result message).
    var onMagnifierIntent: ((MagnifierVoiceIntent) -> String)?
    /// Optional zero-click `Fn` (or mouse `btn 4`) + scroll wheel handler (`steps > 0` open/enlarge, `steps < 0` shrink/close).
    var onFnScrollWheel: ((Int) -> Void)?
    /// Optional single-hand `Fn` (or mouse `btn 4`) + `⌥ Option` + scroll wheel handler (`steps > 0` zoom in, `steps < 0` zoom out).
    var onFnOptionScrollWheel: ((Int) -> Void)?
    /// Lock-free / fast check whether the screen magnification feature master switch is enabled.
    var isMagnifierFeatureEnabledProvider: (() -> Bool)?
    /// Lock-free / fast check whether the optical magnifier is currently open (used by `CGEventTap` for conditional ESC & Fn+right-click cancel).
    var isMagnifierEnabledProvider: (() -> Bool)?
    /// Immediate magnifier dismiss callback invoked from `CGEventTap` (`"esc"` or `"fn_right_click"`).
    var onQuickCancelMagnifier: ((String) -> Void)?
    /// Thread-safe check whether `MenuBarHubPanel` or standalone floating deck is currently expanded.
    var isDismissiblePanelOpenProvider: (() -> Bool)?
    /// Immediate UI panel dismiss callback invoked from `CGEventTap` (`"esc"`).
    var onQuickDismissPanel: ((String) -> Void)?
    /// High-frequency Quartz pointer location callback (`CGEvent.location`, top-left origin) while magnifier is open.
    var onCursorQuartzLocation: ((CGPoint) -> Void)?
    /// Ultra-lightweight interaction wake callback (clicks, plain scroll, typing while magnifier is open).
    var onUserInteractionWhileMagnifierOpen: ((CGPoint?) -> Void)?
    /// Notifies Boundless UI about live Fn listening state & transient intent pulse.
    var onVoiceActivityChanged: ((Bool, String?) -> Void)?

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var workspaceObserver: NSObjectProtocol?

    var isEventTapActive: Bool {
        guard let tap = eventTap else { return false }
        return CGEvent.tapIsEnabled(tap: tap)
    }

    var ghostPillWindowID: CGWindowID {
        ghostTransformController.windowID
    }

    init(
        config: SidecarConfig,
        model: PhonemeNeuralNet?,
        modelPath: String = "",
        modelByteCount: Int? = nil,
        modelError: String? = nil,
        configPath: String = SidecarConfig.defaultPath,
        rightPathASR: RightPathASRControlling = RightPathASR(),
        enforceL1Disabled: Bool = false,
        mouseActionSink: MouseButtonActionSink = SystemMouseButtonActionSink(),
        isExternalMouseDaemonActiveProvider: @escaping () -> Bool = { HardwareProbe.probeLegacyDaemon().running },
        hidFnFlagProvider: @escaping () -> Bool = { CGEventSource.flagsState(.hidSystemState).contains(.maskSecondaryFn) }
    ) {
        var effectiveConfig = config
        if enforceL1Disabled {
            effectiveConfig.l1Decision.enabled = false
        }
        self.config = effectiveConfig
        self.configPath = configPath
        self.model = model
        self.modelError = modelError
        let fileSize = modelByteCount
            ?? ((try? FileManager.default.attributesOfItem(atPath: modelPath)[.size] as? Int) ?? 0)
        if let model = model {
            self.modelMetadata = ModelMetadataInfo(
                ready: true,
                format: "VCM1-INT8",
                filePath: modelPath,
                fileSizeBytes: fileSize,
                vocabSize: model.vocabSize,
                dModel: model.dModel,
                numCommands: model.numCommands,
                crcVerified: true
            )
        } else {
            self.modelMetadata = ModelMetadataInfo(
                ready: false,
                format: "VCM1-INT8",
                filePath: modelPath,
                fileSizeBytes: fileSize,
                vocabSize: 0,
                dModel: 0,
                numCommands: 0,
                crcVerified: false
            )
        }
        self.l1Client = L1DecisionClient(config: effectiveConfig.l1Decision)
        self.rightPathASR = rightPathASR
        let pasteboard = SystemPasteboardController()
        self.clipboard = pasteboard
        self.rewriter = PostCommitRewriter(
            pasteboard: pasteboard,
            backspaceDelayMs: effectiveConfig.backspaceDelayMs,
            postBackspaceSettleMs: effectiveConfig.postBackspaceSettleMs
        )
        self.hud = HudOverlayController()
        let derivedProfilesDir = ((configPath as NSString).deletingLastPathComponent as NSString)
            .appendingPathComponent("profiles")
        self.contextProfileStore = LazyProfileStore(profilesDirectory: derivedProfilesDir)
        self.contextVisualEye = VisualContextEye()
        self.contextRouter = ContextVoiceRouter()
        self.ghostTransformController = GhostTransformController()
        self.mouseActionSink = mouseActionSink
        self.isExternalMouseDaemonActiveProvider = isExternalMouseDaemonActiveProvider
        self.hidFnFlagProvider = hidFnFlagProvider
        self.grayZoneEntries = Self.loadGrayZoneLog()

        self.contextVisualEye.onSlashCommandsObserved = { [weak self] subCtx, observations in
            guard let self = self else { return }
            let key = LazyProfileStore.contextKey(bundleId: subCtx.bundleId, subContext: subCtx.profileSubContextTag)
            _ = self.contextProfileStore.mergeObservedCommands(
                contextKey: key,
                appBundleId: subCtx.bundleId,
                appName: subCtx.appName,
                subContext: subCtx.profileSubContextTag,
                surfaceType: subCtx.surfaceType,
                observations: observations
            )
        }

        self.mouseButtonController.onFnHoldStarted = { [weak self] in
            guard let self = self else { return }
            self.updateFnKeyTelemetry(isDown: true)
            guard !self.wheelGestureState.wasWheelUsedInCurrentHold else { return }
            if let newId = self.fnState.handleFnDown() {
                SidecarLogger.shared.info(
                    "[Session #\(newId)] Synthesized Mouse ▲ hold (>=\(self.currentConfig().mouse.upHoldFnMs)ms) -> Fn DOWN"
                )
                self.onSessionDown(sessionId: newId, triggerSource: "mouse_up_hold")
            }
        }
        self.mouseButtonController.onFnHoldEnded = { [weak self] cancelledByGesture in
            guard let self = self else { return }
            self.updateFnKeyTelemetry(isDown: false)
            if let endedId = self.fnState.handleFnUp() {
                SidecarLogger.shared.info(
                    "[Session #\(endedId)] Synthesized Mouse ▲ UP -> Fn UP (gestureCancelled=\(cancelledByGesture))"
                )
                self.onSessionUp(sessionId: endedId, wheelGestureUsedHint: cancelledByGesture)
            }
        }
    }

    // MARK: - Live Config Access & Persistence

    func currentConfig() -> SidecarConfig {
        configLock.lock()
        defer { configLock.unlock() }
        return config
    }

    @discardableResult
    func updateConfig(_ next: SidecarConfig, persist: Bool = true) -> SidecarConfig {
        var sanitized = next
        sanitized.sanitize()
        configLock.lock()
        self.config = sanitized
        configLock.unlock()

        l1Client.updateConfig(sanitized.l1Decision)
        if eventTap != nil {
            contextVisualEye.setEnabled(sanitized.enableContextCommandRouter)
        }
        if !sanitized.enableContextCommandRouter {
            ghostTransformController.dismissActive(animated: false)
        }
        if persist {
            sanitized.save(to: configPath)
        }
        onConfigChanged?(sanitized)
        return sanitized
    }

    // MARK: - Workbench State Snapshots & Playground

    func currentKeyState() -> KeyTelemetryState {
        telemetryLock.lock()
        defer { telemetryLock.unlock() }
        return keyState
    }

    func recentSessions() -> [SessionRecord] {
        telemetryLock.lock()
        defer { telemetryLock.unlock() }
        return sessionsHistory
    }

    func clearSessions() {
        telemetryLock.lock()
        sessionsHistory.removeAll()
        telemetryLock.unlock()
    }

    func grayZoneLog() -> [GrayZoneEntry] {
        telemetryLock.lock()
        defer { telemetryLock.unlock() }
        return grayZoneEntries
    }

    func appendTrainingCandidate(id: String, text: String, targetCommand: String) -> Bool {
        let entry: [String: Any] = [
            "timestampMs": Int64(Date().timeIntervalSince1970 * 1000),
            "text": text,
            "targetCommand": targetCommand,
            "source": "workbench_grayzone",
        ]
        guard let jsonData = try? JSONSerialization.data(withJSONObject: entry),
              var line = String(data: jsonData, encoding: .utf8) else {
            return false
        }
        line += "\n"
        let url = URL(fileURLWithPath: SidecarConfig.trainingCandidatesPath)
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: url.path) {
                let handle = try FileHandle(forWritingTo: url)
                try handle.seekToEnd()
                if let d = line.data(using: .utf8) {
                    try handle.write(contentsOf: d)
                }
                try handle.close()
            } else {
                try line.write(to: url, atomically: true, encoding: .utf8)
            }

            telemetryLock.lock()
            for idx in grayZoneEntries.indices where grayZoneEntries[idx].id == id {
                grayZoneEntries[idx].addedToDataset = true
            }
            let copy = grayZoneEntries
            telemetryLock.unlock()
            Self.saveGrayZoneLog(copy)
            return true
        } catch {
            SidecarLogger.shared.error("Failed to append training candidate: \(error.localizedDescription)")
            return false
        }
    }

    func buildHealthSnapshot(port: Int) -> HealthSnapshot {
        let cfg = currentConfig()
        let devices = HardwareProbe.connectedMouseDevices()
        let wetype = HardwareProbe.probeWeType()
        let legacy = HardwareProbe.probeLegacyDaemon()
        return HealthSnapshot(
            timestampMs: Int64(Date().timeIntervalSince1970 * 1000),
            sidecarPid: Int(getpid()),
            port: port,
            accessibilityGranted: AXIsProcessTrusted(),
            eventTapActive: isEventTapActive,
            weTypeInstalled: wetype.installed,
            weTypeRunning: wetype.running,
            weTypeOverlayVisible: AXHelper.isWeTypeOverlayVisible(),
            model: modelMetadata,
            devices: devices,
            m575Online: devices.contains { $0.isM575 },
            legacyDaemonPid: legacy.pid,
            legacyDaemonRunning: legacy.running,
            copilotEnabled: cfg.copilotEnabled,
            executionMode: cfg.executionMode
        )
    }

    func buildFullState(port: Int) -> WorkbenchStateSnapshot {
        let cmds = VoiceCommand.allCases
            .filter { $0 != .passDictation }
            .map { cmd in
                CommandDefinitionInfo(
                    id: cmd.rawValue,
                    canonicalName: cmd.canonicalName,
                    displayName: cmd.displayName,
                    shortcut: cmd.shortcutDisplay,
                    sampleTriggers: cmd.sampleTriggers,
                    defaultHighRisk: cmd.defaultHighRisk,
                    isGlobalWithoutTextField: cmd.isGlobalWithoutTextField
                )
            }
        return WorkbenchStateSnapshot(
            health: buildHealthSnapshot(port: port),
            config: currentConfig(),
            keyState: currentKeyState(),
            sessions: recentSessions(),
            grayZoneLog: grayZoneLog(),
            commands: cmds
        )
    }

    /// Real on-device Swift `PhonemeNeuralNet` inference for the Instant Playground!
    func predictPlayground(
        text: String,
        durationMs: Double = 650,
        hadSelection: Bool = false,
        inTextField: Bool = true
    ) -> PlaygroundResult {
        let cfg = currentConfig()
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

        // Layer 0.5: Extended deterministic local system/window/editing intents
        if let sysMatch = SystemVoiceIntentMatcher.match(trimmed) {
            let phonemes = model?.tokenizer.textToPhonemeSymbols(trimmed) ?? []
            let packEnabled = cfg.isPackEnabled(sysMatch.intent.pack)
            let globalBlocked = (!inTextField && !sysMatch.intent.isGlobalWithoutTextField)
            let rejection: String? = !packEnabled
                ? "pack_disabled:\(sysMatch.intent.pack.rawValue)"
                : (globalBlocked ? "requires_text_field" : nil)
            let wouldExec = packEnabled && !globalBlocked
            let topItem = ClassProbabilityItem(
                id: 100 + (SystemVoiceIntent.allCases.firstIndex(of: sysMatch.intent) ?? 0),
                canonicalName: sysMatch.intent.canonicalName,
                displayName: sysMatch.intent.displayName,
                shortcut: sysMatch.intent.shortcutDisplay,
                prob: sysMatch.confidence
            )
            return PlaygroundResult(
                text: trimmed,
                phonemes: phonemes,
                decisionCommand: wouldExec ? sysMatch.intent.canonicalName : VoiceCommand.passDictation.canonicalName,
                decisionLabel: wouldExec ? sysMatch.intent.displayName : VoiceCommand.passDictation.displayName,
                decisionShortcut: wouldExec ? sysMatch.intent.shortcutDisplay : VoiceCommand.passDictation.shortcutDisplay,
                rawTopCommand: sysMatch.intent.canonicalName,
                rawTopLabel: sysMatch.intent.displayName,
                rawTopProb: sysMatch.confidence,
                passProb: 1.0 - sysMatch.confidence,
                marginOverPass: sysMatch.confidence - (1.0 - sysMatch.confidence),
                thresholdUsed: cfg.confidenceThreshold,
                probabilities: [topItem],
                top3: [topItem],
                latencyMs: 0.12,
                guardrailRejection: rejection,
                ruleDisabled: !packEnabled,
                wouldExecute: wouldExec
            )
        }

        guard let model = model else {
            return PlaygroundResult(
                text: trimmed,
                phonemes: [],
                decisionCommand: VoiceCommand.passDictation.canonicalName,
                decisionLabel: VoiceCommand.passDictation.displayName,
                decisionShortcut: VoiceCommand.passDictation.shortcutDisplay,
                rawTopCommand: VoiceCommand.passDictation.canonicalName,
                rawTopLabel: VoiceCommand.passDictation.displayName,
                rawTopProb: 1.0,
                passProb: 1.0,
                marginOverPass: 0.0,
                thresholdUsed: cfg.confidenceThreshold,
                probabilities: [],
                top3: [],
                latencyMs: 0.0,
                guardrailRejection: "model_unavailable",
                ruleDisabled: false,
                wouldExecute: false
            )
        }
        let phonemes = model.tokenizer.textToPhonemeSymbols(trimmed)
        let rawDecision = model.predict(
            text: trimmed,
            durationMs: durationMs,
            hadSelection: hadSelection,
            inTextField: inTextField,
            confidenceThreshold: 0.0, // evaluate per-command threshold below
            marginOverPassThreshold: 0.0
        )

        let rawCmd = rawDecision.rawTopCommand
        let rule = cfg.rule(for: rawCmd)
        let thresholdUsed = (rawCmd == .passDictation) ? cfg.confidenceThreshold : rule.confidenceThreshold
        let margin = rawDecision.rawTopProb - rawDecision.passProb

        let guardrail = rawCmd == .passDictation ? nil : CommandGuardrail.rejectionReason(for: trimmed, candidate: rawCmd)
        let packEnabled = rawCmd == .passDictation || cfg.isPackEnabled(rawCmd.voicePack)
        var finalCmd: VoiceCommand = .passDictation
        var ruleDisabled = false
        if rawCmd != .passDictation {
            if !rule.enabled || !packEnabled {
                ruleDisabled = true
            } else if rawDecision.rawTopProb >= thresholdUsed &&
                      margin >= cfg.marginOverPassThreshold &&
                      guardrail == nil {
                finalCmd = rawCmd
            }
        }

        let probs = Self.buildProbabilityItems(rawDecision.probabilities)
        let top3 = Array(probs.sorted { $0.prob > $1.prob }.prefix(3))

        return PlaygroundResult(
            text: trimmed,
            phonemes: phonemes,
            decisionCommand: finalCmd.canonicalName,
            decisionLabel: finalCmd.displayName,
            decisionShortcut: finalCmd.shortcutDisplay,
            rawTopCommand: rawCmd.canonicalName,
            rawTopLabel: rawCmd.displayName,
            rawTopProb: rawDecision.rawTopProb,
            passProb: rawDecision.passProb,
            marginOverPass: margin,
            thresholdUsed: thresholdUsed,
            probabilities: probs,
            top3: top3,
            latencyMs: rawDecision.latencyMs,
            guardrailRejection: guardrail,
            ruleDisabled: ruleDisabled,
            wouldExecute: finalCmd != .passDictation
        )
    }

    func requestRightPathPermissions() {
        rightPathASR.requestPermissionsIfNeeded()
    }

    // MARK: - Event Tap Lifecycle

    func start() -> Bool {
        if eventTap != nil { return true }

        // Install `.defaultTap` CGEventTap WITHOUT `.flagsChanged` (`0x1000`) so WeType 3.0.5's
        // `ShortcutKeyMonitor.checkForFlagsChangedCompetitors` NEVER flags Cue as a competitor.
        // Physical Fn modifier edges are observed passively via `NSEvent.addGlobalMonitorForEvents(.flagsChanged)`
        // (which does NOT register a CGEventTap in `CGGetEventTapList`) plus `CGEventSource.flagsState(.hidSystemState)`.
        // Middle button (`buttonNumber == 2`) is passed through immediately on line 1 with zero work!
        let mask = Self.eventTapMask
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()

        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            // IRON RULE: Middle mouse button (buttonNumber == 2) MUST pass through immediately untouched!
            if type == .otherMouseDown || type == .otherMouseUp || type == .otherMouseDragged {
                if event.getIntegerValueField(.mouseEventButtonNumber) == 2 {
                    return Unmanaged.passUnretained(event)
                }
            }
            return SidecarCoordinator.dispatchOuterEventTap(type: type, event: event, userInfo: userInfo)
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

        // Pre-warm current frontmost application immediately (never touches WeType or Cue)
        if let front = NSWorkspace.shared.frontmostApplication {
            let pid = front.processIdentifier
            let name = front.localizedName ?? ""
            let bundleId = front.bundleIdentifier ?? ""
            prewarmQueue.async {
                AXHelper.prewarmManualAccessibility(for: pid, appName: name, bundleId: bundleId)
            }
        }

        if workspaceObserver == nil {
            workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification,
                object: nil,
                queue: nil
            ) { [weak self] note in
                guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
                let pid = app.processIdentifier
                let name = app.localizedName ?? ""
                let bundleId = app.bundleIdentifier ?? ""
                self?.prewarmQueue.async {
                    AXHelper.prewarmManualAccessibility(for: pid, appName: name, bundleId: bundleId)
                }
            }
        }

        if flagsGlobalMonitor == nil {
            flagsGlobalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] nsEvent in
                self?.handleGlobalFlagsChanged(nsEvent)
            }
        }

        if currentConfig().enableRightPathASR {
            rightPathASR.requestPermissionsIfNeeded()
        }
        contextVisualEye.setEnabled(currentConfig().enableContextCommandRouter)

        self.eventTap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        self.runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        let externalDaemon = isExternalMouseDaemonActiveProvider()
        SidecarLogger.shared.info(
            "SidecarCoordinator active (WeType-safe CGEventTap without flagsChanged: btn 3/4 + Fn-wheel magnifier; " +
            "builtinMouseSynth=\(!externalDaemon); btn 2 & plain scroll untouched; mode=\(currentConfig().executionMode.rawValue))"
        )
        return true
    }

    func stop() {
        stopKeyTicker()
        cancelUpHoldTimer()
        mouseButtonController.resetAll(reason: "coordinator_stop")
        owningSideButtonCycle = false
        wheelGestureState.resetAll()
        fnState.resetAll(reason: "coordinator_stop")
        contextVisualEye.setEnabled(false)
        ghostTransformController.shutdown()
        if let monitor = flagsGlobalMonitor {
            NSEvent.removeMonitor(monitor)
            flagsGlobalMonitor = nil
        }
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

    /// Outer CGEventTap dispatch helper — enforces line-1 middle-button (`buttonNumber == 2`) physical passthrough
    /// before any `userInfo` dereference, lock, log, or downstream state machine invocation.
    @inline(__always)
    static func dispatchOuterEventTap(
        type: CGEventType,
        event: CGEvent,
        userInfo: UnsafeMutableRawPointer?
    ) -> Unmanaged<CGEvent>? {
        if type == .otherMouseDown || type == .otherMouseUp || type == .otherMouseDragged {
            if event.getIntegerValueField(.mouseEventButtonNumber) == 2 {
                return Unmanaged.passUnretained(event)
            }
        }
        guard let userInfo = userInfo else {
            return Unmanaged.passUnretained(event)
        }
        let coord = Unmanaged<SidecarCoordinator>.fromOpaque(userInfo).takeUnretainedValue()
        if coord.handleTapEvent(type: type, event: event) {
            return nil
        }
        return Unmanaged.passUnretained(event)
    }

    // MARK: - Event Tap Callback (Dual-Signal: Mouse btn 3/4 + Fn 63 + Fn-Wheel Magnifier)

    /// Returns `true` when the event should be consumed (standalone mouse side buttons 3/4,
    /// Fn/btn4 + scrollWheel, Fn/btn4 + right-click dismiss, conditional ESC dismiss while magnifier
    /// or expanded panel is open, and suppressed Tap Enter).
    func handleTapEvent(type: CGEventType, event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            SidecarLogger.shared.warn("CGEventTap disabled (\(type.rawValue)); resetting state and re-enabling...")
            mouseButtonController.resetAll(reason: "tap_disabled_\(type.rawValue)")
            owningSideButtonCycle = false
            wheelGestureState.resetAll()
            fnState.resetAll(reason: "tap_disabled_\(type.rawValue)")
            resetKeyTelemetry(reason: "Tap 重置")
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return false
        }

        // 0A. High-frequency zero-lag pointer & click interaction sync (zero work when magnifier is off!)
        if type == .mouseMoved || type == .leftMouseDragged || type == .rightMouseDragged {
            if isMagnifierEnabledProvider?() == true {
                onCursorQuartzLocation?(event.location)
            }
            return false
        }

        if type == .otherMouseDragged {
            if isMagnifierEnabledProvider?() == true {
                onCursorQuartzLocation?(event.location)
            }
            let cfg = currentConfig()
            let btn = event.getIntegerValueField(.mouseEventButtonNumber)
            let upBtn: Int64 = cfg.mouse.swapButtons ? 3 : 4
            let downBtn: Int64 = cfg.mouse.swapButtons ? 4 : 3
            if (btn == upBtn || btn == downBtn) && owningSideButtonCycle {
                return true
            }
            return false
        }

        if type == .leftMouseDown || type == .leftMouseUp {
            if isMagnifierEnabledProvider?() == true {
                onUserInteractionWhileMagnifierOpen?(event.location)
            }
            return false
        }

        // 0B. Single-hand instant cancel: hold Fn / mouse btn 4 + right-click while magnifier is open
        // Swallows BOTH rightMouseDown and matching rightMouseUp so no context menu pops up!
        if type == .rightMouseDown || type == .rightMouseUp {
            let isDown = (type == .rightMouseDown)
            let hasFnFlag = event.flags.contains(.maskSecondaryFn) || hidFnFlagProvider()
            let magEnabled = isMagnifierEnabledProvider?() ?? false
            let decision = wheelGestureState.handleRightMouseButton(
                isDown: isDown,
                hasSecondaryFnFlag: hasFnFlag,
                isMagnifierEnabled: magEnabled
            )
            if decision.triggeredFirstGestureInHold {
                markActiveSessionsWheelGestureUsed()
                cancelUpHoldTimer()
                mouseButtonController.cancelActiveHoldForGesture()
                rightPathASR.cancelAllSessions()
                DispatchQueue.main.async { [weak self] in
                    self?.onVoiceActivityChanged?(false, nil)
                }
            }
            if decision.shouldCancelMagnifier {
                SidecarLogger.shared.info("Quick-cancelled magnifier via Fn/btn 4 + right-click")
                onQuickCancelMagnifier?("fn_right_click")
            } else if magEnabled && !decision.consumeEvent {
                onUserInteractionWhileMagnifierOpen?(event.location)
            }
            return decision.consumeEvent
        }

        // 0C. Zero-click Fn / mouse btn 4 + scroll wheel magnifier control (swallows wheel event only while held)
        if type == .scrollWheel {
            if isMagnifierFeatureEnabledProvider?() == false {
                return false
            }
            let magEnabled = isMagnifierEnabledProvider?() ?? false
            let hasFnFlag = event.flags.contains(.maskSecondaryFn) || hidFnFlagProvider()
            let isFnWheelCandidate = (onFnScrollWheel != nil) && (wheelGestureState.isHoldActive || hasFnFlag)
            if magEnabled {
                if isFnWheelCandidate {
                    onCursorQuartzLocation?(event.location)
                } else {
                    onUserInteractionWhileMagnifierOpen?(event.location)
                }
            }
            guard let wheelHandler = onFnScrollWheel else { return false }
            guard wheelGestureState.isHoldActive || hasFnFlag else { return false }

            let isContinuous = event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
            let rawDelta = event.getIntegerValueField(.scrollWheelEventDeltaAxis1)
            let rawPointDelta = event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1)
            let nsEvent = NSEvent(cgEvent: event)
            let isInverted = nsEvent?.isDirectionInvertedFromDevice ?? false
            let isMomentum = !(nsEvent?.momentumPhase.isEmpty ?? true)

            let decision = wheelGestureState.handleScrollWheel(
                rawDeltaAxis1: rawDelta,
                rawPointDeltaAxis1: rawPointDelta,
                isContinuous: isContinuous,
                isDirectionInvertedFromDevice: isInverted,
                isMomentum: isMomentum,
                hasSecondaryFnFlag: hasFnFlag
            )
            guard decision.consumeEvent else { return false }

            onCursorQuartzLocation?(event.location)

            if decision.triggeredFirstWheelInHold {
                markActiveSessionsWheelGestureUsed()
                cancelUpHoldTimer()
                mouseButtonController.cancelActiveHoldForGesture()
                rightPathASR.cancelAllSessions()
                DispatchQueue.main.async { [weak self] in
                    self?.onVoiceActivityChanged?(false, nil)
                }
            }

            if decision.steps != 0 {
                let steps = decision.steps
                let isOptionZoom = event.flags.contains(.maskAlternate)
                let zoomHandler = onFnOptionScrollWheel
                DispatchQueue.main.async {
                    if isOptionZoom, let zoomHandler = zoomHandler {
                        zoomHandler(steps)
                    } else {
                        wheelHandler(steps)
                    }
                }
            }
            return true
        }

        // 1. Handle ERGO M575 side buttons (btn 3 & btn 4; btn 2 already bypassed at callback entry!)
        //    When no external legacy mouse daemon holds `/tmp/m575-voice-helper.lock`, Cue owns and
        //    synthesizes all 3×2 mouse actions (Hold ▲ -> Fn, Tap ▲ -> Enter, Tap/Hold ▼ -> Delete,
        //    Chord ▲+▼ -> F1/ESC) and consumes the raw side-button events so browsers never navigate Back/Forward.
        //    When an external legacy daemon IS active, Cue yields cleanly with 100% lossless passthrough.
        if type == .otherMouseDown || type == .otherMouseUp {
            let cfg = currentConfig()
            let btn = event.getIntegerValueField(.mouseEventButtonNumber)
            let upBtn: Int64 = cfg.mouse.swapButtons ? 3 : 4
            let downBtn: Int64 = cfg.mouse.swapButtons ? 4 : 3
            guard btn == upBtn || btn == downBtn else { return false }

            let isDown = (type == .otherMouseDown)
            let isUpBtn = (btn == upBtn)
            if isDown && !mouseButtonController.isAnyButtonPressed {
                telemetryLock.lock()
                let idle = !keyState.upPressed && !keyState.downPressed
                telemetryLock.unlock()
                if idle {
                    owningSideButtonCycle = !isExternalMouseDaemonActiveProvider()
                }
            }
            let ownSynthesis = owningSideButtonCycle

            handleSideButtonEdge(isUpButton: isUpBtn, isDown: isDown, config: cfg, synthesizeLocally: ownSynthesis)

            if ownSynthesis {
                if isDown {
                    mouseButtonController.handleMouseDown(isUpButton: isUpBtn)
                } else {
                    mouseButtonController.handleMouseUp(isUpButton: isUpBtn)
                    if !mouseButtonController.isAnyButtonPressed {
                        owningSideButtonCycle = false
                    }
                }
                return true
            }
            return false
        }

        // 2. Conditional Ghost Transform Tab/Esc handling + conditional ESC instant dismiss ONLY when
        //    magnifier or expanded panel is open (100% zero-delay passthrough when closed!) + passive `/` observation.
        if type == .keyDown || type == .keyUp {
            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
            let isKeyDown = (type == .keyDown)
            let isAutoRepeat = isKeyDown && (event.getIntegerValueField(.keyboardEventAutorepeat) != 0)
            let hasGhostModifiers = !event.flags.intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift]).isEmpty
            if ghostTransformController.handleTapKeyEvent(
                keyCode: keyCode,
                isKeyDown: isKeyDown,
                isAutoRepeat: isAutoRepeat,
                hasSystemModifiers: hasGhostModifiers
            ) {
                return true
            }

            // Passive observation of plain `/` (keyCode 44) to lazily capture slash completion popups in background.
            if isKeyDown && !isAutoRepeat && keyCode == 44 && !hasGhostModifiers && currentConfig().enableContextCommandRouter {
                prewarmQueue.async { [weak self] in
                    guard let self = self,
                          let front = NSWorkspace.shared.frontmostApplication else { return }
                    self.contextVisualEye.notifySlashKeyTyped(
                        bundleId: front.bundleIdentifier ?? "",
                        appName: front.localizedName ?? "",
                        pid: front.processIdentifier
                    )
                }
            }

            if keyCode == 53 {
                let hasSystemModifiers = !event.flags.intersection([.maskCommand, .maskControl, .maskAlternate]).isEmpty
                let isAutoRepeat = (type == .keyDown) && (event.getIntegerValueField(.keyboardEventAutorepeat) != 0)
                let magEnabled = isMagnifierEnabledProvider?() ?? false
                let panelOpen = isDismissiblePanelOpenProvider?() ?? false
                let escDecision = wheelGestureState.handleEscapeKey(
                    isKeyDown: type == .keyDown,
                    isAutoRepeat: isAutoRepeat,
                    hasSystemModifiers: hasSystemModifiers,
                    isMagnifierEnabled: magEnabled,
                    isPanelOpen: panelOpen
                )
                switch escDecision.target {
                case .magnifier:
                    SidecarLogger.shared.info("Quick-cancelled magnifier via ESC (swallowed)")
                    onQuickCancelMagnifier?("esc")
                case .panel:
                    SidecarLogger.shared.info("Quick-dismissed Cue panel via ESC (swallowed)")
                    onQuickDismissPanel?("esc")
                case .none:
                    break
                }
                return escDecision.consumeEvent
            } else if keyCode == 36 {
                let now = ProcessInfo.processInfo.systemUptime
                if wheelGestureState.shouldSuppressReturnKey(isKeyDown: type == .keyDown, now: now) {
                    SidecarLogger.shared.info("Suppressed synthetic Tap Enter after btn 4 magnifier gesture")
                    return true
                }
            } else if keyCode != 63 && type == .keyDown {
                wheelGestureState.clearReturnSuppression()
                if isMagnifierEnabledProvider?() == true {
                    onUserInteractionWhileMagnifierOpen?(nil)
                }
            }
        }

        // 3. Handle physical or external synthetic Fn (keyCode == 63)
        guard type == .flagsChanged || type == .keyDown || type == .keyUp else { return false }
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        if keyCode != 63 {
            if type == .flagsChanged {
                wheelGestureState.syncFnFlagIfImplicit(event.flags.contains(.maskSecondaryFn))
            }
            return false
        }

        // Ignore Cue's own synthesized Fn echo so it flows straight to WeType without double-triggering `fnState`.
        if event.getIntegerValueField(.eventSourceUserData) == cueSyntheticFnEventTag {
            return false
        }

        let isDownEdge: Bool
        switch type {
        case .flagsChanged:
            isDownEdge = event.flags.contains(.maskSecondaryFn)
        case .keyDown:
            isDownEdge = true
        case .keyUp:
            isDownEdge = false
        default:
            return false
        }

        processExternalFnEdge(isDownEdge: isDownEdge, eventTypeRaw: type.rawValue, rawFlags: event.flags.rawValue)
        return false
    }

    /// Passive global `NSEvent` `.flagsChanged` observer (never registers a `CGEventTap` in `CGGetEventTapList`).
    private func handleGlobalFlagsChanged(_ nsEvent: NSEvent) {
        let keyCode = Int64(nsEvent.keyCode)
        let hasFn = nsEvent.modifierFlags.contains(.function)
        if keyCode != 63 {
            wheelGestureState.syncFnFlagIfImplicit(hasFn)
            return
        }
        processExternalFnEdge(
            isDownEdge: hasFn,
            eventTypeRaw: CGEventType.flagsChanged.rawValue,
            rawFlags: UInt64(nsEvent.modifierFlags.rawValue)
        )
    }

    private func processExternalFnEdge(isDownEdge: Bool, eventTypeRaw: UInt32, rawFlags: UInt64) {
        let wheelUsedBeforeFnEdge = wheelGestureState.wasWheelUsedInCurrentHold
        wheelGestureState.setFnKeyDown(isDownEdge)
        updateFnKeyTelemetry(isDown: isDownEdge)

        if isDownEdge {
            // If user already triggered btn 4 + wheel during this hold, do not open a voice session.
            if !wheelUsedBeforeFnEdge, let newId = fnState.handleFnDown() {
                SidecarLogger.shared.info(
                    String(format: "[Session #%llu] Captured Fn DOWN (type=%u keyCode=63 flags=0x%llx)", newId, eventTypeRaw, rawFlags)
                )
                onSessionDown(sessionId: newId, triggerSource: "fn_key_63")
            }
        } else {
            if let endedId = fnState.handleFnUp() {
                SidecarLogger.shared.info(
                    String(format: "[Session #%llu] Captured Fn UP (type=%u keyCode=63 flags=0x%llx)", endedId, eventTypeRaw, rawFlags)
                )
                onSessionUp(sessionId: endedId, wheelGestureUsedHint: wheelUsedBeforeFnEdge)
            }
        }
    }

    private func markActiveSessionsWheelGestureUsed() {
        sessionLock.lock()
        for session in activeSessions.values {
            session.wheelGestureUsed = true
        }
        sessionLock.unlock()
    }

    private func handleSideButtonEdge(
        isUpButton: Bool,
        isDown: Bool,
        config: SidecarConfig,
        synthesizeLocally: Bool
    ) {
        let now = ProcessInfo.processInfo.systemUptime
        var snapshotToBroadcast: KeyTelemetryState

        telemetryLock.lock()
        if isUpButton {
            if isDown {
                if !keyState.upPressed {
                    keyState.upPressed = true
                    keyState.upHoldMs = 0
                    upDownAt = now
                    keyState.chordActive = keyState.upPressed && keyState.downPressed
                    keyState.lastEvent = keyState.chordActive ? "▲+▼ 骑缝按下" : "▲ 上侧键按下 (btn 4)"
                }
            } else {
                let heldMs = upDownAt.map { Int(max(0, (now - $0) * 1000.0)) } ?? keyState.upHoldMs
                keyState.upPressed = false
                keyState.upHoldMs = heldMs
                upDownAt = nil
                keyState.chordActive = false
                keyState.lastEvent = "▲ 上侧键松开 (\(heldMs) ms)"
            }
        } else {
            if isDown {
                if !keyState.downPressed {
                    keyState.downPressed = true
                    keyState.downHoldMs = 0
                    downDownAt = now
                    keyState.chordActive = keyState.upPressed && keyState.downPressed
                    keyState.lastEvent = keyState.chordActive ? "▲+▼ 骑缝按下" : "▼ 下侧键按下 (btn 3)"
                }
            } else {
                let heldMs = downDownAt.map { Int(max(0, (now - $0) * 1000.0)) } ?? keyState.downHoldMs
                keyState.downPressed = false
                keyState.downHoldMs = heldMs
                downDownAt = nil
                keyState.chordActive = false
                keyState.lastEvent = "▼ 下侧键松开 (\(heldMs) ms)"
            }
        }
        keyState.timestampMs = Int64(Date().timeIntervalSince1970 * 1000)
        snapshotToBroadcast = keyState
        let anyPressed = keyState.upPressed || keyState.downPressed || keyState.fnPressed
        let chordNow = keyState.chordActive
        telemetryLock.unlock()

        wheelGestureState.setChordActive(chordNow)
        let wheelUsedBeforeBtnEdge = wheelGestureState.wasWheelUsedInCurrentHold
        if isUpButton {
            wheelGestureState.setUpButtonDown(isDown, now: now, upHoldFnMs: config.mouse.upHoldFnMs)
        }

        if anyPressed {
            ensureKeyTickerRunning()
        } else {
            stopKeyTicker()
        }
        onKeyStateChanged?(snapshotToBroadcast)

        // When Cue owns local synthesis, `mouseButtonController` drives Fn DOWN/UP + session edges directly.
        if synthesizeLocally {
            cancelUpHoldTimer()
            return
        }

        // External legacy daemon coexistence mode:
        // Fallback trigger for mouse ▲ hold >= upHoldFnMs so session capture stays 100% reliable
        // even if the external daemon's synthetic Fn was posted below our session tap.
        if isUpButton {
            if isDown {
                if !chordNow {
                    armUpHoldSessionTimer(delayMs: config.mouse.upHoldFnMs)
                }
            } else {
                cancelUpHoldTimer()
                if fnState.isFnDown {
                    if let endedId = fnState.handleFnUp() {
                        SidecarLogger.shared.info("[Session #\(endedId)] Captured Mouse ▲ UP ending voice session")
                        onSessionUp(sessionId: endedId, wheelGestureUsedHint: wheelUsedBeforeBtnEdge)
                    }
                }
            }
        } else if isDown {
            // Entering chord cancels pending ▲ voice hold timer
            cancelUpHoldTimer()
        }
    }

    private func updateFnKeyTelemetry(isDown: Bool) {
        let now = ProcessInfo.processInfo.systemUptime
        var snapshotToBroadcast: KeyTelemetryState

        telemetryLock.lock()
        if isDown {
            if !keyState.fnPressed {
                keyState.fnPressed = true
                keyState.fnHoldMs = 0
                fnDownAt = now
                keyState.lastEvent = "Fn 语音键按下 (keyCode 63)"
            }
        } else {
            let heldMs = fnDownAt.map { Int(max(0, (now - $0) * 1000.0)) } ?? keyState.fnHoldMs
            keyState.fnPressed = false
            keyState.fnHoldMs = heldMs
            fnDownAt = nil
            keyState.lastEvent = "Fn 语音键松开 (\(heldMs) ms)"
        }
        keyState.timestampMs = Int64(Date().timeIntervalSince1970 * 1000)
        snapshotToBroadcast = keyState
        let anyPressed = keyState.upPressed || keyState.downPressed || keyState.fnPressed
        telemetryLock.unlock()

        if anyPressed {
            ensureKeyTickerRunning()
        } else {
            stopKeyTicker()
        }
        onKeyStateChanged?(snapshotToBroadcast)
    }

    private func resetKeyTelemetry(reason: String) {
        stopKeyTicker()
        cancelUpHoldTimer()
        telemetryLock.lock()
        keyState.upPressed = false
        keyState.downPressed = false
        keyState.fnPressed = false
        keyState.chordActive = false
        upDownAt = nil
        downDownAt = nil
        fnDownAt = nil
        keyState.lastEvent = reason
        keyState.timestampMs = Int64(Date().timeIntervalSince1970 * 1000)
        let snap = keyState
        telemetryLock.unlock()
        onKeyStateChanged?(snap)
    }

    private func armUpHoldSessionTimer(delayMs: Int) {
        cancelUpHoldTimer()
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + .milliseconds(max(120, delayMs)))
        timer.setEventHandler { [weak self] in
            guard let self = self else { return }
            self.upHoldSessionTimer = nil
            self.telemetryLock.lock()
            let stillUpOnly = self.keyState.upPressed && !self.keyState.downPressed && !self.keyState.chordActive
            self.telemetryLock.unlock()
            guard stillUpOnly && !self.wheelGestureState.wasWheelUsedInCurrentHold else { return }
            if let newId = self.fnState.handleFnDown() {
                SidecarLogger.shared.info("[Session #\(newId)] Captured Mouse ▲ hold (>=\(delayMs)ms) starting voice session")
                self.onSessionDown(sessionId: newId, triggerSource: "mouse_up_hold")
            }
        }
        upHoldSessionTimer = timer
        timer.resume()
    }

    private func cancelUpHoldTimer() {
        upHoldSessionTimer?.cancel()
        upHoldSessionTimer = nil
    }

    private func ensureKeyTickerRunning() {
        guard keyTickerTimer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .userInteractive))
        timer.schedule(deadline: .now() + .milliseconds(45), repeating: .milliseconds(45))
        timer.setEventHandler { [weak self] in
            guard let self = self else { return }
            let now = ProcessInfo.processInfo.systemUptime
            self.telemetryLock.lock()
            if self.keyState.upPressed, let t = self.upDownAt {
                self.keyState.upHoldMs = Int(max(0, (now - t) * 1000.0))
            }
            if self.keyState.downPressed, let t = self.downDownAt {
                self.keyState.downHoldMs = Int(max(0, (now - t) * 1000.0))
            }
            if self.keyState.fnPressed, let t = self.fnDownAt {
                self.keyState.fnHoldMs = Int(max(0, (now - t) * 1000.0))
            }
            let anyPressed = self.keyState.upPressed || self.keyState.downPressed || self.keyState.fnPressed
            self.keyState.timestampMs = Int64(Date().timeIntervalSince1970 * 1000)
            let snap = self.keyState
            self.telemetryLock.unlock()

            self.onKeyStateChanged?(snap)
            if !anyPressed {
                self.stopKeyTicker()
            }
        }
        keyTickerTimer = timer
        timer.resume()
    }

    private func stopKeyTicker() {
        keyTickerTimer?.cancel()
        keyTickerTimer = nil
    }

    // MARK: - Session Down / Up Dual-Path Lifecycle

    private func onSessionDown(sessionId: UInt64, triggerSource: String) {
        let now = ProcessInfo.processInfo.systemUptime
        let cfg = currentConfig()
        onVoiceActivityChanged?(true, nil)
        workQueue.async { [weak self] in
            guard let self = self, self.fnState.isSessionStillCurrent(sessionId) else { return }
            let clipSnapshot = self.clipboard.saveSnapshot()
            let snapshot = AXHelper.captureSnapshot()
            let session = ActiveSession(
                id: sessionId,
                startTime: now,
                triggerSource: triggerSource,
                snapshot: snapshot,
                clipboardSnapshot: clipSnapshot,
                wheelGestureUsed: self.wheelGestureState.wasWheelUsedInCurrentHold
            )

            self.sessionLock.lock()
            self.activeSessions[sessionId] = session
            self.sessionLock.unlock()

            if self.fnState.isFnDown && self.fnState.isSessionStillCurrent(sessionId) && !session.wheelGestureUsed {
                // Smart right-path ASR: only capture microphone when outside text fields so WeType
                // inside text fields runs with zero mic contention, while Desktop/Finder/Browser gain global voice!
                if cfg.copilotEnabled && cfg.enableRightPathASR && !snapshot.inTextField {
                    self.rightPathASR.startSession(sessionId: sessionId)
                }
            }

            SidecarLogger.shared.info(
                "[Session #\(sessionId)] DOWN src=\(triggerSource) app='\(snapshot.appName)'(\(snapshot.appPid)) " +
                "inTextField=\(snapshot.inTextField) hadSel=\(snapshot.hadSelection) valLen=\(snapshot.beforeValue?.count ?? -1) " +
                "placeholder=\(snapshot.isBeforeValuePlaceholder) clipCC=\(clipSnapshot.changeCount) clipBytes=\(clipSnapshot.totalBytes)"
            )
        }
    }

    private func onSessionUp(sessionId: UInt64, wheelGestureUsedHint: Bool = false) {
        let upTime = ProcessInfo.processInfo.systemUptime
        onVoiceActivityChanged?(false, nil)

        workQueue.async { [weak self] in
            guard let self = self else { return }
            let cfg = self.currentConfig()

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
            let beforeSelCount = session.snapshot.beforeSelectedText?.count ?? (session.snapshot.beforeRange?.length ?? 0)
            let beforeLen = session.snapshot.beforeValue?.count ?? 0

            // If this hold triggered an Fn/btn4 + scroll wheel magnifier gesture, close silently
            // without waiting on WeType or touching the current input box.
            if session.wheelGestureUsed || wheelGestureUsedHint {
                self.rightPathASR.cancelSession(sessionId: sessionId)
                let rec = SessionRecord(
                    id: sessionId,
                    timestampMs: Int64(Date().timeIntervalSince1970 * 1000),
                    triggerSource: session.triggerSource,
                    holdDurationMs: Int(durationMs),
                    appName: session.snapshot.appName.isEmpty ? "桌面" : session.snapshot.appName,
                    bundleId: session.snapshot.bundleId,
                    inTextField: session.snapshot.inTextField,
                    beforeLength: beforeLen,
                    beforeSelectionCount: beforeSelCount,
                    insertedText: "",
                    insertedCharCount: 0,
                    commitWaitMs: 0,
                    commitStatus: "wheel_gesture",
                    utteranceSource: "fn_wheel",
                    phonemes: [],
                    top3: [],
                    probabilities: [],
                    neuralLatencyMs: 0,
                    guardrailRejection: nil,
                    rawTopCommand: VoiceCommand.passDictation.canonicalName,
                    rawTopProb: 1.0,
                    passProb: 1.0,
                    finalCommand: VoiceCommand.passDictation.canonicalName,
                    finalLabel: VoiceCommand.passDictation.displayName,
                    finalShortcut: "—",
                    decisionSource: "magnifier_wheel",
                    executionMode: cfg.executionMode.rawValue,
                    actionKind: "magnifier_wheel",
                    actionResult: "Fn + 滚轮调节阅读视窗，静默收尾未干预输入"
                )
                self.recordSession(rec)
                return
            }

            if !cfg.copilotEnabled {
                self.rightPathASR.cancelSession(sessionId: sessionId)
                let rec = SessionRecord(
                    id: sessionId,
                    timestampMs: Int64(Date().timeIntervalSince1970 * 1000),
                    triggerSource: session.triggerSource,
                    holdDurationMs: Int(durationMs),
                    appName: session.snapshot.appName.isEmpty ? "桌面" : session.snapshot.appName,
                    bundleId: session.snapshot.bundleId,
                    inTextField: session.snapshot.inTextField,
                    beforeLength: beforeLen,
                    beforeSelectionCount: beforeSelCount,
                    insertedText: "",
                    insertedCharCount: 0,
                    commitWaitMs: 0,
                    commitStatus: "paused",
                    utteranceSource: "paused",
                    phonemes: [],
                    top3: [],
                    probabilities: [],
                    neuralLatencyMs: 0,
                    guardrailRejection: nil,
                    rawTopCommand: VoiceCommand.passDictation.canonicalName,
                    rawTopProb: 1.0,
                    passProb: 1.0,
                    finalCommand: VoiceCommand.passDictation.canonicalName,
                    finalLabel: VoiceCommand.passDictation.displayName,
                    finalShortcut: "—",
                    decisionSource: "passThrough",
                    executionMode: cfg.executionMode.rawValue,
                    actionKind: "paused",
                    actionResult: "副驾驶已暂停，未干预输入"
                )
                self.recordSession(rec)
                return
            }

            // 1. Wait for WeType floating window dismissal + AXValue stabilization
            let stabilized = AXHelper.waitForWeTypeCommit(
                snapshot: session.snapshot,
                stableMs: cfg.weTypeSettleStableMs,
                overlayGraceMs: cfg.weTypeOverlayGraceMs,
                noOverlayStableMs: cfg.weTypeNoOverlayStableMs,
                noOverlayFirstTextWaitMs: cfg.weTypeNoOverlayFirstTextWaitMs,
                maxWaitMs: cfg.weTypeMaxWaitMs,
                isCancelled: { !self.fnState.isSessionStillCurrent(sessionId) }
            )

            guard self.fnState.isSessionStillCurrent(sessionId) else {
                self.rightPathASR.cancelSession(sessionId: sessionId)
                return
            }

            let commitStatusStr = "\(stabilized.status)"

            // 2. Collect optional right-path ASR transcript
            let rightPathText: String
            if cfg.enableRightPathASR {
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
                // Record empty/no-text telemetry so user sees button capture worked even without WeType commit!
                let rec = SessionRecord(
                    id: sessionId,
                    timestampMs: Int64(Date().timeIntervalSince1970 * 1000),
                    triggerSource: session.triggerSource,
                    holdDurationMs: Int(durationMs),
                    appName: session.snapshot.appName.isEmpty ? "桌面" : session.snapshot.appName,
                    bundleId: session.snapshot.bundleId,
                    inTextField: session.snapshot.inTextField,
                    beforeLength: beforeLen,
                    beforeSelectionCount: beforeSelCount,
                    insertedText: "",
                    insertedCharCount: 0,
                    commitWaitMs: stabilized.waitMs,
                    commitStatus: commitStatusStr,
                    utteranceSource: "none",
                    phonemes: [],
                    top3: [],
                    probabilities: [],
                    neuralLatencyMs: 0,
                    guardrailRejection: nil,
                    rawTopCommand: VoiceCommand.passDictation.canonicalName,
                    rawTopProb: 1.0,
                    passProb: 1.0,
                    finalCommand: VoiceCommand.passDictation.canonicalName,
                    finalLabel: VoiceCommand.passDictation.displayName,
                    finalShortcut: "—",
                    decisionSource: "passThrough",
                    executionMode: cfg.executionMode.rawValue,
                    actionKind: "pass",
                    actionResult: session.snapshot.inTextField
                        ? (stabilized.diff.isIntegrityValid
                            ? "未检测到微信上屏文本 (\(commitStatusStr))"
                            : "AX 差分校验未通过 (\(stabilized.diff.integrityFailureReason ?? "unknown"), \(commitStatusStr))")
                        : "非输入框场景且未开启右路本地ASR"
                )
                self.recordSession(rec)
                return
            }

            // 3.5 Check built-in Boundless Magnifier voice intents (Layer 0, when feature + handler + optics pack enabled)
            let magnifierFeatureEnabled = self.isMagnifierFeatureEnabledProvider?() ?? true
            let magnifierCurrentlyEnabled = magnifierFeatureEnabled && (self.isMagnifierEnabledProvider?() ?? false)
            if magnifierFeatureEnabled,
               cfg.isPackEnabled(.optics),
               let magHandler = self.onMagnifierIntent,
               let magMatch = MagnifierVoiceIntentMatcher.match(utterance, magnifierEnabled: magnifierCurrentlyEnabled) {
                var actionKind = "pass"
                var actionResult = "放大镜语音意图"
                if session.snapshot.inTextField && stabilized.status != .confirmed {
                    actionKind = "aborted"
                    actionResult = "定稿未确认 (\(commitStatusStr))，安全放行"
                } else if session.snapshot.inTextField && !stabilized.diff.isIntegrityValid {
                    actionKind = "aborted"
                    actionResult = "AX 差分校验异常，安全放行"
                } else if cfg.executionMode == .preview {
                    actionKind = "preview"
                    actionResult = "[预览命中] 光学放大镜 · \(magMatch.intent.displayName)"
                    self.onVoiceActivityChanged?(false, "◎ 预览 · \(magMatch.intent.displayName)")
                } else if self.fnState.isSessionStillCurrent(sessionId) {
                    let erase = session.snapshot.inTextField
                        ? self.rewriter.eraseCommittedUtteranceOnly(
                            snapshot: session.snapshot,
                            diff: stabilized.diff,
                            expectedAfterValue: stabilized.afterValue,
                            initialClipboard: session.clipboardSnapshot
                        )
                        : (ok: true, backspacesSent: 0, abortReason: nil)
                    if erase.ok {
                        let feedback = magHandler(magMatch.intent)
                        actionKind = "executed"
                        actionResult = feedback
                        self.onVoiceActivityChanged?(false, feedback)
                    } else {
                        actionKind = "aborted"
                        actionResult = "安全中止改写: \(erase.abortReason ?? "unknown")"
                    }
                }

                let magRecord = SessionRecord(
                    id: sessionId,
                    timestampMs: Int64(Date().timeIntervalSince1970 * 1000),
                    triggerSource: session.triggerSource,
                    holdDurationMs: Int(durationMs),
                    appName: session.snapshot.appName.isEmpty ? "桌面" : session.snapshot.appName,
                    bundleId: session.snapshot.bundleId,
                    inTextField: session.snapshot.inTextField,
                    beforeLength: beforeLen,
                    beforeSelectionCount: beforeSelCount,
                    insertedText: insertedText,
                    insertedCharCount: insertedText.count,
                    commitWaitMs: stabilized.waitMs,
                    commitStatus: commitStatusStr,
                    utteranceSource: utteranceSource,
                    phonemes: self.model?.tokenizer.textToPhonemeSymbols(utterance) ?? [],
                    top3: [],
                    probabilities: [],
                    neuralLatencyMs: 0.1,
                    guardrailRejection: nil,
                    rawTopCommand: magMatch.intent.canonicalName,
                    rawTopProb: magMatch.confidence,
                    passProb: 1.0 - magMatch.confidence,
                    finalCommand: magMatch.intent.canonicalName,
                    finalLabel: magMatch.intent.displayName,
                    finalShortcut: magMatch.intent.shortcutBadge,
                    decisionSource: "magnifier_intent",
                    executionMode: cfg.executionMode.rawValue,
                    actionKind: actionKind,
                    actionResult: actionResult
                )
                self.recordSession(magRecord)
                return
            }

            // 3.6 Layer 0.5: Extended deterministic local system/window/editing intents (with full P0-1/P0-2/P0-3 safety)
            if let sysMatch = SystemVoiceIntentMatcher.match(utterance) {
                let intent = sysMatch.intent
                let packEnabled = cfg.isPackEnabled(intent.pack)
                var actionKind = "pass"
                var actionResult = "静默放行微信文字"
                var guardrailNote: String? = nil

                if !packEnabled {
                    guardrailNote = "pack_disabled:\(intent.pack.rawValue)"
                    actionResult = "能力包已暂停 (\(intent.pack.displayName))，静默放行"
                } else if !session.snapshot.inTextField && !intent.isGlobalWithoutTextField {
                    actionKind = "aborted"
                    actionResult = "非输入框场景，跳过文本类指令 \(intent.shortcutDisplay)"
                } else if session.snapshot.inTextField && stabilized.status != .confirmed {
                    actionKind = "aborted"
                    actionResult = "微信定稿未确认 (\(commitStatusStr))，安全放行"
                } else if session.snapshot.inTextField && !stabilized.diff.isIntegrityValid {
                    actionKind = "aborted"
                    actionResult = "AX 差分校验异常 (\(stabilized.diff.integrityFailureReason ?? "mismatch"))，安全放行"
                } else if cfg.executionMode == .preview {
                    actionKind = "preview"
                    actionResult = "[预览模式] 命中 \(intent.displayName) \(intent.shortcutDisplay) (未退格、未发快捷键)"
                    if cfg.enableHudPill {
                        self.hud.show(message: "🔍 预览命中 \(intent.displayName) \(intent.shortcutDisplay)", duration: 0.9)
                    }
                    self.onVoiceActivityChanged?(false, "预览 · \(intent.displayName) \(intent.shortcutDisplay)")
                } else if self.fnState.isSessionStillCurrent(sessionId) {
                    let outcome = self.rewriter.executeSystemIntent(
                        intent,
                        snapshot: session.snapshot,
                        diff: stabilized.diff,
                        expectedAfterValue: stabilized.afterValue,
                        initialClipboard: session.clipboardSnapshot
                    )
                    if outcome.executed {
                        actionKind = "executed"
                        let clipSuffix = outcome.restoredClipboard ? " · 已复原剪贴板" : ""
                        actionResult = "⚡ 已退格 \(outcome.backspacesSent) 字并执行 \(intent.displayName) \(intent.shortcutDisplay)\(clipSuffix)"
                        if cfg.enableHudPill, let msg = outcome.hudMessage, !msg.isEmpty {
                            self.hud.show(message: msg, duration: 0.7)
                        }
                        self.onVoiceActivityChanged?(false, "⚡ \(intent.displayName) \(intent.shortcutDisplay)")
                    } else {
                        actionKind = "aborted"
                        actionResult = "安全中止改写: \(outcome.abortReason ?? "unknown")"
                    }
                }

                let sysRecord = SessionRecord(
                    id: sessionId,
                    timestampMs: Int64(Date().timeIntervalSince1970 * 1000),
                    triggerSource: session.triggerSource,
                    holdDurationMs: Int(durationMs),
                    appName: session.snapshot.appName.isEmpty ? "桌面" : session.snapshot.appName,
                    bundleId: session.snapshot.bundleId,
                    inTextField: session.snapshot.inTextField,
                    beforeLength: beforeLen,
                    beforeSelectionCount: beforeSelCount,
                    insertedText: insertedText,
                    insertedCharCount: insertedText.count,
                    commitWaitMs: stabilized.waitMs,
                    commitStatus: commitStatusStr,
                    utteranceSource: utteranceSource,
                    phonemes: self.model?.tokenizer.textToPhonemeSymbols(utterance) ?? [],
                    top3: [],
                    probabilities: [],
                    neuralLatencyMs: 0.12,
                    guardrailRejection: guardrailNote,
                    rawTopCommand: intent.canonicalName,
                    rawTopProb: sysMatch.confidence,
                    passProb: 1.0 - sysMatch.confidence,
                    finalCommand: packEnabled ? intent.canonicalName : VoiceCommand.passDictation.canonicalName,
                    finalLabel: packEnabled ? intent.displayName : VoiceCommand.passDictation.displayName,
                    finalShortcut: packEnabled ? intent.shortcutDisplay : "—",
                    decisionSource: "system_intent",
                    executionMode: cfg.executionMode.rawValue,
                    actionKind: actionKind,
                    actionResult: actionResult
                )
                self.recordSession(sysRecord)
                return
            }

            // 3.7 Layer 0.75: Context-Aware Dynamic Voice Command Router (opt-in via enableContextCommandRouter)
            if cfg.enableContextCommandRouter {
                let composerEmpty = ContextVoiceRouter.isComposerEmpty(snapshot: session.snapshot)
                let subCtx = self.contextVisualEye.cachedSubContext(
                    for: session.snapshot.bundleId,
                    appName: session.snapshot.appName
                )
                let profile = self.contextProfileStore.profileForHotPath(
                    bundleId: session.snapshot.bundleId,
                    appName: session.snapshot.appName,
                    subContext: subCtx.profileSubContextTag,
                    surfaceType: subCtx.surfaceType
                )
                let routeDecision = self.contextRouter.route(
                    utterance: utterance,
                    profile: profile,
                    composerEmpty: composerEmpty
                )

                if routeDecision.action != .passthrough,
                   let rendered = routeDecision.renderedCommand,
                   let trigger = routeDecision.matchedTrigger {
                    var actionKind = "pass"
                    var actionResult = "上下文路由放行"
                    let isDestructive = (routeDecision.risk == .destructive)
                    let isFillOnly = (routeDecision.action == .ghostFillOnly || isDestructive)

                    if session.snapshot.inTextField && stabilized.status != .confirmed {
                        actionKind = "aborted"
                        actionResult = "微信定稿未确认 (\(commitStatusStr))，安全放行"
                    } else if session.snapshot.inTextField && !stabilized.diff.isIntegrityValid {
                        actionKind = "aborted"
                        actionResult = "AX 差分校验异常 (\(stabilized.diff.integrityFailureReason ?? "mismatch"))，安全放行"
                    } else if cfg.executionMode == .preview {
                        actionKind = "preview"
                        actionResult = "[预览命中] 上下文指令 \(rendered) (\(routeDecision.action.rawValue))"
                        if cfg.enableHudPill {
                            self.hud.show(message: "🔍 预览 · \(rendered)", duration: 0.9)
                        }
                        self.onVoiceActivityChanged?(false, "◎ 预览 · \(rendered)")
                    } else if self.fnState.isSessionStillCurrent(sessionId) {
                        switch routeDecision.action {
                        case .directTransform:
                            let outcome = self.rewriter.replaceWithAtomicPaste(
                                text: rendered,
                                submitAfter: true,
                                isDestructive: false,
                                surfaceType: profile.surfaceType,
                                snapshot: session.snapshot,
                                diff: stabilized.diff,
                                expectedAfterValue: stabilized.afterValue,
                                initialClipboard: session.clipboardSnapshot
                            )
                            if outcome.executed {
                                actionKind = "executed"
                                actionResult = "⚡ 已退格 \(outcome.backspacesSent) 字并原子替换执行 \(rendered)"
                                if cfg.enableHudPill {
                                    self.hud.show(message: "⚡ \(rendered)", duration: 0.7)
                                }
                                self.onVoiceActivityChanged?(false, "⚡ \(rendered)")
                            } else {
                                actionKind = "aborted"
                                actionResult = "安全中止上下文替换: \(outcome.abortReason ?? "unknown")"
                            }

                        case .ghostConfirmSubmit, .ghostFillOnly:
                            actionKind = "ghost_pending"
                            actionResult = isFillOnly
                                ? "◎ 幽灵确认（高危仅填入不发送）：\(rendered)"
                                : "◎ 幽灵确认（Tab 变身发送）：\(rendered)"
                            let capturedSnapshot = session.snapshot
                            let capturedDiff = stabilized.diff
                            let capturedAfterValue = stabilized.afterValue
                            let capturedClip = session.clipboardSnapshot
                            let capturedSurface = profile.surfaceType
                            let capturedContextKey = profile.profileId
                            let capturedSubContext = profile.subContext
                            let habitPhrase: String? = (routeDecision.extractedArgs == nil) ? utterance : nil

                            self.ghostTransformController.present(
                                presentation: GhostPillPresentation(
                                    spokenText: utterance,
                                    targetCommand: rendered,
                                    isDestructive: isDestructive,
                                    isFillOnly: isFillOnly,
                                    timeoutSeconds: 1.5
                                ),
                                onConfirm: { [weak self] in
                                    guard let self = self else { return }
                                    self.workQueue.async {
                                        let outcome = self.rewriter.replaceWithAtomicPaste(
                                            text: rendered,
                                            submitAfter: !isFillOnly,
                                            isDestructive: isDestructive,
                                            surfaceType: capturedSurface,
                                            snapshot: capturedSnapshot,
                                            diff: capturedDiff,
                                            expectedAfterValue: capturedAfterValue,
                                            initialClipboard: capturedClip
                                        )
                                        if outcome.executed {
                                            _ = self.contextProfileStore.recordConfirmation(
                                                contextKey: capturedContextKey,
                                                appBundleId: capturedSnapshot.bundleId,
                                                appName: capturedSnapshot.appName,
                                                subContext: capturedSubContext,
                                                surfaceType: capturedSurface,
                                                trigger: trigger,
                                                spokenPhrase: habitPhrase
                                            )
                                            let badge = isFillOnly ? "◎ 已填入 \(rendered)" : "⚡ \(rendered)"
                                            if self.currentConfig().enableHudPill {
                                                self.hud.show(message: badge, duration: 0.7)
                                            }
                                            self.onVoiceActivityChanged?(false, badge)
                                        }
                                    }
                                },
                                onDismiss: nil
                            )

                        case .passthrough:
                            break
                        }
                    }

                    let ctxRecord = SessionRecord(
                        id: sessionId,
                        timestampMs: Int64(Date().timeIntervalSince1970 * 1000),
                        triggerSource: session.triggerSource,
                        holdDurationMs: Int(durationMs),
                        appName: session.snapshot.appName.isEmpty ? "桌面" : session.snapshot.appName,
                        bundleId: session.snapshot.bundleId,
                        inTextField: session.snapshot.inTextField,
                        beforeLength: beforeLen,
                        beforeSelectionCount: beforeSelCount,
                        insertedText: insertedText,
                        insertedCharCount: insertedText.count,
                        commitWaitMs: stabilized.waitMs,
                        commitStatus: commitStatusStr,
                        utteranceSource: utteranceSource,
                        phonemes: self.model?.tokenizer.textToPhonemeSymbols(utterance) ?? [],
                        top3: [],
                        probabilities: [],
                        neuralLatencyMs: routeDecision.latencyMs,
                        guardrailRejection: routeDecision.rejectReason,
                        rawTopCommand: trigger,
                        rawTopProb: Float(routeDecision.score),
                        passProb: Float(max(0.0, 1.0 - routeDecision.score)),
                        finalCommand: trigger,
                        finalLabel: rendered,
                        finalShortcut: rendered,
                        decisionSource: "context_router",
                        executionMode: cfg.executionMode.rawValue,
                        actionKind: actionKind,
                        actionResult: actionResult
                    )
                    self.recordSession(ctxRecord)
                    return
                }
            }

            // 4. Run pure-Swift Phoneme Conv-GRU Neural Classifier + per-command rules + P0-1 Guardrail
            guard let model = self.model else {
                let degradedRecord = SessionRecord(
                    id: sessionId,
                    timestampMs: Int64(Date().timeIntervalSince1970 * 1000),
                    triggerSource: session.triggerSource,
                    holdDurationMs: Int(durationMs),
                    appName: session.snapshot.appName.isEmpty ? "桌面" : session.snapshot.appName,
                    bundleId: session.snapshot.bundleId,
                    inTextField: session.snapshot.inTextField,
                    beforeLength: beforeLen,
                    beforeSelectionCount: beforeSelCount,
                    insertedText: insertedText,
                    insertedCharCount: insertedText.count,
                    commitWaitMs: stabilized.waitMs,
                    commitStatus: commitStatusStr,
                    utteranceSource: utteranceSource,
                    phonemes: [],
                    top3: [],
                    probabilities: [],
                    neuralLatencyMs: 0,
                    guardrailRejection: "model_unavailable",
                    rawTopCommand: VoiceCommand.passDictation.canonicalName,
                    rawTopProb: 1.0,
                    passProb: 1.0,
                    finalCommand: VoiceCommand.passDictation.canonicalName,
                    finalLabel: VoiceCommand.passDictation.displayName,
                    finalShortcut: "—",
                    decisionSource: "pass_through",
                    executionMode: cfg.executionMode.rawValue,
                    actionKind: "pass",
                    actionResult: "音素模型未就绪，已安全放行普通听写"
                )
                self.recordSession(degradedRecord)
                return
            }
            let phonemes = model.tokenizer.textToPhonemeSymbols(utterance)
            let rawDecision = model.predict(
                text: utterance,
                durationMs: durationMs,
                hadSelection: session.snapshot.hadSelection,
                inTextField: session.snapshot.inTextField,
                confidenceThreshold: 0.0,
                marginOverPassThreshold: 0.0
            )

            let rawTopCmd = rawDecision.rawTopCommand
            let rule = cfg.rule(for: rawTopCmd)
            let effectiveThreshold = (rawTopCmd == .passDictation) ? cfg.confidenceThreshold : rule.confidenceThreshold
            var guardrail = rawTopCmd == .passDictation ? nil : CommandGuardrail.rejectionReason(for: utterance, candidate: rawTopCmd)

            // High-risk extra safety: if highRiskGuard is on and confidence < max(threshold, 0.92), require higher confidence
            let requiredThreshold = (rule.highRiskGuard && rawTopCmd != .passDictation)
                ? max(effectiveThreshold, 0.92)
                : effectiveThreshold

            let packEnabled = rawTopCmd == .passDictation || cfg.isPackEnabled(rawTopCmd.voicePack)
            var triggeredCmd: VoiceCommand = .passDictation
            if rawTopCmd != .passDictation &&
               packEnabled &&
               rule.enabled &&
               rawDecision.rawTopProb >= requiredThreshold &&
               (rawDecision.rawTopProb - rawDecision.passProb) >= cfg.marginOverPassThreshold &&
               guardrail == nil {
                triggeredCmd = rawTopCmd
            } else if rawTopCmd != .passDictation && !packEnabled {
                guardrail = "pack_disabled:\(rawTopCmd.voicePack.rawValue)"
            } else if rawTopCmd != .passDictation && !rule.enabled {
                guardrail = "command_disabled_in_rules"
            }

            var decision = CommandDecision(
                command: triggeredCmd,
                rawTopCommand: rawTopCmd,
                rawTopProb: rawDecision.rawTopProb,
                passProb: rawDecision.passProb,
                probabilities: rawDecision.probabilities,
                source: .neural,
                latencyMs: rawDecision.latencyMs,
                guardrailRejection: guardrail
            )

            // 5. Optional L1 AI Decision API consultation in gray zone
            if decision.guardrailRejection == nil && self.l1Client.shouldConsult(for: decision) {
                if let (l1Cmd, l1Conf) = self.l1Client.decideSync(
                    utterance: utterance,
                    durationMs: durationMs,
                    hadSelection: session.snapshot.hadSelection,
                    inTextField: session.snapshot.inTextField
                ), self.fnState.isSessionStillCurrent(sessionId) {
                    let l1Rule = cfg.rule(for: l1Cmd)
                    let rejection = CommandGuardrail.rejectionReason(for: utterance, candidate: l1Cmd)
                    let finalCmd: VoiceCommand = (rejection == nil && l1Rule.enabled) ? l1Cmd : .passDictation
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

            let probItems = Self.buildProbabilityItems(decision.probabilities)
            let top3 = Array(probItems.sorted { $0.prob > $1.prob }.prefix(3))

            // Record gray-zone / unmatched utterances for incremental retraining
            if decision.command == .passDictation {
                let maxNonPass = decision.probabilities.dropFirst().max() ?? 0
                if maxNonPass >= 0.12 || decision.guardrailRejection != nil {
                    let gz = GrayZoneEntry(
                        id: "\(Int64(Date().timeIntervalSince1970 * 1000))-\(sessionId)",
                        timestampMs: Int64(Date().timeIntervalSince1970 * 1000),
                        text: utterance,
                        phonemes: phonemes,
                        rawTopCommand: decision.rawTopCommand.canonicalName,
                        rawTopLabel: decision.rawTopCommand.displayName,
                        rawTopProb: decision.rawTopProb,
                        passProb: decision.passProb,
                        guardrailRejection: decision.guardrailRejection,
                        addedToDataset: false
                    )
                    self.recordGrayZone(gz)
                }
            }

            // 6. Determine Action Outcome (Respect Preview vs Live mode + P1-1 / P0-2 safety gates!)
            var actionKind = "pass"
            var actionResult = "静默放行微信文字"

            if decision.command != .passDictation {
                if !session.snapshot.inTextField && !decision.command.isGlobalWithoutTextField {
                    actionKind = "aborted"
                    actionResult = "非输入框场景，跳过文本类指令 \(decision.command.shortcutDisplay)"
                } else if session.snapshot.inTextField && stabilized.status != .confirmed {
                    actionKind = "aborted"
                    actionResult = "微信定稿未确认 (\(commitStatusStr))，安全放行"
                } else if session.snapshot.inTextField && !stabilized.diff.isIntegrityValid {
                    actionKind = "aborted"
                    actionResult = "AX 差分校验异常 (\(stabilized.diff.integrityFailureReason ?? "mismatch"))，安全放行"
                } else if cfg.executionMode == .preview {
                    actionKind = "preview"
                    actionResult = "[预览模式] 命中 \(decision.command.displayName) \(decision.command.shortcutDisplay) (未退格、未发快捷键)"
                    if cfg.enableHudPill {
                        self.hud.show(message: "🔍 预览命中 \(decision.command.displayName) \(decision.command.shortcutDisplay)", duration: 0.9)
                    }
                    self.onVoiceActivityChanged?(false, "预览 · \(decision.command.displayName) \(decision.command.shortcutDisplay)")
                } else if self.fnState.isSessionStillCurrent(sessionId) {
                    let outcome = self.rewriter.execute(
                        command: decision.command,
                        snapshot: session.snapshot,
                        diff: stabilized.diff,
                        expectedAfterValue: stabilized.afterValue,
                        initialClipboard: session.clipboardSnapshot
                    )
                    if outcome.executed {
                        actionKind = "executed"
                        let clipSuffix = outcome.restoredClipboard ? " · 已复原剪贴板" : ""
                        actionResult = "⚡ 已退格 \(outcome.backspacesSent) 字并执行 \(decision.command.displayName) \(decision.command.shortcutDisplay)\(clipSuffix)"
                        if cfg.enableHudPill, let msg = outcome.hudMessage, !msg.isEmpty {
                            self.hud.show(message: msg, duration: 0.7)
                        }
                        self.onVoiceActivityChanged?(false, "⚡ \(decision.command.displayName) \(decision.command.shortcutDisplay)")
                    } else {
                        actionKind = "aborted"
                        actionResult = "安全中止改写: \(outcome.abortReason ?? "unknown")"
                    }
                }
            } else if let guardReason = decision.guardrailRejection {
                actionResult = "护栏拦截 (\(guardReason))，静默放行微信文字"
            }

            let record = SessionRecord(
                id: sessionId,
                timestampMs: Int64(Date().timeIntervalSince1970 * 1000),
                triggerSource: session.triggerSource,
                holdDurationMs: Int(durationMs),
                appName: session.snapshot.appName.isEmpty ? "桌面" : session.snapshot.appName,
                bundleId: session.snapshot.bundleId,
                inTextField: session.snapshot.inTextField,
                beforeLength: beforeLen,
                beforeSelectionCount: beforeSelCount,
                insertedText: insertedText,
                insertedCharCount: insertedText.count,
                commitWaitMs: stabilized.waitMs,
                commitStatus: commitStatusStr,
                utteranceSource: utteranceSource,
                phonemes: phonemes,
                top3: top3,
                probabilities: probItems,
                neuralLatencyMs: decision.latencyMs,
                guardrailRejection: decision.guardrailRejection,
                rawTopCommand: decision.rawTopCommand.canonicalName,
                rawTopProb: decision.rawTopProb,
                passProb: decision.passProb,
                finalCommand: decision.command.canonicalName,
                finalLabel: decision.command.displayName,
                finalShortcut: decision.command.shortcutDisplay,
                decisionSource: decision.source.rawValue,
                executionMode: cfg.executionMode.rawValue,
                actionKind: actionKind,
                actionResult: actionResult
            )
            self.recordSession(record)
        }
    }

    private func recordSession(_ record: SessionRecord) {
        telemetryLock.lock()
        sessionsHistory.insert(record, at: 0)
        if sessionsHistory.count > 50 {
            sessionsHistory.removeLast(sessionsHistory.count - 50)
        }
        telemetryLock.unlock()

        SidecarLogger.shared.info(
            "[Session #\(record.id)] mode=\(record.executionMode) text='\(record.insertedText)' -> \(record.finalCommand) (\(record.actionResult))"
        )
        onSessionRecorded?(record)
    }

    private func recordGrayZone(_ entry: GrayZoneEntry) {
        telemetryLock.lock()
        grayZoneEntries.insert(entry, at: 0)
        if grayZoneEntries.count > 100 {
            grayZoneEntries.removeLast(grayZoneEntries.count - 100)
        }
        let copy = grayZoneEntries
        telemetryLock.unlock()

        Self.saveGrayZoneLog(copy)
        onGrayZoneRecorded?(entry)
    }

    private static func buildProbabilityItems(_ probs: [Float]) -> [ClassProbabilityItem] {
        var items: [ClassProbabilityItem] = []
        items.reserveCapacity(VoiceCommand.allCases.count)
        for cmd in VoiceCommand.allCases {
            let p = cmd.rawValue < probs.count ? probs[cmd.rawValue] : 0
            items.append(ClassProbabilityItem(
                id: cmd.rawValue,
                canonicalName: cmd.canonicalName,
                displayName: cmd.displayName,
                shortcut: cmd.shortcutDisplay,
                prob: p
            ))
        }
        return items
    }

    private static func loadGrayZoneLog() -> [GrayZoneEntry] {
        let url = URL(fileURLWithPath: SidecarConfig.grayZoneLogPath)
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([GrayZoneEntry].self, from: data) else {
            return []
        }
        return decoded
    }

    private static func saveGrayZoneLog(_ entries: [GrayZoneEntry]) {
        let url = URL(fileURLWithPath: SidecarConfig.grayZoneLogPath)
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(entries)
            try data.write(to: url, options: .atomic)
        } catch {
            SidecarLogger.shared.debug("Could not persist gray-zone log: \(error.localizedDescription)")
        }
    }
}
