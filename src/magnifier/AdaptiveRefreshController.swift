import Foundation
import CoreGraphics

/// Energy-aware refresh tier driven by real cursor motion.
/// Dynamically scales `.active` to native ProMotion 120Hz (capped at 120Hz) while preserving
/// ultra-low-power idle/deepIdle tiers and strict 0Hz paused (zero capture overhead).
public enum RefreshTier: String, Codable, Equatable, Sendable {
    /// Cursor is actively moving or user is adjusting controls: silky native display refresh (up to 120Hz ProMotion).
    case active
    /// Cursor has settled for >0.65s: throttled to 6 Hz (keeps blinking carets/videos alive at minimal power).
    case idle
    /// Cursor has been stationary for >4.5s: throttled to 3 Hz ultra-low power.
    case deepIdle
    /// Magnifier is paused or awaiting permission: 0 Hz (capture stream stopped, display link stopped).
    case paused

    /// Default 60Hz-compatible FPS accessor (for legacy callers without display refresh metadata).
    public var targetFPS: Int {
        targetFPS(forMaxDisplayHz: 60)
    }

    /// Computes optimal capture & presentation FPS for the active physical display refresh rate.
    /// - On ProMotion 120Hz displays, `.active` presentation runs at full 120Hz (cursor & GPU pan).
    /// - On standard 60Hz displays, `.active` runs at 60Hz.
    /// - On higher-refresh external monitors (>120Hz), caps at 120Hz for crisp smoothness without excess GPU bandwidth.
    public func targetFPS(forMaxDisplayHz maxDisplayHz: Int) -> Int {
        switch self {
        case .active:
            return max(60, min(120, maxDisplayHz))
        case .idle:
            return 6
        case .deepIdle:
            return 3
        case .paused:
            return 0
        }
    }

    /// Computes optimal `ScreenCaptureKit` full-screen capture FPS decoupled from 120Hz presentation VSync.
    /// Capping active full-screen Retina capture at 60Hz cuts WindowServer GPU/VRAM bandwidth by 50%
    /// (e.g. 3.70 GB/s -> 1.85 GB/s on 16" MBP) while visual cursor & edge-push panning stay silky at 120Hz!
    public func captureFPS(forMaxDisplayHz maxDisplayHz: Int) -> Int {
        switch self {
        case .active:
            return max(30, min(60, maxDisplayHz))
        case .idle:
            return 10
        case .deepIdle:
            return 3
        case .paused:
            return 0
        }
    }

    public var frameIntervalSeconds: Double {
        frameIntervalSeconds(forMaxDisplayHz: 60)
    }

    public func frameIntervalSeconds(forMaxDisplayHz maxDisplayHz: Int) -> Double {
        let fps = targetFPS(forMaxDisplayHz: maxDisplayHz)
        guard fps > 0 else { return 0 }
        return 1.0 / Double(fps)
    }

    public var displayLabel: String {
        displayLabel(forMaxDisplayHz: 60)
    }

    public func displayLabel(forMaxDisplayHz maxDisplayHz: Int) -> String {
        switch self {
        case .active: return "活跃跟随 \(targetFPS(forMaxDisplayHz: maxDisplayHz))Hz"
        case .idle: return "静置节能 6Hz"
        case .deepIdle: return "深度节能 3Hz"
        case .paused: return "已暂停 0Hz"
        }
    }
}

/// Pure, testable state machine deciding capture FPS based on cursor displacement & idle duration.
/// Includes a small deadzone so trackball micro-vibration never keeps the GPU pinned at high refresh rates.
public struct AdaptiveRefreshController: Sendable {
    public let movementDeadzonePt: CGFloat
    public let idleThresholdSec: TimeInterval
    public let deepIdleThresholdSec: TimeInterval

    public private(set) var tier: RefreshTier = .paused
    private var lastAnchorCursor: CGPoint?
    private var lastActivityTime: TimeInterval = 0

    public init(
        movementDeadzonePt: CGFloat = 1.5,
        idleThresholdSec: TimeInterval = 0.65,
        deepIdleThresholdSec: TimeInterval = 4.5
    ) {
        self.movementDeadzonePt = movementDeadzonePt
        self.idleThresholdSec = idleThresholdSec
        self.deepIdleThresholdSec = deepIdleThresholdSec
    }

    /// Force active tier (e.g., when the user drags a zoom/size slider or toggles a preset).
    @discardableResult
    public mutating func noteInteraction(now: TimeInterval) -> Bool {
        lastActivityTime = now
        let changed = (tier != .active)
        tier = .active
        return changed
    }

    /// Evaluates cursor position at timestamp `now` and returns `(tierChanged, newTier)`.
    @discardableResult
    public mutating func tick(cursor: CGPoint, enabled: Bool, now: TimeInterval) -> (changed: Bool, tier: RefreshTier) {
        let previous = tier
        guard enabled else {
            tier = .paused
            lastAnchorCursor = nil
            return (tier != previous, tier)
        }

        if let anchor = lastAnchorCursor {
            let dx = cursor.x - anchor.x
            let dy = cursor.y - anchor.y
            let distSq = dx * dx + dy * dy
            if distSq >= movementDeadzonePt * movementDeadzonePt {
                lastAnchorCursor = cursor
                lastActivityTime = now
                tier = .active
                return (tier != previous, tier)
            }
        } else {
            lastAnchorCursor = cursor
            lastActivityTime = now
            tier = .active
            return (tier != previous, tier)
        }

        let elapsed = max(0, now - lastActivityTime)
        if elapsed >= deepIdleThresholdSec {
            tier = .deepIdle
        } else if elapsed >= idleThresholdSec {
            tier = .idle
        } else {
            tier = .active
        }
        return (tier != previous, tier)
    }

    public func currentTargetFPS(forMaxDisplayHz maxDisplayHz: Int) -> Int {
        tier.targetFPS(forMaxDisplayHz: maxDisplayHz)
    }
}
