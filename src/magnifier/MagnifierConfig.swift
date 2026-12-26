import Foundation
import CoreGraphics

/// Visual shape of the optical magnifier lens.
public enum LensShape: String, Codable, CaseIterable, Equatable, Sendable {
    case roundedRect
    case circle

    public var displayName: String {
        switch self {
        case .roundedRect: return "圆角视窗"
        case .circle: return "圆形镜片"
        }
    }
}

/// How the lens positions itself relative to the physical cursor.
public enum LensPlacementMode: String, Codable, CaseIterable, Equatable, Sendable {
    /// Lens centers directly on the cursor so the magnified center aligns 1:1 with the click hotspot.
    case centered
    /// Lens floats smoothly above-right (auto-flipping near edges) to leave the unmagnified area visible.
    case smartOffset

    public var displayName: String {
        switch self {
        case .centered: return "跟随居中"
        case .smartOffset: return "偏置避让"
        }
    }
}

/// Crosshair reticle behavior inside the lens.
public enum CrosshairMode: String, Codable, CaseIterable, Equatable, Sendable {
    /// Automatically appears only when the cursor is offset from lens center (edge-clamped or smartOffset).
    case auto
    /// Always draws a subtle optical center dot at the exact mapped cursor point.
    case always
    /// Never draws a reticle.
    case off

    public var displayName: String {
        switch self {
        case .auto: return "边缘自动"
        case .always: return "常显准星"
        case .off: return "隐藏"
        }
    }
}

/// One-click spatial footprint presets so users sitting far from the screen can feel out the ideal area instantly.
public enum LensSizePreset: String, Codable, CaseIterable, Equatable, Sendable {
    case compact
    case balanced
    case large
    case codeStrip

    public var shortLabel: String {
        switch self {
        case .compact: return "精读"
        case .balanced: return "适中"
        case .large: return "大视野"
        case .codeStrip: return "宽幅"
        }
    }

    public var subtitle: String {
        switch self {
        case .compact: return "词条与小图标"
        case .balanced: return "日常远距阅读"
        case .large: return "整段内容与面板"
        case .codeStrip: return "代码行与表格"
        }
    }

    public var lensSize: CGSize {
        switch self {
        case .compact: return CGSize(width: 240, height: 160)
        case .balanced: return CGSize(width: 360, height: 230)
        case .large: return CGSize(width: 480, height: 310)
        case .codeStrip: return CGSize(width: 580, height: 210)
        }
    }

    public static func matching(width: Double, height: Double, tolerance: Double = 6.0) -> LensSizePreset? {
        for preset in allCases {
            if abs(preset.lensSize.width - width) <= tolerance &&
                abs(preset.lensSize.height - height) <= tolerance {
                return preset
            }
        }
        return nil
    }
}

/// Persistent configuration for the standalone Cursor Magnifier module.
/// Kept completely independent from `SidecarConfig` so parallel worktrees never collide,
/// while structured as a clean Codable value type for effortless future embedding.
public struct MagnifierConfig: Codable, Equatable, Sendable {
    public static let minWidth: Double = 160
    public static let maxWidth: Double = 760
    public static let minHeight: Double = 120
    public static let maxHeight: Double = 520
    public static let minZoom: Double = 1.3
    public static let maxZoom: Double = 6.0
    public static let defaultPort: Int = 18769

    public var enabled: Bool = true
    public var lensWidth: Double = 360
    public var lensHeight: Double = 230
    public var zoomFactor: Double = 2.2
    public var shape: LensShape = .roundedRect
    public var placement: LensPlacementMode = .centered
    public var crosshair: CrosshairMode = .auto
    public var showControlPanelOnLaunch: Bool = true
    public var controlPanelExpanded: Bool = false
    public var crispPixelMode: Bool = false
    public var httpPort: Int = MagnifierConfig.defaultPort

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        lensWidth = try c.decodeIfPresent(Double.self, forKey: .lensWidth) ?? 360
        lensHeight = try c.decodeIfPresent(Double.self, forKey: .lensHeight) ?? 230
        zoomFactor = try c.decodeIfPresent(Double.self, forKey: .zoomFactor) ?? 2.2
        shape = try c.decodeIfPresent(LensShape.self, forKey: .shape) ?? .roundedRect
        placement = try c.decodeIfPresent(LensPlacementMode.self, forKey: .placement) ?? .centered
        crosshair = try c.decodeIfPresent(CrosshairMode.self, forKey: .crosshair) ?? .auto
        showControlPanelOnLaunch = try c.decodeIfPresent(Bool.self, forKey: .showControlPanelOnLaunch) ?? true
        controlPanelExpanded = try c.decodeIfPresent(Bool.self, forKey: .controlPanelExpanded) ?? false
        crispPixelMode = try c.decodeIfPresent(Bool.self, forKey: .crispPixelMode) ?? false
        httpPort = try c.decodeIfPresent(Int.self, forKey: .httpPort) ?? MagnifierConfig.defaultPort
        sanitize()
    }

    public mutating func sanitize() {
        lensWidth = min(Self.maxWidth, max(Self.minWidth, (lensWidth / 2.0).rounded() * 2.0))
        lensHeight = min(Self.maxHeight, max(Self.minHeight, (lensHeight / 2.0).rounded() * 2.0))
        zoomFactor = min(Self.maxZoom, max(Self.minZoom, (zoomFactor * 10.0).rounded() / 10.0))
        if httpPort < 1024 || httpPort > 65535 {
            httpPort = Self.defaultPort
        }
    }

    public mutating func applyPreset(_ preset: LensSizePreset) {
        lensWidth = Double(preset.lensSize.width)
        lensHeight = Double(preset.lensSize.height)
        sanitize()
    }

    public mutating func stepZoom(delta: Double) {
        zoomFactor += delta
        sanitize()
    }

    public mutating func stepSize(deltaWidth: Double, deltaHeight: Double) {
        lensWidth += deltaWidth
        lensHeight += deltaHeight
        sanitize()
    }

    /// For circle mode, effective lens size is a square based on the shorter-to-average diameter,
    /// clamped within allowed bounds so switching between roundedRect and circle feels balanced.
    public var effectiveLensSize: CGSize {
        switch shape {
        case .roundedRect:
            return CGSize(width: lensWidth, height: lensHeight)
        case .circle:
            let side = min(Self.maxHeight, max(Self.minHeight, ((lensWidth + lensHeight) * 0.5).rounded()))
            return CGSize(width: side, height: side)
        }
    }

    /// Logical screen area (in points) actually captured around the cursor before magnification.
    public var effectiveSourceSize: CGSize {
        let lens = effectiveLensSize
        return CGSize(
            width: max(24.0, lens.width / zoomFactor),
            height: max(24.0, lens.height / zoomFactor)
        )
    }

    public var activePreset: LensSizePreset? {
        LensSizePreset.matching(width: lensWidth, height: lensHeight)
    }

    public static var defaultPath: String {
        NSHomeDirectory() + "/.config/voice-mouse/magnifier.json"
    }

    public static func load(from path: String = MagnifierConfig.defaultPath) -> MagnifierConfig {
        let url = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return MagnifierConfig()
        }
        do {
            let data = try Data(contentsOf: url)
            var cfg = try JSONDecoder().decode(MagnifierConfig.self, from: data)
            cfg.sanitize()
            return cfg
        } catch {
            return MagnifierConfig()
        }
    }

    @discardableResult
    public func save(to path: String = MagnifierConfig.defaultPath) -> Bool {
        let url = URL(fileURLWithPath: path)
        let dir = url.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(self)
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }
}

