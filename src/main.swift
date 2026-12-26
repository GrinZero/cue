import Cocoa
import CoreGraphics
import Darwin

// MARK: - Configuration
struct Config {
    var upButton: Int64 = 4        // ERGO M575 Upper/Front side button (Button 5 -> CGEvent buttonNumber 4)
    var downButton: Int64 = 3      // ERGO M575 Lower/Rear side button  (Button 4 -> CGEvent buttonNumber 3)
    var fnHoldDelay: TimeInterval = 0.19         // Hold >= 190ms on ▲ triggers Hold-Fn voice input
    var deleteHoldDelay: TimeInterval = 0.24     // Hold >= 240ms on ▼ triggers fast Delete auto-repeat
    var deleteRepeatInterval: TimeInterval = 0.045 // ~22 chars/sec smooth backspace repeat
    var chordHoldDelay: TimeInterval = 0.24      // Chord ▲+▼: Tap (<240ms) = F1, Hold (>=240ms) = ESC
}

var config = Config()
var shouldReplace = false

var args = CommandLine.arguments.dropFirst()
while let arg = args.first {
    args = args.dropFirst()
    switch arg {
    case "--swap-buttons":
        swap(&config.upButton, &config.downButton)
    case "--replace":
        shouldReplace = true
    case "--fn-hold-ms":
        if let valStr = args.first, let ms = Double(valStr) {
            config.fnHoldDelay = max(0.08, ms / 1000.0)
            args = args.dropFirst()
        }
    case "--del-hold-ms":
        if let valStr = args.first, let ms = Double(valStr) {
            config.deleteHoldDelay = max(0.10, ms / 1000.0)
            args = args.dropFirst()
        }
    case "--chord-hold-ms":
        if let valStr = args.first, let ms = Double(valStr) {
            config.chordHoldDelay = max(0.12, ms / 1000.0)
            args = args.dropFirst()
        }
    default:
        break
    }
}

func log(_ msg: String) {
    let df = DateFormatter()
    df.dateFormat = "HH:mm:ss.SSS"
    print("[\(df.string(from: Date()))] \(msg)")
    fflush(stdout)
}

