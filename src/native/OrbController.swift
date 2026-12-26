import Cocoa
import Combine
import QuartzCore
import SwiftUI

/// Controls when the tiny floating desktop orb appears (default: on-demand, never cluttering the desk).
public enum OrbDisplayMode: String, CaseIterable, Codable, Sendable {
    case smartAuto
    case alwaysCompact
    case hidden

    public var title: String {
        switch self {
        case .smartAuto: return "按需浮现"
        case .alwaysCompact: return "极简常驻"
        case .hidden: return "纯菜单栏"
        }
    }

    public var shortTitle: String {
        switch self {
        case .smartAuto: return "按需"
        case .alwaysCompact: return "常驻"
        case .hidden: return "隐藏"
        }
    }
}

/// Persistent UI preference for the floating micro-orb (`~/.config/cue/ui.json`).
public struct CueUIPreferences: Codable, Sendable {
    public var orbDisplayMode: OrbDisplayMode = .smartAuto

    public init(orbDisplayMode: OrbDisplayMode = .smartAuto) {
        self.orbDisplayMode = orbDisplayMode
    }

    public static func load(from path: String) -> CueUIPreferences {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
              let decoded = try? JSONDecoder().decode(CueUIPreferences.self, from: data) else {
            return CueUIPreferences()
        }
        return decoded
    }

    public func save(to path: String) {
        let url = URL(fileURLWithPath: path)
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(self) {
            try? data.write(to: url, options: .atomic)
        }
    }
}

@MainActor
private final class OrbViewState: ObservableObject {
    @Published var isListening: Bool = false
    @Published var isEnabled: Bool = true
    @Published var isLiveMode: Bool = true
    @Published var isMagnifierActive: Bool = false
    @Published var isMagnifierPinned: Bool = false
    @Published var magnifierZoomLabel: String = "1.25×"
    @Published var pulseBanner: String? = nil
    @Published var isPulseAmber: Bool = true
    @Published var orbRevealOnPulse: Bool = false
    @Published var orbDisplayMode: OrbDisplayMode = .smartAuto
    @Published var isOrbPeekActive: Bool = false
    @Published var reduceMotion: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

    var onOrbClicked: (() -> Void)?

    var shouldShowOrb: Bool {
        switch orbDisplayMode {
        case .alwaysCompact:
            return true
        case .smartAuto:
            return isListening || isOrbPeekActive || (orbRevealOnPulse && pulseBanner != nil)
        case .hidden:
            return false
        }
    }

    var shouldExpandToPill: Bool {
        isListening || (orbRevealOnPulse && pulseBanner != nil && !(pulseBanner?.isEmpty ?? true))
    }

    var headline: String {
        if let pulse = pulseBanner, !pulse.isEmpty { return pulse }
        if isListening { return "聆听中 · 说出指令" }
        return isEnabled ? "按住 Fn · 开口即达" : "已静默暂停"
    }
}

private final class OrbPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class OrbFirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private final class OrbInteractionView<Content: View>: NSView {
    private let hostingView: OrbFirstMouseHostingView<Content>
    private var dragStartScreenPoint: NSPoint?
    private var dragStartWindowOrigin: NSPoint?
    private var didCrossDragThreshold: Bool = false

    var onWheelAreaDelta: ((Double, Double) -> Void)?

