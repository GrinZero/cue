import Cocoa
import SwiftUI

/// Custom borderless floating panel that stays non-activating by default (so clicking controls never
/// interrupts the user's focused editor/browser), while transparently allowing key focus ONLY when
/// the user explicitly interacts with a text input field inside the expanded Micro-Deck.
private final class BoundlessHostPanel: NSPanel {
    var allowsKeyFocus: Bool = false

    override var canBecomeKey: Bool { allowsKeyFocus }
    override var canBecomeMain: Bool { false }
}

private final class OrbFirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Transparent hosting view that ensures first-click responsiveness, gentle scroll-wheel zoom,
/// and drag threshold >= 4pt so micro-jitters never swallow button clicks.
private final class BoundlessInteractionView<Content: View>: NSView {
    private let hostingView: OrbFirstMouseHostingView<Content>
    private var dragStartScreenPoint: NSPoint?
    private var windowStartOrigin: NSPoint?
    private var isDraggingWindow: Bool = false

    var onWheelZoomDelta: ((Double) -> Void)?
    var onUserClickTextInputCheck: ((NSPoint) -> Void)?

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
            let step = (dy > 0 ? 0.1 : -0.1)
            onWheelZoomDelta?(step)
        }
        super.scrollWheel(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        dragStartScreenPoint = NSEvent.mouseLocation
        windowStartOrigin = window?.frame.origin
        isDraggingWindow = false
        onUserClickTextInputCheck?(event.locationInWindow)
        super.mouseDown(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let panel = window, let startPt = dragStartScreenPoint, let startOrigin = windowStartOrigin else {
            super.mouseDragged(with: event)
            return
        }
        let current = NSEvent.mouseLocation
        let dx = current.x - startPt.x
        let dy = current.y - startPt.y

        if !isDraggingWindow {
            if hypot(dx, dy) < 4.0 {
                return
            }
            isDraggingWindow = true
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
        windowStartOrigin = nil
        isDraggingWindow = false
        super.mouseUp(with: event)
    }
}

/// Manages both the ultra-compact on-demand desktop orb (plus optional standalone deck)
/// and the expressive macOS Menu Bar Hub popover.
@MainActor
final class BoundlessWindowController {
    private let viewModel: BoundlessViewModel
    private let panel: BoundlessHostPanel
    private let menuBarHub: MenuBarHubController
    private var isOrbShown: Bool = false

    public var onQuitRequested: (() -> Void)? {
        didSet {
            viewModel.onQuitRequested = onQuitRequested
        }
    }

    public var windowID: CGWindowID {
        CGWindowID(panel.windowNumber)
    }

    public var hubWindowID: CGWindowID {
        menuBarHub.windowID
    }

    public var visibleContentFrame: CGRect? {
        guard isOrbShown, panel.isVisible else { return nil }
        return panel.frame.insetBy(dx: BoundlessTheme.shadowPadding, dy: BoundlessTheme.shadowPadding)
    }

    init(viewModel: BoundlessViewModel) {
        self.viewModel = viewModel

        let initialSize = BoundlessTheme.orbWindowSize
        let startOrigin = Self.defaultBottomRightOrigin(for: initialSize)
        let p = BoundlessHostPanel(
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

        self.menuBarHub = MenuBarHubController(viewModel: viewModel)

        let rootView = BoundlessRootView(viewModel: viewModel)
        let interactionView = BoundlessInteractionView(rootView: rootView)
        interactionView.frame = NSRect(origin: .zero, size: initialSize)
        interactionView.onWheelZoomDelta = { [weak viewModel] delta in
            Task { @MainActor in
                guard let vm = viewModel, !vm.isExpanded else { return }
                if !vm.magnifier.config.enabled {
                    vm.patchMagnifier(MagnifierConfigPatch(enabled: true), flash: false)
                }
                vm.stepMagnifierZoom(delta)
            }
        }
        interactionView.onUserClickTextInputCheck = { [weak self] _ in
            Task { @MainActor in
                self?.updateKeyboardFocusAllowance()
            }
        }
        p.contentView = interactionView

        viewModel.onExpansionChanged = { [weak self] expanded in
            self?.animateWindowFrame(targetSize: expanded ? BoundlessTheme.deckWindowSize : self?.currentCompactTargetSize() ?? BoundlessTheme.orbWindowSize, allowsKey: expanded)
        }
        viewModel.onOrbPresentationChanged = { [weak self] in
            self?.syncOrbPresentation()
        }
        viewModel.onRequestKeyboardFocus = { [weak self] in
            self?.enableTransientKeyboardFocus()
        }
    }

    public func show() {
        syncOrbPresentation(forceInitial: true)
    }

    public func hide() {
        panel.orderOut(nil)
        isOrbShown = false
    }

    public func openMenuBarHub(tab: MenuBarHubTab? = nil) {
        menuBarHub.open(tab: tab)
    }

    public func toggleVisibility() {
        if isOrbShown && panel.isVisible {
            hide()
        } else {
            viewModel.previewOrbBriefly(duration: 6.0)
        }
    }

    public func moveVisibleOrigin(to point: CGPoint) {
        let pad = BoundlessTheme.shadowPadding
        panel.setFrameOrigin(NSPoint(x: point.x - pad, y: point.y - pad))
    }

    private func currentCompactTargetSize() -> CGSize {
        viewModel.shouldExpandOrbToPill ? BoundlessTheme.orbPillWindowSize : BoundlessTheme.orbWindowSize
    }

    private func syncOrbPresentation(forceInitial: Bool = false) {
        let shouldShow = viewModel.shouldShowFloatingOrb

        if !shouldShow {
            guard isOrbShown || forceInitial else { return }
            isOrbShown = false
            if viewModel.reduceMotion || forceInitial {
                panel.orderOut(nil)
                panel.alphaValue = 1.0
            } else {
                NSAnimationContext.runAnimationGroup({ ctx in
                    ctx.duration = 0.22
                    panel.animator().alphaValue = 0.0
                }, completionHandler: { [weak self] in
                    Task { @MainActor [weak self] in
                        guard let self = self, !self.viewModel.shouldShowFloatingOrb else { return }
                        self.panel.orderOut(nil)
                        self.panel.alphaValue = 1.0
                    }
                })
            }
            return
        }

        let targetSize = viewModel.isExpanded ? BoundlessTheme.deckWindowSize : currentCompactTargetSize()
        if !isOrbShown || !panel.isVisible {
            isOrbShown = true
            let origin = anchoredOrigin(for: targetSize)
            panel.setFrame(NSRect(origin: origin, size: targetSize), display: true)
            panel.alphaValue = viewModel.reduceMotion ? 1.0 : 0.0
            panel.orderFrontRegardless()
            if !viewModel.reduceMotion {
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.18
                    ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
                    panel.animator().alphaValue = 1.0
                }
            }
        } else if abs(panel.frame.width - targetSize.width) > 0.5 || abs(panel.frame.height - targetSize.height) > 0.5 {
            animateWindowFrame(targetSize: targetSize, allowsKey: viewModel.isExpanded)
        }
    }

    private func updateKeyboardFocusAllowance() {
        if viewModel.isExpanded {
            panel.allowsKeyFocus = true
            panel.makeKey()
        } else {
            panel.allowsKeyFocus = false
            panel.resignKey()
        }
    }

    private func enableTransientKeyboardFocus() {
        if menuBarHub.isOpen {
            menuBarHub.enableKeyboardFocus()
            return
        }
        panel.allowsKeyFocus = true
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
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

    private func animateWindowFrame(targetSize: CGSize, allowsKey: Bool) {
        let targetOrigin = anchoredOrigin(for: targetSize)
        let targetFrame = NSRect(origin: targetOrigin, size: targetSize)
        panel.allowsKeyFocus = allowsKey

        if viewModel.reduceMotion {
            panel.setFrame(targetFrame, display: true)
        } else {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.22
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
                panel.animator().setFrame(targetFrame, display: true)
            }
        }

        if !allowsKey {
            panel.resignKey()
        }
    }

    private static func defaultBottomRightOrigin(for size: CGSize) -> NSPoint {
        let vf = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let pad = BoundlessTheme.shadowPadding
        let x = vf.maxX - size.width + pad - 24
        let y = vf.minY - pad + 26
        return NSPoint(x: x, y: y)
    }
}
