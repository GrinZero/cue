import Cocoa
import CoreGraphics
import Foundation
import QuartzCore

// MARK: - Pure Conditional Key-Interception State Machine (Unit-Testable, Zero .flagsChanged)

enum GhostKeyDecision: Equatable, Sendable {
    case passThrough
    case confirmAndConsume
    case dismissAndConsume
    case dismissAndPassThrough
    case consumePairedKeyUp
}

/// Lock-protected state machine for the 1.5s Ghost Transform confirmation window.
/// - Only intercepts a single plain `Tab` (`keyCode == 48`) or `Esc` (`keyCode == 53`) while the pill is visible.
/// - Any other regular typing key immediately dismisses the pill WITHOUT swallowing the user's keystroke.
/// - Consumes paired `keyUp` for consumed `Tab`/`Esc` so no orphan keyUp leaks to foreground apps.
/// - NEVER registers or inspects `.flagsChanged` in any `CGEventTap`.
final class GhostTransformState: @unchecked Sendable {
    static let keyCodeTab: Int64 = 48
    static let keyCodeEscape: Int64 = 53
    static let keyCodeFn: Int64 = 63

    private let lock = NSLock()
    private var active: Bool = false
    private var pendingSuppressedTabKeyUp: Bool = false
    private var pendingSuppressedEscKeyUp: Bool = false

    var isActive: Bool {
        lock.lock()
        defer { lock.unlock() }
        return active
    }

    func activate() {
        lock.lock()
        active = true
        pendingSuppressedTabKeyUp = false
        pendingSuppressedEscKeyUp = false
        lock.unlock()
    }

    func deactivate() {
        lock.lock()
        active = false
        lock.unlock()
    }

    func resetAll() {
        lock.lock()
        active = false
        pendingSuppressedTabKeyUp = false
        pendingSuppressedEscKeyUp = false
        lock.unlock()
    }

    func handleKeyEvent(
        keyCode: Int64,
        isKeyDown: Bool,
        isAutoRepeat: Bool,
        hasSystemModifiers: Bool
    ) -> GhostKeyDecision {
        lock.lock()
        defer { lock.unlock() }

        // Always pair-consume keyUp for a Tab/Esc that we already swallowed on keyDown.
        if !isKeyDown {
            if keyCode == Self.keyCodeTab && pendingSuppressedTabKeyUp {
                pendingSuppressedTabKeyUp = false
                return .consumePairedKeyUp
            }
            if keyCode == Self.keyCodeEscape && pendingSuppressedEscKeyUp {
                pendingSuppressedEscKeyUp = false
                return .consumePairedKeyUp
            }
            return .passThrough
        }

        // Ignore auto-repeat while a swallowed Tab/Esc is still held down.
        if isAutoRepeat {
            if (keyCode == Self.keyCodeTab && pendingSuppressedTabKeyUp)
                || (keyCode == Self.keyCodeEscape && pendingSuppressedEscKeyUp) {
                return .consumePairedKeyUp
            }
        }

        guard active else {
            return .passThrough
        }

        // Plain Tab (no Cmd/Ctrl/Opt/Shift) confirms the Ghost Transform immediately.
        if keyCode == Self.keyCodeTab && !hasSystemModifiers {
            active = false
            pendingSuppressedTabKeyUp = true
            return .confirmAndConsume
        }

        // Plain Esc silently dismisses the Ghost Pill.
        if keyCode == Self.keyCodeEscape && !hasSystemModifiers {
            active = false
            pendingSuppressedEscKeyUp = true
            return .dismissAndConsume
        }

        // Ignore bare Fn key edge; any other keystroke dismisses the pill without swallowing the user's input.
        if keyCode == Self.keyCodeFn {
            return .passThrough
        }

        active = false
        return .dismissAndPassThrough
    }
}

// MARK: - Non-Activating Dual-Mode Ghost Transform Pill UI

private final class NonActivatingGhostPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class GhostPillClickView: NSVisualEffectView {
    var onClick: (() -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }
}

