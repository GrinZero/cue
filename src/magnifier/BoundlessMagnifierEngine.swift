import Cocoa
import CoreGraphics
import IOSurface
import QuartzCore
import os

private final class DisplayLinkProxy: NSObject {
    private weak var owner: BoundlessMagnifierEngine?

    init(owner: BoundlessMagnifierEngine) {
        self.owner = owner
        super.init()
    }

    @objc func handleTick(_ link: CADisplayLink) {
        owner?.onDisplayLinkTick()
    }
}

/// High-cohesion, ultra-low-latency optical magnifier engine embedded directly into Cue.
/// - Zero-copy ScreenCaptureKit capture + self-exclusion of BOTH lens and host floating capsule/deck windows.
/// - 100% click-through & scroll-through lens (`ignoresMouseEvents = true`).
/// - ProMotion 120Hz native VSync (`CADisplayLink`) + immediate-first pointer coalescing + single-transaction GPU updates.
/// - Adaptive energy-saving refresh (up to 120Hz active -> 6Hz idle -> 3Hz deepIdle -> 0Hz paused with ZERO timers/capture).
/// - Driven seamlessly by the Boundless UI, global Carbon hotkeys (no bare ESC!), voice intents, and HTTP API.
public final class BoundlessMagnifierEngine: @unchecked Sendable {
    public let configPath: String
    public let lockPath: String
    public let port: UInt16

    private let captureEngine = ScreenCaptureEngine()
    private let lensController = BoundlessLensWindowController()
    private let hotkeyManager = MagnifierHotkeyManager()
    private var viewportController = DeadzoneViewportController()
    private let cursorGuard = SystemCursorGuard()

    // C-level nanosecond unfair lock for EventTap pointer sync & SCStream frame coalescing
    private var hotLock = os_unfair_lock_s()
    private var featureEnabledThreadSafeFlag: Bool = true
    private var enabledThreadSafeFlag: Bool = false
    private var displayLinkHighRateThreadSafe: Bool = false
    private var isStarted: Bool = false
    private var pendingQuartzCursor: CGPoint?
    private var pendingUserInteraction: Bool = false
    private var pendingCursorDispatchScheduled: Bool = false
    private var pendingSurface: IOSurface?
    private var pendingSurfaceDisplayID: CGDirectDisplayID = 0
    private var pendingSurfaceDispatchScheduled: Bool = false

    private var config: MagnifierConfig
    // Longer idle thresholds (4s / 15s) prevent SCStream.updateConfiguration() hitching during normal reading pauses
    // (ScreenCaptureKit is already dirty-rect event-driven and emits 0 frames while desktop content is static!).
    private var refreshController = AdaptiveRefreshController(
        movementDeadzonePt: 0.75,
        idleThresholdSec: 4.0,
        deepIdleThresholdSec: 15.0
    )
    private var displayLink: CADisplayLink?
    private var displayLinkProxy: DisplayLinkProxy?
    private var displayLinkScreenID: CGDirectDisplayID = 0
    private var displayLinkHighRate: Bool = false
    private var fallbackTrackingTimer: DispatchSourceTimer?
    private var screenParamsObserver: NSObjectProtocol?
    private var appActivateObserver: NSObjectProtocol?
    private var saveWorkItem: DispatchWorkItem?
    private var snapshotThrottleWorkItem: DispatchWorkItem?
    private var lastSnapshotEmitUptime: TimeInterval = 0

    private var cachedDisplays: [DisplayDescriptor] = []
    private var cachedPrimaryDisplayHeight: CGFloat = CGDisplayBounds(CGMainDisplayID()).height
    private var latestSurface: IOSurface?
    private var latestSurfaceDisplayID: CGDirectDisplayID = 0
    private var activeDisplay: DisplayDescriptor = DisplayDescriptor(
        displayID: CGMainDisplayID(),
        frame: CGRect(x: 0, y: 0, width: 1728, height: 1117),
        backingScaleFactor: 2.0,
        maxRefreshRateHz: 60
    )
    private var lastConfiguredCaptureEnabled: Bool = false
    private var lastConfiguredDisplayID: CGDirectDisplayID = 0
    private var lastConfiguredBackingScale: CGFloat = 0
    private var lastConfiguredTargetFPS: Int = -1
    private var lastCursor: CGPoint = .zero
    private var lastQuartzAppKitCursor: CGPoint?
    private var lastQuartzCursorUptime: TimeInterval = 0
    private var lastHideFailureLogUptime: TimeInterval = 0
    private var lastLayout: MagnifierFrameLayout?
    private var lastRenderUptime: TimeInterval = 0
    private var previewOverridePoint: CGPoint?
    private var previewOverrideUntil: TimeInterval = 0
    private var permissionState: CapturePermissionState = ScreenCaptureEngine.isPermissionGranted() ? .granted : .deniedWaiting
    private var excludedWindowCount: Int = 0
    private var lastError: String?

    /// Provides the frame of the Cue floating capsule/deck so the lens gracefully parks beside it while tuning.
    public var hostPanelFrameProvider: (() -> CGRect?)?
    /// Provides any additional Cue window IDs to exclude from ScreenCaptureKit so zero mirror artifacts occur.
    public var additionalExcludedWindowIDsProvider: (() -> Set<CGWindowID>)?
    /// Notifies Boundless UI whenever magnifier state changes (called on main queue).
    public var onSnapshotChanged: ((MagnifierRuntimeSnapshot) -> Void)?
    /// Optional hotkey trigger to toggle the Boundless Micro-Deck.
    public var onToggleDeckRequested: (() -> Void)?
    /// Optional concise feedback hook when zero-click Fn+wheel opens/closes the lens.
    public var onWheelFeedback: ((String) -> Void)?

    public init(config: MagnifierConfig, configPath: String, lockPath: String, port: UInt16) {
        var sanitized = config
        sanitized.sanitize()
        self.config = sanitized
        self.featureEnabledThreadSafeFlag = sanitized.featureEnabled
        self.enabledThreadSafeFlag = sanitized.featureEnabled && sanitized.enabled
        self.configPath = configPath
        self.lockPath = lockPath
        self.port = port

        wireCallbacks()
    }

    /// Lock-protected, main-thread-deadlock-free master feature flag for fast checks inside `CGEventTap` (~15 ns).
    public var isFeatureEnabledThreadSafe: Bool {
        os_unfair_lock_lock(&hotLock)
        let flag = featureEnabledThreadSafeFlag
        os_unfair_lock_unlock(&hotLock)
        return flag
    }

    /// Lock-protected, main-thread-deadlock-free active lens state for fast checks inside `CGEventTap` (~15 ns).
    public var isEnabledThreadSafe: Bool {
        os_unfair_lock_lock(&hotLock)
        let flag = featureEnabledThreadSafeFlag && enabledThreadSafeFlag
        os_unfair_lock_unlock(&hotLock)
        return flag
    }

