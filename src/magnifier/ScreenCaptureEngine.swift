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
/// - Excludes our own magnifier overlay window(s) at the WindowServer compositor level (defense-in-depth with `sharingType = .none`).
/// - Dynamically adapts capture frame rate (60Hz active -> 6Hz idle -> 3Hz deepIdle -> 0Hz paused).
/// - Handles macOS Screen Recording permission cleanly via `CGPreflightScreenCaptureAccess` / `CGRequestScreenCaptureAccess` + automatic polling.
public final class ScreenCaptureEngine: NSObject, @unchecked Sendable {
    public typealias FrameHandler = @Sendable (IOSurface, CGDirectDisplayID, CGSize) -> Void
    public typealias StatusHandler = @Sendable (CapturePermissionState, Int, String?) -> Void

    private let sampleQueue = DispatchQueue(
        label: "com.yuanxinsuo.CursorMagnifier.capture",
        qos: .userInteractive
    )
    private let stateLock = NSLock()

    private var stream: SCStream?
    private var currentDisplayID: CGDirectDisplayID = 0
    private var currentBackingScale: CGFloat = 2.0
    private var currentTargetFPS: Int = 60
    private var currentExcludedCount: Int = 0
    private var isTransitioning: Bool = false
    private var desiredEnabled: Bool = false
    private var desiredDisplayID: CGDirectDisplayID = CGMainDisplayID()
    private var desiredBackingScale: CGFloat = 2.0
    private var desiredFPS: Int = 60

    private var permissionPollTimer: DispatchSourceTimer?
    private var lastStatus: CapturePermissionState = .deniedWaiting
    private var lastErrorMessage: String?

    public var excludedWindowIDsProvider: (@Sendable () -> Set<CGWindowID>)?
    public var onFrame: FrameHandler?
    public var onStatusChanged: StatusHandler?

    public override init() {
        super.init()
        let preflight = CGPreflightScreenCaptureAccess()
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

    public func currentSnapshot() -> (state: CapturePermissionState, granted: Bool, excludedCount: Int, lastError: String?) {
        stateLock.lock()
        defer { stateLock.unlock() }
        return (lastStatus, CGPreflightScreenCaptureAccess(), currentExcludedCount, lastErrorMessage)
    }

    /// Starts (or updates) capture for the given display and FPS tier.
    public func configure(enabled: Bool, displayID: CGDirectDisplayID, backingScale: CGFloat, targetFPS: Int) {
        stateLock.lock()
        desiredEnabled = enabled
        desiredDisplayID = displayID
        desiredBackingScale = max(1.0, backingScale)
        desiredFPS = max(0, targetFPS)

        let shouldStop = (!enabled || targetFPS <= 0)
        let activeStream = stream
        let displayChanged = (displayID != currentDisplayID)
        let scaleChanged = abs(backingScale - currentBackingScale) > 0.05
        let fpsChanged = (targetFPS != currentTargetFPS)
        let busy = isTransitioning
        stateLock.unlock()

        if shouldStop {
            stopPermissionPolling()
            if activeStream != nil {
                stopStreamAsync()
            } else {
                let granted = CGPreflightScreenCaptureAccess()
                updateStatus(granted ? .granted : .deniedWaiting, excludedCount: 0, error: nil)
            }
            return
        }

        if !CGPreflightScreenCaptureAccess() {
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
            startOrRestartStream(displayID: displayID, backingScale: backingScale, targetFPS: targetFPS)
        } else if fpsChanged, let liveStream = activeStream {
            updateStreamFPS(liveStream, displayID: displayID, backingScale: backingScale, targetFPS: targetFPS)
        }
    }

    /// Refreshes the exclusion filter (e.g., right after the lens panel receives a real `windowNumber`).
    public func refreshExclusionFilter() {
        stateLock.lock()
        let activeStream = stream
        let displayID = currentDisplayID
        let scale = currentBackingScale
        let fps = currentTargetFPS
        let enabled = desiredEnabled
        let busy = isTransitioning
        stateLock.unlock()

        guard enabled, activeStream != nil, !busy, CGPreflightScreenCaptureAccess() else { return }
        startOrRestartStream(displayID: displayID, backingScale: scale, targetFPS: max(1, fps))
    }

    public func stop() {
        stateLock.lock()
        desiredEnabled = false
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
                        scale: backingScale,
                        fps: 0,
                        excludedCount: 0,
                        status: .error,
                        error: "未检测到可用显示器"
                    )
                    return
                }