/// Partial update payload for optimistic HTTP/UI mutations.
public struct MagnifierConfigPatch: Codable, Sendable {
    public var enabled: Bool?
    public var lensWidth: Double?
    public var lensHeight: Double?
    public var zoomFactor: Double?
    public var shape: LensShape?
    public var placement: LensPlacementMode?
    public var crosshair: CrosshairMode?
    public var controlPanelExpanded: Bool?
    public var crispPixelMode: Bool?

    public init(
        enabled: Bool? = nil,
        lensWidth: Double? = nil,
        lensHeight: Double? = nil,
        zoomFactor: Double? = nil,
        shape: LensShape? = nil,
        placement: LensPlacementMode? = nil,
        crosshair: CrosshairMode? = nil,
        controlPanelExpanded: Bool? = nil,
        crispPixelMode: Bool? = nil
    ) {
        self.enabled = enabled
        self.lensWidth = lensWidth
        self.lensHeight = lensHeight
        self.zoomFactor = zoomFactor
        self.shape = shape
        self.placement = placement
        self.crosshair = crosshair
        self.controlPanelExpanded = controlPanelExpanded
        self.crispPixelMode = crispPixelMode
    }

    public func apply(to config: inout MagnifierConfig) {
        if let v = enabled { config.enabled = v }
        if let v = lensWidth { config.lensWidth = v }
        if let v = lensHeight { config.lensHeight = v }
        if let v = zoomFactor { config.zoomFactor = v }
        if let v = shape { config.shape = v }
        if let v = placement { config.placement = v }
        if let v = crosshair { config.crosshair = v }
        if let v = controlPanelExpanded { config.controlPanelExpanded = v }
        if let v = crispPixelMode { config.crispPixelMode = v }
        config.sanitize()
    }
}

/// Screen capture permission lifecycle state.
public enum CapturePermissionState: String, Codable, Equatable, Sendable {
    case granted
    case deniedWaiting
    case capturing
    case error

    public var label: String {
        switch self {
        case .granted: return "权限就绪"
        case .deniedWaiting: return "等待屏幕录制授权"
        case .capturing: return "实时采样中"
        case .error: return "采集重试中"
        }
    }
}

/// Live runtime status snapshot exposed to both the native panel and local HTTP API.
public struct MagnifierRuntimeSnapshot: Codable, Equatable, Sendable {
    public let pid: Int32
    public let port: Int
    public let lockPath: String
    public let permissionState: CapturePermissionState
    public let permissionGranted: Bool
    public let refreshTier: String
    public let targetFPS: Int
    public let activeDisplayID: UInt32
    public let activeDisplayWidth: Double
    public let activeDisplayHeight: Double
    public let lensVisible: Bool
    public let excludedWindowCount: Int
    public let lastError: String?
    public let config: MagnifierConfig

    public init(
        pid: Int32,
        port: Int,
        lockPath: String,
        permissionState: CapturePermissionState,
        permissionGranted: Bool,
        refreshTier: String,
        targetFPS: Int,
        activeDisplayID: UInt32,
        activeDisplayWidth: Double,
        activeDisplayHeight: Double,
        lensVisible: Bool,
        excludedWindowCount: Int,
        lastError: String?,
        config: MagnifierConfig
    ) {
        self.pid = pid
        self.port = port
        self.lockPath = lockPath
        self.permissionState = permissionState
        self.permissionGranted = permissionGranted
        self.refreshTier = refreshTier
        self.targetFPS = targetFPS
        self.activeDisplayID = activeDisplayID
        self.activeDisplayWidth = activeDisplayWidth
        self.activeDisplayHeight = activeDisplayHeight
        self.lensVisible = lensVisible
        self.excludedWindowCount = excludedWindowCount
        self.lastError = lastError
        self.config = config
    }
}