struct GhostPillPresentation: Equatable, Sendable {
    let spokenText: String
    let targetCommand: String
    let isDestructive: Bool
    let isFillOnly: Bool
    let timeoutSeconds: TimeInterval
    /// `nil` automatically tracks macOS effective Dark / Light appearance.
    let darkModeOverride: Bool?

    init(
        spokenText: String,
        targetCommand: String,
        isDestructive: Bool,
        isFillOnly: Bool,
        timeoutSeconds: TimeInterval = 1.5,
        darkModeOverride: Bool? = nil
    ) {
        self.spokenText = spokenText
        self.targetCommand = targetCommand
        self.isDestructive = isDestructive
        self.isFillOnly = isFillOnly
        self.timeoutSeconds = timeoutSeconds
        self.darkModeOverride = darkModeOverride
    }
}

/// Manages the transient non-activating Ghost Transform Pill (`• 压缩它 → /compact  [Tab 变身]`),
/// dark/light dual-mode glass aesthetics aligned with `BoundlessTheme`, 1.5s hairline countdown,
/// non-activating click confirmation, and conditional single-`Tab` / `Esc` key handling.
final class GhostTransformController: @unchecked Sendable {
    private let state = GhostTransformState()
    private let windowLock = NSLock()
    private var currentWindowID: CGWindowID = 0

    // Main-thread UI state
    private var panel: NonActivatingGhostPanel?
    private var progressLayer: CALayer?
    private var dismissWorkItem: DispatchWorkItem?
    private var onConfirmCallback: (() -> Void)?
    private var onDismissCallback: (() -> Void)?

    var isPendingConfirmation: Bool {
        state.isActive
    }

    var windowID: CGWindowID {
        windowLock.lock()
        defer { windowLock.unlock() }
        return currentWindowID
    }

    /// Hook called synchronously from `SidecarCoordinator.handleTapEvent` for `.keyDown`/`.keyUp`.
    /// Returns `true` when the key event must be consumed (`Tab` confirm or `Esc` dismiss + paired `keyUp`).
    func handleTapKeyEvent(
        keyCode: Int64,
        isKeyDown: Bool,
        isAutoRepeat: Bool,
        hasSystemModifiers: Bool
    ) -> Bool {
        let decision = state.handleKeyEvent(
            keyCode: keyCode,
            isKeyDown: isKeyDown,
            isAutoRepeat: isAutoRepeat,
            hasSystemModifiers: hasSystemModifiers
        )
        switch decision {
        case .passThrough:
            return false
        case .consumePairedKeyUp:
            return true
        case .confirmAndConsume:
            DispatchQueue.main.async { [weak self] in
                self?.confirmOnMain()
            }
            return true
        case .dismissAndConsume:
            DispatchQueue.main.async { [weak self] in
                self?.dismissOnMain(animated: true)
            }
            return true
        case .dismissAndPassThrough:
            DispatchQueue.main.async { [weak self] in
                self?.dismissOnMain(animated: true)
            }
            return false
        }
    }

    /// Displays the non-activating Ghost Pill near the bottom-center of the active screen (or explicit anchor).
    func present(
        presentation: GhostPillPresentation,
        anchorBottomLeft: NSPoint? = nil,
        onConfirm: @escaping () -> Void,
        onDismiss: (() -> Void)? = nil
    ) {
        state.activate()
        let work: () -> Void = { [weak self] in
            self?.showOnMain(
                presentation: presentation,
                anchorBottomLeft: anchorBottomLeft,
                onConfirm: onConfirm,
                onDismiss: onDismiss
            )
        }
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }

    func confirmActive() {
        state.deactivate()
        let work: () -> Void = { [weak self] in
            self?.confirmOnMain()
        }
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }

    func dismissActive(animated: Bool = true) {
        state.deactivate()
        let work: () -> Void = { [weak self] in
            self?.dismissOnMain(animated: animated)
        }
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }

