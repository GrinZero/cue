import Cocoa
import CoreGraphics
import CoreMedia
import IOSurface
import ScreenCaptureKit

/// Pure helper so self-exclusion filtering can be exhaustively verified in unit tests.
public enum WindowExclusionFilter {
    /// Returns only those window IDs that should be passed to `SCContentFilter(display:excludingWindows:)`
    /// (always excludes our own magnifier lens window(s) to eliminate recursive mirror-in-mirror artifacts).
    public static func excludedIDsToApply(
        availableWindowIDs: [CGWindowID],
        ownOverlayWindowIDs: Set<CGWindowID>
    ) -> [CGWindowID] {
        guard !ownOverlayWindowIDs.isEmpty else { return [] }
        return availableWindowIDs.filter { ownOverlayWindowIDs.contains($0) }
    }
}

/// High-performance, zero-copy `ScreenCaptureKit` display capture engine.
/// - Excludes our own magnifier overlay & host floating windows via `SCContentFilter` with live hot-swapping
///   (`SCStream.updateContentFilter`) — NEVER tears down & restarts the stream after opening!
/// - Caches screen-recording permission state in memory so hot-path `configure()` / `currentSnapshot()` NEVER
///   block the main thread on `CGPreflightScreenCaptureAccess()` (~6ms–26ms TCC IPC).
/// - Supports native ProMotion 120Hz active capture (`queueDepth = 3`) -> 6Hz idle -> 3Hz deepIdle -> 0Hz paused.
public final class ScreenCaptureEngine: NSObject, @unchecked Sendable {
    public typealias FrameHandler = @Sendable (IOSurface, CGDirectDisplayID, CGSize) -> Void
    public typealias StatusHandler = @Sendable (CapturePermissionState, Int, String?) -> Void

    private let sampleQueue = DispatchQueue(
        label: "io.pocketlake.cue.magnifier.capture",
        qos: .userInteractive
    )
    private let stateLock = NSLock()

    private var stream: SCStream?
    private var currentDisplayID: CGDirectDisplayID = 0
    private var currentDisplayFrame: CGRect = .zero
    private var currentBackingScale: CGFloat = 2.0
    private var currentTargetFPS: Int = 0
    private var currentExcludedCount: Int = 0
    private var appliedExcludedIDs: Set<CGWindowID> = []
    private var isTransitioning: Bool = false
    private var isUpdatingFilter: Bool = false

    private var desiredEnabled: Bool = false
    private var desiredDisplayID: CGDirectDisplayID = CGMainDisplayID()
    private var desiredBackingScale: CGFloat = 2.0
    private var desiredFPS: Int = 0

    private var permissionPollTimer: DispatchSourceTimer?
    private var cachedPermissionGranted: Bool = false
    private var lastStatus: CapturePermissionState = .deniedWaiting
    private var lastErrorMessage: String?

    public var excludedWindowIDsProvider: (@Sendable () -> Set<CGWindowID>)?
    public var onFrame: FrameHandler?
    public var onStatusChanged: StatusHandler?

    public override init() {
        super.init()
        let preflight = CGPreflightScreenCaptureAccess()
        self.cachedPermissionGranted = preflight
        self.lastStatus = preflight ? .granted : .deniedWaiting
    }

    deinit {
        stop()
    }

    public static func isPermissionGranted() -> Bool {
        CGPreflightScreenCaptureAccess()
    }

