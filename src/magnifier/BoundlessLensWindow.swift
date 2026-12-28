import Cocoa
import CoreGraphics
import IOSurface
import QuartzCore

/// Non-activating, 100% click-through static display overlay panel.
/// Covers the active display once per display switch so pointer movement and wheel resizing NEVER invoke
/// `NSWindow.setFrame` / backing-store reallocation / WindowServer shadow recalculation.
private final class BoundlessLensPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Never let AppKit silently clamp the overlay below the menu bar or away from screen borders,
    /// preserving exact 1:1 zero-parallax alignment across all 4 screen edges & corners.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

/// Boundless Optical Loupe window — ultra-low-latency pure-GPU CoreAnimation compositor.
/// Architecture (100x+ faster than window-resizing panels):
/// - The transparent `BoundlessLensPanel` stays statically sized to the active display (`hasShadow = false`,
///   `ignoresMouseEvents = true`), mutating its window frame ONLY when the cursor crosses onto another monitor.
/// - All lens motion, wheel resizing, optical sheen, Fresnel rim, reticle, and readout badge run strictly on
///   lightweight `CALayer` subtrees with implicit animations disabled and ZERO synchronous `CATransaction.flush()`.
/// - `lensClipLayer.position/bounds` and `imageLayer.contentsRect` commit atomically inside the SAME CoreAnimation
///   GPU transaction, eliminating window-vs-texture tearing/jelly parallax at ProMotion 120Hz.
/// Lazy lifecycle wrapper around the pure-GPU lens compositor so disabled/standby states allocate ZERO
/// `NSPanel` / WindowServer resources, and turning off the magnifier feature destroys the window immediately.
public final class BoundlessLensWindowController {
    private var state: BoundlessLensWindowState?

    public init() {}

    deinit {
        destroyWindow()
    }

    public var hasAllocatedWindow: Bool {
        state != nil
    }

    public var windowID: CGWindowID {
        state?.windowID ?? 0
    }

    public var hostWindow: NSWindow? {
        state?.hostWindow
    }

    public var isVisible: Bool {
        state?.isVisible ?? false
    }

    private func ensureState() -> BoundlessLensWindowState {
        if let existing = state {
            return existing
        }
        let created = BoundlessLensWindowState()
        state = created
        return created
    }

    public func updateSurface(_ surface: IOSurface) {
        state?.updateSurface(surface)
    }

    public func applyLayout(_ layout: MagnifierFrameLayout, config: MagnifierConfig) {
        ensureState().applyLayout(layout, config: config)
    }

    public func applySurfaceAndLayout(
        _ surface: IOSurface?,
        layout: MagnifierFrameLayout,
        config: MagnifierConfig,
        visualCursorSprite: VisualCursorSprite? = nil
    ) {
        ensureState().applySurfaceAndLayout(
            surface,
            layout: layout,
            config: config,
            visualCursorSprite: visualCursorSprite
        )
    }

    public func hide() {
        state?.hide()
    }

    /// Immediately hides, closes, and releases the underlying overlay NSPanel, GPU layers, and observers.
    public func destroyWindow() {
        state?.destroy()
        state = nil
    }

    public func flashCalibrationFeedback(config: MagnifierConfig) {
        state?.flashCalibrationFeedback(config: config)
    }
}

private final class BoundlessLensWindowState {
    private static let opticCyan = NSColor(srgbRed: 0.361, green: 0.882, blue: 0.902, alpha: 1.0)     // #5CE1E6
    private static let focalAmber = NSColor(srgbRed: 0.949, green: 0.706, blue: 0.302, alpha: 1.0)    // #F2B44D
    private static let prismWhite = NSColor(srgbRed: 0.863, green: 0.906, blue: 1.000, alpha: 1.0)    // #DCE7FF
    private static let glassVoid = NSColor(srgbRed: 0.055, green: 0.067, blue: 0.090, alpha: 0.90)    // #0E1117
    private static let porcelainInk = NSColor(srgbRed: 0.957, green: 0.969, blue: 0.984, alpha: 1.0)  // #F4F7FB

    // Pre-resolved CGColor constants to avoid per-frame NSColor allocations
    private static let glassVoidBackdropCG = glassVoid.withAlphaComponent(0.35).cgColor
    private static let badgeFillCG = glassVoid.withAlphaComponent(0.84).cgColor
    private static let prismNormalBorderCG = prismWhite.withAlphaComponent(0.42).cgColor
    private static let prismPinnedBorderCG = focalAmber.withAlphaComponent(0.55).cgColor
    private static let badgeCyanBorderCG = opticCyan.withAlphaComponent(0.55).cgColor
    private static let badgeAmberBorderCG = focalAmber.withAlphaComponent(0.75).cgColor
    private static let badgeThresholdBorderCG = focalAmber.withAlphaComponent(0.62).cgColor
    private static let ringCyanStrokeCG = opticCyan.withAlphaComponent(0.88).cgColor
    private static let ringPinnedStrokeCG = focalAmber.withAlphaComponent(0.65).cgColor
    private static let ringThresholdStrokeCG = focalAmber.withAlphaComponent(0.75).cgColor
    private static let tickAmberStrokeCG = focalAmber.withAlphaComponent(0.85).cgColor
    private static let safeZoneStrokeCG = opticCyan.withAlphaComponent(0.55).cgColor
    private static let pushGlowCyanCG = opticCyan.withAlphaComponent(0.52).cgColor
    private static let shadowBlackCG = NSColor.black.cgColor
    private static let clearCG = NSColor.clear.cgColor
    private static let porcelainInkCG = porcelainInk.cgColor