// MARK: - Single-Instance Lock
let lockPath = "/tmp/m575-voice-helper.lock"
if shouldReplace, let oldPidStr = try? String(contentsOfFile: lockPath, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
   let oldPid = pid_t(oldPidStr), oldPid > 1, oldPid != getpid() {
    kill(oldPid, SIGTERM)
    usleep(150_000)
}

let lockFD = open(lockPath, O_CREAT | O_RDWR, 0o644)
if lockFD < 0 || flock(lockFD, LOCK_EX | LOCK_NB) != 0 {
    log("Another m575-voice-helper instance is already running. Pass --replace to restart it.")
    exit(0)
}
_ = ftruncate(lockFD, 0)
let pidData = "\(getpid())\n".data(using: .utf8)!
_ = pidData.withUnsafeBytes { write(lockFD, $0.baseAddress, pidData.count) }

// MARK: - Key Synthesis Helpers
let kVK_Return: CGKeyCode = 36
let kVK_Delete: CGKeyCode = 51
let kVK_Escape: CGKeyCode = 53
let kVK_Function: CGKeyCode = 63
let kVK_F1: CGKeyCode = 122

let eventSource = CGEventSource(stateID: .hidSystemState)

func currentUserModifiers() -> CGEventFlags {
    let raw = CGEventSource.flagsState(.combinedSessionState)
    return raw.intersection([.maskShift, .maskControl, .maskAlternate, .maskCommand])
}

func postKeyTap(_ keyCode: CGKeyCode, preserveModifiers: Bool = true, isFunctionKey: Bool = false, isAutorepeat: Bool = false) {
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
    guard let ev = CGEvent(keyboardEventSource: eventSource, virtualKey: kVK_Function, keyDown: isDown) else {
        return
    }
    var flags = currentUserModifiers()
    if isDown {
        flags.insert(.maskSecondaryFn)
    } else {
        flags.remove(.maskSecondaryFn)
    }
    ev.flags = flags
    ev.post(tap: .cghidEventTap)
}

// MARK: - State Machine (Serialized on Main RunLoop)
final class ButtonController {
    var isUpPressed = false
    var isDownPressed = false
    var fnIsActive = false
    var deleteRepeatActive = false

    // Chord (▲ + ▼) state:
    // chordActive = entered two-button chord during this press cycle (suppresses single-button Enter/Delete on release)
    // chordActionFired = true once either Hold->ESC or Release->F1 has fired for this chord cycle
    var chordActive = false
    var chordActionFired = false

    var upHoldTimer: DispatchSourceTimer?
    var downHoldTimer: DispatchSourceTimer?
    var deleteRepeatTimer: DispatchSourceTimer?
    var chordHoldTimer: DispatchSourceTimer?

    func cancelUpTimer() {
        upHoldTimer?.cancel()
        upHoldTimer = nil
    }

    func cancelDownTimers() {
        downHoldTimer?.cancel()
        downHoldTimer = nil
        deleteRepeatTimer?.cancel()
        deleteRepeatTimer = nil
        deleteRepeatActive = false
    }

    func cancelChordTimer() {
        chordHoldTimer?.cancel()
        chordHoldTimer = nil
    }

    func resetAll() {
        cancelUpTimer()
        cancelDownTimers()
        cancelChordTimer()
        if fnIsActive {
            postFnState(down: false)
            fnIsActive = false
            log("[RESET] Released active Fn state")
        }
        isUpPressed = false
        isDownPressed = false
        chordActive = false
        chordActionFired = false
    }

    func startChordCycle() {
        cancelUpTimer()
        cancelDownTimers()
        cancelChordTimer()
        chordActive = true
        chordActionFired = false

        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + config.chordHoldDelay)
        timer.setEventHandler { [weak self] in
            guard let self = self else { return }
            self.chordHoldTimer = nil
            guard self.chordActive && !self.chordActionFired && self.isUpPressed && self.isDownPressed else { return }
            self.chordActionFired = true
            log("[ACTION] Hold Chord (▲ + ▼) -> ESC")
            postKeyTap(kVK_Escape, preserveModifiers: true)
        }
        chordHoldTimer = timer
        timer.resume()
    }

    func handleMouseDown(button: Int64) {
        if button == config.upButton {
            guard !isUpPressed else { return }
            isUpPressed = true

            // Check for ▲ + ▼ simultaneous chord (if ▼ is already down and hasn't entered repeat mode yet)
            if isDownPressed && !deleteRepeatActive && !fnIsActive && !chordActive {
                startChordCycle()
                return
            }
            if chordActive { return }

            let timer = DispatchSource.makeTimerSource(queue: .main)
            timer.schedule(deadline: .now() + config.fnHoldDelay)
            timer.setEventHandler { [weak self] in
                guard let self = self else { return }
                self.upHoldTimer = nil
                guard self.isUpPressed && !self.isDownPressed && !self.chordActive else { return }
                self.fnIsActive = true
                log("[ACTION] Hold ▲ -> Fn DOWN (Voice Input Start)")
                postFnState(down: true)
            }
            upHoldTimer = timer
            timer.resume()

        } else if button == config.downButton {
            guard !isDownPressed else { return }
            isDownPressed = true

            // Check for ▲ + ▼ simultaneous chord (if ▲ is already down and hasn't entered Fn-Hold mode yet)
            if isUpPressed && !fnIsActive && !deleteRepeatActive && !chordActive {
                startChordCycle()
                return
            }
            if chordActive || fnIsActive { return }

            let timer = DispatchSource.makeTimerSource(queue: .main)
            timer.schedule(deadline: .now() + config.deleteHoldDelay)
            timer.setEventHandler { [weak self] in
                guard let self = self else { return }
                self.downHoldTimer = nil
                guard self.isDownPressed && !self.isUpPressed && !self.chordActive else { return }
                self.deleteRepeatActive = true
                log("[ACTION] Hold ▼ -> Fast Delete Repeat Start")
                postKeyTap(kVK_Delete, preserveModifiers: true, isAutorepeat: false)

                let rep = DispatchSource.makeTimerSource(queue: .main)
                rep.schedule(deadline: .now() + config.deleteRepeatInterval, repeating: config.deleteRepeatInterval)
                rep.setEventHandler { [weak self] in
                    guard let self = self, self.isDownPressed, self.deleteRepeatActive else { return }
                    postKeyTap(kVK_Delete, preserveModifiers: true, isAutorepeat: true)
                }
                self.deleteRepeatTimer = rep
                rep.resume()
            }
            downHoldTimer = timer
            timer.resume()
        }
    }

    func handleMouseUp(button: Int64) {
        if button == config.upButton {
            guard isUpPressed else { return }
            isUpPressed = false
            cancelUpTimer()

            if chordActive {
                cancelChordTimer()
                if !chordActionFired {
                    chordActionFired = true
                    log("[ACTION] Tap Chord (▲ + ▼) -> F1 (Screenshot)")
                    postKeyTap(kVK_F1, preserveModifiers: true, isFunctionKey: true)
                }
            } else if fnIsActive {
                fnIsActive = false
                log("[ACTION] Release ▲ -> Fn UP (Voice Input End)")
                postFnState(down: false)
            } else {
                log("[ACTION] Tap ▲ -> Enter")
                postKeyTap(kVK_Return, preserveModifiers: true)
            }

            if !isUpPressed && !isDownPressed {
                chordActive = false
                chordActionFired = false
            }

        } else if button == config.downButton {
            guard isDownPressed else { return }
            isDownPressed = false
            let wasRepeating = deleteRepeatActive
            cancelDownTimers()

            if chordActive {
                cancelChordTimer()
                if !chordActionFired {
                    chordActionFired = true
                    log("[ACTION] Tap Chord (▲ + ▼) -> F1 (Screenshot)")
                    postKeyTap(kVK_F1, preserveModifiers: true, isFunctionKey: true)
                }
            } else if wasRepeating {
                log("[ACTION] Release ▼ -> Fast Delete Repeat End")
            } else if !fnIsActive {
                log("[ACTION] Tap ▼ -> Delete (Backspace)")
                postKeyTap(kVK_Delete, preserveModifiers: true)
            }

            if !isUpPressed && !isDownPressed {
                chordActive = false
                chordActionFired = false
            }
        }
    }
}

