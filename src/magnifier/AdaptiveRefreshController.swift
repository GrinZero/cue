import Foundation
import CoreGraphics

/// Energy-aware refresh tier driven by real cursor motion.
public enum RefreshTier: String, Codable, Equatable, Sendable {
    /// Cursor is actively moving or user is adjusting controls: silky 60 Hz follow & capture.
    case active
    /// Cursor has settled for >0.65s: throttled to 6 Hz (keeps blinking carets/videos alive at ~10% power).
    case idle
    /// Cursor has been stationary for >4.5s: throttled to 3 Hz ultra-low power.
    case deepIdle
    /// Magnifier is paused or awaiting permission: 0 Hz (capture stream stopped).
    case paused

    public var targetFPS: Int {
        switch self {
        case .active: return 60
        case .idle: return 6
        case .deepIdle: return 3
        case .paused: return 0
        }
    }

    public var frameIntervalSeconds: Double {
        guard targetFPS > 0 else { return 0 }
        return 1.0 / Double(targetFPS)
    }

    public var displayLabel: String {
        switch self {
        case .active: return "活跃跟随 60Hz"
        case .idle: return "静置节能 6Hz"
        case .deepIdle: return "深度节能 3Hz"
        case .paused: return "已暂停 0Hz"
        }
    }
}

/// Pure, testable state machine deciding capture FPS based on cursor displacement & idle duration.
/// Includes a small deadzone so trackball micro-vibration never keeps the GPU pinned at 60Hz.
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
}
