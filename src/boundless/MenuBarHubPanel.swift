import Cocoa
import Combine
import SwiftUI

/// Custom borderless popover panel anchored cleanly beneath the macOS status bar icon.
/// Overrides `acceptsFirstMouse` & key-focus policy so every click lands on the very first press,
/// and handles local `ESC` cleanly even when `CGEventTap` is inactive (e.g. before Accessibility grant).
private final class MenuBarHubPanel: NSPanel {
    var allowsKeyFocus: Bool = false
    var onEscapePressed: (() -> Void)?

    override var canBecomeKey: Bool { allowsKeyFocus }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onEscapePressed?()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown &&
            event.keyCode == 53 &&
            event.modifierFlags.intersection([.command, .control, .option]).isEmpty {
            onEscapePressed?()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 &&
            event.modifierFlags.intersection([.command, .control, .option]).isEmpty {
            onEscapePressed?()
            return
        }
        super.keyDown(with: event)
    }
}

private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Manages the expressive macOS Menu Bar status item + custom frosted-glass Hub dropdown panel.
@MainActor
final class MenuBarHubController {
    private let viewModel: BoundlessViewModel
    private let statusItem: NSStatusItem
    private let panel: MenuBarHubPanel
    private var globalClickMonitor: Any?
    private var cancellables = Set<AnyCancellable>()

    public var windowID: CGWindowID {
        CGWindowID(panel.windowNumber)
    }

    public var isOpen: Bool {
        panel.isVisible && viewModel.isHubOpen
    }

    public var statusButtonFrameOnScreen: CGRect? {
        guard let btn = statusItem.button, let win = btn.window else { return nil }
        return win.convertToScreen(btn.convert(btn.bounds, to: nil))
    }

    init(viewModel: BoundlessViewModel) {
        self.viewModel = viewModel
        self.statusItem = NSStatusBar.system.statusItem(withLength: 26)
        self.statusItem.isVisible = true

        let size = BoundlessTheme.hubWindowSize
        let p = MenuBarHubPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isFloatingPanel = true
        p.level = .statusBar
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = false
        p.hidesOnDeactivate = false
        p.isMovableByWindowBackground = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
        self.panel = p

        p.onEscapePressed = { [weak self] in
            self?.close()
        }

        let hosting = FirstMouseHostingView(rootView: MenuBarHubRootView(viewModel: viewModel))
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        hosting.frame = NSRect(origin: .zero, size: size)
        p.contentView = hosting

        configureStatusButton()
        bindState()
    }

    deinit {
        if let mon = globalClickMonitor {
            NSEvent.removeMonitor(mon)
        }
    }

    private func configureStatusButton() {
        guard let btn = statusItem.button else { return }
        btn.target = self
        btn.action = #selector(handleStatusItemClick(_:))
        btn.sendAction(on: [.leftMouseUp, .rightMouseUp])
        btn.toolTip = "Super Fn · 点击展开光学菜单栏"
        updateStatusIcon()
    }

    private func bindState() {
        viewModel.onRequestHubToggle = { [weak self] in
            self?.toggle()
        }
        viewModel.onRequestHubOpen = { [weak self] tab in
            self?.open(tab: tab)
        }
        viewModel.onRequestHubClose = { [weak self] in
            self?.close()
        }

        Publishers.CombineLatest4(
            viewModel.$isListeningFn,
            viewModel.$magnifier.map { $0.config.enabled }.removeDuplicates(),
            viewModel.$sidecarConfig.map { $0.copilotEnabled }.removeDuplicates(),
            viewModel.$isHubOpen
        )
        .receive(on: DispatchQueue.main)
        .sink { [weak self] _, _, _, _ in
            self?.updateStatusIcon()
        }
        .store(in: &cancellables)
    }

    @objc private func handleStatusItemClick(_ sender: NSStatusBarButton) {
        if let ev = NSApp.currentEvent, ev.type == .rightMouseUp {
            showQuickContextMenu(from: sender)
            return
        }
        toggle()
    }

