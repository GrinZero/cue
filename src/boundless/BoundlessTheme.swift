import Cocoa
import SwiftUI

/// Design Token System for Super Fn (Boundless Optical-Acoustic Artifact)
/// Palette: Translucent Optical Obsidian-Mist + Glacial Prism Edge + Focal Amber + Optic Cyan.
/// Explicitly avoids opaque boxed dashboards, neon-on-black templates, and cramped sub-10pt typography.
public enum BoundlessTheme {
    // MARK: - 6 Named Color Tokens
    /// `#0E1117` — Deep translucent optical glass base (layered over real macOS behind-window blur)
    static let glassVoid = Color(red: 0.055, green: 0.067, blue: 0.090)
    /// `#DCE7FF` — Razor-thin Fresnel refraction highlight along optical glass bevels
    static let prismEdge = Color(red: 0.863, green: 0.906, blue: 1.000)
    /// `#F4F7FB` — High-contrast porcelain ink, crisp even from across the desk
    static let porcelainInk = Color(red: 0.957, green: 0.969, blue: 0.984)
    /// `#929EB3` — Disciplined secondary annotation & optical scale markings
    static let mistSlate = Color(red: 0.573, green: 0.620, blue: 0.702)
    /// `#F2B44D` — Focal Amber: reserved for live Fn listening, calibration feedback & fired intent
    static let focalAmber = Color(red: 0.949, green: 0.706, blue: 0.302)
    /// `#5CE1E6` — Optic Cyan: optical lens active state & multicoat lens refraction accent
    static let opticCyan = Color(red: 0.361, green: 0.882, blue: 0.902)

    // Semantic accents derived strictly from the 6 core tokens
    static let jadeReady = Color(red: 0.420, green: 0.875, blue: 0.690)
    static let coralAlert = Color(red: 0.945, green: 0.455, blue: 0.455)

    // MARK: - Optical Multicoat Gradients
    /// Signature camera-lens multicoat rim gradient (top-left cyan -> glacial porcelain -> bottom-right warm amber)
    static let multicoatRimGradient = LinearGradient(
        colors: [
            opticCyan.opacity(0.65),
            prismEdge.opacity(0.42),
            prismEdge.opacity(0.10),
            focalAmber.opacity(0.45),
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let activeListeningRimGradient = LinearGradient(
        colors: [
            focalAmber.opacity(0.95),
            prismEdge.opacity(0.75),
            opticCyan.opacity(0.85),
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let topSpecularSheen = LinearGradient(
        colors: [
            prismEdge.opacity(0.18),
            opticCyan.opacity(0.05),
            Color.clear,
        ],
        startPoint: .top,
        endPoint: .bottom
    )

    // MARK: - Spatial Dimensions (Compact, Far-View Readable)
    static let shadowPadding: CGFloat = 22.0
    static let capsuleSize = CGSize(width: 336, height: 60)
    static let deckSize = CGSize(width: 392, height: 568)

    static var capsuleWindowSize: CGSize {
        CGSize(width: capsuleSize.width + shadowPadding * 2, height: capsuleSize.height + shadowPadding * 2)
    }

    static var deckWindowSize: CGSize {
        CGSize(width: deckSize.width + shadowPadding * 2, height: deckSize.height + shadowPadding * 2)
    }

    // MARK: - Typography Scale (Legible from Distance)
    static func displayMetric(_ size: CGFloat = 15) -> Font {
        .system(size: size, weight: .semibold, design: .rounded).monospacedDigit()
    }

    static func bodyTitle(_ size: CGFloat = 13.5) -> Font {
        .system(size: size, weight: .semibold, design: .default)
    }

    static func bodyCopy(_ size: CGFloat = 12) -> Font {
        .system(size: size, weight: .regular, design: .default)
    }

    static func monoCaption(_ size: CGFloat = 11) -> Font {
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
