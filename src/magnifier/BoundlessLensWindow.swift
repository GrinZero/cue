import Cocoa
import CoreGraphics
import IOSurface
import QuartzCore

/// Non-activating, 100% click-through floating lens window.
/// Sets `sharingType = .none` and `ignoresMouseEvents = true` so underlying clicks/scrolls pass through
/// untouched and WindowServer never mirrors the lens into itself.
private final class BoundlessLensPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    /// Never let AppKit silently clamp the floating lens below the menu bar or away from screen borders,
    /// which would break 1:1 zero-parallax alignment between the window frame and `imageLayer.contentsRect`.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

/// Boundless Optical Loupe window — an ultra-thin, floating multicoated glass lens.
/// Visual grammar:
/// - Zero thick black frame: edge-to-edge magnified reality with a razor-thin Fresnel refraction rim
///   (subtle cyan-to-porcelain-to-amber optical multicoat sheen at top, soft floating ambient shadow).
/// - Transient Leica-inspired calibration ticks + optical readout pill (`2.4× · 360×230`) appear ONLY
///   while resizing/zooming or when parked beside the Micro-Deck, then dissolve cleanly into pure optics.
/// - Precision optical reticle appears automatically only when the lens center is offset from the real cursor.
public final class BoundlessLensWindowController {
    private static let opticCyan = NSColor(srgbRed: 0.361, green: 0.882, blue: 0.902, alpha: 1.0)     // #5CE1E6
    private static let focalAmber = NSColor(srgbRed: 0.949, green: 0.706, blue: 0.302, alpha: 1.0)    // #F2B44D
    private static let prismWhite = NSColor(srgbRed: 0.863, green: 0.906, blue: 1.000, alpha: 1.0)    // #DCE7FF
    private static let glassVoid = NSColor(srgbRed: 0.055, green: 0.067, blue: 0.090, alpha: 0.90)    // #0E1117
    private static let porcelainInk = NSColor(srgbRed: 0.957, green: 0.969, blue: 0.984, alpha: 1.0)  // #F4F7FB

    private let panel: BoundlessLensPanel
    private let rootView: NSView
    private let imageLayer: CALayer
    private let topSheenLayer: CAGradientLayer
    private let fresnelRingLayer: CAShapeLayer
    private let prismEdgeLayer: CALayer
    private let calibrationTickLayer: CAShapeLayer
    private let reticleHaloLayer: CAShapeLayer
    private let reticleLayer: CAShapeLayer
    private let badgeContainer: NSView
    private let badgeLabel: NSTextField

    private var calibrationFadeWorkItem: DispatchWorkItem?
    private var currentShape: LensShape = .roundedRect
    private var currentCrispMode: Bool = false
    private var isShown: Bool = false

    public var windowID: CGWindowID {
        CGWindowID(panel.windowNumber)
    }

    public var isVisible: Bool {
        isShown && panel.isVisible
    }

