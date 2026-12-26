import Foundation
import CoreGraphics

/// Pure, deterministic, zero-side-effect viewport state machine implementing:
/// 1. Anchor-on-Open: locks the magnified viewport immediately at the cursor with zero parallax (`Phi(R0) == R0`).
/// 2. Safe-Zone Deadzone Stability: while the pointer moves freely inside the central ~78% safe zone,
///    both `sourceRect` and `lensFrame` stay 100% stationary (0.00pt drift) for calm reading & micro-interaction.
/// 3. Edge-Push Panning: when the pointer pushes against/beyond the safe-zone boundary, the viewport pans
///    smoothly in the push direction, clamping flush to display borders so all 4 edges & corners remain reachable.
/// 4. Decoupled Dual-Space Coordinate Integrity: underlying native cursor sits at `R` (so hover/click/drag/scroll
///    hit the exact true pixel natively), while the synchronized visual cursor renders at `V = Phi(R)` with 0.00pt error.
public struct DeadzoneViewportController: Sendable {
    public private(set) var lockedDisplayID: CGDirectDisplayID?
    public private(set) var lockedSourceRect: CGRect?
    public private(set) var lockedLensFrame: CGRect?
    private var wasParkedForControlPanel: Bool = false

    public init() {}

    public var isAnchored: Bool {
        lockedSourceRect != nil && lockedLensFrame != nil
    }

    /// Clears the locked viewport anchor (called when magnifier closes, resets, or switches modes).
    public mutating func reset() {
        lockedDisplayID = nil
        lockedSourceRect = nil
        lockedLensFrame = nil
        wasParkedForControlPanel = false
    }

