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

/// Subclass of `NSHostingView` that accepts the very first click even when Super Fn
/// is not the active app, guaranteeing 100% single-click responsiveness on every button & tab.
private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Transparent hosting view that handles smooth dragging on empty/header areas (with a 4pt click
/// threshold so clicks are never swallowed into drags) and instant mouse-wheel region resizing.
private final class BoundlessInteractionView<Content: View>: NSView {
    private let hostingView: FirstMouseHostingView<Content>
    private var dragStartScreenPoint: NSPoint?
    private var dragStartWindowOrigin: NSPoint?
    private var didCrossDragThreshold: Bool = false
    var onWheelAreaDelta: ((Double, Double) -> Void)?

    init(rootView: Content) {
        self.hostingView = FirstMouseHostingView(rootView: rootView)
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
        // Gentle scroll wheel over the ambient capsule resizes the reading pane region immediately.
        let dy = event.scrollingDeltaY
        if abs(dy) > 0.25 {
            let dir = dy > 0 ? 1.0 : -1.0
            onWheelAreaDelta?(dir * 48.0, dir * 30.0)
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

/// Manages the completely frameless floating Super Fn host window + minimal macOS menu bar anchor.
@MainActor
final class BoundlessWindowController {
    private let viewModel: BoundlessViewModel
    private let panel: BoundlessHostPanel
    private var statusItem: NSStatusItem?
    private var isWindowShown: Bool = false

    public var onQuitRequested: (() -> Void)?

    public var windowID: CGWindowID {
        CGWindowID(panel.windowNumber)
    }

    public var visibleContentFrame: CGRect? {
        guard isWindowShown, panel.isVisible else { return nil }
        return panel.frame.insetBy(dx: BoundlessTheme.shadowPadding, dy: BoundlessTheme.shadowPadding)
    }

    init(viewModel: BoundlessViewModel) {
        self.viewModel = viewModel

        let initialSize = BoundlessTheme.capsuleWindowSize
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

        let rootView = BoundlessRootView(viewModel: viewModel)
        let interactionView = BoundlessInteractionView(rootView: rootView)
        interactionView.frame = NSRect(origin: .zero, size: initialSize)
        interactionView.onWheelAreaDelta = { [weak viewModel] dw, dh in
            Task { @MainActor in
                guard let vm = viewModel, !vm.isExpanded else { return }
                if !vm.magnifier.config.enabled {
                    vm.patchMagnifier(MagnifierConfigPatch(enabled: true), flash: false)
                }
                vm.stepMagnifierArea(deltaWidth: dw, deltaHeight: dh)
            }
        }
        p.contentView = interactionView

        viewModel.onExpansionChanged = { [weak self] expanded in
            self?.animateWindowFrame(expanded: expanded)
        }
        viewModel.onRequestKeyboardFocus = { [weak self] in
            self?.enableTransientKeyboardFocus()
        }

        setupMenuBarAnchor()
    }

    public func show() {
        panel.orderFrontRegardless()
        isWindowShown = true
    }

    public func hide() {
        panel.orderOut(nil)
        isWindowShown = false
    }

    public func toggleVisibility() {
        if isWindowShown && panel.isVisible {
            hide()
        } else {
            show()
        }
    }

    /// Positions the visible capsule/deck cleanly on screen (helpful for initial placement & edge clamping).
    public func moveVisibleOrigin(to point: CGPoint) {
        let pad = BoundlessTheme.shadowPadding
        panel.setFrameOrigin(NSPoint(x: point.x - pad, y: point.y - pad))
    }

    private func enableTransientKeyboardFocus() {
        panel.allowsKeyFocus = true
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    /// Spatially continuous anchor expansion: grows upward and slightly inward from the capsule's bottom-right anchor
    /// so the user's eyes and pointer never lose their place.
    private func animateWindowFrame(expanded: Bool) {
        let current = panel.frame
        let targetSize = expanded ? BoundlessTheme.deckWindowSize : BoundlessTheme.capsuleWindowSize
        let screenFrame = (panel.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let pad = BoundlessTheme.shadowPadding

        // Keep the right edge & bottom edge anchored when growing/shrinking!
        var newX = current.maxX - targetSize.width
        var newY = current.minY

        let minX = screenFrame.minX - pad + 10
        let maxX = screenFrame.maxX - targetSize.width + pad - 10
        let minY = screenFrame.minY - pad + 10
        let maxY = screenFrame.maxY - targetSize.height + pad - 10
        newX = min(maxX, max(minX, newX))
        newY = min(maxY, max(minY, newY))

        let targetFrame = NSRect(x: newX, y: newY, width: targetSize.width, height: targetSize.height)
        if !expanded {
            panel.allowsKeyFocus = false
            panel.resignKey()
        }

        if viewModel.reduceMotion {
            panel.setFrame(targetFrame, display: true)
        } else {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.24
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
                panel.animator().setFrame(targetFrame, display: true)
            }
        }
    }

    private func setupMenuBarAnchor() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let btn = item.button {
            if let img = NSImage(systemSymbolName: "sparkle.magnifyingglass", accessibilityDescription: "Super Fn") {
                img.isTemplate = true
                btn.image = img
            } else {
                btn.title = "Fn"
            }
            btn.toolTip = "Super Fn · 超级 Fn 无界助手"
        }

        let menu = NSMenu()
        let toggleShow = NSMenuItem(title: "显示 / 隐藏 超级 Fn 微核", action: #selector(MenuTarget.toggleShow), keyEquivalent: "")
        let toggleDeck = NSMenuItem(title: "展开 / 收起 光学微盘", action: #selector(MenuTarget.toggleDeck), keyEquivalent: "")
        let toggleMag = NSMenuItem(title: "开关 光标放大镜 (⌥⌘Z)", action: #selector(MenuTarget.toggleMag), keyEquivalent: "")
        let quitItem = NSMenuItem(title: "退出 Super Fn", action: #selector(MenuTarget.quitApp), keyEquivalent: "q")

        let target = MenuTarget(controller: self, viewModel: viewModel)
        objc_setAssociatedObject(menu, "superFnMenuTarget", target, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        for mi in [toggleShow, toggleDeck, toggleMag, quitItem] {
            mi.target = target
        }

        menu.addItem(toggleShow)
        menu.addItem(toggleDeck)
        menu.addItem(toggleMag)
        menu.addItem(.separator())
        menu.addItem(quitItem)
        item.menu = menu
        self.statusItem = item
    }

    private static func defaultBottomRightOrigin(for size: CGSize) -> NSPoint {
        let vf = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let pad = BoundlessTheme.shadowPadding
        let x = vf.maxX - size.width + pad - 24
        let y = vf.minY - pad + 26
        return NSPoint(x: x, y: y)
    }

    @objc private final class MenuTarget: NSObject {
        weak var controller: BoundlessWindowController?
        weak var viewModel: BoundlessViewModel?

        init(controller: BoundlessWindowController, viewModel: BoundlessViewModel) {
            self.controller = controller
            self.viewModel = viewModel
        }

        @objc func toggleShow() {
            Task { @MainActor in controller?.toggleVisibility() }
        }

        @objc func toggleDeck() {
            Task { @MainActor in
                controller?.show()
                viewModel?.toggleExpanded()
            }
        }

        @objc func toggleMag() {
            Task { @MainActor in viewModel?.toggleMagnifier() }
        }

        @objc func quitApp() {
            Task { @MainActor in controller?.onQuitRequested?() }
        }
    }
}