    /// Runtime inspection helpers for zero-overhead teardown verification in unit tests.
    public var isDisplayDriverActive: Bool {
        displayLink != nil || fallbackTrackingTimer != nil
    }

    public var isObservingSystemEvents: Bool {
        screenParamsObserver != nil || appActivateObserver != nil
    }

    public var hasAllocatedLensWindow: Bool {
        lensController.hasAllocatedWindow
    }

    public var registeredHotkeyActions: Set<MagnifierHotkeyAction> {
        hotkeyManager.registeredActions
    }

    public func start() {
        dispatchPrecondition(condition: .onQueue(.main))
        isStarted = true
        refreshCachedDisplaysOnMain()
        if let first = cachedDisplays.first(where: { $0.displayID == CGMainDisplayID() }) ?? cachedDisplays.first {
            activeDisplay = first
        }

        if !config.featureEnabled {
            teardownFeatureHooksOnMain()
            hotkeyManager.registerAll(includeMagnifierHotkeys: false)
            emitSnapshotOnMain(immediate: true)
            return
        }

        attachSystemObserversOnMain()
        hotkeyManager.registerAll(includeMagnifierHotkeys: true)

        // Zero-overhead idle start when magnifier defaults to standby: no DisplayLink, no timer, no capture stream!
        if config.enabled {
            ensureDisplayDriverRunning(for: activeDisplay, highRate: true)
            tickTracking(forceRedraw: true, allowCaptureReconfigure: true)
        } else {
            stopDisplayDriver()
            lensController.hide()
            configureCaptureIfNeeded(enabled: false, display: activeDisplay, targetFPS: 0)
        }
        emitSnapshotOnMain(immediate: true)
    }

    public func stop() {
        isStarted = false
        if saveWorkItem != nil {
            saveWorkItem?.cancel()
            saveWorkItem = nil
            _ = config.save(to: configPath)
        }
        snapshotThrottleWorkItem?.cancel()
        snapshotThrottleWorkItem = nil
        teardownFeatureHooksOnMain()
        setThreadSafeFlags(featureEnabled: false, enabled: false)
        hotkeyManager.unregisterAll()
    }

