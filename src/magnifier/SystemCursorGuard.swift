import Cocoa
import CoreGraphics
import Darwin

/// Snapshot of the active macOS system cursor sprite & top-left hotspot for 1:1 visual replication
/// inside the magnified viewport.
public struct VisualCursorSprite {
    public let revision: UInt64
    public let cgImage: CGImage
    public let sizePoints: CGSize
    /// Hotspot in AppKit/NSCursor convention: origin at TOP-LEFT of the cursor image, Y increasing downward.
    public let hotSpotTopLeft: CGPoint
    /// Ready-to-use `CALayer.anchorPoint` in unflipped macOS CoreAnimation coordinates (origin bottom-left, Y up)
    /// so placing `layer.position = visualCursorPoint` aligns the cursor tip to 0.00pt error.
    public var calayerAnchorPoint: CGPoint {
        let w = max(1.0, sizePoints.width)
        let h = max(1.0, sizePoints.height)
        return CGPoint(
            x: min(1.0, max(0.0, hotSpotTopLeft.x / w)),
            y: min(1.0, max(0.0, 1.0 - hotSpotTopLeft.y / h))
        )
    }

    public init(revision: UInt64 = 1, cgImage: CGImage, sizePoints: CGSize, hotSpotTopLeft: CGPoint) {
        self.revision = revision
        self.cgImage = cgImage
        self.sizePoints = sizePoints
        self.hotSpotTopLeft = hotSpotTopLeft
    }
}

/// Abstract system cursor backend so WindowServer unhide recovery, balanced hide/show counts,
/// and fail-closed fallback can be deterministically verified in unit tests without touching the live desktop cursor.
public protocol CursorSystemBackend: AnyObject {
    func configureBackgroundCursorPermission()
    func hideCursor() -> CGError
    func showCursor() -> CGError
    func isCursorVisible() -> Bool
    func currentCursorSeed() -> Int32?
    func captureSystemCursorSprite(backingScale: CGFloat, revision: UInt64) -> VisualCursorSprite?
}

public final class CoreGraphicsCursorBackend: CursorSystemBackend {
    private typealias CGSMainConnectionIDFunc = @convention(c) () -> Int32
    private typealias CGSSetConnectionPropertyFunc = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> CGError
    private typealias CGSCurrentCursorSeedFunc = @convention(c) () -> Int32
    private typealias CGCursorIsVisibleFunc = @convention(c) () -> Int32

    private static let cgHandle: UnsafeMutableRawPointer? = dlopen(
        "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics",
        RTLD_LAZY
    )
    private static let mainConnectionFn: CGSMainConnectionIDFunc? = {
        guard let h = cgHandle, let sym = dlsym(h, "CGSMainConnectionID") else { return nil }
        return unsafeBitCast(sym, to: CGSMainConnectionIDFunc.self)
    }()
    private static let setConnectionPropertyFn: CGSSetConnectionPropertyFunc? = {
        guard let h = cgHandle, let sym = dlsym(h, "CGSSetConnectionProperty") else { return nil }
        return unsafeBitCast(sym, to: CGSSetConnectionPropertyFunc.self)
    }()
    private static let currentCursorSeedFn: CGSCurrentCursorSeedFunc? = {
        guard let h = cgHandle, let sym = dlsym(h, "CGSCurrentCursorSeed") else { return nil }
        return unsafeBitCast(sym, to: CGSCurrentCursorSeedFunc.self)
    }()
    private static let cursorIsVisibleFn: CGCursorIsVisibleFunc? = {
        guard let h = cgHandle, let sym = dlsym(h, "CGCursorIsVisible") else { return nil }
        return unsafeBitCast(sym, to: CGCursorIsVisibleFunc.self)
    }()

    public init() {}

