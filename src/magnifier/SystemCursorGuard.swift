import Cocoa
import CoreGraphics
import Darwin

/// Snapshot of the active macOS system cursor sprite & top-left hotspot for 1:1 visual replication
/// inside the magnified viewport.
public struct VisualCursorSprite {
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
}

/// Fail-safe, idempotent macOS hardware cursor visibility & live-shape guard.
/// - Enables background cursor control (`SetsCursorInBackground`) without activating our app or stealing focus.
/// - Strictly pairs `CGDisplayHideCursor` / `CGDisplayShowCursor` via an exact boolean state so hide count never leaks.
/// - NEVER calls `CGAssociateMouseAndMouseCursorPosition(false)`: physical mouse motion & clicks can NEVER lock up.
/// - Uses `CGSCurrentCursorSeed()` (~10 ns integer read) so 120Hz frame ticks allocate ZERO objects unless the
///   system cursor shape actually changed (e.g., arrow -> I-beam -> pointingHand -> resize).
/// - Automatically restores hardware cursor on `deinit`, `NSApplication.willTerminateNotification`, and explicit `restore()`.
public final class SystemCursorGuard {
    private typealias CGSMainConnectionIDFunc = @convention(c) () -> Int32
    private typealias CGSSetConnectionPropertyFunc = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> CGError
    private typealias CGSCurrentCursorSeedFunc = @convention(c) () -> Int32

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

    public private(set) var isHardwareCursorHidden: Bool = false
    private var backgroundPropertyConfigured: Bool = false
    private var lastCursorSeed: Int32 = Int32.min
    private var lastSpriteRefreshUptime: TimeInterval = 0
    private var cachedSprite: VisualCursorSprite?
    private var terminateObserver: NSObjectProtocol?

    public init() {
        self.terminateObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.restoreHardwareCursorIfNeeded()
        }
    }

    deinit {
        if let obs = terminateObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        restoreHardwareCursorIfNeeded()
    }

    /// Idempotently hides or restores the hardware cursor. Safe to call on every frame.
    /// Returns `true` if the hardware cursor is currently hidden (so the lens should draw the visual cursor).
    @discardableResult
    public func setHardwareCursorHidden(_ shouldHide: Bool) -> Bool {
        if shouldHide {
            guard !isHardwareCursorHidden else { return true }
            configureBackgroundCursorPermissionIfNeeded()
            let err = CGDisplayHideCursor(CGMainDisplayID())
            if err == .success {
                isHardwareCursorHidden = true
                return true
            }
            return false
        } else {
            restoreHardwareCursorIfNeeded()
            return false
        }
    }

    /// Immediately restores the hardware cursor if currently hidden. Safe to call from any teardown/escape path.
    public func restoreHardwareCursorIfNeeded() {
        guard isHardwareCursorHidden else { return }
        isHardwareCursorHidden = false
        _ = CGDisplayShowCursor(CGMainDisplayID())
    }

    /// Fast ~10ns check whether the active macOS cursor shape changed since the last sprite fetch.
    public func hasCursorShapeChanged() -> Bool {
        if let seedFn = Self.currentCursorSeedFn {
            return seedFn() != lastCursorSeed
        }
        return (ProcessInfo.processInfo.systemUptime - lastSpriteRefreshUptime) >= 0.06
    }

    /// Returns the current system cursor sprite (refreshing only when `CGSCurrentCursorSeed()` changes,
    /// or every 60ms if the seed symbol is unavailable). Zero allocations on steady-state 120Hz frames!
    public func currentCursorSprite(backingScale: CGFloat) -> VisualCursorSprite {
        if let seedFn = Self.currentCursorSeedFn {
            let seed = seedFn()
            if seed == lastCursorSeed, let cached = cachedSprite {
                return cached
            }
            lastCursorSeed = seed
            let sprite = Self.captureSystemCursorSprite(backingScale: backingScale) ?? Self.makeFallbackArrowSprite(backingScale: backingScale)
            cachedSprite = sprite
            return sprite
        }

        let now = ProcessInfo.processInfo.systemUptime
        if let cached = cachedSprite, (now - lastSpriteRefreshUptime) < 0.06 {
            return cached
        }
        lastSpriteRefreshUptime = now
        let sprite = Self.captureSystemCursorSprite(backingScale: backingScale) ?? Self.makeFallbackArrowSprite(backingScale: backingScale)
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

    private func configureBackgroundCursorPermissionIfNeeded() {
        guard !backgroundPropertyConfigured else { return }
        backgroundPropertyConfigured = true
        guard let mainConn = Self.mainConnectionFn,
              let setProp = Self.setConnectionPropertyFn else {
            return
        }
        let cid = mainConn()
        _ = setProp(cid, cid, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
    }

    private static func captureSystemCursorSprite(backingScale: CGFloat) -> VisualCursorSprite? {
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
            return VisualCursorSprite(
                cgImage: cg,
                sizePoints: ptSize,
                hotSpotTopLeft: sysCursor.hotSpot
            )
        }
        return nil
    }

    /// High-contrast crisp macOS-style vector pointer fallback in case `NSCursor.currentSystem` is ever nil.
    public static func makeFallbackArrowSprite(backingScale: CGFloat = 2.0) -> VisualCursorSprite {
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
            cgImage: img,
            sizePoints: CGSize(width: ptW, height: ptH),
            hotSpotTopLeft: CGPoint(x: 4.0, y: 3.0)
        )
    }
}