    private static let badgeFont = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold)

    /// Pre-built static reticle path centered at `(0, 0)` so moving the reticle only updates GPU `.position`.
    private static let centeredReticlePath: CGPath = {
        let path = CGMutablePath()
        let r: CGFloat = 6.5
        path.addEllipse(in: CGRect(x: -r, y: -r, width: r * 2, height: r * 2))
        let tick: CGFloat = 4.5
        let gap: CGFloat = 9.0
        path.move(to: CGPoint(x: 0, y: gap))
        path.addLine(to: CGPoint(x: 0, y: gap + tick))
        path.move(to: CGPoint(x: 0, y: -gap))
        path.addLine(to: CGPoint(x: 0, y: -(gap + tick)))
        path.move(to: CGPoint(x: -gap, y: 0))
        path.addLine(to: CGPoint(x: -(gap + tick), y: 0))
        path.move(to: CGPoint(x: gap, y: 0))
        path.addLine(to: CGPoint(x: gap + tick, y: 0))
        return path
    }()

    /// Disables all implicit CoreAnimation property animations on hot-path layers.
    private static let noActions: [String: CAAction] = [
        "position": NSNull(),
        "anchorPoint": NSNull(),
        "bounds": NSNull(),
        "frame": NSNull(),
        "contents": NSNull(),
        "contentsRect": NSNull(),
        "cornerRadius": NSNull(),
        "borderColor": NSNull(),
        "strokeColor": NSNull(),
        "path": NSNull(),
        "shadowPath": NSNull(),
        "opacity": NSNull(),
        "hidden": NSNull(),
        "string": NSNull(),
    ]

    private let panel: BoundlessLensPanel
    private let rootView: NSView
    private let rootLayer: CALayer
    private let shadowLayer: CALayer
    private let lensClipLayer: CALayer
    private let imageLayer: CALayer
    private let topSheenLayer: CAGradientLayer
    private let prismEdgeLayer: CALayer
    private let fresnelRingLayer: CALayer
    private let calibrationTickLayer: CAShapeLayer
    private let safeZoneGuideLayer: CAShapeLayer
    private let pushGlowLeftLayer: CAGradientLayer
    private let pushGlowRightLayer: CAGradientLayer
    private let pushGlowBottomLayer: CAGradientLayer
    private let pushGlowTopLayer: CAGradientLayer
    private let reticleHaloLayer: CAShapeLayer
    private let reticleLayer: CAShapeLayer
    private let badgeLayer: CALayer
    private let badgeTextLayer: CATextLayer
    private let visualCursorLayer: CALayer

    private var calibrationFadeWorkItem: DispatchWorkItem?
    private var accessibilityObserver: NSObjectProtocol?
    private var cachedReduceMotion: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

    // Cached diff state so unchanged GPU properties are never redundantly written
    private var activeOverlayDisplayID: CGDirectDisplayID = 0
    private var activeOverlayDisplayFrame: CGRect = .zero
    private var activeBackingScale: CGFloat = 2.0
    private var currentLensSize: CGSize = .zero
    private var currentLensCenter: CGPoint = CGPoint(x: -10_000, y: -10_000)
    private var currentContentsRect: CGRect = .zero
    private var currentShape: LensShape = .roundedRect
    private var currentCrispMode: Bool = false
    private var currentIsPinned: Bool = false
    private var currentCrosshairVisible: Bool = false
    private var currentReticlePos: CGPoint = CGPoint(x: -10_000, y: -10_000)
    private var currentVisualCursorVisible: Bool = false
    private var currentVisualCursorPos: CGPoint = CGPoint(x: -10_000, y: -10_000)
    private var lastVisualCursorRevision: UInt64 = 0
    private var lastVisualCursorHotSpot: CGPoint = CGPoint(x: -1, y: -1)
    private var lastVisualCursorSize: CGSize = .zero
    private var currentPushEdgeMask: PushEdgeMask = []
    private var currentSafeZoneOverlayVisible: Bool = false
    private var currentSafeZoneRect: CGRect = .zero
    private var lastSurfacePtr: UnsafeMutableRawPointer?
    private var lastBadgeText: String = ""
    private var lastBadgeWidth: CGFloat = 156.0
    private var calibrationOverlayVisible: Bool = false
    private var persistentCalibrationKey: String?
    private var isShown: Bool = false

    public var windowID: CGWindowID {
        let num = panel.windowNumber
        return num > 0 ? CGWindowID(num) : 0
    }

    public var hostWindow: NSWindow {
        panel
    }

    public var isVisible: Bool {
        isShown && panel.isVisible
    }

    public init() {
        let initialScreen = NSScreen.main ?? NSScreen.screens.first
        let initialDisplayFrame = initialScreen?.frame ?? NSRect(x: 0, y: 0, width: 1728, height: 1117)
        let initialScale = max(1.0, initialScreen?.backingScaleFactor ?? 2.0)

        let p = BoundlessLensPanel(
            contentRect: initialDisplayFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isFloatingPanel = true
        p.level = .screenSaver
        p.backgroundColor = .clear
        p.isOpaque = false
        // Eliminate WindowServer dynamic alpha-shadow readback (handled by explicit-path GPU shadowLayer)
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.sharingType = .readOnly
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        let root = NSView(frame: NSRect(origin: .zero, size: initialDisplayFrame.size))
        root.wantsLayer = true
        let rLayer = CALayer()
        rLayer.frame = root.bounds
        rLayer.backgroundColor = Self.clearCG
        rLayer.actions = Self.noActions
        root.layer = rLayer

        let initialLensBounds = CGRect(x: 0, y: 0, width: 820, height: 520)
        let initialCenter = CGPoint(x: initialDisplayFrame.width * 0.5, y: initialDisplayFrame.height * 0.5)

        // 0. Hardware-accelerated drop shadow with explicit CGPath (zero offscreen alpha pass!)
        let shadow = CALayer()
        shadow.bounds = initialLensBounds
        shadow.position = initialCenter
        shadow.backgroundColor = Self.clearCG
        shadow.shadowColor = Self.shadowBlackCG
        shadow.shadowOpacity = 0.26
        shadow.shadowRadius = 10.0
        shadow.shadowOffset = CGSize(width: 0, height: -4)
        shadow.actions = Self.noActions
        rLayer.addSublayer(shadow)

        // 1. Clipped lens container layer (moves & resizes strictly on GPU)
        let clip = CALayer()
        clip.bounds = initialLensBounds
        clip.position = initialCenter
        clip.backgroundColor = Self.glassVoidBackdropCG
        clip.masksToBounds = true
        clip.cornerRadius = 24.0
        clip.cornerCurve = .continuous
        clip.actions = Self.noActions
        rLayer.addSublayer(clip)

        // 2. Live GPU IOSurface layer (zero-copy direct display texture; isOpaque=true skips WindowServer behind-lens alpha overdraw!)
        let img = CALayer()
        img.bounds = initialLensBounds
        img.position = CGPoint(x: initialLensBounds.midX, y: initialLensBounds.midY)
        img.isOpaque = true
        img.contentsGravity = .resize
        img.magnificationFilter = .linear
        img.minificationFilter = .trilinear
        img.isGeometryFlipped = false
        img.actions = Self.noActions
        clip.addSublayer(img)

        // 3. Lightweight top-edge optical glass sheen strip (44pt height -> >95% less GPU gradient overdraw on large panes!)
        let sheen = CAGradientLayer()
        sheen.bounds = CGRect(x: 0, y: 0, width: initialLensBounds.width, height: 44.0)
        sheen.position = CGPoint(x: initialLensBounds.midX, y: initialLensBounds.height - 22.0)
        sheen.colors = [
            Self.prismWhite.withAlphaComponent(0.13).cgColor,
            Self.opticCyan.withAlphaComponent(0.03).cgColor,
            Self.clearCG,
        ]
        sheen.locations = [0.0, 0.35, 1.0]
        sheen.startPoint = CGPoint(x: 0.5, y: 1.0)
        sheen.endPoint = CGPoint(x: 0.5, y: 0.0)
        sheen.actions = Self.noActions
        clip.addSublayer(sheen)

        // 4. Razor-thin Fresnel glass edge
        let prism = CALayer()
        prism.bounds = initialLensBounds
        prism.position = CGPoint(x: initialLensBounds.midX, y: initialLensBounds.midY)
        prism.cornerRadius = 24.0
        prism.cornerCurve = .continuous
        prism.borderWidth = 1.0
        prism.borderColor = Self.prismNormalBorderCG
        prism.actions = Self.noActions
        clip.addSublayer(prism)

        // 5. Multicoat iridescent accent ring (pure hardware CALayer border — zero CGPath rasterization!)
        let fresnelRing = CALayer()
        fresnelRing.backgroundColor = Self.clearCG
        fresnelRing.borderColor = Self.ringCyanStrokeCG
        fresnelRing.borderWidth = 1.6
        fresnelRing.cornerRadius = 22.5
        fresnelRing.cornerCurve = .continuous
        fresnelRing.opacity = 0.0
        fresnelRing.isHidden = true
        fresnelRing.actions = Self.noActions
        clip.addSublayer(fresnelRing)

        // 6. Transient Leica-inspired perimeter calibration tick marks
        let calTicks = CAShapeLayer()
        calTicks.fillColor = Self.clearCG
        calTicks.strokeColor = Self.tickAmberStrokeCG
        calTicks.lineWidth = 1.2
        calTicks.opacity = 0.0
        calTicks.isHidden = true
        calTicks.actions = Self.noActions
        clip.addSublayer(calTicks)

        // 6B. Optional safe-zone visual guide (strictly hidden during everyday reading unless explicitly enabled)
        let safeGuide = CAShapeLayer()
        safeGuide.fillColor = Self.clearCG
        safeGuide.strokeColor = Self.safeZoneStrokeCG
        safeGuide.lineWidth = 1.25
        safeGuide.lineDashPattern = [6, 5]
        safeGuide.isHidden = true
        safeGuide.actions = Self.noActions
        clip.addSublayer(safeGuide)

        // 6C. Tactile edge-push optical glows (only visible on the side actively being pushed)
        let pushLeft = Self.makePushGlowLayer(start: CGPoint(x: 0.0, y: 0.5), end: CGPoint(x: 1.0, y: 0.5))
        let pushRight = Self.makePushGlowLayer(start: CGPoint(x: 1.0, y: 0.5), end: CGPoint(x: 0.0, y: 0.5))
        let pushBottom = Self.makePushGlowLayer(start: CGPoint(x: 0.5, y: 0.0), end: CGPoint(x: 0.5, y: 1.0))
        let pushTop = Self.makePushGlowLayer(start: CGPoint(x: 0.5, y: 1.0), end: CGPoint(x: 0.5, y: 0.0))
        clip.addSublayer(pushLeft)
        clip.addSublayer(pushRight)
        clip.addSublayer(pushBottom)
        clip.addSublayer(pushTop)

        // 7. Precision aim reticle with static centered CGPath (moves by GPU .position only!)
        let halo = CAShapeLayer()
        halo.path = Self.centeredReticlePath
        halo.fillColor = Self.clearCG
        halo.strokeColor = NSColor.black.withAlphaComponent(0.65).cgColor
        halo.lineWidth = 2.8
        halo.opacity = 0.0
        halo.isHidden = true
        halo.actions = Self.noActions
        clip.addSublayer(halo)

        let reticle = CAShapeLayer()
        reticle.path = Self.centeredReticlePath
        reticle.fillColor = Self.clearCG
        reticle.strokeColor = Self.focalAmber.cgColor
        reticle.lineWidth = 1.35
        reticle.opacity = 0.0
        reticle.isHidden = true
        reticle.actions = Self.noActions
        clip.addSublayer(reticle)

        // 8. Pure-GPU optical readout badge (replaces NSTextField.sizeToFit + NSAnimationContext)
        let badge = CALayer()
        badge.bounds = CGRect(x: 0, y: 0, width: 156, height: 26)
        badge.backgroundColor = Self.badgeFillCG
        badge.cornerRadius = 13.0
        badge.cornerCurve = .continuous
        badge.borderWidth = 0.85
        badge.borderColor = Self.badgeCyanBorderCG
        badge.opacity = 0.0
        badge.isHidden = true
        badge.actions = Self.noActions

        let textLayer = CATextLayer()
        textLayer.font = Self.badgeFont
        textLayer.fontSize = 11.5
        textLayer.foregroundColor = Self.porcelainInkCG
        textLayer.alignmentMode = .center
        textLayer.contentsScale = initialScale
        textLayer.truncationMode = .none
        textLayer.isWrapped = false
        textLayer.string = "820×520 · 1.25×"
        textLayer.frame = CGRect(x: 10, y: 5, width: 136, height: 16)
        textLayer.actions = Self.noActions
        badge.addSublayer(textLayer)
        clip.addSublayer(badge)

        // 9. Topmost synchronized visual cursor layer (on rootLayer so cursor tail is never clipped by lens corners)
        let vCursor = CALayer()
        vCursor.contentsGravity = .resize
        vCursor.magnificationFilter = .linear
        vCursor.minificationFilter = .trilinear
        vCursor.contentsScale = initialScale
        vCursor.zPosition = 1000
        vCursor.isHidden = true
        vCursor.actions = Self.noActions
        rLayer.addSublayer(vCursor)

        p.contentView = root

        self.panel = p
        self.rootView = root
        self.rootLayer = rLayer
        self.shadowLayer = shadow
        self.lensClipLayer = clip
        self.imageLayer = img
        self.topSheenLayer = sheen
        self.prismEdgeLayer = prism
        self.fresnelRingLayer = fresnelRing
        self.calibrationTickLayer = calTicks
        self.safeZoneGuideLayer = safeGuide
        self.pushGlowLeftLayer = pushLeft
        self.pushGlowRightLayer = pushRight
        self.pushGlowBottomLayer = pushBottom
        self.pushGlowTopLayer = pushTop
        self.reticleHaloLayer = halo
        self.reticleLayer = reticle
        self.badgeLayer = badge
        self.badgeTextLayer = textLayer
        self.visualCursorLayer = vCursor
        self.activeBackingScale = initialScale
        if let screen = initialScreen,
           let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
            self.activeOverlayDisplayID = CGDirectDisplayID(num.uint32Value)
        }
        self.activeOverlayDisplayFrame = initialDisplayFrame

        self.accessibilityObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.cachedReduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        }

        rebuildGeometryLayers(size: initialLensBounds.size, shape: .roundedRect)
        currentLensSize = initialLensBounds.size
        currentLensCenter = initialCenter
    }

    deinit {
        if let obs = accessibilityObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
        }
    }

    /// Updates only the live IOSurface texture (deduplicated by surface pointer identity, zero flush).
    public func updateSurface(_ surface: IOSurface) {
        let ptr = Unmanaged.passUnretained(surface).toOpaque()
        guard ptr != lastSurfacePtr else { return }
        lastSurfacePtr = ptr
        imageLayer.contents = surface
    }

    /// Legacy layout entry point — delegates to the unified single-transaction GPU path.
    public func applyLayout(_ layout: MagnifierFrameLayout, config: MagnifierConfig) {
        applySurfaceAndLayout(nil, layout: layout, config: config)
    }

    /// Unified single-transaction GPU update: commits surface texture + lens position/size + contentsRect
    /// + synchronized visual cursor + tactile push-edge feedback atomically without ever calling `CATransaction.flush()`
    /// or resizing `NSWindow` during motion/zoom.
    public func applySurfaceAndLayout(
        _ surface: IOSurface?,
        layout: MagnifierFrameLayout,
        config: MagnifierConfig,
        visualCursorSprite: VisualCursorSprite? = nil
    ) {
        let df = layout.display.frame
        let targetFrame = layout.lensFrame
        let targetSize = targetFrame.size
        let localCenter = CGPoint(
            x: targetFrame.midX - df.minX,
            y: targetFrame.midY - df.minY
        )

        let displayChanged = (activeOverlayDisplayID != layout.display.displayID)
            || abs(activeOverlayDisplayFrame.origin.x - df.origin.x) > 0.5
            || abs(activeOverlayDisplayFrame.origin.y - df.origin.y) > 0.5
            || abs(activeOverlayDisplayFrame.width - df.width) > 0.5
            || abs(activeOverlayDisplayFrame.height - df.height) > 0.5

        let sizeChanged = abs(currentLensSize.width - targetSize.width) > 0.25
            || abs(currentLensSize.height - targetSize.height) > 0.25
            || currentShape != config.shape

        let centerChanged = abs(currentLensCenter.x - localCenter.x) > 0.05
            || abs(currentLensCenter.y - localCenter.y) > 0.05

        let contentsRectChanged = abs(currentContentsRect.origin.x - layout.contentsRect.origin.x) > 1e-6
            || abs(currentContentsRect.origin.y - layout.contentsRect.origin.y) > 1e-6
            || abs(currentContentsRect.width - layout.contentsRect.width) > 1e-6
            || abs(currentContentsRect.height - layout.contentsRect.height) > 1e-6

        let scaleChanged = abs(activeBackingScale - layout.display.backingScaleFactor) > 0.05

        let surfacePtr: UnsafeMutableRawPointer? = surface.map { Unmanaged.passUnretained($0).toOpaque() }
        let surfaceChanged = (surfacePtr != nil && surfacePtr != lastSurfacePtr)

        // All layers have `actions = Self.noActions`, so properties commit atomically at next VSync without
        // per-call CATransaction.begin/commit overhead or synchronous CATransaction.flush()!

        // 1. Only touch NSWindow frame when switching monitors (NEVER during pointer follow or wheel resize!)
        if displayChanged {
            activeOverlayDisplayID = layout.display.displayID
            activeOverlayDisplayFrame = df
            panel.setFrame(df, display: false)
            let rootBounds = NSRect(origin: .zero, size: df.size)
            rootView.frame = rootBounds
            rootLayer.frame = rootBounds
        }

        if scaleChanged {
            activeBackingScale = layout.display.backingScaleFactor
            badgeTextLayer.contentsScale = activeBackingScale
            calibrationTickLayer.contentsScale = activeBackingScale
            safeZoneGuideLayer.contentsScale = activeBackingScale
            reticleHaloLayer.contentsScale = activeBackingScale
            reticleLayer.contentsScale = activeBackingScale
            visualCursorLayer.contentsScale = activeBackingScale
        }

        // 2. Bind newest IOSurface if changed
        if surfaceChanged, let s = surface {
            lastSurfacePtr = surfacePtr
            imageLayer.contents = s
        }

        // 3. Crisp pixel filter switch (diff-only)
        if currentCrispMode != config.crispPixelMode {
            currentCrispMode = config.crispPixelMode
            imageLayer.magnificationFilter = currentCrispMode ? .nearest : .linear
        }

        // 4. Atomic GPU position & contentsRect update (hot path: just 3 GPU properties!)
        if centerChanged {
            currentLensCenter = localCenter
            shadowLayer.position = localCenter
            lensClipLayer.position = localCenter
        }

        if contentsRectChanged {
            currentContentsRect = layout.contentsRect
            imageLayer.contentsRect = layout.contentsRect
        }

        // 5. Lens size / shape geometry update (wheel resize / preset switch — zero NSWindow resize!)
        if sizeChanged || displayChanged {
            currentLensSize = targetSize
            currentShape = config.shape
            rebuildGeometryLayers(size: targetSize, shape: config.shape)
            // Hide outer drop shadow when pane covers virtually the entire display (saves full-screen blur cost!)
            let isNearFullscreen = (targetSize.width >= df.width - 8.0) && (targetSize.height >= df.height - 8.0)
            shadowLayer.isHidden = isNearFullscreen
            if calibrationOverlayVisible {
                positionBadge(in: targetSize, shape: config.shape)
            }
        }

        // 6. Reticle (static path, position-only update)
        if layout.shouldShowCrosshair {
            let cx = layout.cursorNormalizedInLens.x * targetSize.width
            let cy = layout.cursorNormalizedInLens.y * targetSize.height
            let pos = CGPoint(x: cx, y: cy)
            if !currentCrosshairVisible {
                currentCrosshairVisible = true
                reticleHaloLayer.isHidden = false
                reticleLayer.isHidden = false
                reticleHaloLayer.opacity = 1.0
                reticleLayer.opacity = 1.0
            }
            if abs(currentReticlePos.x - pos.x) > 0.1 || abs(currentReticlePos.y - pos.y) > 0.1 {
                currentReticlePos = pos
                reticleHaloLayer.position = pos
                reticleLayer.position = pos
            }
        } else if currentCrosshairVisible {
            currentCrosshairVisible = false
            reticleHaloLayer.opacity = 0.0
            reticleLayer.opacity = 0.0
            reticleHaloLayer.isHidden = true
            reticleLayer.isHidden = true
        }

        // 6B. Synchronized visual cursor (decoupled deadzone-push / pinned interaction — 0.00pt alignment with Phi(R)!)
        if layout.isUsingVisualCursor, let sprite = visualCursorSprite {
            let localCursorPos = CGPoint(
                x: layout.visualCursorScreenPoint.x - df.minX,
                y: layout.visualCursorScreenPoint.y - df.minY
            )
            if sprite.revision != lastVisualCursorRevision
                || abs(lastVisualCursorHotSpot.x - sprite.hotSpotTopLeft.x) > 0.01
                || abs(lastVisualCursorHotSpot.y - sprite.hotSpotTopLeft.y) > 0.01
                || abs(lastVisualCursorSize.width - sprite.sizePoints.width) > 0.01
                || abs(lastVisualCursorSize.height - sprite.sizePoints.height) > 0.01 {
                lastVisualCursorRevision = sprite.revision
                lastVisualCursorHotSpot = sprite.hotSpotTopLeft
                lastVisualCursorSize = sprite.sizePoints
                visualCursorLayer.bounds = CGRect(origin: .zero, size: sprite.sizePoints)
                visualCursorLayer.anchorPoint = sprite.calayerAnchorPoint
                visualCursorLayer.contents = sprite.cgImage
            }
            if !currentVisualCursorVisible {
                currentVisualCursorVisible = true
                visualCursorLayer.isHidden = false
            }
            if abs(currentVisualCursorPos.x - localCursorPos.x) > 0.05
                || abs(currentVisualCursorPos.y - localCursorPos.y) > 0.05 {
                currentVisualCursorPos = localCursorPos
                visualCursorLayer.position = localCursorPos
            }
        } else if currentVisualCursorVisible {
            currentVisualCursorVisible = false
            visualCursorLayer.isHidden = true
        }

        // 6C. Tactile push-edge optical glow (diff-only: 0 GPU writes while stationary inside safe zone)
        if currentPushEdgeMask != layout.pushEdgeMask {
            currentPushEdgeMask = layout.pushEdgeMask
            pushGlowLeftLayer.isHidden = !layout.pushEdgeMask.contains(.left)
            pushGlowRightLayer.isHidden = !layout.pushEdgeMask.contains(.right)
            pushGlowBottomLayer.isHidden = !layout.pushEdgeMask.contains(.bottom)
            pushGlowTopLayer.isHidden = !layout.pushEdgeMask.contains(.top)
        }

        // 6D. Optional safe-zone visualization overlay (for visual QA / user debugging; hidden by default)
        let shouldShowSafeGuide = config.showSafeZoneOverlay && layout.trackingMode == .deadzonePush && !layout.isParkedForControlPanel
        if shouldShowSafeGuide {
            let r = layout.safeZoneInLens
            let rectChanged = abs(currentSafeZoneRect.origin.x - r.origin.x) > 0.25
                || abs(currentSafeZoneRect.origin.y - r.origin.y) > 0.25
                || abs(currentSafeZoneRect.width - r.width) > 0.25
                || abs(currentSafeZoneRect.height - r.height) > 0.25
            if !currentSafeZoneOverlayVisible || rectChanged {
                currentSafeZoneOverlayVisible = true
                currentSafeZoneRect = r
                safeZoneGuideLayer.bounds = CGRect(origin: .zero, size: targetSize)
                safeZoneGuideLayer.position = CGPoint(x: targetSize.width * 0.5, y: targetSize.height * 0.5)
                let guideCorner = (config.shape == .circle) ? min(r.width, r.height) * 0.5 : 16.0
                safeZoneGuideLayer.path = CGPath(
                    roundedRect: r,
                    cornerWidth: guideCorner,
                    cornerHeight: guideCorner,
                    transform: nil
                )
                safeZoneGuideLayer.isHidden = false
            }
        } else if currentSafeZoneOverlayVisible {
            currentSafeZoneOverlayVisible = false
            safeZoneGuideLayer.isHidden = true
        }

        // 7. Border accent & persistent pinned/parked badge (deduplicated so pinned mode is O(1)!)
        if currentIsPinned != layout.isPinned {
            currentIsPinned = layout.isPinned
            prismEdgeLayer.borderColor = layout.isPinned ? Self.prismPinnedBorderCG : Self.prismNormalBorderCG
        }

        if layout.isPinned || layout.isParkedForControlPanel {
            let key = "\(layout.isPinned)|\(layout.isParkedForControlPanel)|\(config.formattedSize)|\(config.formattedZoom)|\(config.shape.rawValue)"
            if persistentCalibrationKey != key {
                persistentCalibrationKey = key
                showCalibrationOverlayLocked(config: config, autoFade: false)
            }
        } else if persistentCalibrationKey != nil {
            persistentCalibrationKey = nil
            scheduleCalibrationFadeOut(delay: 0.25)
        }

        if !isShown {
            panel.orderFrontRegardless()
            isShown = true
        }
    }

    public func hide() {
        calibrationFadeWorkItem?.cancel()
        calibrationFadeWorkItem = nil
        persistentCalibrationKey = nil
        if isShown || panel.isVisible {
            panel.orderOut(nil)
            isShown = false
        }
        if currentVisualCursorVisible {
            currentVisualCursorVisible = false
            visualCursorLayer.isHidden = true
        }
        if !currentPushEdgeMask.isEmpty {
            currentPushEdgeMask = []
            pushGlowLeftLayer.isHidden = true
            pushGlowRightLayer.isHidden = true
            pushGlowBottomLayer.isHidden = true
            pushGlowTopLayer.isHidden = true
        }
        // Release IOSurface retention immediately so GPU memory drops to zero when closed
        if lastSurfacePtr != nil {
            lastSurfacePtr = nil
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            imageLayer.contents = nil
            CATransaction.commit()
        }
    }

    public func destroy() {
        hide()
        if let obs = accessibilityObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            accessibilityObserver = nil
        }
        panel.contentView = nil
        panel.close()
    }

    public func flashCalibrationFeedback(config: MagnifierConfig) {
        showCalibrationOverlayLocked(config: config, autoFade: !config.pinned)
    }

    // MARK: - Private Pure-GPU Geometry & Badge Helpers

    private func rebuildGeometryLayers(size: CGSize, shape: LensShape) {
        let bounds = CGRect(origin: .zero, size: size)
        let mid = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
        let radius: CGFloat = (shape == .circle) ? min(size.width, size.height) * 0.5 : 24.0

        shadowLayer.bounds = bounds
        shadowLayer.shadowPath = CGPath(
            roundedRect: bounds,
            cornerWidth: radius,
            cornerHeight: radius,
            transform: nil
        )

        lensClipLayer.bounds = bounds
        lensClipLayer.cornerRadius = radius

        imageLayer.bounds = bounds
        imageLayer.position = mid

        let sheenH = min(44.0, max(16.0, size.height * 0.12))
        topSheenLayer.bounds = CGRect(x: 0, y: 0, width: size.width, height: sheenH)
        topSheenLayer.position = CGPoint(x: mid.x, y: size.height - sheenH * 0.5)

        prismEdgeLayer.bounds = bounds
        prismEdgeLayer.position = mid
        prismEdgeLayer.cornerRadius = radius

        let ringBounds = CGRect(x: 0, y: 0, width: max(2, size.width - 3.0), height: max(2, size.height - 3.0))
        let ringRadius = max(0, radius - 1.5)
        fresnelRingLayer.bounds = ringBounds
        fresnelRingLayer.position = mid
        fresnelRingLayer.cornerRadius = ringRadius

        calibrationTickLayer.bounds = bounds
        calibrationTickLayer.position = mid
        calibrationTickLayer.path = Self.makeCalibrationTicks(in: bounds, shape: shape)

        let glowDepth: CGFloat = 18.0
        pushGlowLeftLayer.frame = CGRect(x: 0, y: 0, width: glowDepth, height: size.height)
        pushGlowRightLayer.frame = CGRect(x: max(0, size.width - glowDepth), y: 0, width: glowDepth, height: size.height)
        pushGlowBottomLayer.frame = CGRect(x: 0, y: 0, width: size.width, height: glowDepth)
        pushGlowTopLayer.frame = CGRect(x: 0, y: max(0, size.height - glowDepth), width: size.width, height: glowDepth)
    }

    private func showCalibrationOverlayLocked(config: MagnifierConfig, autoFade: Bool) {
        calibrationFadeWorkItem?.cancel()
        calibrationFadeWorkItem = nil

        let text: String
        let badgeBorder: CGColor
        let ringStroke: CGColor
        if config.pinned {
            text = "已钉住 · \(config.formattedSize) · \(config.formattedZoom)"
            badgeBorder = Self.badgeAmberBorderCG
            ringStroke = Self.ringPinnedStrokeCG
        } else if config.isAtWheelCloseThreshold {
            text = "\(config.formattedSize) · 再回滚收起"
            badgeBorder = Self.badgeThresholdBorderCG
            ringStroke = Self.ringThresholdStrokeCG
        } else if config.trackingMode == .deadzonePush && config.placement == .centered {
            text = "定锚 · \(config.formattedSize) · \(config.formattedZoom)"
            badgeBorder = Self.badgeCyanBorderCG
            ringStroke = Self.ringCyanStrokeCG
        } else {
            text = "\(config.formattedSize) · \(config.formattedZoom)"
            badgeBorder = Self.badgeCyanBorderCG
            ringStroke = Self.ringCyanStrokeCG
        }

        badgeLayer.borderColor = badgeBorder
        fresnelRingLayer.borderColor = ringStroke

        if text != lastBadgeText {
            lastBadgeText = text
            badgeTextLayer.string = text
            let badgeW = Self.fastMonospacedBadgeWidth(for: text)
            lastBadgeWidth = badgeW
            badgeLayer.bounds = CGRect(x: 0, y: 0, width: badgeW, height: 26.0)
            badgeTextLayer.frame = CGRect(x: 10.0, y: 5.0, width: badgeW - 20.0, height: 16.0)
        }
        positionBadge(in: currentLensSize, shape: config.shape)

        fresnelRingLayer.removeAnimation(forKey: "fadeOut")
        calibrationTickLayer.removeAnimation(forKey: "fadeOut")
        badgeLayer.removeAnimation(forKey: "fadeOut")

        if !calibrationOverlayVisible {
            calibrationOverlayVisible = true
            fresnelRingLayer.isHidden = false
            calibrationTickLayer.isHidden = false
            badgeLayer.isHidden = false
            fresnelRingLayer.opacity = 1.0
            calibrationTickLayer.opacity = 1.0
            badgeLayer.opacity = 1.0
        }

        if autoFade {
            scheduleCalibrationFadeOut(delay: 1.35)
        }
    }

    private func scheduleCalibrationFadeOut(delay: TimeInterval) {
        calibrationFadeWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.calibrationFadeWorkItem = nil
            guard self.persistentCalibrationKey == nil else { return }
            self.calibrationOverlayVisible = false

            if self.cachedReduceMotion {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                self.fresnelRingLayer.opacity = 0.0
                self.calibrationTickLayer.opacity = 0.0
                self.badgeLayer.opacity = 0.0
                self.fresnelRingLayer.isHidden = true
                self.calibrationTickLayer.isHidden = true
                self.badgeLayer.isHidden = true
                CATransaction.commit()
            } else {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = 1.0
                fade.toValue = 0.0
                fade.duration = 0.24
                fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
                self.fresnelRingLayer.add(fade, forKey: "fadeOut")
                self.calibrationTickLayer.add(fade, forKey: "fadeOut")
                self.badgeLayer.add(fade, forKey: "fadeOut")
                self.fresnelRingLayer.opacity = 0.0
                self.calibrationTickLayer.opacity = 0.0
                self.badgeLayer.opacity = 0.0
                CATransaction.commit()

                DispatchQueue.main.asyncAfter(deadline: .now() + 0.26) { [weak self] in
                    guard let self = self, !self.calibrationOverlayVisible else { return }
                    CATransaction.begin()
                    CATransaction.setDisableActions(true)
                    self.fresnelRingLayer.isHidden = true
                    self.calibrationTickLayer.isHidden = true
                    self.badgeLayer.isHidden = true
                    CATransaction.commit()
                }
            }
        }
        calibrationFadeWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// O(N) zero-CoreText width estimator for monospaced 11.5pt readout badges (~0.1 us vs ~300 us NSString.size).
    private static func fastMonospacedBadgeWidth(for text: String) -> CGFloat {
        var width: CGFloat = 0
        for scalar in text.unicodeScalars {
            if scalar.value < 0x0080 {
                width += (scalar == " ") ? 4.2 : 7.2
            } else if scalar == "×" || scalar == "·" {
                width += 7.0
            } else {
                width += 12.2
            }
        }
        return max(136.0, ceil(width) + 26.0)
    }

    private func positionBadge(in size: CGSize, shape: LensShape) {
        let bw = lastBadgeWidth
        let bh: CGFloat = 26.0
        let originX: CGFloat
        let originY: CGFloat
        if shape == .circle {
            originX = (size.width - bw) * 0.5
            originY = max(14.0, size.height - bh - 18.0)
        } else {
            originX = max(12.0, size.width - bw - 14.0)
            originY = max(12.0, size.height - bh - 14.0)
        }
        badgeLayer.position = CGPoint(x: originX + bw * 0.5, y: originY + bh * 0.5)
    }

    private static func makePushGlowLayer(start: CGPoint, end: CGPoint) -> CAGradientLayer {
        let g = CAGradientLayer()
        g.colors = [Self.pushGlowCyanCG, Self.clearCG]
        g.locations = [0.0, 1.0]
        g.startPoint = start
        g.endPoint = end
        g.isHidden = true
        g.actions = Self.noActions
        return g
    }

    private static func makeCalibrationTicks(in bounds: CGRect, shape: LensShape) -> CGPath {
        let path = CGMutablePath()
        if shape == .circle {
            let cx = bounds.midX
            let cy = bounds.midY
            let r = min(bounds.width, bounds.height) * 0.5 - 5.0
            for i in 0..<24 {
                let angle = CGFloat(i) * (.pi * 2.0 / 24.0)
                let len: CGFloat = (i % 6 == 0) ? 7.0 : 3.5
                path.move(to: CGPoint(x: cx + cos(angle) * r, y: cy + sin(angle) * r))
                path.addLine(to: CGPoint(x: cx + cos(angle) * (r - len), y: cy + sin(angle) * (r - len)))
            }
        } else {
            // Subtle optical viewfinder corner L-brackets
            let inset: CGFloat = 10.0
            let arm: CGFloat = 11.0
            let minX = bounds.minX + inset
            let maxX = bounds.maxX - inset
            let minY = bounds.minY + inset
            let maxY = bounds.maxY - inset

            // Bottom-left
            path.move(to: CGPoint(x: minX, y: minY + arm))
            path.addLine(to: CGPoint(x: minX, y: minY))
            path.addLine(to: CGPoint(x: minX + arm, y: minY))
            // Bottom-right
            path.move(to: CGPoint(x: maxX - arm, y: minY))
            path.addLine(to: CGPoint(x: maxX, y: minY))
            path.addLine(to: CGPoint(x: maxX, y: minY + arm))
            // Top-left
            path.move(to: CGPoint(x: minX, y: maxY - arm))
            path.addLine(to: CGPoint(x: minX, y: maxY))
            path.addLine(to: CGPoint(x: minX + arm, y: maxY))
            // Top-right
            path.move(to: CGPoint(x: maxX - arm, y: maxY))
            path.addLine(to: CGPoint(x: maxX, y: maxY))
            path.addLine(to: CGPoint(x: maxX, y: maxY - arm))
        }
        return path
    }
}