                let excludedWindows = shareable.windows.filter { ownIDs.contains($0.windowID) }
                let filter = SCContentFilter(display: scDisplay, excludingWindows: excludedWindows)

                let cfg = self.makeStreamConfiguration(
                    display: scDisplay,
                    backingScale: backingScale,
                    targetFPS: max(1, targetFPS)
                )

                let newStream = SCStream(filter: filter, configuration: cfg, delegate: self)
                try newStream.addStreamOutput(self, type: .screen, sampleHandlerQueue: self.sampleQueue)
                try await newStream.startCapture()

                self.finishTransition(
                    newStream: newStream,
                    displayID: scDisplay.displayID,
                    scale: backingScale,
                    fps: max(1, targetFPS),
                    excludedCount: excludedWindows.count,
                    status: .capturing,
                    error: nil
                )
            } catch {
                let nsErr = error as NSError
                let isPermissionErr = !CGPreflightScreenCaptureAccess()
                    || nsErr.domain == SCStreamErrorDomain && nsErr.code == SCStreamError.userDeclined.rawValue
                let status: CapturePermissionState = isPermissionErr ? .deniedWaiting : .error
                self.finishTransition(
                    newStream: nil,
                    displayID: 0,
                    scale: backingScale,
                    fps: 0,
                    excludedCount: 0,
                    status: status,
                    error: isPermissionErr ? nil : error.localizedDescription
                )
                if isPermissionErr {
                    self.startPermissionPolling()
                }
            }
        }
    }

    private func finishTransition(
        newStream: SCStream?,
        displayID: CGDirectDisplayID,
        scale: CGFloat,
        fps: Int,
        excludedCount: Int,
        status: CapturePermissionState,
        error: String?
    ) {
        stateLock.lock()
        self.stream = newStream
        self.currentDisplayID = displayID
        self.currentBackingScale = scale
        self.currentTargetFPS = fps
        self.currentExcludedCount = excludedCount
        self.isTransitioning = false
        let wantEnabled = desiredEnabled
        let wantDisplay = desiredDisplayID
        let wantScale = desiredBackingScale
        let wantFPS = desiredFPS
        stateLock.unlock()

        updateStatus(status, excludedCount: excludedCount, error: error)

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
        if isTransitioning {
            stateLock.unlock()
            return
        }
        currentTargetFPS = targetFPS
        stateLock.unlock()

        let bounds = CGDisplayBounds(displayID)
        let cfg = SCStreamConfiguration()
        cfg.width = max(64, Int((bounds.width * backingScale).rounded()))
        cfg.height = max(64, Int((bounds.height * backingScale).rounded()))
        cfg.pixelFormat = kCVPixelFormatType_32BGRA
        cfg.showsCursor = false
        cfg.capturesAudio = false
        cfg.queueDepth = 4
        cfg.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(max(1, targetFPS)))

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
        stateLock.unlock()

        guard let oldStream = old else { return }
        Task.detached(priority: .utility) { [weak self] in
            try? await oldStream.stopCapture()
            let granted = CGPreflightScreenCaptureAccess()
            self?.updateStatus(granted ? .granted : .deniedWaiting, excludedCount: 0, error: nil)
        }
    }

    private func makeStreamConfiguration(display: SCDisplay, backingScale: CGFloat, targetFPS: Int) -> SCStreamConfiguration {
        let cfg = SCStreamConfiguration()
        cfg.width = max(64, Int((display.frame.width * backingScale).rounded()))
        cfg.height = max(64, Int((display.frame.height * backingScale).rounded()))
        cfg.pixelFormat = kCVPixelFormatType_32BGRA
        cfg.showsCursor = false
        cfg.capturesAudio = false
        cfg.queueDepth = 4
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
