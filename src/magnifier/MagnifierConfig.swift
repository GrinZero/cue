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

/// How the magnified viewport responds when the user moves the pointer.
public enum LensTrackingMode: String, Codable, CaseIterable, Equatable, Sendable {
    /// Locks viewport in place on open; pointer moves freely inside the central safe zone (~78%)
    /// while viewport stays completely still; pushing against the safe-zone boundary smoothly pans ("edge push").
    case deadzonePush
    /// Legacy continuous zero-parallax follow (lens tracks cursor on every frame).
    case continuousFollow

    public var displayName: String {
        switch self {
        case .deadzonePush: return "定锚推墙"
        case .continuousFollow: return "实时跟随"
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

/// One-click spatial footprint presets so users sitting far from the screen can pick a reading pane instantly.
public enum LensSizePreset: String, Codable, CaseIterable, Equatable, Sendable {
    case compact
    case balanced
    case large
    case codeStrip

    public var shortLabel: String {
        switch self {
        case .compact: return "卡片"
        case .balanced: return "整段"
        case .large: return "大屏"
        case .codeStrip: return "宽幅"
        }
    }

    public var subtitle: String {
        switch self {
        case .compact: return "词条与小控件"
        case .balanced: return "日常远距阅读"
        case .large: return "大段文档与网页"
        case .codeStrip: return "宽行代码与表格"
        }
    }

    public var lensSize: CGSize {
        switch self {
        case .compact: return CGSize(width: 560, height: 350)
        case .balanced: return CGSize(width: 960, height: 600)
        case .large: return CGSize(width: 1360, height: 850)
        case .codeStrip: return CGSize(width: 1520, height: 520)
        }
    }

    public static func matching(width: Double, height: Double, tolerance: Double = 10.0) -> LensSizePreset? {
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
/// Region-first philosophy: the reading pane footprint (`lensWidth × lensHeight`) is the primary control axis,
/// while magnification stays in a gentle, natural far-view reading range (`1.10×–2.20×`, default `1.25×`).
public struct MagnifierConfig: Codable, Equatable, Sendable {
    public static let currentSchemaVersion: Int = 2

    public static let minWidth: Double = 220
    public static let maxWidth: Double = 2240
    public static let minHeight: Double = 140
    public static let maxHeight: Double = 1400
    public static let defaultWidth: Double = 960
    public static let defaultHeight: Double = 600
    public static let wheelCloseThresholdWidth: Double = 380
    public static let wheelCloseThresholdHeight: Double = 240
    public static let wheelEnlargeWidthStep: Double = 128
    public static let wheelShrinkWidthStep: Double = 192

    public static let minZoom: Double = 1.10
    public static let maxZoom: Double = 3.00
    public static let defaultZoom: Double = 1.25
    public static let minDeadzoneRatio: Double = 0.55
    public static let maxDeadzoneRatio: Double = 0.90
    public static let defaultDeadzoneRatio: Double = 0.78
    public static let defaultPort: Int = 18769

    public var schemaVersion: Int = MagnifierConfig.currentSchemaVersion
    /// Master feature switch allowing users to completely disable screen/cursor magnification (zero hooks/window/capture).
    public var featureEnabled: Bool = true
    public var enabled: Bool = true
    public var lensWidth: Double = MagnifierConfig.defaultWidth
    public var lensHeight: Double = MagnifierConfig.defaultHeight
    public var zoomFactor: Double = MagnifierConfig.defaultZoom
    public var shape: LensShape = .roundedRect
    public var placement: LensPlacementMode = .centered
    public var trackingMode: LensTrackingMode = .deadzonePush
    public var deadzoneRatio: Double = MagnifierConfig.defaultDeadzoneRatio
    public var showSafeZoneOverlay: Bool = false
    public var crosshair: CrosshairMode = .auto
    public var pinned: Bool = false
    public var pinnedCenterX: Double? = nil
    public var pinnedCenterY: Double? = nil
    public var showControlPanelOnLaunch: Bool = true
    public var controlPanelExpanded: Bool = false
    public var crispPixelMode: Bool = false
    public var httpPort: Int = MagnifierConfig.defaultPort

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        featureEnabled = try c.decodeIfPresent(Bool.self, forKey: .featureEnabled) ?? true
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        lensWidth = try c.decodeIfPresent(Double.self, forKey: .lensWidth) ?? Self.defaultWidth
        lensHeight = try c.decodeIfPresent(Double.self, forKey: .lensHeight) ?? Self.defaultHeight
        zoomFactor = try c.decodeIfPresent(Double.self, forKey: .zoomFactor) ?? Self.defaultZoom
        shape = try c.decodeIfPresent(LensShape.self, forKey: .shape) ?? .roundedRect
        placement = try c.decodeIfPresent(LensPlacementMode.self, forKey: .placement) ?? .centered
        trackingMode = try c.decodeIfPresent(LensTrackingMode.self, forKey: .trackingMode) ?? .deadzonePush
        deadzoneRatio = try c.decodeIfPresent(Double.self, forKey: .deadzoneRatio) ?? Self.defaultDeadzoneRatio
        showSafeZoneOverlay = try c.decodeIfPresent(Bool.self, forKey: .showSafeZoneOverlay) ?? false
        crosshair = try c.decodeIfPresent(CrosshairMode.self, forKey: .crosshair) ?? .auto
        pinned = try c.decodeIfPresent(Bool.self, forKey: .pinned) ?? false
        pinnedCenterX = try c.decodeIfPresent(Double.self, forKey: .pinnedCenterX)
        pinnedCenterY = try c.decodeIfPresent(Double.self, forKey: .pinnedCenterY)
        showControlPanelOnLaunch = try c.decodeIfPresent(Bool.self, forKey: .showControlPanelOnLaunch) ?? true
        controlPanelExpanded = try c.decodeIfPresent(Bool.self, forKey: .controlPanelExpanded) ?? false
        crispPixelMode = try c.decodeIfPresent(Bool.self, forKey: .crispPixelMode) ?? false
        httpPort = try c.decodeIfPresent(Int.self, forKey: .httpPort) ?? MagnifierConfig.defaultPort
        sanitize()
    }

    /// Migrates legacy schema versions (e.g. unversioned v1 `560×360` / `1.45×` or v0 `360×230` / `2.2×`)
    /// to the spacious v2 defaults (`820×520` / `1.25×`) while preserving genuinely custom user sizes/zooms.
    @discardableResult
    public mutating func migrateToCurrentSchemaIfNeeded() -> Bool {
        guard schemaVersion < Self.currentSchemaVersion else {
            return false
        }

        let legacyDefaultSizes: [(Double, Double)] = [
            (560, 360),
            (360, 230),
        ]
        if legacyDefaultSizes.contains(where: { abs(lensWidth - $0.0) <= 4.0 && abs(lensHeight - $0.1) <= 4.0 }) {
            lensWidth = Self.defaultWidth
            lensHeight = Self.defaultHeight
        }

        let legacyDefaultZooms: [Double] = [1.45, 2.20, 2.40, 3.00]
        if legacyDefaultZooms.contains(where: { abs(zoomFactor - $0) <= 0.02 }) {
            zoomFactor = Self.defaultZoom
        }

        schemaVersion = Self.currentSchemaVersion
        sanitize()
        return true
    }

    public mutating func sanitize() {
        if !featureEnabled {
            enabled = false
            pinned = false
        }
        lensWidth = min(Self.maxWidth, max(Self.minWidth, (lensWidth / 2.0).rounded() * 2.0))
        lensHeight = min(Self.maxHeight, max(Self.minHeight, (lensHeight / 2.0).rounded() * 2.0))
        zoomFactor = min(Self.maxZoom, max(Self.minZoom, (zoomFactor * 20.0).rounded() / 20.0))
        deadzoneRatio = min(Self.maxDeadzoneRatio, max(Self.minDeadzoneRatio, (deadzoneRatio * 100.0).rounded() / 100.0))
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

    public var isAtMinimumArea: Bool {
        lensWidth <= Self.minWidth + 2.0 || lensHeight <= Self.minHeight + 2.0
    }

    /// Threshold at which continuing to scroll backward with `Fn + wheel` smoothly closes the lens
    /// and restores the standard reading pane size (`820×520`) for the next open.
    public var isAtWheelCloseThreshold: Bool {
        lensWidth <= Self.wheelCloseThresholdWidth + 2.0 || lensHeight <= Self.wheelCloseThresholdHeight + 2.0
    }

    /// Pure, unit-testable state transition for `Fn / btn 4 + scroll wheel` steps.
    /// - Positive steps open (restoring standard `820×520` if previously left compact) or expand proportionally.
    /// - Negative steps shrink briskly (`wheelShrinkWidthStep`) and auto-close at `isAtWheelCloseThreshold`,
    ///   restoring `defaultWidth × defaultHeight` (`820×520`) so the lens never gets stuck at minimum size!
    public enum FnWheelStepOutcome: Equatable, Sendable {
        case noChange
        case opened
        case resized
        case closedAndRestoredStandardSize
    }

    @discardableResult
    public mutating func applyFnWheelSteps(_ steps: Int, maxDisplaySize: CGSize? = nil) -> FnWheelStepOutcome {
        guard featureEnabled, steps != 0 else { return .noChange }
        if steps > 0 {
            if !enabled {
                if isAtWheelCloseThreshold {
                    lensWidth = Self.defaultWidth
                    lensHeight = Self.defaultHeight
                }
                enabled = true
                pinned = false
                if steps > 1 {
                    stepAreaProportional(steps: steps - 1, widthStep: Self.wheelEnlargeWidthStep, maxDisplaySize: maxDisplaySize)
                }
                sanitize()
                return .opened
            } else {
                stepAreaProportional(steps: steps, widthStep: Self.wheelEnlargeWidthStep, maxDisplaySize: maxDisplaySize)
                return .resized
            }
        } else {
            guard enabled else { return .noChange }
            if isAtWheelCloseThreshold {
                enabled = false
                pinned = false
                lensWidth = Self.defaultWidth
                lensHeight = Self.defaultHeight
                sanitize()
                return .closedAndRestoredStandardSize
            }
            stepAreaProportional(steps: steps, widthStep: Self.wheelShrinkWidthStep, maxDisplaySize: maxDisplaySize)
            if isAtMinimumArea {
                enabled = false
                pinned = false
                lensWidth = Self.defaultWidth
                lensHeight = Self.defaultHeight
                sanitize()
                return .closedAndRestoredStandardSize
            }
            return .resized
        }
    }

    /// Smoothly steps reading pane size proportionally (preserving current aspect ratio) for wheel gestures.
    /// When `maxDisplaySize` is provided, caps expansion cleanly to the active display bounds so scrolling back
    /// down responds immediately on the very first notch with zero dead travel.
    public mutating func stepAreaProportional(steps: Int, widthStep: Double = 128.0, maxDisplaySize: CGSize? = nil) {
        guard steps != 0 else { return }
        let aspect = max(0.65, min(3.2, lensHeight > 1 ? lensWidth / lensHeight : defaultAspect))
        let capW = maxDisplaySize.map { min(Self.maxWidth, max(Self.minWidth, Double($0.width))) } ?? Self.maxWidth
        let capH = maxDisplaySize.map { min(Self.maxHeight, max(Self.minHeight, Double($0.height))) } ?? Self.maxHeight
        let maxW = min(capW, capH * aspect)
        let minW = max(Self.minWidth, Self.minHeight * aspect)
        let effectiveStartW = steps < 0 ? min(lensWidth, maxW) : lensWidth
        let nextW = min(maxW, max(minW, effectiveStartW + Double(steps) * widthStep))
        lensWidth = nextW
        lensHeight = nextW / aspect
        sanitize()
    }

    /// Scales the reading pane proportionally along the primary area slider (`0.0` = compact card, `1.0` = large pane).
    public mutating func setAreaScale(_ progress: Double) {
        let clamped = min(1.0, max(0.0, progress))
        let aspect = max(0.65, min(2.9, lensHeight > 1 ? lensWidth / lensHeight : (defaultAspect)))
        let minW = Self.minWidth
        let maxW = min(Self.maxWidth, Self.maxHeight * aspect)
        let targetW = minW + (maxW - minW) * clamped
        let targetH = targetW / aspect
        lensWidth = targetW
        lensHeight = targetH
        sanitize()
    }

    private var defaultAspect: Double {
        Self.defaultWidth / Self.defaultHeight
    }

    /// Normalized `[0, 1]` progress of the current pane width along its allowed aspect-preserving span.
    public var areaScaleProgress: Double {
        let aspect = max(0.65, min(2.9, lensHeight > 1 ? lensWidth / lensHeight : defaultAspect))
        let minW = Self.minWidth
        let maxW = min(Self.maxWidth, Self.maxHeight * aspect)
        guard maxW > minW + 1.0 else { return 0.5 }
        return min(1.0, max(0.0, (lensWidth - minW) / (maxW - minW)))
    }

    public var pinnedCenter: CGPoint? {
        guard let x = pinnedCenterX, let y = pinnedCenterY else { return nil }
        return CGPoint(x: x, y: y)
    }

    public static func formatZoom(_ value: Double) -> String {
        let scaled = value * 10.0
        if abs(scaled - scaled.rounded()) > 0.01 {
            return String(format: "%.2f×", value)
        }
        return String(format: "%.1f×", value)
    }

    public var formattedZoom: String {
        Self.formatZoom(zoomFactor)
    }

    public var formattedSize: String {
        let s = effectiveLensSize
        return "\(Int(s.width.rounded()))×\(Int(s.height.rounded()))"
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
        NSHomeDirectory() + "/.config/cue/magnifier.json"
    }

    public static func load(from path: String = MagnifierConfig.defaultPath) -> MagnifierConfig {
        let url = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return MagnifierConfig()
        }
        do {
            let data = try Data(contentsOf: url)
            var cfg = try JSONDecoder().decode(MagnifierConfig.self, from: data)
            let migrated = cfg.migrateToCurrentSchemaIfNeeded()
            cfg.sanitize()
            if migrated {
                _ = cfg.save(to: path)
            }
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
    public var featureEnabled: Bool?
    public var enabled: Bool?
    public var lensWidth: Double?
    public var lensHeight: Double?
    public var zoomFactor: Double?
    public var shape: LensShape?
    public var placement: LensPlacementMode?
    public var trackingMode: LensTrackingMode?
    public var deadzoneRatio: Double?
    public var showSafeZoneOverlay: Bool?
    public var crosshair: CrosshairMode?
    public var pinned: Bool?
    public var pinnedCenterX: Double?
    public var pinnedCenterY: Double?
    public var controlPanelExpanded: Bool?
    public var crispPixelMode: Bool?

    public init(
        featureEnabled: Bool? = nil,
        enabled: Bool? = nil,
        lensWidth: Double? = nil,
        lensHeight: Double? = nil,
        zoomFactor: Double? = nil,
        shape: LensShape? = nil,
        placement: LensPlacementMode? = nil,
        trackingMode: LensTrackingMode? = nil,
        deadzoneRatio: Double? = nil,
        showSafeZoneOverlay: Bool? = nil,
        crosshair: CrosshairMode? = nil,
        pinned: Bool? = nil,
        pinnedCenterX: Double? = nil,
        pinnedCenterY: Double? = nil,
        controlPanelExpanded: Bool? = nil,
        crispPixelMode: Bool? = nil
    ) {
        self.featureEnabled = featureEnabled
        self.enabled = enabled
        self.lensWidth = lensWidth
        self.lensHeight = lensHeight
        self.zoomFactor = zoomFactor
        self.shape = shape
        self.placement = placement
        self.trackingMode = trackingMode
        self.deadzoneRatio = deadzoneRatio
        self.showSafeZoneOverlay = showSafeZoneOverlay
        self.crosshair = crosshair
        self.pinned = pinned
        self.pinnedCenterX = pinnedCenterX
        self.pinnedCenterY = pinnedCenterY
        self.controlPanelExpanded = controlPanelExpanded
        self.crispPixelMode = crispPixelMode
    }

    public func apply(to config: inout MagnifierConfig) {
        if let v = featureEnabled {
            config.featureEnabled = v
            if !v {
                config.enabled = false
                config.pinned = false
            }
        }
        if let v = enabled {
            config.enabled = config.featureEnabled ? v : false
        }
        if let v = lensWidth { config.lensWidth = v }
        if let v = lensHeight { config.lensHeight = v }
        if let v = zoomFactor { config.zoomFactor = v }
        if let v = shape { config.shape = v }
        if let v = placement { config.placement = v }
        if let v = trackingMode { config.trackingMode = v }
        if let v = deadzoneRatio { config.deadzoneRatio = v }
        if let v = showSafeZoneOverlay { config.showSafeZoneOverlay = v }
        if let v = crosshair { config.crosshair = v }
        if let v = pinned {
            config.pinned = config.featureEnabled ? v : false
        }
        if let v = pinnedCenterX { config.pinnedCenterX = v }
        if let v = pinnedCenterY { config.pinnedCenterY = v }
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
