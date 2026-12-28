import Cocoa
import ApplicationServices
import CoreGraphics

struct AXTextSnapshot: @unchecked Sendable {
    let timestamp: TimeInterval
    let appPid: pid_t
    let bundleId: String
    let appName: String
    let focusedElement: AXUIElement?
    let role: String?
    let beforeValue: String?
    let beforeSelectedText: String?
    let beforeRange: CFRange?
    /// Non-empty placeholder candidates exposed by the focused control (e.g. `AXPlaceholderValue`
    /// or `AXDescription` on Chromium/Electron `contenteditable` fields).
    let placeholderCandidates: [String]

    init(
        timestamp: TimeInterval,
        appPid: pid_t,
        bundleId: String,
        appName: String,
        focusedElement: AXUIElement?,
        role: String?,
        beforeValue: String?,
        beforeSelectedText: String?,
        beforeRange: CFRange?,
        placeholderCandidates: [String] = []
    ) {
        self.timestamp = timestamp
        self.appPid = appPid
        self.bundleId = bundleId
        self.appName = appName
        self.focusedElement = focusedElement
        self.role = role
        self.beforeValue = beforeValue
        self.beforeSelectedText = beforeSelectedText
        self.beforeRange = beforeRange
        self.placeholderCandidates = placeholderCandidates
    }

    var hadSelection: Bool {
        if let sel = beforeSelectedText, !sel.isEmpty { return true }
        if let rng = beforeRange, rng.length > 0 { return true }
        return false
    }

    var inTextField: Bool {
        beforeValue != nil
    }

    var isBeforeValuePlaceholder: Bool {
        guard let before = beforeValue else { return false }
        return PrefixSuffixDiff.matchesPlaceholder(beforeValue: before, candidates: placeholderCandidates)
    }
}

/// Explicit commit-stabilization states (P1-1).
/// Only `.confirmed` allows post-commit rewriting in a text field!
enum AXCommitStatus: Equatable, Sendable {
    case confirmed
    case noChange
    case unconfirmedDraft
    case timedOut
    case cancelled
}

struct AXStabilizedResult: Equatable, Sendable {
    let status: AXCommitStatus
    let afterValue: String?
    let afterRange: CFRange?
    let diff: TextDiffResult
    let waitMs: Int
    let overlayWasSeen: Bool
    let overlayDismissed: Bool

    static func == (lhs: AXStabilizedResult, rhs: AXStabilizedResult) -> Bool {
        lhs.status == rhs.status &&
        lhs.afterValue == rhs.afterValue &&
        lhs.afterRange?.location == rhs.afterRange?.location &&
        lhs.afterRange?.length == rhs.afterRange?.length &&
        lhs.diff == rhs.diff &&
        lhs.waitMs == rhs.waitMs &&
        lhs.overlayWasSeen == rhs.overlayWasSeen &&
        lhs.overlayDismissed == rhs.overlayDismissed
    }
}

/// Injectable hooks for deterministic unit testing of `waitForWeTypeCommit` (all 4 P1-1 scenarios).
struct CommitPollHooks {
    let nowSec: () -> TimeInterval
    let readValue: () -> String?
    let readRange: () -> CFRange?
    let isOverlayVisible: () -> Bool
    let sleepStepMs: (Int) -> Void
}

enum TargetVerificationResult: Equatable, Sendable {
    case verified
    case failed(String)
}

enum AXHelper {
    private static let manualAccessibilityAttr: CFString = "AXManualAccessibility" as CFString
    private static let weTypeOwnerNames: Set<String> = ["微信输入法", "WeType"]

    /// Silently enables `AXManualAccessibility = true` on `pid` so Electron/Chromium apps
    /// (such as Orca, VSCode, Slack, Feishu) construct their full AX tree ahead of time.
    /// Never touches Input Method processes (WeType / 微信输入法) or Cue itself.
    /// Benign errors (like `kAXErrorAttributeUnsupported` on native Cocoa/Chrome) are ignored.
    @discardableResult
    static func prewarmManualAccessibility(for pid: pid_t, appName: String = "", bundleId: String = "") -> AXError {
        guard pid > 0, pid != getpid() else { return .invalidUIElement }
        if bundleId.localizedCaseInsensitiveContains("wetype")
            || weTypeOwnerNames.contains(appName)
            || appName.localizedCaseInsensitiveContains("WeType")
            || bundleId == "io.pocketlake.cue" {
            return .success
        }
        let appEl = AXUIElementCreateApplication(pid)
        let err = AXUIElementSetAttributeValue(appEl, manualAccessibilityAttr, kCFBooleanTrue)
        if err == .success {
            SidecarLogger.shared.debug("Pre-warmed AXManualAccessibility=true for '\(appName)' (pid=\(pid))")
        }
        return err
    }