    func shutdown() {
        state.resetAll()
        let work = { [weak self] in
            guard let self = self else { return }
            self.dismissWorkItem?.cancel()
            self.dismissWorkItem = nil
            self.onConfirmCallback = nil
            self.onDismissCallback = nil
            self.panel?.orderOut(nil)
            self.panel = nil
            self.setWindowID(0)
        }
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.sync(execute: work)
        }
    }

    // MARK: - Main-Thread Rendering

    private static func resolveDarkMode(override: Bool?) -> Bool {
        if let explicit = override { return explicit }
        let appearance = NSApp?.effectiveAppearance ?? NSAppearance.currentDrawing()
        let match = appearance.bestMatch(from: [.darkAqua, .aqua])
        return match == .darkAqua
    }

    private func showOnMain(
        presentation: GhostPillPresentation,
        anchorBottomLeft: NSPoint?,
        onConfirm: @escaping () -> Void,
        onDismiss: (() -> Void)?
    ) {
        dispatchPrecondition(condition: .onQueue(.main))
        dismissWorkItem?.cancel()
        dismissWorkItem = nil
        onConfirmCallback = onConfirm
        onDismissCallback = onDismiss

        let dark = Self.resolveDarkMode(override: presentation.darkModeOverride)

        // Restrained BoundlessTheme-aligned dual-mode palette (Less is more)
        let accentColor: NSColor = presentation.isDestructive
            ? (dark ? NSColor(calibratedRed: 0.935, green: 0.440, blue: 0.440, alpha: 1.0)
                    : NSColor(calibratedRed: 0.780, green: 0.210, blue: 0.200, alpha: 1.0))
            : (dark ? NSColor(calibratedRed: 0.310, green: 0.851, blue: 0.875, alpha: 1.0)
                    : NSColor(calibratedRed: 0.039, green: 0.557, blue: 0.627, alpha: 1.0))

        let spokenColor = dark
            ? NSColor(calibratedRed: 0.62, green: 0.67, blue: 0.75, alpha: 1.0)
            : NSColor(calibratedRed: 0.38, green: 0.43, blue: 0.52, alpha: 1.0)
        let arrowColor = dark
            ? NSColor.white.withAlphaComponent(0.32)
            : NSColor.black.withAlphaComponent(0.28)
        let cmdColor = dark
            ? NSColor(calibratedRed: 0.949, green: 0.961, blue: 0.980, alpha: 1.0)
            : NSColor(calibratedRed: 0.067, green: 0.094, blue: 0.141, alpha: 1.0)
        let hintBg = dark
            ? NSColor.white.withAlphaComponent(0.09)
            : NSColor.black.withAlphaComponent(0.06)
        let hintColor = dark
            ? NSColor(calibratedRed: 0.84, green: 0.88, blue: 0.94, alpha: 1.0)
            : NSColor(calibratedRed: 0.22, green: 0.26, blue: 0.34, alpha: 1.0)

        let spokenDisplay = Self.truncateDisplay(presentation.spokenText, maxChars: 14)
        let cmdDisplay = Self.truncateDisplay(presentation.targetCommand, maxChars: 34)

        let spokenLabel = NSTextField(labelWithString: spokenDisplay)
        spokenLabel.font = NSFont.systemFont(ofSize: 12.5, weight: .regular)
        spokenLabel.textColor = spokenColor
        spokenLabel.sizeToFit()

        let arrowLabel = NSTextField(labelWithString: "→")
        arrowLabel.font = NSFont.systemFont(ofSize: 12.0, weight: .medium)
        arrowLabel.textColor = arrowColor
        arrowLabel.sizeToFit()

        let cmdLabel = NSTextField(labelWithString: cmdDisplay)
        cmdLabel.font = NSFont.monospacedSystemFont(ofSize: 13.0, weight: .semibold)
        cmdLabel.textColor = presentation.isDestructive ? accentColor : cmdColor
        cmdLabel.sizeToFit()

        let hintText = presentation.isFillOnly ? "Tab 仅填入 · 不发送" : "Tab 变身"
        let hintLabel = NSTextField(labelWithString: hintText)
        hintLabel.font = NSFont.systemFont(ofSize: 11.0, weight: .medium)
        hintLabel.textColor = presentation.isDestructive ? accentColor : hintColor
        hintLabel.sizeToFit()

        let dotSize: CGFloat = 6.5
        let padL: CGFloat = 14
        let padR: CGFloat = 10
        let gap: CGFloat = 8
        let hintPadX: CGFloat = 8
        let hintW = hintLabel.frame.width + hintPadX * 2
        let pillH: CGFloat = 34
        let pillW = min(
            560.0,
            ceil(
                padL + dotSize + gap +
                spokenLabel.frame.width + 6 +
                arrowLabel.frame.width + 6 +
                cmdLabel.frame.width + 12 +
                hintW + padR
            )
        )

        let p: NonActivatingGhostPanel
        if let existing = panel {
            p = existing
        } else {
            p = NonActivatingGhostPanel(
                contentRect: NSRect(x: 0, y: 0, width: pillW, height: pillH),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.isFloatingPanel = true
            p.level = .statusBar
            p.backgroundColor = .clear
            p.isOpaque = false
            p.hasShadow = true
            p.ignoresMouseEvents = false
            p.hidesOnDeactivate = false
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            self.panel = p
        }

        let blur = GhostPillClickView(frame: NSRect(x: 0, y: 0, width: pillW, height: pillH))
        blur.material = dark ? .hudWindow : .popover
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        blur.wantsLayer = true
        blur.layer?.cornerRadius = pillH / 2.0
        blur.layer?.cornerCurve = .continuous
        blur.layer?.masksToBounds = true
        blur.layer?.borderWidth = 0.75
        blur.layer?.borderColor = (presentation.isDestructive
            ? accentColor.withAlphaComponent(dark ? 0.56 : 0.45)
            : (dark ? NSColor.white.withAlphaComponent(0.16) : NSColor.black.withAlphaComponent(0.11))).cgColor
        blur.onClick = { [weak self] in
            self?.confirmActive()
        }

        // Disciplined obsidian / ceramic tint layer (AppKit overrides NSVisualEffectView.layer.backgroundColor)
        let tintLayer = NSView(frame: NSRect(x: 0, y: 0, width: pillW, height: pillH))
        tintLayer.wantsLayer = true
        tintLayer.layer?.backgroundColor = (dark
            ? NSColor(calibratedRed: 0.063, green: 0.078, blue: 0.114, alpha: 0.84)
            : NSColor(calibratedRed: 0.976, green: 0.984, blue: 0.996, alpha: 0.88)).cgColor
        blur.addSubview(tintLayer)

        // Status dot
        let dot = NSView(frame: NSRect(x: padL, y: (pillH - dotSize) / 2.0, width: dotSize, height: dotSize))
        dot.wantsLayer = true
        dot.layer?.cornerRadius = dotSize / 2.0
        dot.layer?.backgroundColor = accentColor.cgColor
        blur.addSubview(dot)

        var x = padL + dotSize + gap
        spokenLabel.frame.origin = NSPoint(x: x, y: (pillH - spokenLabel.frame.height) / 2.0)
        blur.addSubview(spokenLabel)
        x += spokenLabel.frame.width + 6

        arrowLabel.frame.origin = NSPoint(x: x, y: (pillH - arrowLabel.frame.height) / 2.0)
        blur.addSubview(arrowLabel)
        x += arrowLabel.frame.width + 6

        cmdLabel.frame.origin = NSPoint(x: x, y: (pillH - cmdLabel.frame.height) / 2.0)
        blur.addSubview(cmdLabel)
        x += cmdLabel.frame.width + 12

        // Clickable Tab keycap chip
        let hintChip = NSView(frame: NSRect(x: x, y: 6, width: hintW, height: pillH - 12))
        hintChip.wantsLayer = true
        hintChip.layer?.cornerRadius = (pillH - 12) / 2.0
        hintChip.layer?.backgroundColor = (presentation.isDestructive
            ? accentColor.withAlphaComponent(dark ? 0.16 : 0.11)
            : hintBg).cgColor
        hintLabel.frame.origin = NSPoint(x: hintPadX, y: (hintChip.frame.height - hintLabel.frame.height) / 2.0)
        hintChip.addSubview(hintLabel)
        blur.addSubview(hintChip)

        // Hairline 1.5pt countdown progress bar along bottom edge
        let barWidth = max(8.0, pillW - 28.0)
        let bar = CALayer()
        bar.backgroundColor = accentColor.withAlphaComponent(0.68).cgColor
        bar.anchorPoint = CGPoint(x: 0, y: 0)
        bar.bounds = CGRect(x: 0, y: 0, width: barWidth, height: 1.5)
        bar.position = CGPoint(x: 14, y: 0)
        bar.cornerRadius = 0.75
        blur.layer?.addSublayer(bar)
        self.progressLayer = bar

        let origin = anchorBottomLeft ?? Self.defaultAnchorOrigin(pillWidth: pillW, pillHeight: pillH)
        p.contentView = blur
        p.setFrame(NSRect(x: origin.x, y: origin.y, width: pillW, height: pillH), display: true)
        p.alphaValue = 0.0
        p.orderFrontRegardless()
        setWindowID(CGWindowID(p.windowNumber))

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.13
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            p.animator().alphaValue = 1.0
        }

        if presentation.timeoutSeconds > 0 {
            let anim = CABasicAnimation(keyPath: "bounds.size.width")
            anim.fromValue = barWidth
            anim.toValue = 0.0
            anim.duration = presentation.timeoutSeconds
            anim.fillMode = .forwards
            anim.isRemovedOnCompletion = false
            bar.add(anim, forKey: "countdown")

            let work = DispatchWorkItem { [weak self] in
                self?.dismissActive(animated: true)
            }
            dismissWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + presentation.timeoutSeconds, execute: work)
        }
    }

    private func confirmOnMain() {
        dispatchPrecondition(condition: .onQueue(.main))
        dismissWorkItem?.cancel()
        dismissWorkItem = nil
        let cb = onConfirmCallback
        onConfirmCallback = nil
        onDismissCallback = nil
        hidePanelOnMain(animated: true)
        cb?()
    }

    private func dismissOnMain(animated: Bool) {
        dispatchPrecondition(condition: .onQueue(.main))
        dismissWorkItem?.cancel()
        dismissWorkItem = nil
        let cb = onDismissCallback
        onConfirmCallback = nil
        onDismissCallback = nil
        hidePanelOnMain(animated: animated)
        cb?()
    }

    private func hidePanelOnMain(animated: Bool) {
        guard let p = panel else { return }
        if animated {
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.15
                p.animator().alphaValue = 0.0
            }, completionHandler: { [weak self, weak p] in
                DispatchQueue.main.async {
                    p?.orderOut(nil)
                    if self?.state.isActive == false {
                        self?.setWindowID(0)
                    }
                }
            })
        } else {
            p.orderOut(nil)
            setWindowID(0)
        }
    }

    private func setWindowID(_ id: CGWindowID) {
        windowLock.lock()
        currentWindowID = id
        windowLock.unlock()
    }

    private static func defaultAnchorOrigin(pillWidth: CGFloat, pillHeight: CGFloat) -> NSPoint {
        let screen = NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let x = visible.midX - pillWidth / 2.0
        let y = visible.minY + 92.0
        return NSPoint(x: max(visible.minX + 16, min(visible.maxX - pillWidth - 16, x)), y: y)
    }

    private static func truncateDisplay(_ text: String, maxChars: Int) -> String {
        guard text.count > maxChars, maxChars > 2 else { return text }
        return String(text.prefix(maxChars - 1)) + "…"
    }
}