    init(rootView: Content) {
        self.hostingView = OrbFirstMouseHostingView(rootView: rootView)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor

        hostingView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(hostingView)
        NSLayoutConstraint.activate([
            hostingView.leadingAnchor.constraint(equalTo: leadingAnchor),
            hostingView.trailingAnchor.constraint(equalTo: trailingAnchor),
            hostingView.topAnchor.constraint(equalTo: topAnchor),
            hostingView.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func scrollWheel(with event: NSEvent) {
        let dy = event.scrollingDeltaY
        if abs(dy) > 0.25 {
            let dir: Double = (dy > 0 ? 1.0 : -1.0)
            onWheelAreaDelta?(dir * 32.0, dir * 20.0)
        }
        super.scrollWheel(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        dragStartScreenPoint = NSEvent.mouseLocation
        dragStartWindowOrigin = window?.frame.origin
        didCrossDragThreshold = false
        super.mouseDown(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let panel = window,
              let startScreen = dragStartScreenPoint,
              let startOrigin = dragStartWindowOrigin else {
            super.mouseDragged(with: event)
            return
        }
        let currentScreen = NSEvent.mouseLocation
        let dx = currentScreen.x - startScreen.x
        let dy = currentScreen.y - startScreen.y

        if !didCrossDragThreshold {
            guard hypot(dx, dy) >= 4.0 else { return }
            didCrossDragThreshold = true
        }

        var origin = NSPoint(x: startOrigin.x + dx, y: startOrigin.y + dy)
        if let screen = panel.screen ?? NSScreen.main {
            let vf = screen.visibleFrame
            let pad = BoundlessTheme.shadowPadding
            let minX = vf.minX - pad + 8
            let maxX = vf.maxX - panel.frame.width + pad - 8
            let minY = vf.minY - pad + 8
            let maxY = vf.maxY - panel.frame.height + pad - 8
            origin.x = min(maxX, max(minX, origin.x))
            origin.y = min(maxY, max(minY, origin.y))
        }
        panel.setFrameOrigin(origin)
    }

    override func mouseUp(with event: NSEvent) {
        dragStartScreenPoint = nil
        dragStartWindowOrigin = nil
        didCrossDragThreshold = false
        super.mouseUp(with: event)
    }
}

private struct FloatingOrbApertureGlyph: View {
    let isListening: Bool
    let isEnabled: Bool
    let isLiveMode: Bool
    let isMagnifierActive: Bool
    let reduceMotion: Bool
    let isVisibleOnScreen: Bool
    let size: CGFloat
    let subtle: Bool

    var body: some View {
        TimelineView(
            .animation(
                minimumInterval: reduceMotion ? 1.0 : (isListening ? 1.0 / 60.0 : (subtle ? 1.0 / 12.0 : 1.0 / 24.0)),
                paused: !isVisibleOnScreen || reduceMotion
            )
        ) { timeline in
            let t = reduceMotion ? 0.0 : timeline.date.timeIntervalSinceReferenceDate
            Canvas { ctx, canvasSize in
                let center = CGPoint(x: canvasSize.width * 0.5, y: canvasSize.height * 0.5)
                let radius = min(canvasSize.width, canvasSize.height) * 0.5

                if isListening {
                    let pulse = 0.5 + 0.5 * sin(t * 7.2)
                    let outerR = radius - 1.5
                    ctx.stroke(
                        Path(ellipseIn: CGRect(x: center.x - outerR, y: center.y - outerR, width: outerR * 2, height: outerR * 2)),
                        with: .color(BoundlessTheme.focalAmber.opacity(0.42 + 0.40 * pulse)),
                        lineWidth: 1.5
                    )
                    for i in 0..<3 {
                        let baseAngle = t * 3.4 + Double(i) * (.pi * 2.0 / 3.0)
                        var arc = Path()
                        arc.addArc(
                            center: center,
                            radius: radius - 3.8,
                            startAngle: .radians(baseAngle),
                            endAngle: .radians(baseAngle + 0.95),
                            clockwise: false
                        )
                        let color = (i == 0) ? BoundlessTheme.focalAmber : BoundlessTheme.opticCyan
                        ctx.stroke(arc, with: .color(color.opacity(0.88)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    }
                } else {
                    let breathe = 0.5 + 0.5 * sin(t * 1.4)
                    let ringColor: Color = !isEnabled
                        ? BoundlessTheme.mistSlate.opacity(0.32)
                        : (isMagnifierActive ? BoundlessTheme.opticCyan : (isLiveMode ? BoundlessTheme.prismEdge : BoundlessTheme.focalAmber))

                    let outerR = radius - 2.0
                    ctx.stroke(
                        Path(ellipseIn: CGRect(x: center.x - outerR, y: center.y - outerR, width: outerR * 2, height: outerR * 2)),
                        with: .color(ringColor.opacity(isEnabled ? (subtle ? 0.28 + 0.14 * breathe : 0.34 + 0.18 * breathe) : 0.18)),
                        lineWidth: 1.0
                    )

                    let angle = t * (subtle ? 0.35 : 0.55)
                    var glint = Path()
                    glint.addArc(
                        center: center,
                        radius: outerR,
                        startAngle: .radians(angle),
                        endAngle: .radians(angle + 0.72),
                        clockwise: false
                    )
                    ctx.stroke(
                        glint,
                        with: .color((isMagnifierActive ? BoundlessTheme.opticCyan : BoundlessTheme.prismEdge).opacity(isEnabled ? (subtle ? 0.65 : 0.80) : 0.22)),
                        style: StrokeStyle(lineWidth: 1.35, lineCap: .round)
                    )
                }

                let innerR = radius - 5.5
                let pupilRect = CGRect(x: center.x - innerR, y: center.y - innerR, width: innerR * 2, height: innerR * 2)
                let fillTint: Color = isListening
                    ? BoundlessTheme.focalAmber.opacity(0.20)
                    : (isMagnifierActive ? BoundlessTheme.opticCyan.opacity(0.12) : BoundlessTheme.glassVoid.opacity(0.78))
                ctx.fill(Path(ellipseIn: pupilRect), with: .color(fillTint))
                ctx.stroke(Path(ellipseIn: pupilRect), with: .color(BoundlessTheme.prismEdge.opacity(0.16)), lineWidth: 0.65)
            }
            .overlay {
                Text("Fn")
                    .font(.system(size: size * 0.32, weight: .bold, design: .rounded))
                    .foregroundColor(
                        isListening
                            ? BoundlessTheme.focalAmber
                            : (isEnabled ? BoundlessTheme.porcelainInk : BoundlessTheme.mistSlate)
                    )
            }
        }
        .frame(width: size, height: size)
        .allowsHitTesting(false)
    }
}

private struct FloatingOrbView: View {
    @ObservedObject var state: OrbViewState

    var body: some View {
        ZStack {
            if state.shouldExpandToPill {
                transientPill
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
            } else {
                compactOrb
                    .transition(.opacity.combined(with: .scale(scale: 0.88)))
            }
        }
        .padding(BoundlessTheme.shadowPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.clear)
        .animation(state.reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.86), value: state.shouldExpandToPill)
        .animation(state.reduceMotion ? nil : .easeInOut(duration: 0.16), value: state.isListening)
    }

    private var compactOrb: some View {
        Button(action: { state.onOrbClicked?() }) {
            ZStack {
                OpticalBlurBackdrop(material: .hudWindow, blendingMode: .behindWindow, cornerRadius: 23)
                    .allowsHitTesting(false)

                Circle()
                    .fill(BoundlessTheme.glassVoid.opacity(0.68))
                    .allowsHitTesting(false)

                Circle()
                    .strokeBorder(
                        state.isMagnifierPinned
                            ? AnyShapeStyle(BoundlessTheme.focalAmber.opacity(0.65))
                            : (state.isMagnifierActive
                                ? AnyShapeStyle(BoundlessTheme.opticCyan.opacity(0.55))
                                : AnyShapeStyle(BoundlessTheme.quietRimGradient)),
                        lineWidth: 0.9
                    )
                    .allowsHitTesting(false)

                FloatingOrbApertureGlyph(
                    isListening: state.isListening,
                    isEnabled: state.isEnabled,
                    isLiveMode: state.isLiveMode,
                    isMagnifierActive: state.isMagnifierActive,
                    reduceMotion: state.reduceMotion,
                    isVisibleOnScreen: state.shouldShowOrb,
                    size: 36,
                    subtle: true
                )
            }
            .frame(width: BoundlessTheme.orbSize.width, height: BoundlessTheme.orbSize.height)
            .shadow(color: Color.black.opacity(0.32), radius: 9, x: 0, y: 3)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help("Cue · 点击打开菜单栏面板")
    }

    private var transientPill: some View {
        HStack(spacing: 9) {
            Button(action: { state.onOrbClicked?() }) {
                FloatingOrbApertureGlyph(
                    isListening: state.isListening,
                    isEnabled: state.isEnabled,
                    isLiveMode: state.isLiveMode,
                    isMagnifierActive: state.isMagnifierActive,
                    reduceMotion: state.reduceMotion,
                    isVisibleOnScreen: state.shouldShowOrb,
                    size: 32,
                    subtle: false
                )
                .frame(width: 34, height: 34)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)

            Button(action: { state.onOrbClicked?() }) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(state.headline)
                        .font(BoundlessTheme.bodyTitle(12))
                        .foregroundColor(state.isListening ? BoundlessTheme.focalAmber : BoundlessTheme.porcelainInk)
                        .lineLimit(1)
                    if state.isListening {
                        Text("松手即执行 · 普通话原样输入")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(BoundlessTheme.mistSlate)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 36)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if state.isMagnifierActive {
                Text(state.isMagnifierPinned ? "已钉" : state.magnifierZoomLabel)
                    .font(BoundlessTheme.displayMetric(10.5))
                    .foregroundColor(state.isMagnifierPinned ? BoundlessTheme.focalAmber : BoundlessTheme.opticCyan)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(
                        Capsule().fill((state.isMagnifierPinned ? BoundlessTheme.focalAmber : BoundlessTheme.opticCyan).opacity(0.14))
                    )
                    .allowsHitTesting(false)
            }
        }
        .padding(.horizontal, 8)
        .frame(width: BoundlessTheme.orbPillSize.width, height: BoundlessTheme.orbPillSize.height)
        .background {
            ZStack {
                OpticalBlurBackdrop(material: .hudWindow, blendingMode: .behindWindow, cornerRadius: 23)
                Capsule(style: .continuous)
                    .fill(BoundlessTheme.glassVoid.opacity(0.72))
                Capsule(style: .continuous)
                    .strokeBorder(
                        state.isListening ? BoundlessTheme.activeListeningRimGradient : BoundlessTheme.multicoatRimGradient,
                        lineWidth: state.isListening ? 1.1 : 0.8
                    )
            }
            .allowsHitTesting(false)
        }
        .shadow(
            color: state.isListening ? BoundlessTheme.focalAmber.opacity(0.18) : Color.black.opacity(0.32),
            radius: 10,
            x: 0,
            y: 4
        )
    }
}

/// Standalone non-activating `46×46pt` on-demand floating orb & `244×46pt` transient feedback pill.
/// Never steals keyboard focus, hides cleanly with zero timers when hidden, and exposes its `CGWindowID`
/// for `ScreenCaptureKit` self-exclusion.
@MainActor
public final class OrbController {
    private let state = OrbViewState()
    private let panel: OrbPanel
    private var isShown: Bool = false
    private var peekWork: DispatchWorkItem?
    private var pulseWork: DispatchWorkItem?

    public var onOrbClicked: (() -> Void)? {
        didSet { state.onOrbClicked = onOrbClicked }
    }

    public var onWheelAreaDelta: ((Double, Double) -> Void)? {
        didSet { interactionView.onWheelAreaDelta = onWheelAreaDelta }
    }

    private let interactionView: OrbInteractionView<FloatingOrbView>

    public var windowID: CGWindowID {
        CGWindowID(panel.windowNumber)
    }

    public var visibleContentFrame: CGRect? {
        guard isShown, panel.isVisible else { return nil }
        return panel.frame.insetBy(dx: BoundlessTheme.shadowPadding, dy: BoundlessTheme.shadowPadding)
    }

    /// Returns the orb's frame ONLY when the user intentionally keeps the orb visible (`alwaysCompact`, `peek`, or `listening`),
    /// NOT during transient feedback toasts (`Fn+wheel` resize banners) so toasts never hijack magnifier anchoring.
    public var interactivePanelFrame: CGRect? {
        guard isShown, panel.isVisible else { return nil }
        guard state.orbDisplayMode == .alwaysCompact || state.isOrbPeekActive else { return nil }
        return panel.frame.insetBy(dx: BoundlessTheme.shadowPadding, dy: BoundlessTheme.shadowPadding)
    }

    public var orbDisplayMode: OrbDisplayMode {
        state.orbDisplayMode
    }

    public init(initialMode: OrbDisplayMode = .smartAuto) {
        state.orbDisplayMode = initialMode

        let initialSize = BoundlessTheme.orbWindowSize
        let startOrigin = Self.defaultBottomRightOrigin(for: initialSize)
        let p = OrbPanel(
            contentRect: NSRect(origin: startOrigin, size: initialSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isFloatingPanel = true
        p.level = .floating
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = false
        p.hidesOnDeactivate = false
        p.isMovableByWindowBackground = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        self.panel = p

        let view = OrbInteractionView(rootView: FloatingOrbView(state: state))
        view.frame = NSRect(origin: .zero, size: initialSize)
        self.interactionView = view
        p.contentView = view
    }

    public func syncInitial() {
        syncPresentation(forceInitial: true)
    }

    public func setDisplayMode(_ mode: OrbDisplayMode) {
        state.orbDisplayMode = mode
        syncPresentation()
    }

    public func updateCoreState(
        isListening: Bool,
        isEnabled: Bool,
        isLiveMode: Bool,
        isMagnifierActive: Bool,
        isMagnifierPinned: Bool,
        magnifierZoomLabel: String
    ) {
        state.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        state.isListening = isListening
        state.isEnabled = isEnabled
        state.isLiveMode = isLiveMode
        state.isMagnifierActive = isMagnifierActive
        state.isMagnifierPinned = isMagnifierPinned
        state.magnifierZoomLabel = magnifierZoomLabel
        syncPresentation()
    }

    public func triggerPulse(_ message: String, amber: Bool, duration: TimeInterval = 2.0, revealOrb: Bool = true) {
        pulseWork?.cancel()
        state.pulseBanner = message
        state.isPulseAmber = amber
        state.orbRevealOnPulse = revealOrb
        if revealOrb {
            syncPresentation()
        }
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.state.pulseBanner = nil
                self.state.orbRevealOnPulse = false
                self.syncPresentation()
            }
        }
        pulseWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    public func previewBriefly(duration: TimeInterval = 4.0) {
        peekWork?.cancel()
        state.isOrbPeekActive = true
        syncPresentation()
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.state.isOrbPeekActive = false
                self.syncPresentation()
            }
        }
        peekWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    public func shutdown() {
        peekWork?.cancel()
        peekWork = nil
        pulseWork?.cancel()
        pulseWork = nil
        panel.orderOut(nil)
        isShown = false
    }

    private func currentTargetSize() -> CGSize {
        state.shouldExpandToPill ? BoundlessTheme.orbPillWindowSize : BoundlessTheme.orbWindowSize
    }

    private func syncPresentation(forceInitial: Bool = false) {
        let shouldShow = state.shouldShowOrb
        if !shouldShow {
            guard isShown || forceInitial else { return }
            isShown = false
            if state.reduceMotion || forceInitial {
                panel.orderOut(nil)
                panel.alphaValue = 1.0
            } else {
                NSAnimationContext.runAnimationGroup({ ctx in
                    ctx.duration = 0.20
                    panel.animator().alphaValue = 0.0
                }, completionHandler: { [weak self] in
                    Task { @MainActor [weak self] in
                        guard let self = self, !self.state.shouldShowOrb else { return }
                        self.panel.orderOut(nil)
                        self.panel.alphaValue = 1.0
                    }
                })
            }
            return
        }

        let targetSize = currentTargetSize()
        if !isShown || !panel.isVisible {
            isShown = true
            let origin = anchoredOrigin(for: targetSize)
            panel.setFrame(NSRect(origin: origin, size: targetSize), display: true)
            panel.alphaValue = state.reduceMotion ? 1.0 : 0.0
            panel.orderFrontRegardless()
            if !state.reduceMotion {
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.16
                    ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
                    panel.animator().alphaValue = 1.0
                }
            }
        } else if abs(panel.frame.width - targetSize.width) > 0.5 || abs(panel.frame.height - targetSize.height) > 0.5 {
            let origin = anchoredOrigin(for: targetSize)
            let frame = NSRect(origin: origin, size: targetSize)
            if state.reduceMotion {
                panel.setFrame(frame, display: true)
            } else {
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.20
                    ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
                    panel.animator().setFrame(frame, display: true)
                }
            }
        }
    }

    private func anchoredOrigin(for targetSize: CGSize) -> NSPoint {
        let current = panel.frame
        let screenFrame = (panel.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let pad = BoundlessTheme.shadowPadding

        var newX = current.maxX - targetSize.width
        var newY = current.minY

        let minX = screenFrame.minX - pad + 10
        let maxX = screenFrame.maxX - targetSize.width + pad - 10
        let minY = screenFrame.minY - pad + 10
        let maxY = screenFrame.maxY - targetSize.height + pad - 10
        newX = min(maxX, max(minX, newX))
        newY = min(maxY, max(minY, newY))
        return NSPoint(x: newX, y: newY)
    }

    private static func defaultBottomRightOrigin(for size: CGSize) -> NSPoint {
        let vf = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let pad = BoundlessTheme.shadowPadding
        let x = vf.maxX - size.width + pad - 24
        let y = vf.minY - pad + 26
        return NSPoint(x: x, y: y)
    }
}
