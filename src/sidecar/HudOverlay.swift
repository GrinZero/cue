import Cocoa

private final class NonActivatingHudPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Minimal non-activating floating pill HUD at bottom-center of screen.
/// ONLY shown for 0.65s when a voice command actually triggers a rewrite; completely silent during normal dictation.
final class HudOverlayController {
    private var panel: NonActivatingHudPanel?
    private var label: NSTextField?
    private var hideWorkItem: DispatchWorkItem?

    func show(message: String, duration: TimeInterval = 0.65) {
        DispatchQueue.main.async { [weak self] in
            self?.showOnMain(message: message, duration: duration)
        }
    }

    private func ensurePanel() -> (NonActivatingHudPanel, NSTextField) {
        if let p = panel, let l = label {
            return (p, l)
        }

        let p = NonActivatingHudPanel(
            contentRect: NSRect(x: 0, y: 0, width: 220, height: 40),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isFloatingPanel = true
        p.level = .statusBar
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = true
        p.ignoresMouseEvents = true
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        let container = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: 220, height: 40))
        container.material = .hudWindow
        container.blendingMode = .behindWindow
        container.state = .active
        container.wantsLayer = true
        container.layer?.cornerRadius = 20
        container.layer?.masksToBounds = true
        container.layer?.borderWidth = 0.75
        container.layer?.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor

        let tf = NSTextField(labelWithString: "")
        tf.font = NSFont.systemFont(ofSize: 14, weight: .semibold)
        tf.textColor = .white
        tf.alignment = .center
        tf.lineBreakMode = .byTruncatingTail
        tf.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(tf)
        NSLayoutConstraint.activate([
            tf.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            tf.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            tf.leadingAnchor.constraint(greaterThanOrEqualTo: container.leadingAnchor, constant: 18),
            tf.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -18),
        ])

        p.contentView = container
        self.panel = p
        self.label = tf
        return (p, tf)
    }

    private func showOnMain(message: String, duration: TimeInterval) {
        hideWorkItem?.cancel()
        let (p, tf) = ensurePanel()
        tf.stringValue = message
        tf.sizeToFit()

        let pillWidth = max(148.0, min(360.0, tf.frame.width + 44.0))
        let pillHeight: CGFloat = 40.0

        let screen = NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let x = visible.midX - pillWidth / 2.0
        let y = visible.minY + 64.0

        p.setFrame(NSRect(x: x, y: y, width: pillWidth, height: pillHeight), display: true)
        p.contentView?.frame = NSRect(x: 0, y: 0, width: pillWidth, height: pillHeight)
        p.alphaValue = 0.0
        p.orderFrontRegardless()

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.10
            p.animator().alphaValue = 0.96
        }

        let work = DispatchWorkItem { [weak p] in
            guard let p = p else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.16
                p.animator().alphaValue = 0.0
            }, completionHandler: {
                p.orderOut(nil)
            })
        }
        hideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }
}