    public init() {
        let initialRect = NSRect(x: 240, y: 240, width: 820, height: 520)
        let p = BoundlessLensPanel(
            contentRect: initialRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isFloatingPanel = true
        p.level = .screenSaver
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = true
        p.ignoresMouseEvents = true
        p.sharingType = .readOnly
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        let root = NSView(frame: NSRect(origin: .zero, size: initialRect.size))
        root.wantsLayer = true
        root.layer?.backgroundColor = Self.glassVoid.withAlphaComponent(0.35).cgColor
        root.layer?.masksToBounds = true
        root.layer?.cornerRadius = 24.0
        root.layer?.cornerCurve = .continuous

        // 1. Live GPU IOSurface layer (zero-copy direct display texture)
        let img = CALayer()
        img.frame = root.bounds
        img.contentsGravity = .resize
        img.magnificationFilter = .linear
        img.minificationFilter = .trilinear
        img.isGeometryFlipped = false
        root.layer?.addSublayer(img)

        // 2. Ultra-subtle optical glass curvature top sheen (gives tactile convex glass depth without obscuring text)
        let sheen = CAGradientLayer()
        sheen.frame = root.bounds
        sheen.colors = [
            Self.prismWhite.withAlphaComponent(0.14).cgColor,
            Self.opticCyan.withAlphaComponent(0.03).cgColor,
            NSColor.clear.cgColor,
            NSColor.black.withAlphaComponent(0.08).cgColor,
        ]
        sheen.locations = [0.0, 0.14, 0.52, 1.0]
        sheen.startPoint = CGPoint(x: 0.5, y: 1.0)
        sheen.endPoint = CGPoint(x: 0.5, y: 0.0)
        root.layer?.addSublayer(sheen)

        // 3. Razor-thin Fresnel glass edge (no heavy dark bezel!)
        let prism = CALayer()
        prism.frame = root.bounds
        prism.cornerRadius = 24.0
        prism.cornerCurve = .continuous
        prism.borderWidth = 1.0
        prism.borderColor = Self.prismWhite.withAlphaComponent(0.42).cgColor
        root.layer?.addSublayer(prism)

        // 4. Multicoat iridescent accent ring (glows subtly during live calibration)
        let fresnelRing = CAShapeLayer()
        fresnelRing.fillColor = NSColor.clear.cgColor
        fresnelRing.strokeColor = Self.opticCyan.withAlphaComponent(0.88).cgColor
        fresnelRing.lineWidth = 1.6
        fresnelRing.opacity = 0.0
        root.layer?.addSublayer(fresnelRing)

        // 5. Transient Leica-inspired perimeter calibration tick marks
        let calTicks = CAShapeLayer()
        calTicks.fillColor = NSColor.clear.cgColor
        calTicks.strokeColor = Self.focalAmber.withAlphaComponent(0.85).cgColor
        calTicks.lineWidth = 1.2
        calTicks.opacity = 0.0
        root.layer?.addSublayer(calTicks)

        // 6. Precision aim reticle (shown only when cursor is offset from lens center)
        let halo = CAShapeLayer()
        halo.fillColor = NSColor.clear.cgColor
        halo.strokeColor = NSColor.black.withAlphaComponent(0.65).cgColor
        halo.lineWidth = 2.8
        halo.opacity = 0.0
        root.layer?.addSublayer(halo)

        let reticle = CAShapeLayer()
        reticle.fillColor = NSColor.clear.cgColor
        reticle.strokeColor = Self.focalAmber.cgColor
        reticle.lineWidth = 1.35
        reticle.opacity = 0.0
        root.layer?.addSublayer(reticle)

        // 7. Region-first optical readout badge (`820×520 · 1.25×` or `已钉住 · 820×520`)
        let badge = NSView(frame: NSRect(x: 0, y: 0, width: 156, height: 26))
        badge.wantsLayer = true
        badge.layer?.backgroundColor = Self.glassVoid.withAlphaComponent(0.84).cgColor
        badge.layer?.cornerRadius = 13.0
        badge.layer?.cornerCurve = .continuous
        badge.layer?.borderWidth = 0.85
        badge.layer?.borderColor = Self.opticCyan.withAlphaComponent(0.55).cgColor
        badge.alphaValue = 0.0

        let label = NSTextField(labelWithString: "820×520 · 1.25×")
        label.font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold)
        label.textColor = Self.porcelainInk
        label.alignment = .center
        label.frame = NSRect(x: 10, y: 4, width: 136, height: 18)
        badge.addSubview(label)
        root.addSubview(badge)

        p.contentView = root

        self.panel = p
        self.rootView = root
        self.imageLayer = img
        self.topSheenLayer = sheen
        self.prismEdgeLayer = prism
        self.fresnelRingLayer = fresnelRing
        self.calibrationTickLayer = calTicks
        self.reticleHaloLayer = halo
        self.reticleLayer = reticle
        self.badgeContainer = badge
        self.badgeLabel = label

        rebuildGeometryLayers(bounds: root.bounds, shape: .roundedRect)
    }