    private func attachSystemObserversOnMain() {
        if screenParamsObserver == nil {
            screenParamsObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                guard let self = self else { return }
                self.refreshCachedDisplaysOnMain()
                if self.config.featureEnabled && self.config.enabled {
                    self.tickTracking(forceRedraw: true, allowCaptureReconfigure: true)
                }
            }
        }
        if appActivateObserver == nil {
            appActivateObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                guard let self = self, self.config.featureEnabled && self.config.enabled else { return }
                let now = ProcessInfo.processInfo.systemUptime
                _ = self.refreshController.noteInteraction(now: now)
                self.tickTracking(forceRedraw: false, allowCaptureReconfigure: true)
                // Re-check 50ms later in case WindowServer resets cursor visibility after app activation finishes
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                    guard let self = self, self.config.featureEnabled && self.config.enabled else { return }
                    self.tickTracking(forceRedraw: false, allowCaptureReconfigure: true)
                }
            }
        }
    }

    private func removeSystemObserversOnMain() {
        if let obs = screenParamsObserver {
            NotificationCenter.default.removeObserver(obs)
            screenParamsObserver = nil
        }
        if let obs = appActivateObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            appActivateObserver = nil
        }
    }

    /// Complete zero-overhead teardown when the screen magnification feature is disabled or engine stops:
    /// destroys the overlay window, stops capture & display link, removes observers, restores cursor, clears buffers.
    private func teardownFeatureHooksOnMain() {
        let now = ProcessInfo.processInfo.systemUptime
        stopDisplayDriver()
        removeSystemObserversOnMain()
        lastQuartzAppKitCursor = nil
        lastQuartzCursorUptime = 0
        lastLayout = nil
        previewOverridePoint = nil
        previewOverrideUntil = 0
        viewportController.reset()
        cursorGuard.restoreHardwareCursorIfNeeded()
        _ = refreshController.tick(cursor: lastCursor, enabled: false, now: now)
        lensController.destroyWindow()
        latestSurface = nil
        latestSurfaceDisplayID = 0
        lastConfiguredCaptureEnabled = false
        lastConfiguredTargetFPS = 0
        captureEngine.stop()
    }

    /// Pure coalescing decision helper (unit-testable & benchmarkable):
    /// When 120Hz `CADisplayLink` is actively driving VSync, high-frequency `mouseMoved` / `SCStream` frames
    /// stay purely in the lock-protected slot and drain ONCE per VSync (zero mid-frame redundant commits!).
    /// Immediate main-thread dispatch is used ONLY to wake from low-rate idle or on discrete clicks/keystrokes.
    public static func shouldDispatchImmediatelyToMain(
        displayLinkHighRate: Bool,
        isInteractionWake: Bool
    ) -> Bool {
        !displayLinkHighRate || isInteractionWake
    }

    /// High-frequency pointer tracking hook called from `CGEventTap` (`mouseMoved`, `*MouseDragged`, `scrollWheel`).
    /// Ultra-lightweight `os_unfair_lock` coalescing (~25 ns) — never blocks EventTap and coalesces into 120Hz VSync.
    public func updateCursorFromQuartzEvent(_ quartzPoint: CGPoint) {
        os_unfair_lock_lock(&hotLock)
        guard featureEnabledThreadSafeFlag && enabledThreadSafeFlag else {
            os_unfair_lock_unlock(&hotLock)
            return
        }
        pendingQuartzCursor = quartzPoint
        let needImmediate = Self.shouldDispatchImmediatelyToMain(
            displayLinkHighRate: displayLinkHighRateThreadSafe,
            isInteractionWake: false
        )
        let shouldDispatch = needImmediate && !pendingCursorDispatchScheduled
        if shouldDispatch {
            pendingCursorDispatchScheduled = true
        }
        os_unfair_lock_unlock(&hotLock)

        if shouldDispatch {
            DispatchQueue.main.async { [weak self] in
                self?.flushPendingQuartzCursorOnMain()
            }
        }
    }

    /// Ultra-lightweight (~25 ns) hook called from `CGEventTap` on clicks, plain scrollWheel, and typing
    /// while the magnifier is open so `SCStream` stays at native 120Hz (never lags at 3-6Hz behind visual cursor)
    /// and `SystemCursorGuard` immediately re-checks hardware cursor visibility after keystroke/click events.
    public func noteUserInteractionFromEventTap(quartzPoint: CGPoint?) {
        os_unfair_lock_lock(&hotLock)
        guard featureEnabledThreadSafeFlag && enabledThreadSafeFlag else {
            os_unfair_lock_unlock(&hotLock)
            return
        }
        if let pt = quartzPoint {
            pendingQuartzCursor = pt
        }
        pendingUserInteraction = true
        let shouldDispatch = !pendingCursorDispatchScheduled
        if shouldDispatch {
            pendingCursorDispatchScheduled = true
        }
        os_unfair_lock_unlock(&hotLock)

        if shouldDispatch {
            DispatchQueue.main.async { [weak self] in
                self?.flushPendingQuartzCursorOnMain()
            }
        }
    }

    /// Immediate thread-safe dismiss triggered from `CGEventTap` (`ESC` or `Fn/btn 4 + right-click`).
    /// Clears `isEnabledThreadSafe` synchronously so a follow-up `ESC` passes straight through to underlying apps,
    /// while preserving the user's configured `820×520` reading pane size.
    public func quickCancelFromEventTap(reason: String) {
        os_unfair_lock_lock(&hotLock)
        let wasEnabled = enabledThreadSafeFlag
        enabledThreadSafeFlag = false
        pendingQuartzCursor = nil
        pendingSurface = nil
        os_unfair_lock_unlock(&hotLock)
        guard wasEnabled else { return }

        DispatchQueue.main.async { [weak self] in
            self?.quickCancelOnMain(reason: reason)
        }
    }

    @discardableResult
    public func quickCancelSync(reason: String) -> MagnifierRuntimeSnapshot {
        let runner: () -> MagnifierRuntimeSnapshot = {
            self.quickCancelOnMain(reason: reason)
            return self.buildSnapshotOnMain()
        }
        if Thread.isMainThread { return runner() }
        return DispatchQueue.main.sync(execute: runner)
    }

    // MARK: - Thread-Safe Public API

    public func buildSnapshot() -> MagnifierRuntimeSnapshot {
        if Thread.isMainThread { return buildSnapshotOnMain() }
        return DispatchQueue.main.sync { self.buildSnapshotOnMain() }
    }

    @discardableResult
    public func applyPatchSync(_ patch: MagnifierConfigPatch, flashLens: Bool = true) -> MagnifierRuntimeSnapshot {
        if Thread.isMainThread {
            applyPatchOnMain(patch, flashLens: flashLens, throttleSnapshotEmit: false)
            return buildSnapshotOnMain()
        }
        return DispatchQueue.main.sync {
            self.applyPatchOnMain(patch, flashLens: flashLens, throttleSnapshotEmit: false)
            return self.buildSnapshotOnMain()
        }
    }

    @discardableResult
    public func applyPresetSync(_ preset: LensSizePreset) -> MagnifierRuntimeSnapshot {
        if Thread.isMainThread {
            applyPresetOnMain(preset)
            return buildSnapshotOnMain()
        }
        return DispatchQueue.main.sync {
            self.applyPresetOnMain(preset)
            return self.buildSnapshotOnMain()
        }
    }

    @discardableResult
    public func setFeatureEnabledSync(_ featureEnabled: Bool) -> MagnifierRuntimeSnapshot {
        applyPatchSync(
            MagnifierConfigPatch(
                featureEnabled: featureEnabled,
                enabled: featureEnabled ? nil : false,
                pinned: featureEnabled ? nil : false
            ),
            flashLens: false
        )
    }

    @discardableResult
    public func toggleEnabledSync() -> MagnifierRuntimeSnapshot {
        if Thread.isMainThread {
            toggleEnabledOnMain()
            return buildSnapshotOnMain()
        }
        return DispatchQueue.main.sync {
            self.toggleEnabledOnMain()
            return self.buildSnapshotOnMain()
        }
    }

    @discardableResult
    public func stepZoomSync(delta: Double) -> MagnifierRuntimeSnapshot {
        let runner: () -> MagnifierRuntimeSnapshot = {
            var next = self.config
            next.stepZoom(delta: delta)
            self.applyPatchOnMain(MagnifierConfigPatch(zoomFactor: next.zoomFactor), flashLens: true, throttleSnapshotEmit: true)
            return self.buildSnapshotOnMain()
        }
        if Thread.isMainThread { return runner() }
        return DispatchQueue.main.sync(execute: runner)
    }

    @discardableResult
    public func resetZoomSync() -> MagnifierRuntimeSnapshot {
        let runner: () -> MagnifierRuntimeSnapshot = {
            self.applyPatchOnMain(
                MagnifierConfigPatch(zoomFactor: MagnifierConfig.defaultZoom),
                flashLens: true,
                throttleSnapshotEmit: false
            )
            let snap = self.buildSnapshotOnMain()
            self.onWheelFeedback?("◎ 倍率已复位 \(snap.config.formattedZoom)")
            return snap
        }
        if Thread.isMainThread { return runner() }
        return DispatchQueue.main.sync(execute: runner)
    }

    /// Handles `Fn / btn 4 + ⌥ + scroll wheel` smooth single-hand zoom control (0.1× per notch, zero-parallax).
    @discardableResult
    public func handleFnOptionWheelZoomStepsSync(_ steps: Int) -> MagnifierRuntimeSnapshot {
        let runner: () -> MagnifierRuntimeSnapshot = {
            guard self.config.featureEnabled, steps != 0 else { return self.buildSnapshotOnMain() }
            var next = self.config
            let wasEnabled = next.enabled
            if !wasEnabled {
                next.enabled = true
                next.pinned = false
            }
            next.stepZoom(delta: Double(steps) * 0.1)
            self.applyPatchOnMain(
                MagnifierConfigPatch(
                    enabled: true,
                    zoomFactor: next.zoomFactor,
                    pinned: wasEnabled ? nil : false
                ),
                flashLens: true,
                throttleSnapshotEmit: true
            )
            return self.buildSnapshotOnMain()
        }
        if Thread.isMainThread { return runner() }
        return DispatchQueue.main.sync(execute: runner)
    }

    @discardableResult
    public func stepAreaSync(deltaWidth: Double, deltaHeight: Double) -> MagnifierRuntimeSnapshot {
        let runner: () -> MagnifierRuntimeSnapshot = {
            var next = self.config
            next.stepSize(deltaWidth: deltaWidth, deltaHeight: deltaHeight)
            self.applyPatchOnMain(
                MagnifierConfigPatch(lensWidth: next.lensWidth, lensHeight: next.lensHeight),
                flashLens: true,
                throttleSnapshotEmit: true
            )
            return self.buildSnapshotOnMain()
        }
        if Thread.isMainThread { return runner() }
        return DispatchQueue.main.sync(execute: runner)
    }

    /// Handles zero-click `Fn` (or mouse `btn 4`) + scroll wheel steps:
    /// - `steps > 0`: opens immediately at cursor if closed (restoring `960×600` if previously compact); otherwise enlarges up to active display bounds.
    /// - `steps < 0`: shrinks briskly; once at close threshold, smoothly closes AND restores `960×600` so it never sticks tiny.
    @discardableResult
    public func handleFnWheelStepsSync(_ steps: Int) -> MagnifierRuntimeSnapshot {
        let runner: () -> MagnifierRuntimeSnapshot = {
            guard self.config.featureEnabled, steps != 0 else { return self.buildSnapshotOnMain() }
            if self.cachedDisplays.isEmpty {
                self.refreshCachedDisplaysOnMain()
            }
            var next = self.config
            let outcome = next.applyFnWheelSteps(steps, maxDisplaySize: self.activeDisplay.frame.size)
            switch outcome {
            case .noChange:
                return self.buildSnapshotOnMain()
            case .opened:
                self.applyPatchOnMain(
                    MagnifierConfigPatch(
                        enabled: true,
                        lensWidth: next.lensWidth,
                        lensHeight: next.lensHeight,
                        pinned: false
                    ),
                    flashLens: true,
                    throttleSnapshotEmit: false
                )
                let snap = self.buildSnapshotOnMain()
                self.onWheelFeedback?("◎ 视窗已开启 · \(snap.config.formattedSize)")
                return snap
            case .resized:
                // Hot path during continuous wheel scrolling: pure GPU resize + throttled UI snapshot emit!
                self.applyPatchOnMain(
                    MagnifierConfigPatch(lensWidth: next.lensWidth, lensHeight: next.lensHeight),
                    flashLens: true,
                    throttleSnapshotEmit: true
                )
                return self.buildSnapshotOnMain()
            case .closedAndRestoredStandardSize:
                self.applyPatchOnMain(
                    MagnifierConfigPatch(
                        enabled: false,
                        lensWidth: next.lensWidth,
                        lensHeight: next.lensHeight,
                        pinned: false
                    ),
                    flashLens: false,
                    throttleSnapshotEmit: false
                )
                let snap = self.buildSnapshotOnMain()
                self.onWheelFeedback?("◎ 视窗已收起")
                return snap
            }
        }
        if Thread.isMainThread { return runner() }
        return DispatchQueue.main.sync(execute: runner)
    }

    @discardableResult
    public func togglePinnedSync() -> MagnifierRuntimeSnapshot {
        let runner: () -> MagnifierRuntimeSnapshot = {
            guard self.config.featureEnabled else { return self.buildSnapshotOnMain() }
            if self.config.pinned {
                self.applyPatchOnMain(MagnifierConfigPatch(pinned: false), flashLens: true, throttleSnapshotEmit: false)
            } else {
                let anchor = self.currentAnchorPointForPin()
                self.applyPatchOnMain(
                    MagnifierConfigPatch(
                        enabled: true,
                        pinned: true,
                        pinnedCenterX: Double(anchor.x),
                        pinnedCenterY: Double(anchor.y)
                    ),
                    flashLens: true,
                    throttleSnapshotEmit: false
                )
            }
            return self.buildSnapshotOnMain()
        }
        if Thread.isMainThread { return runner() }
        return DispatchQueue.main.sync(execute: runner)
    }

    @discardableResult
    public func setPinnedSync(_ pinned: Bool) -> MagnifierRuntimeSnapshot {
        let runner: () -> MagnifierRuntimeSnapshot = {
            guard self.config.featureEnabled else { return self.buildSnapshotOnMain() }
            if pinned {
                let anchor = self.currentAnchorPointForPin()
                self.applyPatchOnMain(
                    MagnifierConfigPatch(
                        enabled: true,
                        pinned: true,
                        pinnedCenterX: Double(anchor.x),
                        pinnedCenterY: Double(anchor.y)
                    ),
                    flashLens: true,
                    throttleSnapshotEmit: false
                )
            } else {
                self.applyPatchOnMain(MagnifierConfigPatch(pinned: false), flashLens: true, throttleSnapshotEmit: false)
            }
            return self.buildSnapshotOnMain()
        }
        if Thread.isMainThread { return runner() }
        return DispatchQueue.main.sync(execute: runner)
    }

    private func currentAnchorPointForPin() -> CGPoint {
        if let layout = lastLayout {
            return CGPoint(x: layout.sourceRect.midX, y: layout.sourceRect.midY)
        }
        if let overridePt = previewOverridePoint, ProcessInfo.processInfo.systemUptime < previewOverrideUntil {
            return overridePt
        }
        return NSEvent.mouseLocation
    }

    /// Executes a voice-triggered magnifier intent and returns concise confirmation copy.
    public func handleVoiceIntent(_ intent: MagnifierVoiceIntent) -> String {
        guard isFeatureEnabledThreadSafe else {
            return "◎ 屏幕放大已关闭"
        }
        switch intent {
        case .enable:
            let snap = applyPatchSync(MagnifierConfigPatch(enabled: true), flashLens: true)
            return "◎ 阅读视窗已开启 · \(snap.config.formattedSize)"
        case .disable:
            _ = applyPatchSync(MagnifierConfigPatch(enabled: false, pinned: false), flashLens: false)
            return "◎ 阅读视窗已关闭"
        case .toggle:
            let snap = toggleEnabledSync()
            return snap.config.enabled
                ? "◎ 视窗开启 · \(snap.config.formattedSize)"
                : "◎ 阅读视窗已暂停"
        case .enlargeArea:
            let current = buildSnapshot().config
            if !current.enabled {
                _ = applyPatchSync(MagnifierConfigPatch(enabled: true), flashLens: false)
            }
            let snap = stepAreaSync(deltaWidth: 120, deltaHeight: 78)
            return "◎ 区域扩大至 \(snap.config.formattedSize)"
        case .shrinkArea:
            let snap = stepAreaSync(deltaWidth: -120, deltaHeight: -78)
            return "◎ 区域缩小至 \(snap.config.formattedSize)"
        case .pin:
            let snap = setPinnedSync(true)
            return "◎ 已钉在原地 · \(snap.config.formattedSize)"
        case .unpin:
            _ = setPinnedSync(false)
            return "◎ 已恢复跟随鼠标"
        case .zoomIn:
            let current = buildSnapshot().config
            if !current.enabled {
                _ = applyPatchSync(MagnifierConfigPatch(enabled: true), flashLens: false)
            }
            let snap = stepZoomSync(delta: 0.15)
            return "◎ 轻倍率调至 \(snap.config.formattedZoom)"
        case .zoomOut:
            let snap = stepZoomSync(delta: -0.15)
            return "◎ 轻倍率降至 \(snap.config.formattedZoom)"
        case .shapeCircle:
            _ = applyPatchSync(MagnifierConfigPatch(enabled: true, shape: .circle), flashLens: true)
            return "◎ 已切换圆形镜片"
        case .shapeRoundedRect:
            _ = applyPatchSync(MagnifierConfigPatch(enabled: true, shape: .roundedRect), flashLens: true)
            return "◎ 已切换圆角阅读窗"
        case .presetLarge:
            _ = applyPatchSync(MagnifierConfigPatch(enabled: true), flashLens: false)
            let snap = applyPresetSync(.large)
            return "◎ 大屏视窗 · \(snap.config.formattedSize)"
        case .presetCodeStrip:
            _ = applyPatchSync(MagnifierConfigPatch(enabled: true), flashLens: false)
            let snap = applyPresetSync(.codeStrip)
            return "◎ 宽幅视窗 · \(snap.config.formattedSize)"
        }
    }

    public func requestScreenPermission() {
        ScreenCaptureEngine.requestPermissionAndOpenSettings()
        captureEngine.beginPermissionWatch()
    }

    /// Re-checks macOS Screen Recording TCC state off the main thread so permission UI auto-clears once granted.
    @discardableResult
    public func refreshPermissionStateFromBackground() -> Bool {
        captureEngine.refreshPermissionState()
    }

    public func refreshExclusionNow() {
        captureEngine.refreshExclusionFilter(force: false)
    }

    /// Returns the latest computed frame layout (for telemetry / visual QA verification).
    public func currentLayoutSnapshot() -> MagnifierFrameLayout? {
        if Thread.isMainThread { return lastLayout }
        return DispatchQueue.main.sync { self.lastLayout }
    }

    /// Parks the lens at an explicit screen point briefly for crisp verification/demo without stealing real cursor.
    public func previewAtPointOnMain(_ point: CGPoint, holdSeconds: TimeInterval = 3.0) {
        dispatchPrecondition(condition: .onQueue(.main))
        let now = ProcessInfo.processInfo.systemUptime
        previewOverridePoint = point
        previewOverrideUntil = now + holdSeconds
        refreshController.noteInteraction(now: now)
        tickTracking(forceRedraw: true, allowCaptureReconfigure: true)
    }

    // MARK: - Internal Wiring

    private func wireCallbacks() {
        captureEngine.excludedWindowIDsProvider = { [weak self] in
            guard let self = self else { return [] }
            let collect: () -> Set<CGWindowID> = {
                var ids = Set<CGWindowID>()
                let lensID = self.lensController.windowID
                if lensID > 0 { ids.insert(lensID) }
                if let extra = self.additionalExcludedWindowIDsProvider?() {
                    ids.formUnion(extra)
                }
                return ids
            }
            if Thread.isMainThread {
                return collect()
            }
            return DispatchQueue.main.sync(execute: collect)
        }

        // Latest-frame coalescing slot: never queues stale IOSurfaces onto the main thread!
        // When 120Hz CADisplayLink is running, drains atomically inside onDisplayLinkTick() (zero mid-frame CA storms!).
        captureEngine.onFrame = { [weak self] surface, displayID, _ in
            guard let self = self else { return }
            os_unfair_lock_lock(&self.hotLock)
            guard self.featureEnabledThreadSafeFlag && self.enabledThreadSafeFlag else {
                os_unfair_lock_unlock(&self.hotLock)
                return
            }
            self.pendingSurface = surface
            self.pendingSurfaceDisplayID = displayID
            let needImmediate = Self.shouldDispatchImmediatelyToMain(
                displayLinkHighRate: self.displayLinkHighRateThreadSafe,
                isInteractionWake: false
            )
            let shouldDispatch = needImmediate && !self.pendingSurfaceDispatchScheduled
            if shouldDispatch {
                self.pendingSurfaceDispatchScheduled = true
            }
            os_unfair_lock_unlock(&self.hotLock)

            if shouldDispatch {
                DispatchQueue.main.async { [weak self] in
                    self?.flushPendingSurfaceOnMain()
                }
            }
        }

        captureEngine.onStatusChanged = { [weak self] state, excluded, err in
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.permissionState = state
                self.excludedWindowCount = excluded
                self.lastError = err
                if state == .deniedWaiting {
                    self.cursorGuard.restoreHardwareCursorIfNeeded()
                    self.lensController.hide()
                }
                self.emitSnapshotOnMain(immediate: true)
            }
        }

        hotkeyManager.onAction = { [weak self] action in
            self?.handleHotkey(action)
        }
    }

    private func handleHotkey(_ action: MagnifierHotkeyAction) {
        if action == .toggleControlPanel {
            onToggleDeckRequested?()
            return
        }
        guard config.featureEnabled else { return }
        switch action {
        case .toggleEnabled:
            toggleEnabledOnMain()
        case .enlargeArea:
            var next = config
            next.stepSize(deltaWidth: 100, deltaHeight: 64)
            applyPatchOnMain(MagnifierConfigPatch(enabled: true, lensWidth: next.lensWidth, lensHeight: next.lensHeight), flashLens: true, throttleSnapshotEmit: false)
        case .shrinkArea:
            var next = config
            next.stepSize(deltaWidth: -100, deltaHeight: -64)
            applyPatchOnMain(MagnifierConfigPatch(lensWidth: next.lensWidth, lensHeight: next.lensHeight), flashLens: true, throttleSnapshotEmit: false)
        case .togglePin:
            _ = togglePinnedSync()
        case .zoomIn:
            var next = config
            next.stepZoom(delta: 0.1)
            applyPatchOnMain(MagnifierConfigPatch(enabled: true, zoomFactor: next.zoomFactor), flashLens: true, throttleSnapshotEmit: false)
        case .zoomOut:
            var next = config
            next.stepZoom(delta: -0.1)
            applyPatchOnMain(MagnifierConfigPatch(zoomFactor: next.zoomFactor), flashLens: true, throttleSnapshotEmit: false)
        case .resetZoom:
            _ = resetZoomSync()
        case .toggleControlPanel:
            onToggleDeckRequested?()
        }
    }

    private func setThreadSafeFlags(featureEnabled: Bool, enabled: Bool) {
        os_unfair_lock_lock(&hotLock)
        featureEnabledThreadSafeFlag = featureEnabled
        let effectiveEnabled = featureEnabled && enabled
        enabledThreadSafeFlag = effectiveEnabled
        if !effectiveEnabled {
            pendingQuartzCursor = nil
            pendingUserInteraction = false
            pendingSurface = nil
        }
        os_unfair_lock_unlock(&hotLock)
    }

    private func setEnabledThreadSafeFlag(_ enabled: Bool) {
        setThreadSafeFlags(featureEnabled: config.featureEnabled, enabled: enabled)
    }

    private func quickCancelOnMain(reason: String) {
        guard config.enabled else {
            setEnabledThreadSafeFlag(false)
            return
        }
        let restoreStandard = config.isAtWheelCloseThreshold
        let patch = MagnifierConfigPatch(
            enabled: false,
            lensWidth: restoreStandard ? MagnifierConfig.defaultWidth : nil,
            lensHeight: restoreStandard ? MagnifierConfig.defaultHeight : nil,
            pinned: false
        )
        applyPatchOnMain(patch, flashLens: false, throttleSnapshotEmit: false)
        onWheelFeedback?("◎ 视窗已关闭")
        _ = reason
    }

    private func applyPatchOnMain(_ patch: MagnifierConfigPatch, flashLens: Bool, throttleSnapshotEmit: Bool) {
        let wasFeatureEnabled = config.featureEnabled
        let wasEnabled = config.enabled
        let prevTrackingMode = config.trackingMode
        patch.apply(to: &config)
        setThreadSafeFlags(featureEnabled: config.featureEnabled, enabled: config.enabled)

        let featureToggled = (config.featureEnabled != wasFeatureEnabled)
        if featureToggled {
            // Persist master feature toggle synchronously so immediate restart always preserves user choice.
            saveWorkItem?.cancel()
            saveWorkItem = nil
            _ = config.save(to: configPath)
        } else {
            scheduleConfigSave()
        }

        if !config.featureEnabled {
            teardownFeatureHooksOnMain()
            if isStarted && featureToggled {
                hotkeyManager.registerAll(includeMagnifierHotkeys: false)
            }
            emitSnapshotOnMain(immediate: true)
            return
        }

        if featureToggled && isStarted {
            attachSystemObserversOnMain()
            hotkeyManager.registerAll(includeMagnifierHotkeys: true)
        }

        let now = ProcessInfo.processInfo.systemUptime
        if !config.enabled {
            stopDisplayDriver()
            viewportController.reset()
            cursorGuard.restoreHardwareCursorIfNeeded()
            lastQuartzAppKitCursor = nil
            lastQuartzCursorUptime = 0
            _ = refreshController.tick(cursor: lastCursor, enabled: false, now: now)
            lensController.hide()
            latestSurface = nil
            latestSurfaceDisplayID = 0
            configureCaptureIfNeeded(enabled: false, display: activeDisplay, targetFPS: 0)
            emitSnapshotOnMain(immediate: true)
            return
        }

        if !wasEnabled || prevTrackingMode != config.trackingMode {
            viewportController.reset()
            if config.trackingMode != .deadzonePush && !config.pinned {
                cursorGuard.restoreHardwareCursorIfNeeded()
            }
        }

        let tierChanged = refreshController.noteInteraction(now: now)
        let newlyEnabled = !wasEnabled
        tickTracking(
            forceRedraw: true,
            allowCaptureReconfigure: newlyEnabled || tierChanged
        )
        ensureDisplayDriverRunning(for: activeDisplay, highRate: true)

        if flashLens && permissionState != .deniedWaiting {
            lensController.flashCalibrationFeedback(config: config)
        }
        emitSnapshotOnMain(immediate: !throttleSnapshotEmit || newlyEnabled)
    }

    private func applyPresetOnMain(_ preset: LensSizePreset) {
        config.applyPreset(preset)
        scheduleConfigSave()
        let tierChanged = refreshController.noteInteraction(now: ProcessInfo.processInfo.systemUptime)
        if config.enabled {
            tickTracking(forceRedraw: true, allowCaptureReconfigure: tierChanged)
            ensureDisplayDriverRunning(for: activeDisplay, highRate: true)
            if permissionState != .deniedWaiting {
                lensController.flashCalibrationFeedback(config: config)
            }
        }
        emitSnapshotOnMain(immediate: true)
    }

    private func toggleEnabledOnMain() {
        guard config.featureEnabled else {
            emitSnapshotOnMain(immediate: true)
            return
        }
        applyPatchOnMain(MagnifierConfigPatch(enabled: !config.enabled), flashLens: true, throttleSnapshotEmit: false)
    }

    // MARK: - ProMotion 120Hz VSync Driver (0Hz when Closed!)

    private func ensureDisplayDriverRunning(for display: DisplayDescriptor, highRate: Bool) {
        guard config.enabled else {
            stopDisplayDriver()
            return
        }

        let needsRebuild = (displayLink == nil && fallbackTrackingTimer == nil)
            || (displayLink != nil && displayLinkScreenID != display.displayID)

        if needsRebuild {
            stopDisplayDriver()
            if let screen = Self.screen(for: display.displayID) {
                let proxy = DisplayLinkProxy(owner: self)
                let link = screen.displayLink(target: proxy, selector: #selector(DisplayLinkProxy.handleTick(_:)))
                applyFrameRateRange(to: link, display: display, highRate: highRate)
                link.add(to: .main, forMode: .common)
                self.displayLinkProxy = proxy
                self.displayLink = link
                self.displayLinkScreenID = display.displayID
                self.displayLinkHighRate = highRate
                setDisplayLinkHighRateThreadSafe(highRate)
                return
            }

            // Fallback timer if running headless/without matching NSScreen
            let intervalMs = max(8, Int((1000.0 / Double(max(60, min(120, display.maxRefreshRateHz)))).rounded()))
            let timer = DispatchSource.makeTimerSource(queue: .main)
            timer.schedule(deadline: .now(), repeating: .milliseconds(intervalMs), leeway: .milliseconds(1))
            timer.setEventHandler { [weak self] in
                self?.onDisplayLinkTick()
            }
            fallbackTrackingTimer = timer
            displayLinkScreenID = display.displayID
            displayLinkHighRate = highRate
            setDisplayLinkHighRateThreadSafe(false)
            timer.resume()
            return
        }

        if let link = displayLink, displayLinkHighRate != highRate {
            applyFrameRateRange(to: link, display: display, highRate: highRate)
            displayLinkHighRate = highRate
            setDisplayLinkHighRateThreadSafe(highRate)
        }
    }

    private func setDisplayLinkHighRateThreadSafe(_ highRate: Bool) {
        os_unfair_lock_lock(&hotLock)
        displayLinkHighRateThreadSafe = highRate
        os_unfair_lock_unlock(&hotLock)
    }

    private func applyFrameRateRange(to link: CADisplayLink, display: DisplayDescriptor, highRate: Bool) {
        if highRate {
            let maxFPS = Float(max(60, min(120, display.maxRefreshRateHz)))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: maxFPS, preferred: maxFPS)
        } else {
            // Low-power VSync cadence while stationary (still detects motion instantly)
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 4, maximum: 15, preferred: 8)
        }
    }

    private func stopDisplayDriver() {
        displayLink?.invalidate()
        displayLink = nil
        displayLinkProxy = nil
        displayLinkScreenID = 0
        displayLinkHighRate = false
        setDisplayLinkHighRateThreadSafe(false)
        fallbackTrackingTimer?.cancel()
        fallbackTrackingTimer = nil
    }

    /// Called once per display VSync (120Hz on ProMotion when active, low-power when idle).
    fileprivate func onDisplayLinkTick() {
        guard config.enabled else {
            stopDisplayDriver()
            return
        }

        // Drain any coalesced pointer & surface atomically in one single GPU commit
        os_unfair_lock_lock(&hotLock)
        let qpt = pendingQuartzCursor
        pendingQuartzCursor = nil
        let hadInteraction = pendingUserInteraction
        pendingUserInteraction = false
        let surf = pendingSurface
        let surfDisp = pendingSurfaceDisplayID
        pendingSurface = nil
        os_unfair_lock_unlock(&hotLock)

        var surfaceUpdated = false
        if let s = surf {
            latestSurface = s
            latestSurfaceDisplayID = surfDisp
            surfaceUpdated = true
        }

        let cursorOverride: CGPoint?
        if let q = qpt {
            let pt = MagnifierGeometry.appKitPoint(
                fromQuartz: q,
                primaryDisplayHeight: cachedPrimaryDisplayHeight
            )
            lastQuartzAppKitCursor = pt
            lastQuartzCursorUptime = ProcessInfo.processInfo.systemUptime
            cursorOverride = pt
        } else {
            cursorOverride = nil
        }

        var interactionTierChanged = false
        if hadInteraction {
            interactionTierChanged = refreshController.noteInteraction(now: ProcessInfo.processInfo.systemUptime)
        }

        tickTracking(
            forceRedraw: interactionTierChanged,
            cursorOverride: cursorOverride,
            surfaceUpdated: surfaceUpdated,
            allowCaptureReconfigure: true
        )
    }

    private func flushPendingQuartzCursorOnMain() {
        os_unfair_lock_lock(&hotLock)
        let quartzPt = pendingQuartzCursor
        pendingQuartzCursor = nil
        let hadInteraction = pendingUserInteraction
        pendingUserInteraction = false
        pendingCursorDispatchScheduled = false
        os_unfair_lock_unlock(&hotLock)

        guard config.enabled else { return }
        guard quartzPt != nil || hadInteraction else { return }
        if cachedDisplays.isEmpty {
            refreshCachedDisplaysOnMain()
        }

        let now = ProcessInfo.processInfo.systemUptime
        var interactionTierChanged = false
        if hadInteraction {
            interactionTierChanged = refreshController.noteInteraction(now: now)
        }

        let appKitPt: CGPoint?
        if let qpt = quartzPt {
            let pt = MagnifierGeometry.appKitPoint(
                fromQuartz: qpt,
                primaryDisplayHeight: cachedPrimaryDisplayHeight
            )
            lastQuartzAppKitCursor = pt
            lastQuartzCursorUptime = now
            appKitPt = pt
        } else {
            appKitPt = nil
        }
        tickTracking(
            forceRedraw: interactionTierChanged,
            cursorOverride: appKitPt,
            surfaceUpdated: false,
            allowCaptureReconfigure: true
        )
    }

    private func flushPendingSurfaceOnMain() {
        os_unfair_lock_lock(&hotLock)
        let surf = pendingSurface
        let surfDisp = pendingSurfaceDisplayID
        pendingSurface = nil
        pendingSurfaceDispatchScheduled = false
        let quartzPt = pendingQuartzCursor
        pendingQuartzCursor = nil
        let hadInteraction = pendingUserInteraction
        pendingUserInteraction = false
        os_unfair_lock_unlock(&hotLock)

        guard config.enabled, let surface = surf else { return }
        latestSurface = surface
        latestSurfaceDisplayID = surfDisp

        let now = ProcessInfo.processInfo.systemUptime
        var interactionTierChanged = false
        if hadInteraction {
            interactionTierChanged = refreshController.noteInteraction(now: now)
        }

        let cursorOverride: CGPoint?
        if let q = quartzPt {
            let pt = MagnifierGeometry.appKitPoint(fromQuartz: q, primaryDisplayHeight: cachedPrimaryDisplayHeight)
            lastQuartzAppKitCursor = pt
            lastQuartzCursorUptime = now
            cursorOverride = pt
        } else {
            cursorOverride = nil
        }
        // Single atomic transaction: updates texture AND freshest cursor layout together!
        tickTracking(
            forceRedraw: interactionTierChanged,
            cursorOverride: cursorOverride,
            surfaceUpdated: true,
            allowCaptureReconfigure: interactionTierChanged
        )
    }

    private func refreshCachedDisplaysOnMain() {
        let displays = Self.currentDisplays()
        if !displays.isEmpty {
            cachedDisplays = displays
        }
        let mainID = CGMainDisplayID()
        if let primary = cachedDisplays.first(where: { $0.displayID == mainID }) ?? cachedDisplays.first {
            cachedPrimaryDisplayHeight = primary.frame.height
        } else {
            let bounds = CGDisplayBounds(mainID)
            if bounds.height > 1 {
                cachedPrimaryDisplayHeight = bounds.height
            }
        }
    }

    private func tickTracking(
        forceRedraw: Bool,
        cursorOverride: CGPoint? = nil,
        surfaceUpdated: Bool = false,
        allowCaptureReconfigure: Bool = true
    ) {
        guard config.enabled else {
            stopDisplayDriver()
            viewportController.reset()
            cursorGuard.restoreHardwareCursorIfNeeded()
            lensController.hide()
            configureCaptureIfNeeded(enabled: false, display: activeDisplay, targetFPS: 0)
            return
        }

        let now = ProcessInfo.processInfo.systemUptime
        let isPreviewOverride: Bool
        let effectiveCursor: CGPoint
        if let overridePt = previewOverridePoint, now < previewOverrideUntil {
            effectiveCursor = overridePt
            isPreviewOverride = true
        } else {
            previewOverridePoint = nil
            if let explicit = cursorOverride {
                effectiveCursor = explicit
            } else if let recentTapPt = lastQuartzAppKitCursor, (now - lastQuartzCursorUptime) < 0.035 {
                // Prevent lagging AppKit NSEvent.mouseLocation from pulling the cursor backward behind .headInsertEventTap!
                effectiveCursor = recentTapPt
            } else {
                effectiveCursor = NSEvent.mouseLocation
            }
            isPreviewOverride = false
        }
        let cursor = effectiveCursor
        if cachedDisplays.isEmpty {
            refreshCachedDisplaysOnMain()
        }
        let displays = cachedDisplays
        guard !displays.isEmpty else { return }

        let (tierChanged, tier) = refreshController.tick(
            cursor: cursor,
            enabled: true,
            now: now
        )

        let moved = hypot(cursor.x - lastCursor.x, cursor.y - lastCursor.y) > 0.1
        let needClearPushGlow = !moved && (lastLayout?.isPushingEdge == true)
        let cursorShapeChanged = (lastLayout?.isUsingVisualCursor == true) && cursorGuard.hasCursorShapeChanged()
        let needReassertCursorHide = (lastLayout?.isUsingVisualCursor == true) && !isPreviewOverride && cursorGuard.needsHideReassert()
        guard moved || forceRedraw || tierChanged || surfaceUpdated || needClearPushGlow || cursorShapeChanged || needReassertCursorHide else { return }
        lastCursor = cursor

        var layout: MagnifierFrameLayout
        if !moved && !forceRedraw && !needClearPushGlow, let cached = lastLayout {
            layout = cached
        } else {
            guard let computed = viewportController.step(
                realCursor: cursor,
                config: config,
                displays: displays,
                controlPanelFrame: hostPanelFrameProvider?()
            ) else {
                cursorGuard.restoreHardwareCursorIfNeeded()
                return
            }
            layout = computed
        }

        let displayChanged = (layout.display.displayID != activeDisplay.displayID)
        if displayChanged {
            cursorGuard.invalidateCachedSprite()
        }
        activeDisplay = layout.display

        let captureFPS = tier.captureFPS(forMaxDisplayHz: layout.display.maxRefreshRateHz)

        // 1. Order/update the lens overlay FIRST so its real `windowNumber` exists before `SCStream` builds its exclusion filter!
        if permissionState != .deniedWaiting {
            // In preview override mode (automated verification/demo), keep the user's real hardware cursor visible
            // while still rendering the synchronized visual cursor inside the lens!
            let visualSprite: VisualCursorSprite?
            if layout.isUsingVisualCursor {
                if isPreviewOverride {
                    cursorGuard.restoreHardwareCursorIfNeeded()
                    visualSprite = cursorGuard.currentCursorSprite(backingScale: layout.display.backingScaleFactor)
                } else {
                    let hiddenOK = cursorGuard.setHardwareCursorHidden(true)
                    if hiddenOK {
                        visualSprite = cursorGuard.currentCursorSprite(backingScale: layout.display.backingScaleFactor)
                    } else {
                        // Fail-closed: if WindowServer refuses background cursor hiding, fall back immediately to
                        // zero-parallax continuous follow so the visible hardware cursor ALWAYS matches 0.00pt!
                        if (now - lastHideFailureLogUptime) > 5.0 {
                            lastHideFailureLogUptime = now
                            SidecarLogger.shared.warn("Hardware cursor hide unavailable; falling back to zero-parallax alignment for this frame.")
                        }
                        var fallbackCfg = config
                        fallbackCfg.trackingMode = .continuousFollow
                        fallbackCfg.pinned = false
                        if let fallbackLayout = MagnifierGeometry.computeLayout(
                            cursor: cursor,
                            config: fallbackCfg,
                            displays: displays,
                            controlPanelFrame: hostPanelFrameProvider?()
                        ) {
                            layout = fallbackLayout
                        }
                        visualSprite = nil
                    }
                }
            } else {
                cursorGuard.restoreHardwareCursorIfNeeded()
                visualSprite = nil
            }

            lastLayout = layout

            let matchingSurface: IOSurface? = (latestSurfaceDisplayID == layout.display.displayID) ? latestSurface : nil
            lensController.applySurfaceAndLayout(
                matchingSurface,
                layout: layout,
                config: config,
                visualCursorSprite: visualSprite
            )
            lastRenderUptime = now
        } else {
            lastLayout = layout
            cursorGuard.restoreHardwareCursorIfNeeded()
        }

        // 2. Keep DisplayLink cadence matched to active/idle tier & active monitor
        if displayChanged || tierChanged {
            ensureDisplayDriverRunning(for: layout.display, highRate: tier == .active)
        }

        // 3. Reconfigure ScreenCaptureKit ONLY when display, tier/captureFPS, or enabled state actually changed!
        if allowCaptureReconfigure && (displayChanged || tierChanged || !lastConfiguredCaptureEnabled) {
            configureCaptureIfNeeded(enabled: true, display: layout.display, targetFPS: captureFPS)
            if displayChanged || tierChanged {
                emitSnapshotOnMain(immediate: false)
            }
        }
    }

    private func configureCaptureIfNeeded(enabled: Bool, display: DisplayDescriptor, targetFPS: Int) {
        let sameState = (lastConfiguredCaptureEnabled == enabled)
            && (!enabled || (
                lastConfiguredDisplayID == display.displayID
                && abs(lastConfiguredBackingScale - display.backingScaleFactor) <= 0.05
                && lastConfiguredTargetFPS == targetFPS
            ))
        guard !sameState else { return }

        lastConfiguredCaptureEnabled = enabled
        lastConfiguredDisplayID = display.displayID
        lastConfiguredBackingScale = display.backingScaleFactor
        lastConfiguredTargetFPS = enabled ? targetFPS : 0

        captureEngine.configure(
            enabled: enabled,
            displayID: display.displayID,
            backingScale: display.backingScaleFactor,
            targetFPS: enabled ? targetFPS : 0
        )
    }

    private func emitSnapshotOnMain(immediate: Bool = true) {
        guard onSnapshotChanged != nil else { return }
        if immediate {
            snapshotThrottleWorkItem?.cancel()
            snapshotThrottleWorkItem = nil
            lastSnapshotEmitUptime = ProcessInfo.processInfo.systemUptime
            onSnapshotChanged?(buildSnapshotOnMain())
            return
        }

        let now = ProcessInfo.processInfo.systemUptime
        let minInterval: TimeInterval = 0.033 // coalesce high-frequency wheel/tier UI snapshots to <= 30Hz
        let elapsed = now - lastSnapshotEmitUptime
        if elapsed >= minInterval {
            snapshotThrottleWorkItem?.cancel()
            snapshotThrottleWorkItem = nil
            lastSnapshotEmitUptime = now
            onSnapshotChanged?(buildSnapshotOnMain())
        } else if snapshotThrottleWorkItem == nil {
            let delay = max(0.005, minInterval - elapsed)
            let work = DispatchWorkItem { [weak self] in
                guard let self = self else { return }
                self.snapshotThrottleWorkItem = nil
                self.lastSnapshotEmitUptime = ProcessInfo.processInfo.systemUptime
                self.onSnapshotChanged?(self.buildSnapshotOnMain())
            }
            snapshotThrottleWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }
    }

    private func scheduleConfigSave() {
        saveWorkItem?.cancel()
        let snapshotCfg = config
        let path = configPath
        let work = DispatchWorkItem {
            snapshotCfg.save(to: path)
        }
        saveWorkItem = work
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    private func buildSnapshotOnMain() -> MagnifierRuntimeSnapshot {
        let cap = captureEngine.currentSnapshot()
        let effectiveFPS = refreshController.currentTargetFPS(forMaxDisplayHz: activeDisplay.maxRefreshRateHz)
        return MagnifierRuntimeSnapshot(
            pid: getpid(),
            port: Int(port),
            lockPath: lockPath,
            permissionState: cap.state,
            permissionGranted: cap.granted,
            refreshTier: refreshController.tier.rawValue,
            targetFPS: effectiveFPS,
            activeDisplayID: activeDisplay.displayID,
            activeDisplayWidth: Double(activeDisplay.frame.width),
            activeDisplayHeight: Double(activeDisplay.frame.height),
            lensVisible: lensController.isVisible,
            excludedWindowCount: max(excludedWindowCount, cap.excludedCount),
            lastError: lastError ?? cap.lastError,
            config: config
        )
    }

    private static func screen(for displayID: CGDirectDisplayID) -> NSScreen? {
        NSScreen.screens.first { screen in
            guard let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                return false
            }
            return CGDirectDisplayID(num.uint32Value) == displayID
        }
    }

    private static func currentDisplays() -> [DisplayDescriptor] {
        NSScreen.screens.compactMap { screen in
            guard let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                return nil
            }
            let maxHz = max(60, min(240, screen.maximumFramesPerSecond))
            return DisplayDescriptor(
                displayID: CGDirectDisplayID(num.uint32Value),
                frame: screen.frame,
                visibleFrame: screen.visibleFrame,
                backingScaleFactor: screen.backingScaleFactor,
                maxRefreshRateHz: maxHz
            )
        }
    }
}