    public func toggle() {
        if isOpen {
            close()
        } else {
            open()
        }
    }

    public func open(tab: MenuBarHubTab? = nil) {
        if let tab = tab {
            viewModel.hubTab = tab
        }
        positionPanelBelowStatusItem()
        panel.allowsKeyFocus = true
        panel.alphaValue = 0.0
        panel.orderFrontRegardless()
        panel.makeKey()
        viewModel.isHubOpen = true

        if viewModel.reduceMotion {
            panel.alphaValue = 1.0
        } else {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.16
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
                panel.animator().alphaValue = 1.0
            }
        }
        startGlobalDismissMonitor()
    }

    public func close() {
        stopGlobalDismissMonitor()
        let wasKey = panel.isKeyWindow
        viewModel.isHubOpen = false
        panel.makeFirstResponder(nil)
        panel.allowsKeyFocus = false
        panel.resignKey()
        if wasKey && NSApp.isActive && !viewModel.isExpanded {
            NSApp.deactivate()
        }
        if viewModel.reduceMotion {
            panel.orderOut(nil)
            panel.alphaValue = 1.0
        } else {
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.12
                panel.animator().alphaValue = 0.0
            }, completionHandler: { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self = self, !self.viewModel.isHubOpen else { return }
                    self.panel.orderOut(nil)
                    self.panel.alphaValue = 1.0
                }
            })
        }
    }

    public func enableKeyboardFocus() {
        guard panel.isVisible else { return }
        panel.allowsKeyFocus = true
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    private func positionPanelBelowStatusItem() {
        let size = BoundlessTheme.hubWindowSize
        let pad = BoundlessTheme.hubShadowPadding
        let screen = statusItem.button?.window?.screen ?? NSScreen.main ?? NSScreen.screens.first
        let vf = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let fullFrame = screen?.frame ?? vf

        // Fallback neatly to top-right beneath menu bar whenever statusItem frame isn't laid out yet.
        var x: CGFloat = vf.maxX - size.width + pad - 14
        var y: CGFloat = vf.maxY - size.height + pad - 8

        if let btnFrame = statusButtonFrameOnScreen,
           btnFrame.width >= 10,
           btnFrame.minX > vf.minX + 60,
           btnFrame.maxX <= fullFrame.maxX + 2,
           btnFrame.maxY >= vf.maxY - 6 {
            x = btnFrame.midX - size.width * 0.55
            y = btnFrame.minY - size.height + pad - 6
        }

        // Clamp cleanly inside visible screen bounds
        x = min(vf.maxX - size.width + pad - 8, max(vf.minX - pad + 8, x))
        y = max(vf.minY - pad + 8, min(vf.maxY - size.height + pad - 4, y))
        panel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
    }

    private func startGlobalDismissMonitor() {
        stopGlobalDismissMonitor()
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self, self.panel.isVisible else { return }
                let mousePt = NSEvent.mouseLocation
                if let btnRect = self.statusButtonFrameOnScreen, btnRect.insetBy(dx: -4, dy: -4).contains(mousePt) {
                    return
                }
                let visibleRect = self.panel.frame.insetBy(dx: BoundlessTheme.hubShadowPadding - 4, dy: BoundlessTheme.hubShadowPadding - 4)
                if !visibleRect.contains(mousePt) {
                    self.close()
                }
            }
        }
    }

    private func stopGlobalDismissMonitor() {
        if let mon = globalClickMonitor {
            NSEvent.removeMonitor(mon)
            globalClickMonitor = nil
        }
    }

    private func updateStatusIcon() {
        guard let btn = statusItem.button else { return }
        let isListening = viewModel.isListeningFn
        let magOn = viewModel.magnifier.config.enabled
        let coreEnabled = viewModel.sidecarConfig.copilotEnabled

        // Crisp custom 18×18 aperture glyph with optional subtle amber/cyan live dot
        let img = NSImage(size: NSSize(width: 20, height: 18), flipped: false) { rect in
            let center = NSPoint(x: rect.midX, y: rect.midY)
            let ringR: CGFloat = 6.2
            let strokeColor: NSColor
            if !coreEnabled {
                strokeColor = NSColor.labelColor.withAlphaComponent(0.45)
            } else {
                strokeColor = NSColor.labelColor
            }

            // Outer optical aperture ring
            let ring = NSBezierPath(ovalIn: NSRect(x: center.x - ringR, y: center.y - ringR, width: ringR * 2, height: ringR * 2))
            ring.lineWidth = self.viewModel.isHubOpen ? 1.8 : 1.4
            strokeColor.setStroke()
            ring.stroke()

            // Crisp miniature "Fn" mark inside
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 6.8, weight: .bold),
                .foregroundColor: strokeColor,
            ]
            let label = NSString(string: "Fn")
            let textSize = label.size(withAttributes: attrs)
            label.draw(
                at: NSPoint(x: center.x - textSize.width * 0.5, y: center.y - textSize.height * 0.5 + 0.1),
                withAttributes: attrs
            )

            // Semantic status micro-dot (only when listening or magnifier active — zero clutter when idle)
            if isListening || magOn {
                let dotR: CGFloat = 2.6
                let dotRect = NSRect(x: rect.maxX - dotR * 2 - 0.5, y: rect.maxY - dotR * 2 - 0.5, width: dotR * 2, height: dotR * 2)
                let dotColor = isListening
                    ? NSColor(red: 0.949, green: 0.706, blue: 0.302, alpha: 1.0)
                    : NSColor(red: 0.310, green: 0.851, blue: 0.875, alpha: 1.0)
                dotColor.setFill()
                NSBezierPath(ovalIn: dotRect).fill()
            }
            return true
        }
        img.isTemplate = !(isListening || magOn)
        btn.image = img
        btn.title = ""
        btn.appearsDisabled = false
    }

    private func showQuickContextMenu(from button: NSStatusBarButton) {
        if isOpen {
            close()
        }
        let menu = NSMenu()
        let openItem = NSMenuItem(title: "打开光学菜单栏面板", action: #selector(ctxOpenHub), keyEquivalent: "")
        let magItem = NSMenuItem(
            title: viewModel.magnifier.config.enabled ? "关闭光标放大镜 (⌥⌘Z)" : "开启光标放大镜 (⌥⌘Z)",
            action: #selector(ctxToggleMag),
            keyEquivalent: ""
        )
        let orbMenu = NSMenu()
        for mode in OrbDisplayMode.allCases {
            let mi = NSMenuItem(title: mode.title, action: #selector(ctxSetOrbMode(_:)), keyEquivalent: "")
            mi.representedObject = mode.rawValue
            mi.state = (viewModel.orbDisplayMode == mode) ? .on : .off
            mi.target = self
            orbMenu.addItem(mi)
        }
        let orbRoot = NSMenuItem(title: "桌面小光球", action: nil, keyEquivalent: "")
        orbRoot.submenu = orbMenu
        let quitItem = NSMenuItem(title: "退出 Super Fn", action: #selector(ctxQuit), keyEquivalent: "q")

        for item in [openItem, magItem, quitItem] { item.target = self }
        menu.addItem(openItem)
        menu.addItem(magItem)
        menu.addItem(orbRoot)
        menu.addItem(.separator())
        menu.addItem(quitItem)
        statusItem.menu = menu
        button.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func ctxOpenHub() { open() }
    @objc private func ctxToggleMag() { viewModel.toggleMagnifier() }
    @objc private func ctxQuit() { viewModel.requestQuit() }

    @objc private func ctxSetOrbMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let mode = OrbDisplayMode(rawValue: raw) else { return }
        viewModel.setOrbDisplayMode(mode)
    }
}