    public func configureBackgroundCursorPermission() {
        guard let mainConn = Self.mainConnectionFn,
              let setProp = Self.setConnectionPropertyFn else {
            return
        }
        let cid = mainConn()
        _ = setProp(cid, cid, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
    }

    public func hideCursor() -> CGError {
        CGDisplayHideCursor(CGMainDisplayID())
    }

    public func showCursor() -> CGError {
        CGDisplayShowCursor(CGMainDisplayID())
    }

    public func isCursorVisible() -> Bool {
        if let fn = Self.cursorIsVisibleFn {
            return fn() != 0
        }
        return false
    }

    public func currentCursorSeed() -> Int32? {
        Self.currentCursorSeedFn?()
    }

    public func captureSystemCursorSprite(backingScale: CGFloat, revision: UInt64) -> VisualCursorSprite? {
        guard let sysCursor = NSCursor.currentSystem else { return nil }
        let nsImage = sysCursor.image
        let ptSize = nsImage.size
        guard ptSize.width >= 4, ptSize.height >= 4 else { return nil }

        let scale = max(1.0, min(3.0, backingScale))
        var proposed = NSRect(origin: .zero, size: ptSize)
        let hints: [NSImageRep.HintKey: Any] = [
            .ctm: AffineTransform(scale: scale)
        ]
        if let cg = nsImage.cgImage(forProposedRect: &proposed, context: nil, hints: hints) {
            let rawHot = sysCursor.hotSpot
            let safeHot = CGPoint(
                x: rawHot.x.isFinite ? min(ptSize.width, max(0.0, rawHot.x)) : 0.0,
                y: rawHot.y.isFinite ? min(ptSize.height, max(0.0, rawHot.y)) : 0.0
            )
            return VisualCursorSprite(
                revision: revision,
                cgImage: cg,
                sizePoints: ptSize,
                hotSpotTopLeft: safeHot
            )
        }
        return nil
    }
}

/// Fail-safe, idempotent macOS hardware cursor visibility & live-shape guard.
/// - Enables background cursor control (`SetsCursorInBackground`) without activating our app or stealing focus.
/// - Verifies live `CGCursorIsVisible()` so if WindowServer unhides the hardware cursor (e.g., after typing,
///   clicking, WeType overlays, or switching frontmost apps), it cleanly unwinds its stale balance and re-hides
///   with exact balanced pairing (`hideBalanceCount` never leaks > 1).
/// - Fail-closed: if WindowServer refuses background hiding, immediately unwinds and returns `false` so the engine
///   never displays a double cursor or a misaligned frozen viewport.
/// - NEVER calls `CGAssociateMouseAndMouseCursorPosition(false)`: physical mouse motion & clicks can NEVER lock up.
/// - Uses `CGSCurrentCursorSeed()` (~10 ns integer read) so 120Hz frame ticks allocate ZERO objects unless the
///   system cursor shape actually changed (e.g., arrow -> I-beam -> pointingHand -> resize).
/// - Automatically restores hardware cursor on `deinit`, `NSApplication.willTerminateNotification`, and explicit `restore()`.
public final class SystemCursorGuard {
    private let backend: CursorSystemBackend
    private let visibilityGraceSec: TimeInterval
    private let maxConsecutiveVisibilityFailures: Int

    public private(set) var isHardwareCursorHidden: Bool = false
    public private(set) var hideBalanceCount: Int = 0
    public private(set) var reassertCount: Int = 0

    private var lastHideAssertUptime: TimeInterval = 0
    private var consecutiveVisibilityFailures: Int = 0
    private var hideTemporarilyUnavailableUntil: TimeInterval = 0
    private var lastCursorSeed: Int32 = Int32.min
    private var lastSpriteRefreshUptime: TimeInterval = 0
    private var nextSpriteRevision: UInt64 = 1
    private var cachedSprite: VisualCursorSprite?
    private var terminateObserver: NSObjectProtocol?

