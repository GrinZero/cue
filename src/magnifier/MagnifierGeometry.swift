import Foundation
import CoreGraphics

/// Platform-agnostic descriptor of a physical display in AppKit screen coordinates
/// (origin at bottom-left of primary screen, Y increasing upward).
public struct DisplayDescriptor: Equatable, Sendable {
    public let displayID: CGDirectDisplayID
    public let frame: CGRect
    public let visibleFrame: CGRect
    public let backingScaleFactor: CGFloat
    public let maxRefreshRateHz: Int

    public init(
        displayID: CGDirectDisplayID,
        frame: CGRect,
        visibleFrame: CGRect? = nil,
        backingScaleFactor: CGFloat = 2.0,
        maxRefreshRateHz: Int = 60
    ) {
        self.displayID = displayID
        self.frame = frame
        self.visibleFrame = visibleFrame ?? frame
        self.backingScaleFactor = max(1.0, backingScaleFactor)
        self.maxRefreshRateHz = max(30, min(240, maxRefreshRateHz))
    }
}

/// Complete deterministic layout output for a single frame of the optical magnifier.
public struct MagnifierFrameLayout: Equatable, Sendable {
    /// Display that owns the cursor and supplies the live capture surface.
    public let display: DisplayDescriptor
    /// Logical AppKit screen rect being sampled and magnified (always strictly inside `display.frame`).
    public let sourceRect: CGRect
    /// Normalized `[0, 1]` crop rect for `CALayer.contentsRect` (unflipped macOS AppKit Y-up origin).
    public let contentsRect: CGRect
    /// AppKit screen frame for the click-through lens window (always clamped inside `display.frame` with safety margin).
    public let lensFrame: CGRect
    /// Normalized `[0, 1]` position of the cursor's aim point inside the lens view (AppKit bottom-left origin).
    public let cursorNormalizedInLens: CGPoint
    /// True when the lens center does not sit directly on top of the physical cursor
    /// (e.g., clamped at a screen edge, smartOffset mode, or parked next to the control panel).
    public let isLensOffsetFromCursor: Bool
    /// True when the lens is parked beside the control panel for unobstructed live calibration preview.
    public let isParkedForControlPanel: Bool
    /// True when the reading pane is locked in place on a fixed region instead of following the cursor.
    public let isPinned: Bool
    /// Whether the aim reticle should be drawn on this frame given `config.crosshair`.
    public let shouldShowCrosshair: Bool

    public init(
        display: DisplayDescriptor,
        sourceRect: CGRect,
        contentsRect: CGRect,
        lensFrame: CGRect,
        cursorNormalizedInLens: CGPoint,
        isLensOffsetFromCursor: Bool,
        isParkedForControlPanel: Bool,
        isPinned: Bool = false,
        shouldShowCrosshair: Bool
    ) {
        self.display = display
        self.sourceRect = sourceRect
        self.contentsRect = contentsRect
        self.lensFrame = lensFrame
        self.cursorNormalizedInLens = cursorNormalizedInLens
        self.isLensOffsetFromCursor = isLensOffsetFromCursor
        self.isParkedForControlPanel = isParkedForControlPanel
        self.isPinned = isPinned
        self.shouldShowCrosshair = shouldShowCrosshair
    }
}

/// Pure, zero-side-effect spatial geometry engine for cursor tracking, edge clamping,
/// control-panel avoidance, zero-parallax fixed-point projection, and normalized `IOSurface` UV mapping.
public enum MagnifierGeometry {
    /// Safety inset from screen borders for floating offset / parked modes so bezels never clip.
    public static let edgeInset: CGFloat = 10.0
    /// Distance between cursor and lens border in `smartOffset` mode.
    public static let smartOffsetGap: CGFloat = 24.0
    /// Gap between the control panel and the parked live-preview lens when hovering the control panel.
    public static let controlPanelParkGap: CGFloat = 16.0

    /// Converts a Quartz global display point (origin top-left of primary display, Y down, e.g. `CGEvent.location`)
    /// into AppKit global screen coordinates (origin bottom-left of primary display, Y up, e.g. `NSEvent.mouseLocation`).
    public static func appKitPoint(fromQuartz quartzPoint: CGPoint, primaryDisplayHeight: CGFloat) -> CGPoint {
        CGPoint(x: quartzPoint.x, y: primaryDisplayHeight - quartzPoint.y)
    }

    /// Converts an AppKit global screen point (Y up) back to Quartz global display coordinates (Y down).
    public static func quartzPoint(fromAppKit appKitPoint: CGPoint, primaryDisplayHeight: CGFloat) -> CGPoint {
        CGPoint(x: appKitPoint.x, y: primaryDisplayHeight - appKitPoint.y)
    }

