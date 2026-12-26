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

    var hadSelection: Bool {
        if let sel = beforeSelectedText, !sel.isEmpty { return true }
        if let rng = beforeRange, rng.length > 0 { return true }
        return false
    }

    var inTextField: Bool {
        beforeValue != nil
    }
}

struct AXStabilizedResult {
    let afterValue: String?
    let diff: TextDiffResult
    let waitMs: Int
    let overlayWasSeen: Bool
    let overlayDismissed: Bool
}

enum AXHelper {
    private static let manualAccessibilityAttr: CFString = "AXManualAccessibility" as CFString
    private static let weTypeOwnerNames: Set<String> = ["微信输入法", "WeType"]

    /// Silently enables `AXManualAccessibility = true` on `pid` so Electron/Chromium apps
    /// (such as Orca, VSCode, Slack, Feishu) construct their full AX tree ahead of time.
    /// Benign errors (like `kAXErrorAttributeUnsupported` on native Cocoa/Chrome) are ignored.
    @discardableResult
    static func prewarmManualAccessibility(for pid: pid_t, appName: String = "") -> AXError {
        guard pid > 0, pid != getpid() else { return .invalidUIElement }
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
        // Set a short messaging timeout so an unresponsive app can NEVER stall our callback
        AXUIElementSetMessagingTimeout(appEl, 0.08)

        let focused = copyFocusedElement(appEl: appEl)
        let role = focused.flatMap { copyStringAttr($0, kAXRoleAttribute) }
        var beforeValue = focused.flatMap { copyStringAttr($0, kAXValueAttribute) }
        let beforeRange = focused.flatMap { copyRangeAttr($0, kAXSelectedTextRangeAttribute) }
        var beforeSelectedText = focused.flatMap { copyStringAttr($0, kAXSelectedTextAttribute) }

        // Ensure non-editable container elements (e.g. AXGroup with empty value) aren't mistaken for text fields
        if let r = role, !isLikelyTextRole(r, hasValue: beforeValue != nil, element: focused) {
            beforeValue = nil
        }

        // Fallback: if `AXSelectedText` wasn't returned directly (common in some Electron WebAreas),
        // extract the selected substring safely using `beforeValue` + `beforeRange`.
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
            beforeRange: beforeRange
        )
    }

    static func currentFrontmostPid() -> pid_t {
        NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
    }

    static func readCurrentValue(for snapshot: AXTextSnapshot) -> String? {
        if let el = snapshot.focusedElement, let val = copyStringAttr(el, kAXValueAttribute) {
            return val
        }
        guard snapshot.appPid > 0 else { return nil }
        let appEl = AXUIElementCreateApplication(snapshot.appPid)
        AXUIElementSetMessagingTimeout(appEl, 0.08)
        if let el = copyFocusedElement(appEl: appEl), let val = copyStringAttr(el, kAXValueAttribute) {
            return val
        }
        return nil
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

    /// Waits after `Fn Up` until WeType's floating overlay dismisses and `AXValue` stabilizes
    /// for `stableMs` (default 80ms), capped at `maxWaitMs` (default 1200ms).
    /// Periodically checks `isCancelled()` so a new `Fn Down` immediately aborts stale polling.
    static func waitForWeTypeCommit(
        snapshot: AXTextSnapshot,
        stableMs: Int = 80,
        overlayGraceMs: Int = 220,
        maxWaitMs: Int = 1200,
        isCancelled: () -> Bool
    ) -> AXStabilizedResult {
        guard let beforeVal = snapshot.beforeValue else {
            return AXStabilizedResult(
                afterValue: nil,
                diff: .empty,
                waitMs: 0,
                overlayWasSeen: isWeTypeOverlayVisible(),
                overlayDismissed: true
            )
        }

        let start = ProcessInfo.processInfo.systemUptime
        var lastValue = readCurrentValue(for: snapshot) ?? beforeVal
        var lastChangeTime = start
        var hasChanged = (lastValue != beforeVal)
        var overlaySeen = isWeTypeOverlayVisible()
        var overlayHideTime: TimeInterval? = overlaySeen ? nil : start

        let stableSec = Double(stableMs) / 1000.0
        let graceSec = Double(overlayGraceMs) / 1000.0
        let maxWaitSec = Double(maxWaitMs) / 1000.0

        while !isCancelled() {
            let now = ProcessInfo.processInfo.systemUptime
            let elapsed = now - start

            let overlayNow = isWeTypeOverlayVisible()
            if overlayNow {
                overlaySeen = true
                overlayHideTime = nil
            } else if overlayHideTime == nil {
                overlayHideTime = now
            }

            if let cur = readCurrentValue(for: snapshot), cur != lastValue {
                lastValue = cur
                lastChangeTime = now
                if cur != beforeVal {
                    hasChanged = true
                }
            }

            // Completion condition 1: WeType overlay is gone AND text has changed AND remained stable for `stableMs`
            if !overlayNow && hasChanged && (now - lastChangeTime) >= stableSec {
                if let hideT = overlayHideTime, (now - hideT) >= stableSec {
                    break
                }
            }

            // Completion condition 2: Overlay already disappeared, no text ever appeared after grace window
            if !overlayNow && !hasChanged, let hideT = overlayHideTime, (now - hideT) >= graceSec && elapsed >= graceSec {
                break
            }

            // Hard upper bound timeout
            if elapsed >= maxWaitSec {
                break
            }

            usleep(20_000) // 20ms poll cadence
        }

        let waitMs = Int((ProcessInfo.processInfo.systemUptime - start) * 1000.0)
        let diff = PrefixSuffixDiff.compute(
            beforeValue: beforeVal,
            beforeRange: snapshot.beforeRange,
            afterValue: lastValue
        )
        return AXStabilizedResult(
            afterValue: lastValue,
            diff: diff,
            waitMs: waitMs,
            overlayWasSeen: overlaySeen,
            overlayDismissed: !isWeTypeOverlayVisible()
        )
    }

    // MARK: - Private AX Utilities

    private static func copyFocusedElement(appEl: AXUIElement) -> AXUIElement? {
        var val: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(appEl, kAXFocusedUIElementAttribute as CFString, &val)
        if err == .success, let v = val, CFGetTypeID(v) == AXUIElementGetTypeID() {
            return (v as! AXUIElement)
        }
        // System-wide fallback
        let sysEl = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(sysEl, 0.08)
        var sysVal: CFTypeRef?
        if AXUIElementCopyAttributeValue(sysEl, kAXFocusedUIElementAttribute as CFString, &sysVal) == .success,
           let sv = sysVal, CFGetTypeID(sv) == AXUIElementGetTypeID() {
            return (sv as! AXUIElement)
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
        // Some Electron contenteditable elements expose AXWebArea or AXGroup with AXSelectedTextRange
        if copyRangeAttr(el, kAXSelectedTextRangeAttribute) != nil {
            return true
        }
        return false
    }
}
