import Cocoa
import CoreGraphics
import IOSurface

/// High-cohesion optical magnifier engine embedded directly into Super Fn.
/// - Zero-copy ScreenCaptureKit capture + self-exclusion of BOTH lens and host floating capsule/deck windows.
/// - 100% click-through & scroll-through lens (`ignoresMouseEvents = true`).
/// - Adaptive energy-saving refresh (60Hz active -> 6Hz idle -> 3Hz deepIdle -> 0Hz paused).
/// - Driven seamlessly by the Boundless UI, global Carbon hotkeys (no bare ESC!), voice intents, and HTTP API.
public final class BoundlessMagnifierEngine: @unchecked Sendable {
    public let configPath: String
    public let lockPath: String
    public let port: UInt16

    private let captureEngine = ScreenCaptureEngine()
    private let lensController = BoundlessLensWindowController()
    private let hotkeyManager = MagnifierHotkeyManager()

    private let stateLock = NSLock()
    private var enabledThreadSafeFlag: Bool = false
    private var pendingQuartzCursor: CGPoint?
    private var pendingCursorDispatchScheduled: Bool = false

    private var config: MagnifierConfig
    private var refreshController = AdaptiveRefreshController()
    private var trackingTimer: DispatchSourceTimer?
    private var screenParamsObserver: NSObjectProtocol?
    private var saveWorkItem: DispatchWorkItem?

    private var cachedDisplays: [DisplayDescriptor] = []
    private var cachedPrimaryDisplayHeight: CGFloat = CGDisplayBounds(CGMainDisplayID()).height
    private var latestSurface: IOSurface?
    private var latestSurfaceDisplayID: CGDirectDisplayID = 0
    private var activeDisplay: DisplayDescriptor = DisplayDescriptor(
        displayID: CGMainDisplayID(),
        frame: CGRect(x: 0, y: 0, width: 1728, height: 1117)
    )
    private var lastCursor: CGPoint = .zero
    private var lastLayout: MagnifierFrameLayout?
    private var previewOverridePoint: CGPoint?
    private var previewOverrideUntil: TimeInterval = 0
    private var hasRefreshedExclusionAfterShow = false
    private var permissionState: CapturePermissionState = ScreenCaptureEngine.isPermissionGranted() ? .granted : .deniedWaiting
    private var excludedWindowCount: Int = 0
    private var lastError: String?

    /// Provides the frame of the Super Fn floating capsule/deck so the lens gracefully parks beside it while tuning.
    public var hostPanelFrameProvider: (() -> CGRect?)?
    /// Provides any additional Super Fn window IDs to exclude from ScreenCaptureKit so zero mirror artifacts occur.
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
        self.enabledThreadSafeFlag = sanitized.enabled
        self.configPath = configPath
        self.lockPath = lockPath
        self.port = port