    /// Computes the exact zero-parallax fixed-point sampling rectangle `S` such that the magnified pixel
    /// for `anchor` renders at the EXACT same screen coordinate `anchor` inside `lensFrame`:
    ///     `S_origin = anchor - (anchor - L_origin) / zoom`
    /// Whenever `lensFrame` and `anchor` lie inside `displayFrame` and `zoom >= 1`, `S` is mathematically
    /// guaranteed to lie completely inside `displayFrame` (convex combination of `anchor` and `L` bounds),
    /// eliminating both screen-edge parallax drift and out-of-bounds stretching/voids.
    public static func zeroParallaxSourceRect(
        anchor: CGPoint,
        lensFrame: CGRect,
        zoom: CGFloat,
        displayFrame: CGRect
    ) -> CGRect {
        let safeZoom = max(1.0, zoom)
        let srcW = min(displayFrame.width, max(16.0, lensFrame.width / safeZoom))
        let srcH = min(displayFrame.height, max(16.0, lensFrame.height / safeZoom))
        let rawOrigin = CGPoint(
            x: anchor.x - (anchor.x - lensFrame.minX) / safeZoom,
            y: anchor.y - (anchor.y - lensFrame.minY) / safeZoom
        )
        let clampedOrigin = clampOrigin(
            rawOrigin,
            size: CGSize(width: srcW, height: srcH),
            inside: displayFrame,
            inset: 0.0
        )
        return CGRect(origin: clampedOrigin, size: CGSize(width: srcW, height: srcH))
    }

    /// Projects an underlying display coordinate `screenPoint` into the screen coordinate where it appears
    /// inside `lensFrame` when displaying `sourceRect`. Zero parallax means `projectedScreenPoint(for: C) == C`.
    public static func projectedScreenPoint(
        for screenPoint: CGPoint,
        sourceRect: CGRect,
        lensFrame: CGRect
    ) -> CGPoint {
        let u = (screenPoint.x - sourceRect.minX) / max(1.0, sourceRect.width)
        let v = (screenPoint.y - sourceRect.minY) / max(1.0, sourceRect.height)
        return CGPoint(
            x: lensFrame.minX + u * lensFrame.width,
            y: lensFrame.minY + v * lensFrame.height
        )
    }

    /// Selects the display containing `cursor`, or the closest display if cursor sits on a boundary.
    public static func selectDisplay(for cursor: CGPoint, from displays: [DisplayDescriptor]) -> DisplayDescriptor? {
        guard !displays.isEmpty else { return nil }
        if let exact = displays.first(where: { $0.frame.contains(cursor) }) {
            return exact
        }
        return displays.min { a, b in
            squaredDistance(from: cursor, to: a.frame) < squaredDistance(from: cursor, to: b.frame)
        }
    }