    /// Triggers the official macOS Screen Recording prompt and opens System Settings directly to the privacy pane.
    public static func requestPermissionAndOpenSettings() {
        _ = CGRequestScreenCaptureAccess()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            DispatchQueue.main.async {
                NSWorkspace.shared.open(url)
            }
        }
    }

    /// Starts lightweight background polling so Screen Recording permission flips are detected
    /// even when the reading magnifier is currently turned off.
    public func beginPermissionWatch() {
        if !refreshPermissionState() {
            startPermissionPolling()
        }
    }

    /// Re-checks `CGPreflightScreenCaptureAccess()` (call from a background queue) and notifies listeners on change.
    @discardableResult
    public func refreshPermissionState() -> Bool {
        let granted = CGPreflightScreenCaptureAccess()
        stateLock.lock()
        let prev = cachedPermissionGranted
        let enabled = desiredEnabled
        let disp = desiredDisplayID
        let scale = desiredBackingScale
        let fps = max(1, desiredFPS)
        if prev != granted {
            cachedPermissionGranted = granted
            if granted {
                lastErrorMessage = nil
            }
        }
        stateLock.unlock()

        if granted {
            stopPermissionPolling()
            if !prev {
                updateStatus(.granted, excludedCount: 0, error: nil)
                if enabled {
                    startOrRestartStream(displayID: disp, backingScale: scale, targetFPS: fps)
                }
            }
        } else if prev {
            updateStatus(.deniedWaiting, excludedCount: 0, error: nil)
            if enabled {
                startPermissionPolling()
            }
        }
        return granted
    }

    /// Lock-protected, ZERO-IPC status snapshot (reads cached permission state in ~0.05 us instead of ~6 ms TCC IPC).
    public func currentSnapshot() -> (state: CapturePermissionState, granted: Bool, excludedCount: Int, lastError: String?) {
        stateLock.lock()
        defer { stateLock.unlock() }
        return (lastStatus, cachedPermissionGranted, currentExcludedCount, lastErrorMessage)
    }

    /// Starts, stops, or updates capture FPS for the given display with zero synchronous main-thread IPC.
    public func configure(enabled: Bool, displayID: CGDirectDisplayID, backingScale: CGFloat, targetFPS: Int) {
        let clampedScale = max(1.0, backingScale)
        let clampedFPS = max(0, targetFPS)

        stateLock.lock()
        desiredEnabled = enabled
        desiredDisplayID = displayID
        desiredBackingScale = clampedScale
        desiredFPS = clampedFPS

        let shouldStop = (!enabled || clampedFPS <= 0)
        let activeStream = stream
        let displayChanged = (displayID != currentDisplayID)
        let scaleChanged = abs(clampedScale - currentBackingScale) > 0.05
        let fpsChanged = (clampedFPS != currentTargetFPS)
        let busy = isTransitioning
        let granted = cachedPermissionGranted
        stateLock.unlock()

        if shouldStop {
            stopPermissionPolling()
            if activeStream != nil {
                stopStreamAsync()
            } else {
                updateStatus(granted ? .granted : .deniedWaiting, excludedCount: 0, error: nil)
            }
            return
        }

        if !granted {
            if activeStream != nil {
                stopStreamAsync()
            }
            updateStatus(.deniedWaiting, excludedCount: 0, error: nil)
            startPermissionPolling()
            return
        }

        stopPermissionPolling()

        if busy { return }

        if activeStream == nil || displayChanged || scaleChanged {
            startOrRestartStream(displayID: displayID, backingScale: clampedScale, targetFPS: clampedFPS)
        } else if fpsChanged, let liveStream = activeStream {
            updateStreamFPS(liveStream, displayID: displayID, backingScale: clampedScale, targetFPS: clampedFPS)
        }
    }

    /// Seamlessly hot-updates the `SCContentFilter` in place (`updateContentFilter`) WITHOUT tearing down
    /// or restarting the live `SCStream`. Skips work completely if the excluded window set is already up-to-date.
    public func refreshExclusionFilter(force: Bool = false) {
        let ownIDs = excludedWindowIDsProvider?() ?? []

        stateLock.lock()
        let activeStream = stream
        let displayID = currentDisplayID
        let enabled = desiredEnabled
        let busy = isTransitioning || isUpdatingFilter
        let granted = cachedPermissionGranted
        let alreadyApplied = (!force && ownIDs == appliedExcludedIDs && currentExcludedCount >= ownIDs.count)
        if !enabled || activeStream == nil || busy || !granted || alreadyApplied {
            stateLock.unlock()
            return
        }
        isUpdatingFilter = true
        stateLock.unlock()

        guard let liveStream = activeStream else { return }

        Task.detached(priority: .userInitiated) { [weak self] in
            guard let self = self else { return }
            defer {
                self.finishUpdatingFilter()
            }
            do {
                let shareable = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
                guard let scDisplay = shareable.displays.first(where: { $0.displayID == displayID })
                        ?? shareable.displays.first else {
                    return
                }
                let excludedWindows = shareable.windows.filter { ownIDs.contains($0.windowID) }
                let filter = SCContentFilter(display: scDisplay, excludingWindows: excludedWindows)
                try await liveStream.updateContentFilter(filter)

                if self.recordFilterUpdate(for: liveStream, excludedIDs: Set(excludedWindows.map(\.windowID))) {
                    self.updateStatus(.capturing, excludedCount: excludedWindows.count, error: nil)
                }
            } catch {
                // Keep live stream running; transient filter refresh error is non-fatal.
            }
        }
    }

    public func stop() {
        stateLock.lock()
        desiredEnabled = false
        desiredFPS = 0
        stateLock.unlock()
        stopPermissionPolling()
        stopStreamAsync()
    }

    // MARK: - Private Stream Lifecycle

    private func startOrRestartStream(displayID: CGDirectDisplayID, backingScale: CGFloat, targetFPS: Int) {
        stateLock.lock()
        if isTransitioning {
            stateLock.unlock()
            return
        }
        isTransitioning = true
        let oldStream = stream
        stream = nil
        appliedExcludedIDs.removeAll()
        stateLock.unlock()

        let ownIDs = excludedWindowIDsProvider?() ?? []

        Task.detached(priority: .userInitiated) { [weak self] in
            guard let self = self else { return }

            if let old = oldStream {
                try? await old.stopCapture()
            }

            do {
                let shareable = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
                guard let scDisplay = shareable.displays.first(where: { $0.displayID == displayID })
                        ?? shareable.displays.first else {
                    self.finishTransition(
                        newStream: nil,
                        displayID: 0,
                        displayFrame: .zero,
                        scale: backingScale,
                        fps: 0,
                        excludedIDs: [],
                        status: .error,
                        error: "未检测到可用显示器"
                    )
                    return
                }

                // Refresh ownIDs once more right before building the filter so a freshly-shown lens window is included immediately.
                let latestOwnIDs = self.excludedWindowIDsProvider?() ?? ownIDs
                let excludedWindows = shareable.windows.filter { latestOwnIDs.contains($0.windowID) }
                let filter = SCContentFilter(display: scDisplay, excludingWindows: excludedWindows)

                let cfg = self.makeStreamConfiguration(
                    widthPoints: scDisplay.frame.width,
                    heightPoints: scDisplay.frame.height,
                    backingScale: backingScale,
                    targetFPS: max(1, targetFPS)
                )

                let newStream = SCStream(filter: filter, configuration: cfg, delegate: self)
                try newStream.addStreamOutput(self, type: .screen, sampleHandlerQueue: self.sampleQueue)
                try await newStream.startCapture()

                let appliedSet = Set(excludedWindows.map(\.windowID))
                self.finishTransition(
                    newStream: newStream,
                    displayID: scDisplay.displayID,
                    displayFrame: scDisplay.frame,
                    scale: backingScale,
                    fps: max(1, targetFPS),
                    excludedIDs: appliedSet,
                    status: .capturing,
                    error: nil
                )

                // If a freshly ordered overlay window wasn't registered in WindowServer yet during the first query,
                // seamlessly hot-update the filter 60ms later without restarting the stream.
                if !latestOwnIDs.isEmpty && !latestOwnIDs.isSubset(of: appliedSet) {
                    try? await Task.sleep(nanoseconds: 60_000_000)
                    self.refreshExclusionFilter(force: true)
                }
            } catch {
                let nsErr = error as NSError
                let preflightOK = CGPreflightScreenCaptureAccess()
                let isPermissionErr = !preflightOK
                    || (nsErr.domain == SCStreamErrorDomain && nsErr.code == SCStreamError.userDeclined.rawValue)
                if isPermissionErr {
                    self.markPermissionDenied()
                }
                let status: CapturePermissionState = isPermissionErr ? .deniedWaiting : .error
                self.finishTransition(
                    newStream: nil,
                    displayID: 0,
                    displayFrame: .zero,
                    scale: backingScale,
                    fps: 0,
                    excludedIDs: [],
                    status: status,
                    error: isPermissionErr ? nil : error.localizedDescription
                )
                if isPermissionErr {
                    self.startPermissionPolling()
                }
            }
        }
    }

    private func finishUpdatingFilter() {
        stateLock.lock()
        isUpdatingFilter = false
        stateLock.unlock()
    }

    private func recordFilterUpdate(for liveStream: SCStream, excludedIDs: Set<CGWindowID>) -> Bool {
        stateLock.lock()
        let isSameStream = (stream === liveStream)
        if isSameStream {
            appliedExcludedIDs = excludedIDs
            currentExcludedCount = excludedIDs.count
        }
        stateLock.unlock()
        return isSameStream
    }

    private func markPermissionDenied() {
        stateLock.lock()
        cachedPermissionGranted = false
        stateLock.unlock()
    }

    private func finishTransition(
        newStream: SCStream?,
        displayID: CGDirectDisplayID,
        displayFrame: CGRect,
        scale: CGFloat,
        fps: Int,
        excludedIDs: Set<CGWindowID>,
        status: CapturePermissionState,
        error: String?
    ) {
        stateLock.lock()
        self.stream = newStream
        self.currentDisplayID = displayID
        self.currentDisplayFrame = displayFrame
        self.currentBackingScale = scale
        self.currentTargetFPS = fps
        self.appliedExcludedIDs = excludedIDs
        self.currentExcludedCount = excludedIDs.count
        if newStream != nil {
            self.cachedPermissionGranted = true
        }
        self.isTransitioning = false
        let wantEnabled = desiredEnabled
        let wantDisplay = desiredDisplayID
        let wantScale = desiredBackingScale
        let wantFPS = desiredFPS
        stateLock.unlock()

        updateStatus(status, excludedCount: excludedIDs.count, error: error)

        // If desired state changed while starting (e.g., user paused or moved screens), reconcile immediately.
        if !wantEnabled || wantFPS <= 0 {
            if newStream != nil {
                stopStreamAsync()
            }
        } else if let live = newStream {
            if wantDisplay != displayID || abs(wantScale - scale) > 0.05 {
                startOrRestartStream(displayID: wantDisplay, backingScale: wantScale, targetFPS: wantFPS)
            } else if wantFPS != fps {
                updateStreamFPS(live, displayID: displayID, backingScale: scale, targetFPS: wantFPS)
            }
        }
    }

    private func updateStreamFPS(_ liveStream: SCStream, displayID: CGDirectDisplayID, backingScale: CGFloat, targetFPS: Int) {
        stateLock.lock()
        if isTransitioning || currentTargetFPS == targetFPS {
            stateLock.unlock()
            return
        }
        currentTargetFPS = targetFPS
        let cachedFrame = currentDisplayFrame
        stateLock.unlock()

        let frame = (cachedFrame.width > 1 && cachedFrame.height > 1) ? cachedFrame : CGDisplayBounds(displayID)
        let cfg = makeStreamConfiguration(
            widthPoints: frame.width,
            heightPoints: frame.height,
            backingScale: backingScale,
            targetFPS: max(1, targetFPS)
        )

        let priority: TaskPriority = (targetFPS >= 30) ? .userInitiated : .utility
        Task.detached(priority: priority) {
            try? await liveStream.updateConfiguration(cfg)
        }
    }

    private func stopStreamAsync() {
        stateLock.lock()
        let old = stream
        stream = nil
        currentTargetFPS = 0
        currentExcludedCount = 0
        appliedExcludedIDs.removeAll()
        let granted = cachedPermissionGranted
        stateLock.unlock()

        guard let oldStream = old else { return }
        Task.detached(priority: .utility) { [weak self] in
            try? await oldStream.stopCapture()
            self?.updateStatus(granted ? .granted : .deniedWaiting, excludedCount: 0, error: nil)
        }
    }

    /// Computes native Retina capture pixel dimensions, preserving 1:1 sharpness on MacBook Pro / 4K displays
    /// while capping ultra-high-resolution 5K/6K displays inside `4096×2560` to prevent VRAM stalls.
    public static func computeCapturePixelDimensions(
        widthPoints: CGFloat,
        heightPoints: CGFloat,
        backingScale: CGFloat,
        maxPixelWidth: Int = 4096,
        maxPixelHeight: Int = 2560
    ) -> (width: Int, height: Int) {
        let scale = max(1.0, backingScale)
        let rawW = max(64.0, (widthPoints * scale).rounded())
        let rawH = max(64.0, (heightPoints * scale).rounded())
        let capW = CGFloat(max(64, maxPixelWidth))
        let capH = CGFloat(max(64, maxPixelHeight))
        let downscale = min(1.0, min(capW / rawW, capH / rawH))
        let finalW = max(64, Int((rawW * downscale).rounded()))
        let finalH = max(64, Int((rawH * downscale).rounded()))
        return (finalW, finalH)
    }

    private func makeStreamConfiguration(
        widthPoints: CGFloat,
        heightPoints: CGFloat,
        backingScale: CGFloat,
        targetFPS: Int
    ) -> SCStreamConfiguration {
        let cfg = SCStreamConfiguration()
        let dims = Self.computeCapturePixelDimensions(
            widthPoints: widthPoints,
            heightPoints: heightPoints,
            backingScale: backingScale
        )
        cfg.width = dims.width
        cfg.height = dims.height
        cfg.pixelFormat = kCVPixelFormatType_32BGRA
        cfg.showsCursor = false
        cfg.capturesAudio = false
        // Tighter queueDepth (2 for <= 60Hz capture) saves a full ~30MB Retina IOSurface and trims latency by 1 frame.
        cfg.queueDepth = targetFPS > 60 ? 3 : 2
        cfg.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(max(1, targetFPS)))
        return cfg
    }

    private func startPermissionPolling() {
        stateLock.lock()
        if permissionPollTimer != nil {
            stateLock.unlock()
            return
        }
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
        timer.schedule(deadline: .now() + 1.2, repeating: 1.2)
        timer.setEventHandler { [weak self] in
            guard let self = self else { return }
            if CGPreflightScreenCaptureAccess() {
                self.stopPermissionPolling()
                self.stateLock.lock()
                self.cachedPermissionGranted = true
                let enabled = self.desiredEnabled
                let disp = self.desiredDisplayID
                let scale = self.desiredBackingScale
                let fps = max(1, self.desiredFPS)
                self.stateLock.unlock()

                self.updateStatus(.granted, excludedCount: 0, error: nil)
                if enabled {
                    self.startOrRestartStream(displayID: disp, backingScale: scale, targetFPS: fps)
                }
            }
        }
        permissionPollTimer = timer
        stateLock.unlock()
        timer.resume()
    }

    private func stopPermissionPolling() {
        stateLock.lock()
        let timer = permissionPollTimer
        permissionPollTimer = nil
        stateLock.unlock()
        timer?.cancel()
    }

    private func updateStatus(_ status: CapturePermissionState, excludedCount: Int, error: String?) {
        stateLock.lock()
        let changed = (lastStatus != status || currentExcludedCount != excludedCount || lastErrorMessage != error)
        lastStatus = status
        currentExcludedCount = excludedCount
        lastErrorMessage = error
        stateLock.unlock()

        if changed {
            onStatusChanged?(status, excludedCount, error)
        }
    }
}