    public init(
        backend: CursorSystemBackend = CoreGraphicsCursorBackend(),
        observeTermination: Bool = true,
        visibilityGraceSec: TimeInterval = 0.025,
        maxConsecutiveVisibilityFailures: Int = 3
    ) {
        self.backend = backend
        self.visibilityGraceSec = max(0.0, visibilityGraceSec)
        self.maxConsecutiveVisibilityFailures = max(1, maxConsecutiveVisibilityFailures)
        if observeTermination {
            self.terminateObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.willTerminateNotification,
                object: nil,
                queue: nil
            ) { [weak self] _ in
                self?.restoreHardwareCursorIfNeeded()
            }
        }
    }

    deinit {
        if let obs = terminateObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        restoreHardwareCursorIfNeeded()
    }

    /// Ultra-fast (~20 ns) check whether WindowServer has made the hardware cursor visible again while we expect it hidden.
    public func needsHideReassert(now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        guard isHardwareCursorHidden else { return false }
        guard (now - lastHideAssertUptime) >= visibilityGraceSec else { return false }
        return backend.isCursorVisible()
    }

    /// Idempotently hides or restores the hardware cursor. Safe to call on every frame.
    /// Returns `true` ONLY when the hardware cursor is hidden (or within its brief WindowServer settle window),
    /// and automatically re-asserts with balanced pairing if WindowServer unhides the cursor after typing/app-switch.
    @discardableResult
    public func setHardwareCursorHidden(
        _ shouldHide: Bool,
        now: TimeInterval = ProcessInfo.processInfo.systemUptime
    ) -> Bool {
        if shouldHide {
            if now < hideTemporarilyUnavailableUntil {
                return false
            }

            if isHardwareCursorHidden && hideBalanceCount > 0 {
                if (now - lastHideAssertUptime) < visibilityGraceSec {
                    return true
                }
                if !backend.isCursorVisible() {
                    consecutiveVisibilityFailures = 0
                    return true
                }
                // WindowServer made the hardware cursor visible again (e.g., typing / WeType / app focus switch)!
                consecutiveVisibilityFailures += 1
                if consecutiveVisibilityFailures >= maxConsecutiveVisibilityFailures {
                    // Fail-closed: avoid infinite hide-spam or double-cursor if OS blocks background hiding.
                    unwindHideBalance()
                    isHardwareCursorHidden = false
                    hideTemporarilyUnavailableUntil = now + 2.0
                    return false
                }
            }

            let wasReassert = isHardwareCursorHidden
            // Unwind any stale connection hide count before re-hiding so our hide/show balance NEVER leaks!
            unwindHideBalance()
            backend.configureBackgroundCursorPermission()
            let err = backend.hideCursor()
            guard err == .success else {
                isHardwareCursorHidden = false
                hideTemporarilyUnavailableUntil = now + 1.0
                return false
            }
            hideBalanceCount = 1
            lastHideAssertUptime = now

            if visibilityGraceSec == 0.0 && backend.isCursorVisible() {
                consecutiveVisibilityFailures += 1
                if consecutiveVisibilityFailures >= maxConsecutiveVisibilityFailures {
                    unwindHideBalance()
                    isHardwareCursorHidden = false
                    hideTemporarilyUnavailableUntil = now + 2.0
                    return false
                }
            } else if !backend.isCursorVisible() {
                consecutiveVisibilityFailures = 0
            }

            isHardwareCursorHidden = true
            if wasReassert {
                reassertCount += 1
            }
            return true
        } else {
            restoreHardwareCursorIfNeeded()
            return false
        }
    }

    /// Immediately restores the hardware cursor if currently hidden. Safe to call from any teardown/escape path.
    public func restoreHardwareCursorIfNeeded() {
        unwindHideBalance()
        isHardwareCursorHidden = false
        consecutiveVisibilityFailures = 0
        hideTemporarilyUnavailableUntil = 0
    }

    /// Fast ~10ns check whether the active macOS cursor shape changed since the last sprite fetch.
    public func hasCursorShapeChanged() -> Bool {
        if let seed = backend.currentCursorSeed() {
            return seed != lastCursorSeed
        }
        return (ProcessInfo.processInfo.systemUptime - lastSpriteRefreshUptime) >= 0.06
    }