    /// Computes exact capture source rect, GPU `contentsRect`, edge-safe lens frame, and cursor aim reticle.
    public static func computeLayout(
        cursor: CGPoint,
        config: MagnifierConfig,
        displays: [DisplayDescriptor],
        controlPanelFrame: CGRect? = nil
    ) -> MagnifierFrameLayout? {
        let isPinned = config.pinned
        let anchorPoint = (isPinned ? config.pinnedCenter : nil) ?? cursor

        guard let display = selectDisplay(for: anchorPoint, from: displays),
              display.frame.width > 1,
              display.frame.height > 1 else {
            return nil
        }

        let df = display.frame
        let clampedCursor = CGPoint(
            x: min(df.maxX, max(df.minX, cursor.x)),
            y: min(df.maxY, max(df.minY, cursor.y))
        )
        let clampedAnchor = CGPoint(
            x: min(df.maxX, max(df.minX, anchorPoint.x)),
            y: min(df.maxY, max(df.minY, anchorPoint.y))
        )

        // When pinned, the reading pane stays locked in place even when moving the mouse onto the control panel.
        let hoveringPanel: Bool
        if !isPinned, let panelFrame = controlPanelFrame, !panelFrame.isEmpty, panelFrame.insetBy(dx: -6, dy: -6).contains(clampedCursor) {
            hoveringPanel = true
        } else {
            hoveringPanel = false
        }

        let usesFlushEdge = isPinned || (!hoveringPanel && config.placement == .centered)
        let borderInset: CGFloat = usesFlushEdge ? 0.0 : edgeInset

        let rawLensSize = config.effectiveLensSize
        let maxAllowedWidth = max(80.0, df.width - borderInset * 2.0)
        let maxAllowedHeight = max(80.0, df.height - borderInset * 2.0)
        let lensSize = CGSize(
            width: min(rawLensSize.width, maxAllowedWidth),
            height: min(rawLensSize.height, maxAllowedHeight)
        )

        let zoom = CGFloat(max(MagnifierConfig.minZoom, config.zoomFactor))
        let srcW = min(df.width, max(16.0, lensSize.width / zoom))
        let srcH = min(df.height, max(16.0, lensSize.height / zoom))

        let focusPoint: CGPoint
        let lensOrigin: CGPoint

        if isPinned {
            // Stay anchored symmetrically around the pinned region center while clamping flush inside display bounds.
            focusPoint = clampedAnchor
            let idealOrigin = CGPoint(
                x: clampedAnchor.x - lensSize.width * 0.5,
                y: clampedAnchor.y - lensSize.height * 0.5
            )
            lensOrigin = clampOrigin(idealOrigin, size: lensSize, inside: df, inset: 0.0)
        } else if hoveringPanel, let panelFrame = controlPanelFrame {
            // Park lens cleanly above (or below/beside if near top) the control panel,
            // and sample the real screen content centered at that parked spot so area changes are immediately felt.
            let parkedFrame = parkLens(ofSize: lensSize, around: panelFrame, inside: df)
            lensOrigin = parkedFrame.origin
            focusPoint = CGPoint(x: parkedFrame.midX, y: parkedFrame.midY)
        } else {
            focusPoint = clampedCursor
            switch config.placement {
            case .centered:
                let idealOrigin = CGPoint(
                    x: clampedCursor.x - lensSize.width * 0.5,
                    y: clampedCursor.y - lensSize.height * 0.5
                )
                // Flush edge clamping ensures the lens covers all 4 screen borders & corners
                // so the physical cursor ALWAYS stays inside the lens with zero parallax!
                lensOrigin = clampOrigin(idealOrigin, size: lensSize, inside: df, inset: 0.0)

            case .smartOffset:
                lensOrigin = smartOffsetOrigin(
                    for: clampedCursor,
                    lensSize: lensSize,
                    inside: df,
                    gap: smartOffsetGap,
                    inset: edgeInset
                )
            }
        }

        let lensFrame = CGRect(origin: lensOrigin, size: lensSize)

        let sourceRect: CGRect
        if isPinned {
            sourceRect = zeroParallaxSourceRect(
                anchor: clampedAnchor,
                lensFrame: lensFrame,
                zoom: zoom,
                displayFrame: df
            )
        } else if !hoveringPanel && config.placement == .centered {
            // Zero-parallax fixed-point projection: hardware cursor tip aligns 1:1 with underlying pixel everywhere!
            sourceRect = zeroParallaxSourceRect(
                anchor: clampedCursor,
                lensFrame: lensFrame,
                zoom: zoom,
                displayFrame: df
            )
        } else {
            // Offset or control-panel parked modes center the sample window on `focusPoint`.
            let srcOrigin = clampOrigin(
                CGPoint(x: focusPoint.x - srcW * 0.5, y: focusPoint.y - srcH * 0.5),
                size: CGSize(width: srcW, height: srcH),
                inside: df,
                inset: 0.0
            )
            sourceRect = CGRect(origin: srcOrigin, size: CGSize(width: srcW, height: srcH))
        }

        // Normalized [0, 1] contentsRect for unflipped macOS CALayer backed by top-down IOSurface.
        // Empirically verified on macOS: y=0 maps to display bottom (df.minY), y=1 maps to display top (df.maxY).
        let normX = clampUnit((sourceRect.minX - df.minX) / df.width)
        let normY = clampUnit((sourceRect.minY - df.minY) / df.height)
        let normW = clampUnit(sourceRect.width / df.width)
        let normH = clampUnit(sourceRect.height / df.height)
        let contentsRect = CGRect(
            x: min(normX, max(0.0, 1.0 - normW)),
            y: min(normY, max(0.0, 1.0 - normH)),
            width: normW,
            height: normH
        )

        // Where does `focusPoint` land inside `sourceRect` -> inside the lens view?
        let aimX = clampUnit((focusPoint.x - sourceRect.minX) / max(1.0, sourceRect.width))
        let aimY = clampUnit((focusPoint.y - sourceRect.minY) / max(1.0, sourceRect.height))
        let cursorNorm = CGPoint(x: aimX, y: aimY)

        // Detect whether the lens center has shifted away from the actual cursor position.
        let dx = abs(lensFrame.midX - clampedCursor.x)
        let dy = abs(lensFrame.midY - clampedCursor.y)
        let isOffset = isPinned || hoveringPanel || config.placement == .smartOffset || dx > 2.5 || dy > 2.5

        // Measure actual pixel parallax between the physical cursor and its magnified image inside the lens.
        let projectedCursor = projectedScreenPoint(for: clampedCursor, sourceRect: sourceRect, lensFrame: lensFrame)
        let parallaxError = hypot(projectedCursor.x - clampedCursor.x, projectedCursor.y - clampedCursor.y)

        let showCrosshair: Bool
        if isPinned {
            showCrosshair = false
        } else {
            switch config.crosshair {
            case .off:
                showCrosshair = false
            case .always:
                showCrosshair = !hoveringPanel
            case .auto:
                // Only draw an artificial reticle when the magnified target is actually displaced from
                // the real hardware cursor (e.g., `smartOffset` mode); zero-parallax centered mode needs no duplicate cursor!
                showCrosshair = !hoveringPanel && (config.placement == .smartOffset || parallaxError > 1.5)
            }
        }

        return MagnifierFrameLayout(
            display: display,
            sourceRect: sourceRect,
            contentsRect: contentsRect,
            lensFrame: lensFrame,
            cursorNormalizedInLens: cursorNorm,
            isLensOffsetFromCursor: isOffset,
            isParkedForControlPanel: hoveringPanel,
            isPinned: isPinned,
            shouldShowCrosshair: showCrosshair
        )
    }