    public func updateSurface(_ surface: IOSurface) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        imageLayer.contents = surface
        CATransaction.commit()
    }

    public func applyLayout(_ layout: MagnifierFrameLayout, config: MagnifierConfig) {
        let targetFrame = layout.lensFrame
        let sizeChanged = abs(panel.frame.width - targetFrame.width) > 0.5
            || abs(panel.frame.height - targetFrame.height) > 0.5
            || currentShape != config.shape

        currentShape = config.shape

        if currentCrispMode != config.crispPixelMode {
            currentCrispMode = config.crispPixelMode
            imageLayer.magnificationFilter = currentCrispMode ? .nearest : .linear
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        if panel.frame != targetFrame {
            panel.setFrame(targetFrame, display: false)
        }

        let bounds = NSRect(origin: .zero, size: targetFrame.size)
        if rootView.frame != bounds {
            rootView.frame = bounds
        }

        imageLayer.frame = bounds
        imageLayer.contentsRect = layout.contentsRect

        if sizeChanged {
            rebuildGeometryLayers(bounds: bounds, shape: config.shape)
            positionBadge(in: bounds, shape: config.shape)
            panel.invalidateShadow()
        }

        if layout.shouldShowCrosshair {
            let cx = layout.cursorNormalizedInLens.x * bounds.width
            let cy = layout.cursorNormalizedInLens.y * bounds.height
            let path = Self.makeReticlePath(center: CGPoint(x: cx, y: cy))
            reticleHaloLayer.path = path
            reticleLayer.path = path
            reticleHaloLayer.opacity = 1.0
            reticleLayer.opacity = 1.0
        } else {
            reticleHaloLayer.opacity = 0.0
            reticleLayer.opacity = 0.0
        }

        if layout.isPinned {
            prismEdgeLayer.borderColor = Self.focalAmber.withAlphaComponent(0.55).cgColor
            showCalibrationOverlay(config: config, autoFade: false)
        } else {
            prismEdgeLayer.borderColor = Self.prismWhite.withAlphaComponent(0.42).cgColor
            if layout.isParkedForControlPanel {
                showCalibrationOverlay(config: config, autoFade: false)
            }
        }

        CATransaction.commit()
        CATransaction.flush()

        if !isShown {
            panel.orderFrontRegardless()
            isShown = true
        }
    }

    public func hide() {
        guard isShown || panel.isVisible else { return }
        calibrationFadeWorkItem?.cancel()
        panel.orderOut(nil)
        isShown = false
    }

    public func flashCalibrationFeedback(config: MagnifierConfig) {
        showCalibrationOverlay(config: config, autoFade: true)
    }

    private func rebuildGeometryLayers(bounds: NSRect, shape: LensShape) {
        let radius: CGFloat = (shape == .circle) ? min(bounds.width, bounds.height) * 0.5 : 24.0
        rootView.layer?.cornerRadius = radius
        topSheenLayer.frame = bounds
        topSheenLayer.cornerRadius = radius
        prismEdgeLayer.frame = bounds
        prismEdgeLayer.cornerRadius = radius

        let ringInset = bounds.insetBy(dx: 1.5, dy: 1.5)
        let ringRadius = max(0, radius - 1.5)
        fresnelRingLayer.frame = bounds
        fresnelRingLayer.path = CGPath(
            roundedRect: ringInset,
            cornerWidth: ringRadius,
            cornerHeight: ringRadius,
            transform: nil
        )

        calibrationTickLayer.frame = bounds
        calibrationTickLayer.path = Self.makeCalibrationTicks(in: bounds, shape: shape)
    }

    private func showCalibrationOverlay(config: MagnifierConfig, autoFade: Bool) {
        calibrationFadeWorkItem?.cancel()

        let text: String
        if config.pinned {
            text = "已钉住 · \(config.formattedSize) · \(config.formattedZoom)"
            badgeContainer.layer?.borderColor = Self.focalAmber.withAlphaComponent(0.75).cgColor
            fresnelRingLayer.strokeColor = Self.focalAmber.withAlphaComponent(0.65).cgColor
        } else if config.isAtWheelCloseThreshold {
            text = "\(config.formattedSize) · 再回滚收起"
            badgeContainer.layer?.borderColor = Self.focalAmber.withAlphaComponent(0.62).cgColor
            fresnelRingLayer.strokeColor = Self.focalAmber.withAlphaComponent(0.75).cgColor
        } else {
            text = "\(config.formattedSize) · \(config.formattedZoom)"
            badgeContainer.layer?.borderColor = Self.opticCyan.withAlphaComponent(0.55).cgColor
            fresnelRingLayer.strokeColor = Self.opticCyan.withAlphaComponent(0.88).cgColor
        }
        badgeLabel.stringValue = text
        badgeLabel.sizeToFit()
        let badgeW = max(136.0, badgeLabel.frame.width + 24.0)
        badgeContainer.frame.size = NSSize(width: badgeW, height: 26.0)
        badgeLabel.frame = NSRect(x: 12.0, y: 4.0, width: badgeW - 24.0, height: 18.0)
        positionBadge(in: rootView.bounds, shape: config.shape)

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if reduceMotion {
            fresnelRingLayer.opacity = 1.0
            calibrationTickLayer.opacity = 1.0
            badgeContainer.alphaValue = 1.0
        } else {
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.14)
            fresnelRingLayer.opacity = 1.0
            calibrationTickLayer.opacity = 1.0
            CATransaction.commit()

            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.14
                badgeContainer.animator().alphaValue = 1.0
            }
        }

        guard autoFade else { return }

        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            let rm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            if rm {
                self.fresnelRingLayer.opacity = 0.0
                self.calibrationTickLayer.opacity = 0.0
                self.badgeContainer.alphaValue = 0.0
            } else {
                CATransaction.begin()
                CATransaction.setAnimationDuration(0.28)
                self.fresnelRingLayer.opacity = 0.0
                self.calibrationTickLayer.opacity = 0.0
                CATransaction.commit()

                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.28
                    self.badgeContainer.animator().alphaValue = 0.0
                }
            }
        }
        calibrationFadeWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.35, execute: work)
    }

    private func positionBadge(in bounds: NSRect, shape: LensShape) {
        let bw = badgeContainer.frame.width
        let bh = badgeContainer.frame.height
        if shape == .circle {
            let x = (bounds.width - bw) * 0.5
            let y = max(14.0, bounds.height - bh - 18.0)
            badgeContainer.frame = NSRect(x: x, y: y, width: bw, height: bh)
        } else {
            let x = max(12.0, bounds.width - bw - 14.0)
            let y = max(12.0, bounds.height - bh - 14.0)
            badgeContainer.frame = NSRect(x: x, y: y, width: bw, height: bh)
        }
    }

    private static func makeCalibrationTicks(in bounds: NSRect, shape: LensShape) -> CGPath {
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

    private static func makeReticlePath(center: CGPoint) -> CGPath {
        let path = CGMutablePath()
        let r: CGFloat = 6.5
        path.addEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
        let tick: CGFloat = 4.5
        let gap: CGFloat = 9.0
        path.move(to: CGPoint(x: center.x, y: center.y + gap))
        path.addLine(to: CGPoint(x: center.x, y: center.y + gap + tick))
        path.move(to: CGPoint(x: center.x, y: center.y - gap))
        path.addLine(to: CGPoint(x: center.x, y: center.y - gap - tick))
        path.move(to: CGPoint(x: center.x - gap, y: center.y))
        path.addLine(to: CGPoint(x: center.x - gap - tick, y: center.y))
        path.move(to: CGPoint(x: center.x + gap, y: center.y))
        path.addLine(to: CGPoint(x: center.x + gap + tick, y: center.y))
        return path
    }
}