    /// Returns the current system cursor sprite (refreshing only when `CGSCurrentCursorSeed()` changes,
    /// or every 60ms if the seed symbol is unavailable). Zero allocations on steady-state 120Hz frames!
    public func currentCursorSprite(backingScale: CGFloat) -> VisualCursorSprite {
        if let seed = backend.currentCursorSeed() {
            if seed == lastCursorSeed, let cached = cachedSprite {
                return cached
            }
            lastCursorSeed = seed
            let rev = allocateSpriteRevision()
            let sprite = backend.captureSystemCursorSprite(backingScale: backingScale, revision: rev)
                ?? Self.makeFallbackArrowSprite(backingScale: backingScale, revision: rev)
            cachedSprite = sprite
            return sprite
        }

        let now = ProcessInfo.processInfo.systemUptime
        if let cached = cachedSprite, (now - lastSpriteRefreshUptime) < 0.06 {
            return cached
        }
        lastSpriteRefreshUptime = now
        let rev = allocateSpriteRevision()
        let sprite = backend.captureSystemCursorSprite(backingScale: backingScale, revision: rev)
            ?? Self.makeFallbackArrowSprite(backingScale: backingScale, revision: rev)
        cachedSprite = sprite
        return sprite
    }

    /// Invalidates cached cursor sprite (e.g., when backing scale changes across monitors).
    public func invalidateCachedSprite() {
        lastCursorSeed = Int32.min
        lastSpriteRefreshUptime = 0
        cachedSprite = nil
    }

    // MARK: - Private Helpers

    private func unwindHideBalance() {
        while hideBalanceCount > 0 {
            _ = backend.showCursor()
            hideBalanceCount -= 1
        }
    }

    private func allocateSpriteRevision() -> UInt64 {
        let rev = nextSpriteRevision
        nextSpriteRevision &+= 1
        if nextSpriteRevision == 0 { nextSpriteRevision = 1 }
        return rev
    }

    /// High-contrast crisp macOS-style vector pointer fallback in case `NSCursor.currentSystem` is ever nil.
    public static func makeFallbackArrowSprite(backingScale: CGFloat = 2.0, revision: UInt64 = 1) -> VisualCursorSprite {
        let scale = max(1.0, min(3.0, backingScale))
        let ptW: CGFloat = 24
        let ptH: CGFloat = 28
        let pxW = Int((ptW * scale).rounded())
        let pxH = Int((ptH * scale).rounded())
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        let ctx = CGContext(
            data: nil,
            width: pxW,
            height: pxH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.scaleBy(x: scale, y: scale)
        // Flip into top-left origin for intuitive arrow polygon drawing
        ctx.translateBy(x: 0, y: ptH)
        ctx.scaleBy(x: 1, y: -1)

        let path = CGMutablePath()
        path.move(to: CGPoint(x: 4.0, y: 3.0))
        path.addLine(to: CGPoint(x: 4.0, y: 20.5))
        path.addLine(to: CGPoint(x: 8.6, y: 16.4))
        path.addLine(to: CGPoint(x: 11.8, y: 23.2))
        path.addLine(to: CGPoint(x: 14.3, y: 22.0))
        path.addLine(to: CGPoint(x: 11.2, y: 15.3))
        path.addLine(to: CGPoint(x: 16.8, y: 15.3))
        path.closeSubpath()

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 1.5), blur: 2.5, color: CGColor(gray: 0, alpha: 0.45))
        ctx.addPath(path)
        ctx.setLineWidth(2.2)
        ctx.setLineJoin(.round)
        ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.98))
        ctx.strokePath()
        ctx.restoreGState()

        ctx.addPath(path)
        ctx.setFillColor(CGColor(red: 0.06, green: 0.07, blue: 0.09, alpha: 1.0))
        ctx.fillPath()

        let img = ctx.makeImage()!
        return VisualCursorSprite(
            revision: revision,
            cgImage: img,
            sizePoints: CGSize(width: ptW, height: ptH),
            hotSpotTopLeft: CGPoint(x: 4.0, y: 3.0)
        )
    }
}