    /// Captures the exact `t = 0ms` input field snapshot on `Fn Down` BEFORE WeType streams text.
    static func captureSnapshot() -> AXTextSnapshot {
        let now = ProcessInfo.processInfo.systemUptime
        guard let frontApp = NSWorkspace.shared.frontmostApplication else {
            return AXTextSnapshot(
                timestamp: now, appPid: 0, bundleId: "", appName: "",
                focusedElement: nil, role: nil,
                beforeValue: nil, beforeSelectedText: nil, beforeRange: nil
            )
        }

        let pid = frontApp.processIdentifier
        let bundleId = frontApp.bundleIdentifier ?? ""
        let appName = frontApp.localizedName ?? ""

        let appEl = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appEl, 0.08)

        let focused = copyFocusedElement(appEl: appEl)
        let role = focused.flatMap { copyStringAttr($0, kAXRoleAttribute) }
        var beforeValue = focused.flatMap { copyStringAttr($0, kAXValueAttribute) }
        let beforeRange = focused.flatMap { copyRangeAttr($0, kAXSelectedTextRangeAttribute) }
        var beforeSelectedText = focused.flatMap { copyStringAttr($0, kAXSelectedTextAttribute) }
        var placeholderCandidates: [String] = []
        if let ph = focused.flatMap({ copyStringAttr($0, kAXPlaceholderValueAttribute) }),
           !ph.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            placeholderCandidates.append(ph)
        }
        if let desc = focused.flatMap({ copyStringAttr($0, kAXDescriptionAttribute) }),
           !desc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           !placeholderCandidates.contains(desc) {
            placeholderCandidates.append(desc)
        }

        if let r = role, !isLikelyTextRole(r, hasValue: beforeValue != nil, element: focused) {
            beforeValue = nil
        }

        if (beforeSelectedText == nil || beforeSelectedText?.isEmpty == true),
           let val = beforeValue, let rng = beforeRange, rng.length > 0 {
            beforeSelectedText = PrefixSuffixDiff.extractSelectedText(from: val, range: rng)
        }

        return AXTextSnapshot(
            timestamp: now,
            appPid: pid,
            bundleId: bundleId,
            appName: appName,
            focusedElement: focused,
            role: role,
            beforeValue: beforeValue,
            beforeSelectedText: beforeSelectedText,
            beforeRange: beforeRange,
            placeholderCandidates: placeholderCandidates
        )
    }

    static func currentFrontmostPid() -> pid_t {
        NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
    }

    /// P0-2: ONLY reads from the original `snapshot.focusedElement` (never falls back to another control!).
    static func readCurrentValue(for snapshot: AXTextSnapshot) -> String? {
        guard let el = snapshot.focusedElement else { return nil }
        return copyStringAttr(el, kAXValueAttribute)
    }

    static func readCurrentRange(for snapshot: AXTextSnapshot) -> CFRange? {
        guard let el = snapshot.focusedElement else { return nil }
        return copyRangeAttr(el, kAXSelectedTextRangeAttribute)
    }

    /// Best-effort restoration of the original selection highlight range after restoring text.
    static func restoreSelectedRange(_ range: CFRange, for snapshot: AXTextSnapshot) {
        guard let el = snapshot.focusedElement else { return }
        var mutableRange = range
        if let axVal = AXValueCreate(.cfRange, &mutableRange) {
            _ = AXUIElementSetAttributeValue(el, kAXSelectedTextRangeAttribute as CFString, axVal)
        }
    }

    /// P0-2: Live pre-backspace verification of frontmost app PID, exact focused AX element identity
    /// (`CFEqual`), complete text value, and collapsed caret position immediately at insertion end.
    static func verifyTarget(
        snapshot: AXTextSnapshot,
        expectedValue: String,
        expectedCaretUTF16: Int
    ) -> TargetVerificationResult {
        if snapshot.appPid > 0 {
            let curPid = currentFrontmostPid()
            if curPid != snapshot.appPid {
                return .failed("frontmost_app_changed:\(snapshot.appPid)->\(curPid)")
            }
        }

        guard let origEl = snapshot.focusedElement else {
            return .failed("missing_focused_element")
        }

        // Verify the currently focused element in the target app is STILL the exact same control!
        let appEl = AXUIElementCreateApplication(snapshot.appPid)
        AXUIElementSetMessagingTimeout(appEl, 0.08)
        guard let liveFocused = copyFocusedElement(appEl: appEl) else {
            return .failed("live_focused_element_unreadable")
        }
        guard CFEqual(origEl, liveFocused) else {
            return .failed("focused_element_changed_within_app")
        }

        // Verify the full AXValue matches what we classified (no late WeType edit or manual typing)
        guard let liveValue = copyStringAttr(origEl, kAXValueAttribute) else {
            return .failed("live_value_unreadable")
        }
        guard liveValue == expectedValue else {
            return .failed("live_value_changed")
        }

        // Verify collapsed caret sits at the exact end of `insertedText`
        if let liveRange = copyRangeAttr(origEl, kAXSelectedTextRangeAttribute) {
            if liveRange.length != 0 || liveRange.location != expectedCaretUTF16 {
                return .failed("live_caret_mismatch:expected=\(expectedCaretUTF16),actual=\(liveRange.location)+\(liveRange.length)")
            }
        } else if snapshot.beforeRange != nil {
            // Range was readable at t=0ms but became unreadable -> fail closed
            return .failed("live_caret_unreadable")
        }

        return .verified
    }

    /// Checks whether WeType (`微信输入法`) currently has an on-screen recording/voice overlay window.
    static func isWeTypeOverlayVisible() -> Bool {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        for win in list {
            guard let owner = win[kCGWindowOwnerName as String] as? String,
                  weTypeOwnerNames.contains(owner) else {
                continue
            }
            let alpha = (win[kCGWindowAlpha as String] as? Double) ?? 1.0
            if alpha <= 0.01 { continue }
            if let bounds = win[kCGWindowBounds as String] as? [String: Any],
               let w = bounds["Width"] as? Double,
               let h = bounds["Height"] as? Double,
               w >= 40 && h >= 24 {
                return true
            }
        }
        return false
    }

    /// Waits after `Fn Up` until WeType's commit is explicitly confirmed.
    ///
    /// P1-1 Guarantees:
    /// - If WeType overlay WAS seen: waits until overlay disappears AND `AXValue` stabilizes for `stableMs`.
    ///   If overlay is still visible when `maxWaitMs` expires -> returns `.unconfirmedDraft` (NO rewrite!).
    /// - If WeType overlay was NEVER seen (e.g. window query missed it or hid early): uses conservative
    ///   extended stability (`noOverlayStableMs`, default 520ms) and first-text wait (`noOverlayFirstTextWaitMs`,
    ///   default 600ms) so cloud finalization at ~450ms is NOT preempted at 100ms!
    /// - On timeout without stability or on cancellation -> returns `.timedOut`/`.unconfirmedDraft`/`.cancelled` (NO rewrite!).
    static func waitForWeTypeCommit(
        snapshot: AXTextSnapshot,
        stableMs: Int = 80,
        overlayGraceMs: Int = 240,
        noOverlayStableMs: Int = 520,
        noOverlayFirstTextWaitMs: Int = 600,
        maxWaitMs: Int = 1400,
        pollStepMs: Int = 20,
        isCancelled: () -> Bool,
        hooks: CommitPollHooks? = nil
    ) -> AXStabilizedResult {
        let resolvedHooks = hooks ?? CommitPollHooks(
            nowSec: { ProcessInfo.processInfo.systemUptime },
            readValue: { readCurrentValue(for: snapshot) },
            readRange: { readCurrentRange(for: snapshot) },
            isOverlayVisible: { isWeTypeOverlayVisible() },
            sleepStepMs: { ms in usleep(useconds_t(ms) * 1000) }
        )

        guard let beforeVal = snapshot.beforeValue else {
            let visible = resolvedHooks.isOverlayVisible()
            return AXStabilizedResult(
                status: .noChange,
                afterValue: nil,
                afterRange: nil,
                diff: .empty,
                waitMs: 0,
                overlayWasSeen: visible,
                overlayDismissed: !visible
            )
        }

        let start = resolvedHooks.nowSec()
        var lastValue = resolvedHooks.readValue() ?? beforeVal
        var lastChangeTime = start
        var hasChanged = (lastValue != beforeVal)
        var overlaySeen = resolvedHooks.isOverlayVisible()
        var overlayHideTime: TimeInterval? = overlaySeen ? nil : start

        let stableSec = Double(stableMs) / 1000.0
        let graceSec = Double(overlayGraceMs) / 1000.0
        let noOverlayStableSec = Double(noOverlayStableMs) / 1000.0
        let noOverlayFirstSec = Double(noOverlayFirstTextWaitMs) / 1000.0
        let maxWaitSec = Double(maxWaitMs) / 1000.0

        var finalStatus: AXCommitStatus = .timedOut

        while true {
            if isCancelled() {
                finalStatus = .cancelled
                break
            }

            let now = resolvedHooks.nowSec()
            let elapsed = now - start

            let overlayNow = resolvedHooks.isOverlayVisible()
            if overlayNow {
                overlaySeen = true
                overlayHideTime = nil
            } else if overlayHideTime == nil {
                overlayHideTime = now
            }

            if let cur = resolvedHooks.readValue(), cur != lastValue {
                lastValue = cur
                lastChangeTime = now
                if cur != beforeVal {
                    hasChanged = true
                }
            }

            if overlaySeen {
                // Path A: We saw the WeType overlay! Confirm once overlay hides + text stabilizes.
                if !overlayNow, let hideT = overlayHideTime {
                    if hasChanged && (now - lastChangeTime) >= stableSec && (now - hideT) >= stableSec {
                        finalStatus = .confirmed
                        break
                    }
                    if !hasChanged && (now - hideT) >= graceSec {
                        finalStatus = .noChange
                        break
                    }
                }
            } else {
                // Path B: Overlay never observed; apply conservative cloud-finalization wait window!
                if hasChanged && (now - lastChangeTime) >= noOverlayStableSec {
                    finalStatus = .confirmed
                    break
                }
                if !hasChanged && elapsed >= noOverlayFirstSec {
                    finalStatus = .noChange
                    break
                }
            }

            if elapsed >= maxWaitSec {
                if overlayNow || hasChanged {
                    finalStatus = .unconfirmedDraft
                } else {
                    finalStatus = .timedOut
                }
                break
            }

            resolvedHooks.sleepStepMs(pollStepMs)
        }

        let waitMs = Int(round((resolvedHooks.nowSec() - start) * 1000.0))
        let overlayStillVisible = resolvedHooks.isOverlayVisible()
        let finalRange = resolvedHooks.readRange()

        let diff: TextDiffResult
        if finalStatus == .confirmed {
            diff = PrefixSuffixDiff.compute(
                beforeValue: beforeVal,
                beforeRange: snapshot.beforeRange,
                afterValue: lastValue,
                afterRange: finalRange,
                placeholderCandidates: snapshot.placeholderCandidates
            )
        } else {
            diff = .empty
        }

        return AXStabilizedResult(
            status: finalStatus,
            afterValue: lastValue,
            afterRange: finalRange,
            diff: diff,
            waitMs: waitMs,
            overlayWasSeen: overlaySeen,
            overlayDismissed: !overlayStillVisible
        )
    }

    // MARK: - Private AX Utilities

    private static func copyFocusedElement(appEl: AXUIElement) -> AXUIElement? {
        var val: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(appEl, kAXFocusedUIElementAttribute as CFString, &val)
        if err == .success, let v = val, CFGetTypeID(v) == AXUIElementGetTypeID() {
            return (v as! AXUIElement)
        }
        return nil
    }

    private static func copyStringAttr(_ el: AXUIElement, _ attr: String) -> String? {
        var val: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(el, attr as CFString, &val)
        guard err == .success, let s = val as? String else { return nil }
        return s
    }

    private static func copyRangeAttr(_ el: AXUIElement, _ attr: String) -> CFRange? {
        var val: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(el, attr as CFString, &val)
        guard err == .success, let v = val, CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
        let axv = v as! AXValue
        guard AXValueGetType(axv) == .cfRange else { return nil }
        var range = CFRange(location: 0, length: 0)
        if AXValueGetValue(axv, .cfRange, &range) {
            return range
        }
        return nil
    }

    private static func isLikelyTextRole(_ role: String, hasValue: Bool, element: AXUIElement?) -> Bool {
        let textRoles: Set<String> = ["AXTextArea", "AXTextField", "AXComboBox", "AXSearchField"]
        if textRoles.contains(role) { return true }
        guard hasValue, let el = element else { return false }
        var settable = DarwinBoolean(false)
        if AXUIElementIsAttributeSettable(el, kAXValueAttribute as CFString, &settable) == .success, settable.boolValue {
            return true
        }
        if copyRangeAttr(el, kAXSelectedTextRangeAttribute) != nil {
            return true
        }
        return false
    }
}
