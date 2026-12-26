import Cocoa
import SwiftUI

/// Design Token System for Super Fn (Quiet Optical-Acoustic Instrument)
/// Direction: Less is more — disciplined frosted obsidian canvas, hairline prism bevel,
/// with visual brilliance concentrated inside the Menu Bar Hub's aperture hero.
public enum BoundlessTheme {
    // MARK: - Core Color Tokens (Disciplined, High-Contrast)
    /// `#0B0E14` — Calm translucent obsidian glass base over native macOS blur
    static let glassVoid = Color(red: 0.043, green: 0.055, blue: 0.078)
    /// `#DCE7FF` — Hairline Fresnel edge highlight (never noisy neon)
    static let prismEdge = Color(red: 0.863, green: 0.906, blue: 1.000)
    /// `#F2F5FA` — Crisp porcelain ink
    static let porcelainInk = Color(red: 0.949, green: 0.961, blue: 0.980)
    /// `#8D98AB` — Restrained secondary label slate
    static let mistSlate = Color(red: 0.553, green: 0.596, blue: 0.671)
    /// `#F2B44D` — Focal Amber: reserved strictly for listening, fired intents, and pending permissions
    static let focalAmber = Color(red: 0.949, green: 0.706, blue: 0.302)
    /// `#4FD9DF` — Optic Cyan: reserved strictly for magnifier active state and live readiness
    static let opticCyan = Color(red: 0.310, green: 0.851, blue: 0.875)

    // Derived semantic accents
    static let jadeReady = Color(red: 0.380, green: 0.855, blue: 0.665)
    static let coralAlert = Color(red: 0.935, green: 0.440, blue: 0.440)
    /// Soft indigo used exclusively inside the Menu Bar Hub hero aurora
    static let irisBloom = Color(red: 0.440, green: 0.510, blue: 0.960)

    // MARK: - Restrained Optical Gradients
    /// Quiet hairline bevel for everyday surfaces (less rainbow, more machined glass)
    static let quietRimGradient = LinearGradient(
        colors: [
            prismEdge.opacity(0.28),
            prismEdge.opacity(0.11),
            prismEdge.opacity(0.06),
            prismEdge.opacity(0.18),
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    /// Multicoat prism rim reserved for the featured Menu Bar Hub popover & orb edge
    static let multicoatRimGradient = LinearGradient(
        colors: [
            opticCyan.opacity(0.42),
            prismEdge.opacity(0.24),
            prismEdge.opacity(0.08),
            focalAmber.opacity(0.28),
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let activeListeningRimGradient = LinearGradient(
        colors: [
            focalAmber.opacity(0.85),
            prismEdge.opacity(0.55),
            opticCyan.opacity(0.62),
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let topSpecularSheen = LinearGradient(
        colors: [
            prismEdge.opacity(0.09),
            Color.clear,
        ],
        startPoint: .top,
        endPoint: .center
    )

    /// Expressive aurora reserved solely for the Menu Bar Hub's top aperture banner
    static let hubHeroWash = LinearGradient(
        colors: [
            opticCyan.opacity(0.22),
            irisBloom.opacity(0.16),
            focalAmber.opacity(0.14),
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    // MARK: - Surface Fills (Minimal Flat Layering)
    static let surfaceQuiet = Color.white.opacity(0.045)
    static let surfaceHover = Color.white.opacity(0.085)
    static let surfaceRecessed = Color.black.opacity(0.22)
    static let hairline = prismEdge.opacity(0.09)

    // MARK: - Spatial Dimensions
    static let shadowPadding: CGFloat = 18.0
    static let hubShadowPadding: CGFloat = 16.0

    /// Ultra-compact floating micro-orb (replaces the bulky always-on bar)
    static let orbSize = CGSize(width: 46, height: 46)
    /// Sleek transient feedback pill shown only while listening or displaying a brief pulse
    static let orbPillSize = CGSize(width: 244, height: 46)
    /// Compact capsule dimension retained for test compatibility & deck anchor reference
    static let capsuleSize = CGSize(width: 244, height: 46)
    /// Expanded standalone micro-deck (cleaner, calmer, room for region-first optics)
    static let deckSize = CGSize(width: 392, height: 590)
    /// Rich Menu Bar Hub panel dropped directly beneath the macOS status item (zero-clip one-screen fit)
    static let hubSize = CGSize(width: 384, height: 626)

    static var orbWindowSize: CGSize {
        CGSize(width: orbSize.width + shadowPadding * 2, height: orbSize.height + shadowPadding * 2)
    }

    static var orbPillWindowSize: CGSize {
        CGSize(width: orbPillSize.width + shadowPadding * 2, height: orbPillSize.height + shadowPadding * 2)
    }

    static var capsuleWindowSize: CGSize {
        orbPillWindowSize
    }

    static var deckWindowSize: CGSize {
        CGSize(width: deckSize.width + shadowPadding * 2, height: deckSize.height + shadowPadding * 2)
    }

    static var hubWindowSize: CGSize {
        CGSize(width: hubSize.width + hubShadowPadding * 2, height: hubSize.height + hubShadowPadding * 2)
    }

    // MARK: - Typography Scale
    static func displayMetric(_ size: CGFloat = 15) -> Font {
        .system(size: size, weight: .semibold, design: .rounded).monospacedDigit()
    }

    static func bodyTitle(_ size: CGFloat = 13) -> Font {
        .system(size: size, weight: .semibold, design: .default)
    }

    static func bodyCopy(_ size: CGFloat = 12) -> Font {
        .system(size: size, weight: .regular, design: .default)
    }

    static func monoCaption(_ size: CGFloat = 10.5) -> Font {
        .system(size: size, weight: .medium, design: .monospaced)
    }
}

/// Real macOS live behind-window frosted glass (`NSVisualEffectView`) wrapped for SwiftUI.
struct OpticalBlurBackdrop: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow
    var cornerRadius: CGFloat

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        view.wantsLayer = true
        view.layer?.cornerRadius = cornerRadius
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = true
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.layer?.cornerRadius = cornerRadius
    }
}