// MARK: - SCStreamOutput & SCStreamDelegate

extension ScreenCaptureEngine: SCStreamOutput, SCStreamDelegate {
    public func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen else { return }
        guard CMSampleBufferIsValid(sampleBuffer) else { return }

        // Ignore blank/idle/suspended frames so the lens never flashes black while stationary.
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
           let rawStatus = attachments.first?[.status] as? Int,
           let status = SCFrameStatus(rawValue: rawStatus),
           status != .complete {
            return
        }

        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer),
              let surfaceRef = CVPixelBufferGetIOSurface(pixelBuffer)?.takeUnretainedValue() else {
            return
        }

        let surface = unsafeBitCast(surfaceRef, to: IOSurface.self)
        let size = CGSize(width: CVPixelBufferGetWidth(pixelBuffer), height: CVPixelBufferGetHeight(pixelBuffer))

        stateLock.lock()
        let displayID = currentDisplayID
        stateLock.unlock()

        onFrame?(surface, displayID, size)
    }

    public func stream(_ stream: SCStream, didStopWithError error: Error) {
        let isPerm = !CGPreflightScreenCaptureAccess()
        stateLock.lock()
        if self.stream === stream {
            self.stream = nil
            self.currentTargetFPS = 0
            self.appliedExcludedIDs.removeAll()
        }
        if isPerm {
            self.cachedPermissionGranted = false
        }
        let shouldRetry = self.desiredEnabled
        let disp = self.desiredDisplayID
        let scale = self.desiredBackingScale
        let fps = max(1, self.desiredFPS)
        stateLock.unlock()

        updateStatus(isPerm ? .deniedWaiting : .error, excludedCount: 0, error: isPerm ? nil : error.localizedDescription)
        if isPerm {
            startPermissionPolling()
        } else if shouldRetry {
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.startOrRestartStream(displayID: disp, backingScale: scale, targetFPS: fps)
            }
        }
    }
}