    /// Evaluates one frame for physical cursor `realCursor` (AppKit screen coordinates) and returns
    /// the deterministic `MagnifierFrameLayout` (including visual cursor projection & push-edge state).
    public mutating func step(
        realCursor: CGPoint,
        config: MagnifierConfig,
        displays: [DisplayDescriptor],
        controlPanelFrame: CGRect? = nil
    ) -> MagnifierFrameLayout? {
        guard config.enabled else {
            reset()
            return nil
        }

        // 1. Pinned mode: viewport never pans; if realCursor is inside `sourceRect` (and not on host panel),
        //    we still project the synchronized visual cursor so users can click & select text accurately!
        if config.pinned {
            guard let base = MagnifierGeometry.computeLayout(
                cursor: realCursor,
                config: config,
                displays: displays,
                controlPanelFrame: controlPanelFrame
            ) else {
                return nil
            }
            let df = base.display.frame
            let clampedCursor = CGPoint(
                x: min(df.maxX, max(df.minX, realCursor.x)),
                y: min(df.maxY, max(df.minY, realCursor.y))
            )
            let onPanel = Self.isHoveringPanel(cursor: clampedCursor, panelFrame: controlPanelFrame)
            let insideSource = base.sourceRect.insetBy(dx: -0.5, dy: -0.5).contains(clampedCursor)
            let useVisual = insideSource && !onPanel
            return MagnifierGeometry.makeLayout(
                display: base.display,
                sourceRect: base.sourceRect,
                lensFrame: base.lensFrame,
                realCursor: clampedCursor,
                config: config,
                isParkedForControlPanel: false,
                isPinned: true,
                isUsingVisualCursor: useVisual,
                isPushingEdge: false,
                pushEdgeMask: []
            )
        }

        // 2. Legacy continuous-follow or smart-offset modes delegate cleanly to stateless geometry.
        if config.trackingMode != .deadzonePush || config.placement != .centered {
            reset()
            return MagnifierGeometry.computeLayout(
                cursor: realCursor,
                config: config,
                displays: displays,
                controlPanelFrame: controlPanelFrame
            )
        }

        guard let display = MagnifierGeometry.selectDisplay(for: realCursor, from: displays),
              display.frame.width > 1,
              display.frame.height > 1 else {
            return nil
        }

        let df = display.frame
        let clampedCursor = CGPoint(
            x: min(df.maxX, max(df.minX, realCursor.x)),
            y: min(df.maxY, max(df.minY, realCursor.y))
        )

        // 3. Hovering Cue's own control panel -> park lens beside panel & restore native hardware cursor!
        //    Mark `wasParkedForControlPanel` so when the pointer leaves the panel, we cleanly re-anchor at
        //    the current cursor location with zero jump instead of snapping to a stale pre-panel anchor.
        if Self.isHoveringPanel(cursor: clampedCursor, panelFrame: controlPanelFrame) {
            wasParkedForControlPanel = true
            return MagnifierGeometry.computeLayout(
                cursor: clampedCursor,
                config: config,
                displays: displays,
                controlPanelFrame: controlPanelFrame
            )
        }
        if wasParkedForControlPanel {
            reset()
        }

        let rawLensSize = config.effectiveLensSize
        let lensSize = CGSize(
            width: min(rawLensSize.width, max(80.0, df.width)),
            height: min(rawLensSize.height, max(80.0, df.height))
        )
        let zoom = CGFloat(max(MagnifierConfig.minZoom, config.zoomFactor))
        let targetSrcSize = CGSize(
            width: min(df.width, max(16.0, lensSize.width / zoom)),
            height: min(df.height, max(16.0, lensSize.height / zoom))
        )

        // 4. First activation or monitor switch -> anchor immediately at cursor with exact zero parallax (`Phi(R0) == R0`).
        let needsFreshAnchor = (lockedSourceRect == nil)
            || (lockedLensFrame == nil)
            || (lockedDisplayID != display.displayID)

        if needsFreshAnchor {
            let idealLensOrigin = CGPoint(
                x: clampedCursor.x - lensSize.width * 0.5,
                y: clampedCursor.y - lensSize.height * 0.5
            )
            let lensOrigin = MagnifierGeometry.clampOrigin(idealLensOrigin, size: lensSize, inside: df, inset: 0.0)
            let initialLens = CGRect(origin: lensOrigin, size: lensSize)
            let initialSource = MagnifierGeometry.zeroParallaxSourceRect(
                anchor: clampedCursor,
                lensFrame: initialLens,
                zoom: zoom,
                displayFrame: df
            )

            lockedDisplayID = display.displayID
            lockedSourceRect = initialSource
            lockedLensFrame = initialLens

            return MagnifierGeometry.makeLayout(
                display: display,
                sourceRect: initialSource,
                lensFrame: initialLens,
                realCursor: clampedCursor,
                config: config,
                isParkedForControlPanel: false,
                isPinned: false,
                isUsingVisualCursor: true,
                isPushingEdge: false,
                pushEdgeMask: []
            )
        }

        // 5. Already anchored on this display: handle live pane resize or zoom change calmly around existing viewport center.
        var currentSource = lockedSourceRect!
        var currentLens = lockedLensFrame!
        var geometryChanged = false

        let lensSizeChanged = abs(currentLens.width - lensSize.width) > 0.25
            || abs(currentLens.height - lensSize.height) > 0.25
        let sourceSizeChanged = abs(currentSource.width - targetSrcSize.width) > 0.25
            || abs(currentSource.height - targetSrcSize.height) > 0.25

        if lensSizeChanged || sourceSizeChanged {
            // Zero-parallax live resize / zoom: keep the exact pixel directly under `clampedCursor`
            // locked in place (`Phi(clampedCursor) == clampedCursor`, 0.00pt cursor jump) even near screen borders!
            let idealLensOrigin = CGPoint(
                x: clampedCursor.x - lensSize.width * 0.5,
                y: clampedCursor.y - lensSize.height * 0.5
            )
            let resizedLensOrigin = MagnifierGeometry.clampOrigin(idealLensOrigin, size: lensSize, inside: df, inset: 0.0)
            currentLens = CGRect(origin: resizedLensOrigin, size: lensSize)
            currentSource = MagnifierGeometry.zeroParallaxSourceRect(
                anchor: clampedCursor,
                lensFrame: currentLens,
                zoom: zoom,
                displayFrame: df
            )
            geometryChanged = true
        }

        // 6. Safe-Zone Deadzone check:
        //    Inside safe zone -> viewport stays 100% frozen!
        //    Pushing past safe-zone boundary -> pan smoothly along push vector, clamped inside `display.frame`.
        let safeSource = MagnifierGeometry.safeZoneRect(in: currentSource, ratio: CGFloat(config.deadzoneRatio))

        var pushDX: CGFloat = 0.0
        var pushDY: CGFloat = 0.0
        if clampedCursor.x < safeSource.minX {
            pushDX = clampedCursor.x - safeSource.minX
        } else if clampedCursor.x > safeSource.maxX {
            pushDX = clampedCursor.x - safeSource.maxX
        }

        if clampedCursor.y < safeSource.minY {
            pushDY = clampedCursor.y - safeSource.minY
        } else if clampedCursor.y > safeSource.maxY {
            pushDY = clampedCursor.y - safeSource.maxY
        }

        var pushMask: PushEdgeMask = []
        if abs(pushDX) > 1e-4 || abs(pushDY) > 1e-4 {
            let nextSourceOrigin = MagnifierGeometry.clampOrigin(
                CGPoint(x: currentSource.origin.x + pushDX, y: currentSource.origin.y + pushDY),
                size: currentSource.size,
                inside: df,
                inset: 0.0
            )
            let actualDX = nextSourceOrigin.x - currentSource.origin.x
            let actualDY = nextSourceOrigin.y - currentSource.origin.y

            if actualDX < -0.05 { pushMask.insert(.left) }
            if actualDX > 0.05 { pushMask.insert(.right) }
            if actualDY < -0.05 { pushMask.insert(.bottom) }
            if actualDY > 0.05 { pushMask.insert(.top) }

            if abs(actualDX) > 1e-4 || abs(actualDY) > 1e-4 {
                currentSource = CGRect(origin: nextSourceOrigin, size: currentSource.size)
                currentLens = MagnifierGeometry.lensFrame(forSourceRect: currentSource, lensSize: lensSize, inside: df)
                geometryChanged = true
            }
        }

        if geometryChanged {
            lockedSourceRect = currentSource
            lockedLensFrame = currentLens
        }

        return MagnifierGeometry.makeLayout(
            display: display,
            sourceRect: currentSource,
            lensFrame: currentLens,
            realCursor: clampedCursor,
            config: config,
            isParkedForControlPanel: false,
            isPinned: false,
            isUsingVisualCursor: true,
            isPushingEdge: !pushMask.isEmpty,
            pushEdgeMask: pushMask
        )
    }

    private static func isHoveringPanel(cursor: CGPoint, panelFrame: CGRect?) -> Bool {
        guard let panel = panelFrame, !panel.isEmpty else { return false }
        return panel.insetBy(dx: -6.0, dy: -6.0).contains(cursor)
    }
}