let controller = ButtonController()
var globalEventTap: CFMachPort?

let eventCallback: CGEventTapCallBack = { _, type, event, _ in
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        log("[WARN] EventTap disabled (\(type.rawValue)), re-enabling...")
        controller.resetAll()
        if let tap = globalEventTap {
            CGEvent.tapEnable(tap: tap, enable: true)
        }
        return Unmanaged.passUnretained(event)
    }

    let btn = event.getIntegerValueField(.mouseEventButtonNumber)
    // Only intercept ERGO M575 side buttons (default 4 = ▲, 3 = ▼).
    // Middle click (btn == 2) and all other buttons pass right through untouched.
    guard btn == config.upButton || btn == config.downButton else {
        return Unmanaged.passUnretained(event)
    }

    switch type {
    case .otherMouseDown:
        controller.handleMouseDown(button: btn)
        return nil
    case .otherMouseUp:
        controller.handleMouseUp(button: btn)
        return nil
    case .otherMouseDragged:
        return nil
    default:
        return Unmanaged.passUnretained(event)
    }
}

// MARK: - Signal Handling & Startup
signal(SIGINT, SIG_IGN)
signal(SIGTERM, SIG_IGN)
let sigIntSrc = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
sigIntSrc.setEventHandler { controller.resetAll(); log("Exiting on SIGINT"); exit(0) }
sigIntSrc.resume()

let sigTermSrc = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
sigTermSrc.setEventHandler { controller.resetAll(); log("Exiting on SIGTERM"); exit(0) }
sigTermSrc.resume()

guard AXIsProcessTrusted() else {
    log("[ERROR] Accessibility permission (AXIsProcessTrusted) is false. Prompting system dialog...")
    let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
    _ = AXIsProcessTrustedWithOptions(opts)
    exit(1)
}

let mask: CGEventMask =
    (1 << CGEventType.otherMouseDown.rawValue) |
    (1 << CGEventType.otherMouseUp.rawValue) |
    (1 << CGEventType.otherMouseDragged.rawValue)

guard let tap = CGEvent.tapCreate(
    tap: .cgSessionEventTap,
    place: .headInsertEventTap,
    options: .defaultTap,
    eventsOfInterest: mask,
    callback: eventCallback,
    userInfo: nil
) else {
    log("[ERROR] Failed to create CGEventTap.")
    exit(1)
}

globalEventTap = tap
let runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
CGEvent.tapEnable(tap: tap, enable: true)

log("m575-voice-helper v2 started (PID \(getpid())). ▲=btn\(config.upButton) (Hold \(Int(config.fnHoldDelay*1000))ms=Fn, Tap=Enter), ▼=btn\(config.downButton) (Tap=Delete, Hold \(Int(config.deleteHoldDelay*1000))ms=Repeat Delete), ▲+▼ (Tap=F1, Hold \(Int(config.chordHoldDelay*1000))ms=ESC), Middle(btn2)=Passthrough.")
CFRunLoopRun()