        wireCallbacks()
    }

    /// Lock-protected, main-thread-deadlock-free enabled state for fast checks inside `CGEventTap`.
    public var isEnabledThreadSafe: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return enabledThreadSafeFlag
    }

    public func start() {
        dispatchPrecondition(condition: .onQueue(.main))
        refreshCachedDisplaysOnMain()
        if screenParamsObserver == nil {
            screenParamsObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.refreshCachedDisplaysOnMain()
                self?.tickTracking(forceRedraw: true)
            }
        }
        hotkeyManager.registerAll()
        startTrackingLoop()
        tickTracking(forceRedraw: true)
        emitSnapshotOnMain()
    }

    public func stop() {
        trackingTimer?.cancel()
        trackingTimer = nil
        if let obs = screenParamsObserver {
            NotificationCenter.default.removeObserver(obs)
            screenParamsObserver = nil
        }
        saveWorkItem?.cancel()
        setEnabledThreadSafeFlag(false)
        hotkeyManager.unregisterAll()
        captureEngine.stop()
        lensController.hide()
    }

    /// High-frequency pointer tracking hook called from `CGEventTap` (`mouseMoved`, `*MouseDragged`, `scrollWheel`).
    /// Coalesces rapid hardware events without ever blocking the event tap, converting Quartz top-left coordinates
    /// into AppKit bottom-left screen coordinates and updating window + GPU `contentsRect` immediately.
    public func updateCursorFromQuartzEvent(_ quartzPoint: CGPoint) {
        stateLock.lock()
        guard enabledThreadSafeFlag else {
            stateLock.unlock()
            return
        }
        pendingQuartzCursor = quartzPoint
        let shouldDispatch = !pendingCursorDispatchScheduled
        if shouldDispatch {
            pendingCursorDispatchScheduled = true
        }
        stateLock.unlock()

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
        stateLock.lock()
        let wasEnabled = enabledThreadSafeFlag
        enabledThreadSafeFlag = false
        pendingQuartzCursor = nil
        stateLock.unlock()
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
            applyPatchOnMain(patch, flashLens: flashLens)
            return buildSnapshotOnMain()
        }
        return DispatchQueue.main.sync {
            self.applyPatchOnMain(patch, flashLens: flashLens)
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
            self.applyPatchOnMain(MagnifierConfigPatch(zoomFactor: next.zoomFactor), flashLens: true)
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
                flashLens: true
            )
            return self.buildSnapshotOnMain()
        }
        if Thread.isMainThread { return runner() }
        return DispatchQueue.main.sync(execute: runner)
    }

    /// Handles zero-click `Fn` (or mouse `btn 4`) + scroll wheel steps:
    /// - `steps > 0`: opens immediately at cursor if closed (restoring `820×520` if previously compact); otherwise enlarges.
    /// - `steps < 0`: shrinks briskly; once at close threshold, smoothly closes AND restores `820×520` so it never sticks tiny.
    @discardableResult
    public func handleFnWheelStepsSync(_ steps: Int) -> MagnifierRuntimeSnapshot {
        let runner: () -> MagnifierRuntimeSnapshot = {
            guard steps != 0 else { return self.buildSnapshotOnMain() }
            var next = self.config
            let outcome = next.applyFnWheelSteps(steps)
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
                    flashLens: true
                )
                let snap = self.buildSnapshotOnMain()
                self.onWheelFeedback?("◎ 视窗已开启 · \(snap.config.formattedSize)")
                return snap
            case .resized:
                self.applyPatchOnMain(
                    MagnifierConfigPatch(lensWidth: next.lensWidth, lensHeight: next.lensHeight),
                    flashLens: true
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
                    flashLens: false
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
            if self.config.pinned {
                self.applyPatchOnMain(MagnifierConfigPatch(pinned: false), flashLens: true)
            } else {
                let anchor = self.currentAnchorPointForPin()
                self.applyPatchOnMain(
                    MagnifierConfigPatch(
                        enabled: true,
                        pinned: true,
                        pinnedCenterX: Double(anchor.x),
                        pinnedCenterY: Double(anchor.y)
                    ),
                    flashLens: true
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
            if pinned {
                let anchor = self.currentAnchorPointForPin()
                self.applyPatchOnMain(
                    MagnifierConfigPatch(
                        enabled: true,
                        pinned: true,
                        pinnedCenterX: Double(anchor.x),
                        pinnedCenterY: Double(anchor.y)
                    ),
                    flashLens: true
                )
            } else {
                self.applyPatchOnMain(MagnifierConfigPatch(pinned: false), flashLens: true)
            }
            return self.buildSnapshotOnMain()
        }
        if Thread.isMainThread { return runner() }
        return DispatchQueue.main.sync(execute: runner)
    }

    private func currentAnchorPointForPin() -> CGPoint {
        if let layout = lastLayout {
            return CGPoint(x: layout.lensFrame.midX, y: layout.lensFrame.midY)
        }
        if let overridePt = previewOverridePoint, ProcessInfo.processInfo.systemUptime < previewOverrideUntil {
            return overridePt
        }
        return NSEvent.mouseLocation
    }

    /// Executes a voice-triggered magnifier intent and returns concise confirmation copy.
    public func handleVoiceIntent(_ intent: MagnifierVoiceIntent) -> String {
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
        }
    }

    public func requestScreenPermission() {
        ScreenCaptureEngine.requestPermissionAndOpenSettings()
    }

    public func refreshExclusionNow() {
        captureEngine.refreshExclusionFilter()
    }

    /// Parks the lens at an explicit screen point briefly for crisp verification/demo without stealing real cursor.
    public func previewAtPointOnMain(_ point: CGPoint, holdSeconds: TimeInterval = 3.0) {
        dispatchPrecondition(condition: .onQueue(.main))
        let now = ProcessInfo.processInfo.systemUptime
        previewOverridePoint = point
        previewOverrideUntil = now + holdSeconds
        refreshController.noteInteraction(now: now)
        tickTracking(forceRedraw: true)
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

        captureEngine.onFrame = { [weak self] surface, displayID, _ in
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.latestSurface = surface
                self.latestSurfaceDisplayID = displayID
                if self.config.enabled {
                    self.lensController.updateSurface(surface)
                    // Sync with freshest cursor without re-triggering stream reconfigure or snapshot spam.
                    self.tickTracking(forceRedraw: false)
                    if let layout = self.lastLayout {
                        self.lensController.applyLayout(layout, config: self.config)
                    }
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
                    self.lensController.hide()
                }
                self.emitSnapshotOnMain()
            }
        }

        hotkeyManager.onAction = { [weak self] action in
            self?.handleHotkey(action)
        }
    }

    private func handleHotkey(_ action: MagnifierHotkeyAction) {
        switch action {
        case .toggleEnabled:
            toggleEnabledOnMain()
        case .enlargeArea:
            var next = config
            next.stepSize(deltaWidth: 100, deltaHeight: 64)
            applyPatchOnMain(MagnifierConfigPatch(enabled: true, lensWidth: next.lensWidth, lensHeight: next.lensHeight), flashLens: true)
        case .shrinkArea:
            var next = config
            next.stepSize(deltaWidth: -100, deltaHeight: -64)
            applyPatchOnMain(MagnifierConfigPatch(lensWidth: next.lensWidth, lensHeight: next.lensHeight), flashLens: true)
        case .togglePin:
            _ = togglePinnedSync()
        case .zoomIn:
            var next = config
            next.stepZoom(delta: 0.1)
            applyPatchOnMain(MagnifierConfigPatch(enabled: true, zoomFactor: next.zoomFactor), flashLens: true)
        case .zoomOut:
            var next = config
            next.stepZoom(delta: -0.1)
            applyPatchOnMain(MagnifierConfigPatch(zoomFactor: next.zoomFactor), flashLens: true)
        case .toggleControlPanel:
            onToggleDeckRequested?()
        }
    }

    private func setEnabledThreadSafeFlag(_ enabled: Bool) {
        stateLock.lock()
        enabledThreadSafeFlag = enabled
        if !enabled {
            pendingQuartzCursor = nil
        }
        stateLock.unlock()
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
        applyPatchOnMain(patch, flashLens: false)
        onWheelFeedback?("◎ 视窗已关闭")
        _ = reason
    }

    private func applyPatchOnMain(_ patch: MagnifierConfigPatch, flashLens: Bool) {
        let wasEnabled = config.enabled
        patch.apply(to: &config)
        setEnabledThreadSafeFlag(config.enabled)
        scheduleConfigSave()

        let now = ProcessInfo.processInfo.systemUptime
        if config.enabled {
            refreshController.noteInteraction(now: now)
        }
        if !config.enabled {
            lensController.hide()
            captureEngine.configure(
                enabled: false,
                displayID: activeDisplay.displayID,
                backingScale: activeDisplay.backingScaleFactor,
                targetFPS: 0
            )
        } else if !wasEnabled {
            hasRefreshedExclusionAfterShow = false
        }

        tickTracking(forceRedraw: true)
        if flashLens && config.enabled && permissionState != .deniedWaiting {
            lensController.flashCalibrationFeedback(config: config)
        }
        emitSnapshotOnMain()
    }

    private func applyPresetOnMain(_ preset: LensSizePreset) {
        config.applyPreset(preset)
        scheduleConfigSave()
        refreshController.noteInteraction(now: ProcessInfo.processInfo.systemUptime)
        tickTracking(forceRedraw: true)
        if config.enabled && permissionState != .deniedWaiting {
            lensController.flashCalibrationFeedback(config: config)
        }
        emitSnapshotOnMain()
    }

    private func toggleEnabledOnMain() {
        applyPatchOnMain(MagnifierConfigPatch(enabled: !config.enabled), flashLens: true)
    }

    // MARK: - 60Hz Zero-Jitter Tracking Loop

    private func startTrackingLoop() {
        trackingTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now(), repeating: .milliseconds(16), leeway: .milliseconds(2))
        timer.setEventHandler { [weak self] in
            self?.tickTracking(forceRedraw: false)
        }
        trackingTimer = timer
        timer.resume()
    }

    private func flushPendingQuartzCursorOnMain() {
        stateLock.lock()
        let quartzPt = pendingQuartzCursor
        pendingQuartzCursor = nil
        pendingCursorDispatchScheduled = false
        stateLock.unlock()

        guard config.enabled, let qpt = quartzPt else { return }
        if cachedDisplays.isEmpty {
            refreshCachedDisplaysOnMain()
        }
        let appKitPt = MagnifierGeometry.appKitPoint(
            fromQuartz: qpt,
            primaryDisplayHeight: cachedPrimaryDisplayHeight
        )
        tickTracking(forceRedraw: false, cursorOverride: appKitPt)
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

    private func tickTracking(forceRedraw: Bool, cursorOverride: CGPoint? = nil) {
        let now = ProcessInfo.processInfo.systemUptime
        let effectiveCursor: CGPoint
        if let overridePt = previewOverridePoint, now < previewOverrideUntil {
            effectiveCursor = overridePt
        } else {
            previewOverridePoint = nil
            effectiveCursor = cursorOverride ?? NSEvent.mouseLocation
        }
        let cursor = config.pinned ? (config.pinnedCenter ?? effectiveCursor) : effectiveCursor
        if cachedDisplays.isEmpty || forceRedraw {
            refreshCachedDisplaysOnMain()
        }
        let displays = cachedDisplays
        guard !displays.isEmpty else { return }

        let (tierChanged, tier) = refreshController.tick(
            cursor: cursor,
            enabled: config.enabled,
            now: now
        )

        guard config.enabled else {
            if tierChanged || forceRedraw {
                lensController.hide()
                captureEngine.configure(
                    enabled: false,
                    displayID: activeDisplay.displayID,
                    backingScale: activeDisplay.backingScaleFactor,
                    targetFPS: 0
                )
                emitSnapshotOnMain()
            }
            return
        }

        let moved = hypot(cursor.x - lastCursor.x, cursor.y - lastCursor.y) > 0.1
        guard moved || forceRedraw || tierChanged else { return }
        lastCursor = cursor

        guard let layout = MagnifierGeometry.computeLayout(
            cursor: cursor,
            config: config,
            displays: displays,
            controlPanelFrame: hostPanelFrameProvider?()
        ) else {
            return
        }

        let displayChanged = (layout.display.displayID != activeDisplay.displayID)
        activeDisplay = layout.display
        lastLayout = layout

        if displayChanged || tierChanged || forceRedraw {
            captureEngine.configure(
                enabled: true,
                displayID: layout.display.displayID,
                backingScale: layout.display.backingScaleFactor,
                targetFPS: tier.targetFPS
            )
            emitSnapshotOnMain()
        }

        if permissionState != .deniedWaiting {
            if let surface = latestSurface, latestSurfaceDisplayID == layout.display.displayID {
                lensController.updateSurface(surface)
            }
            lensController.applyLayout(layout, config: config)

            if !hasRefreshedExclusionAfterShow && lensController.windowID > 0 {
                hasRefreshedExclusionAfterShow = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                    self?.captureEngine.refreshExclusionFilter()
                }
            }
        }
    }

    private func emitSnapshotOnMain() {
        onSnapshotChanged?(buildSnapshotOnMain())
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
        return MagnifierRuntimeSnapshot(
            pid: getpid(),
            port: Int(port),
            lockPath: lockPath,
            permissionState: cap.state,
            permissionGranted: cap.granted,
            refreshTier: refreshController.tier.rawValue,
            targetFPS: refreshController.tier.targetFPS,
            activeDisplayID: activeDisplay.displayID,
            activeDisplayWidth: Double(activeDisplay.frame.width),
            activeDisplayHeight: Double(activeDisplay.frame.height),
            lensVisible: lensController.isVisible,
            excludedWindowCount: max(excludedWindowCount, cap.excludedCount),
            lastError: lastError ?? cap.lastError,
            config: config
        )
    }

    private static func currentDisplays() -> [DisplayDescriptor] {
        NSScreen.screens.compactMap { screen in
            guard let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                return nil
            }
            return DisplayDescriptor(
                displayID: CGDirectDisplayID(num.uint32Value),
                frame: screen.frame,
                visibleFrame: screen.visibleFrame,
                backingScaleFactor: screen.backingScaleFactor
            )
        }
    }
}