    private static func clampOrigin(_ origin: CGPoint, size: CGSize, inside bounds: CGRect, inset: CGFloat) -> CGPoint {
        let minX = bounds.minX + inset
        let maxX = max(minX, bounds.maxX - inset - size.width)
        let minY = bounds.minY + inset
        let maxY = max(minY, bounds.maxY - inset - size.height)
        return CGPoint(
            x: min(maxX, max(minX, origin.x)),
            y: min(maxY, max(minY, origin.y))
        )
    }

    private static func smartOffsetOrigin(
        for cursor: CGPoint,
        lensSize: CGSize,
        inside bounds: CGRect,
        gap: CGFloat,
        inset: CGFloat
    ) -> CGPoint {
        // Prefer above-right; smoothly flip horizontally or vertically when space runs out near edges.
        let rightX = cursor.x + gap
        let leftX = cursor.x - gap - lensSize.width
        let x: CGFloat
        if rightX + lensSize.width <= bounds.maxX - inset {
            x = rightX
        } else if leftX >= bounds.minX + inset {
            x = leftX
        } else {
            x = clampOrigin(CGPoint(x: cursor.x - lensSize.width * 0.5, y: 0), size: lensSize, inside: bounds, inset: inset).x
        }

        let aboveY = cursor.y + gap
        let belowY = cursor.y - gap - lensSize.height
        let y: CGFloat
        if aboveY + lensSize.height <= bounds.maxY - inset {
            y = aboveY
        } else if belowY >= bounds.minY + inset {
            y = belowY
        } else {
            y = clampOrigin(CGPoint(x: 0, y: cursor.y - lensSize.height * 0.5), size: lensSize, inside: bounds, inset: inset).y
        }

        return clampOrigin(CGPoint(x: x, y: y), size: lensSize, inside: bounds, inset: inset)
    }

    private static func parkLens(ofSize lensSize: CGSize, around panelFrame: CGRect, inside bounds: CGRect) -> CGRect {
        let centeredX = clampOrigin(
            CGPoint(x: panelFrame.midX - lensSize.width * 0.5, y: 0),
            size: lensSize,
            inside: bounds,
            inset: edgeInset
        ).x

        // 1. Prefer directly above the control panel.
        let aboveY = panelFrame.maxY + controlPanelParkGap
        if aboveY + lensSize.height <= bounds.maxY - edgeInset {
            return CGRect(x: centeredX, y: aboveY, width: lensSize.width, height: lensSize.height)
        }

        // 2. Next prefer directly below the control panel.
        let belowY = panelFrame.minY - controlPanelParkGap - lensSize.height
        if belowY >= bounds.minY + edgeInset {
            return CGRect(x: centeredX, y: belowY, width: lensSize.width, height: lensSize.height)
        }

        // 3. Fallback: left or right of the control panel.
        let centeredY = clampOrigin(
            CGPoint(x: 0, y: panelFrame.midY - lensSize.height * 0.5),
            size: lensSize,
            inside: bounds,
            inset: edgeInset
        ).y
        let leftX = panelFrame.minX - controlPanelParkGap - lensSize.width
        if leftX >= bounds.minX + edgeInset {
            return CGRect(x: leftX, y: centeredY, width: lensSize.width, height: lensSize.height)
        }
        let rightX = panelFrame.maxX + controlPanelParkGap
        return CGRect(
            origin: clampOrigin(CGPoint(x: rightX, y: centeredY), size: lensSize, inside: bounds, inset: edgeInset),
            size: lensSize
        )
    }

    private static func clampUnit(_ value: CGFloat) -> CGFloat {
        min(1.0, max(0.0, value))
    }

    private static func squaredDistance(from point: CGPoint, to rect: CGRect) -> CGFloat {
        let dx = max(rect.minX - point.x, 0, point.x - rect.maxX)
        let dy = max(rect.minY - point.y, 0, point.y - rect.maxY)
        return dx * dx + dy * dy
    }
}
