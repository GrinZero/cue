import Cocoa
import CoreGraphics
import Foundation
import ScreenCaptureKit
import Vision

// MARK: - Shared Context Types

enum SurfaceType: String, Codable, Equatable, Sendable {
    case guiComposer = "gui_composer"
    case terminalTUI = "terminal_tui"
}

struct OCRLine: Codable, Equatable, Sendable {
    let text: String
    let confidence: Float
    /// Normalized in ROI coordinates (origin top-left, 0...1).
    let x: Double
    let y: Double
    let width: Double
    let height: Double
}

struct SlashCommandObservation: Codable, Equatable, Sendable {
    let command: String
    let description: String
    let source: String
    let confidence: Float
}

struct VisualSubContext: Codable, Equatable, Sendable {
    let bundleId: String
    let appName: String
    let windowTitle: String
    let surfaceType: SurfaceType
    let clues: [String]
    let activeAgent: String?
    let activeModel: String?
    let activeBranch: String?
    let workspaceName: String?
    let updatedAtMs: Int64

    /// Compact stable sub-context tag used to partition profiles (e.g. `agent:codex`, `host:orca`).
    var profileSubContextTag: String {
        if let agent = activeAgent, !agent.isEmpty {
            return "agent:\(agent)"
        }
        if surfaceType == .terminalTUI {
            return "terminal"
        }
        return "default"
    }
}

// MARK: - Pure OCR Parser & Monospace Glyph Corrector (Unit-Testable)

enum SlashOCRParser {
    private static let cmdRegex = try! NSRegularExpression(
        pattern: #"^(/[a-zA-Z][a-zA-Z0-9_\-:]{1,32})(?:\s+(.*))?$"#
    )
    private static let wordRegex = try! NSRegularExpression(pattern: #"[a-zA-Z][a-zA-Z0-9_\-]{1,32}"#)
    private static let leadingBulletRegex = try! NSRegularExpression(pattern: #"^[>▸•›●\-\s]+"#)

    private static let excludedFilesystemPrefixes: [String] = [
        "/users", "/tmp", "/var", "/applications", "/opt", "/system", "/library", "/etc", "/bin", "/usr",
    ]

    private static let commonSlashStems: Set<String> = [
        "compact", "clear", "usage", "status", "model", "diff", "review", "new", "plan",
        "reset", "quit", "exit", "help", "cost", "mcp", "doctor", "resume", "init",
        "fast", "permissions", "experimental", "skills", "config", "context", "login",
        "logout", "list", "files", "tools", "memory", "history", "export", "import",
        "search", "rename", "title", "theme", "terminal", "vim", "bug", "feedback",
    ]

    private static let terminalBundleNeedles: [String] = [
        "com.apple.terminal",
        "com.googlecode.iterm2",
        "com.mitchellh.ghostty",
        "dev.warp.warp",
        "io.alacritty",
        "org.alacritty",
        "net.kovidgoyal.kitty",
        "com.github.wez.wezterm",
        "co.zeit.hyper",
        "com.raphaelamorim.rio",
    ]

    /// Corrects monospace OCR confusions (`1↔l`, `0↔o`) in a `/command` token using
    /// same-row description words first, then a common slash-command stem set.
    static func correctGlyphs(command rawCommand: String, description: String) -> String {
        let lower = rawCommand.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard lower.hasPrefix("/"), lower.count >= 3 else { return lower }
        let bare = String(lower.dropFirst())
        guard bare.contains("1") || bare.contains("0") else { return lower }

        // 1. Cross-check against alphabetic words in the same-row description (highest precision).
        let descLower = description.lowercased()
        let descNS = descLower as NSString
        let matches = wordRegex.matches(in: descLower, range: NSRange(location: 0, length: descNS.length))
        for m in matches {
            let candidate = descNS.substring(with: m.range)
            if isGlyphConfusableMatch(ocrToken: bare, cleanWord: candidate) {
                return "/\(candidate)"
            }
        }

        // 2. Fallback check against common slash command stems.
        for stem in commonSlashStems {
            if isGlyphConfusableMatch(ocrToken: bare, cleanWord: stem) {
                return "/\(stem)"
            }
        }

        return lower
    }

    /// Returns true if `ocrToken` and `cleanWord` have identical length and every differing character
    /// is strictly a monospace OCR confusion (`1 -> l` or `0 -> o`), with at least one confusion fixed.
    static func isGlyphConfusableMatch(ocrToken: String, cleanWord: String) -> Bool {
        let a = Array(ocrToken.lowercased())
        let b = Array(cleanWord.lowercased())
        guard a.count == b.count, !a.isEmpty else { return false }
        var fixedCount = 0
        for i in 0..<a.count {
            if a[i] == b[i] { continue }
            if (a[i] == "1" && b[i] == "l") || (a[i] == "0" && b[i] == "o") {
                fixedCount += 1
            } else {
                return false
            }
        }
        return fixedCount > 0
    }

    /// Extracts `/command` + description pairs from OCR lines of a slash-completion popup.
    /// Applies monospace `1↔l` / `0↔o` glyph correction before returning observations.
    static func parseSlashCommands(from lines: [OCRLine], source: String) -> [SlashCommandObservation] {
        var rows: [[OCRLine]] = []
        for line in lines {
            if let idx = rows.firstIndex(where: { row in
                guard let ref = row.first else { return false }
                let rowMid = ref.y + ref.height * 0.5
                let lineMid = line.y + line.height * 0.5
                let tol = max(0.018, max(ref.height, line.height) * 0.65)
                return abs(rowMid - lineMid) <= tol
            }) {
                rows[idx].append(line)
            } else {
                rows.append([line])
            }
        }

        rows.sort { ($0.first?.y ?? 0) < ($1.first?.y ?? 0) }
        for i in rows.indices {
            rows[i].sort { $0.x < $1.x }
        }

        var results: [SlashCommandObservation] = []
        var seen = Set<String>()

        for (rowIdx, row) in rows.enumerated() {
            let joined = row.map(\.text).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            let range = NSRange(location: 0, length: (joined as NSString).length)
            let cleaned = leadingBulletRegex.stringByReplacingMatches(in: joined, range: range, withTemplate: "")
            let ns = cleaned as NSString
            guard let m = cmdRegex.firstMatch(in: cleaned, range: NSRange(location: 0, length: ns.length)) else {
                continue
            }

            let rawCmd = ns.substring(with: m.range(at: 1)).lowercased()
            if excludedFilesystemPrefixes.contains(where: { rawCmd.hasPrefix($0) }) {
                continue
            }

            var desc = ""
            if m.range(at: 2).location != NSNotFound {
                desc = ns.substring(with: m.range(at: 2)).trimmingCharacters(in: .whitespacesAndNewlines)
            }

            // Peek next visual row if description is on an indented subline (common in GUI popups).
            if desc.isEmpty && rowIdx + 1 < rows.count {
                let nextText = rows[rowIdx + 1].map(\.text).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
                if !nextText.hasPrefix("/") && nextText.count >= 4 && nextText.count <= 96 {
                    let yGap = (rows[rowIdx + 1].first?.y ?? 1.0) - (row.first?.y ?? 0.0)
                    if yGap >= 0 && yGap < 0.08 {
                        desc = nextText
                    }
                }
            }

            let correctedCmd = correctGlyphs(command: rawCmd, description: desc)
            if seen.insert(correctedCmd).inserted {
                let avgConf = row.map(\.confidence).reduce(0, +) / Float(max(1, row.count))
                results.append(SlashCommandObservation(
                    command: correctedCmd,
                    description: desc,
                    source: source,
                    confidence: avgConf
                ))
            }
        }
        return results
    }

    static func detectSurfaceType(bundleId: String, appName: String, clues: [String]) -> SurfaceType {
        let lowerBundle = bundleId.lowercased()
        let lowerName = appName.lowercased()
        if terminalBundleNeedles.contains(where: { lowerBundle.contains($0) })
            || lowerName == "terminal"
            || lowerName == "iterm2"
            || lowerName == "ghostty"
            || lowerName == "warp"
            || lowerName == "alacritty"
            || lowerName == "kitty"
            || lowerName == "wezterm" {
            return .terminalTUI
        }
        if clues.contains(where: { $0.hasPrefix("tui:") }) {
            return .terminalTUI
        }
        return .guiComposer
    }

    static func inferSubContext(
        bundleId: String,
        appName: String,
        windowTitle: String,
        lines: [OCRLine]
    ) -> VisualSubContext {
        let fullText = ([windowTitle] + lines.map(\.text)).joined(separator: " | ")
        let lower = fullText.lowercased()

        var clues: [String] = []
        let patterns: [(needle: String, tag: String, wordBoundary: Bool)] = [
            ("openai codex", "agent:codex", false),
            ("codex", "agent:codex", true),
            ("claude code", "agent:claude", false),
            ("claude", "agent:claude", true),
            ("gemini", "agent:gemini", true),
            ("antigravity", "agent:antigravity", false),
            ("orca", "host:orca", true),
            ("cursor", "host:cursor", true),
            ("gpt-6", "model:gpt-6", false),
            ("gpt-5", "model:gpt-5", false),
            ("gpt-4", "model:gpt-4", false),
            ("astra", "model:astra", true),
            ("sonnet", "model:claude-sonnet", true),
            ("opus", "model:claude-opus", true),
            ("neon", "model:gemini-neon", true),
            ("context left", "tui:codex-status-bar", false),
            ("for shortcuts", "tui:prompt-footer", false),
            ("/commands", "ui:slash-hint", false),
            ("type /", "ui:slash-hint", false),
            ("@或/", "ui:slash-composer-empty", false),
            ("@ 或 /", "ui:slash-composer-empty", false),
            ("有问题尽管问", "ui:orca-composer-empty", false),
        ]

        for p in patterns {
            let matched: Bool
            if p.wordBoundary {
                let escaped = NSRegularExpression.escapedPattern(for: p.needle)
                matched = lower.range(of: "\\b\(escaped)\\b", options: .regularExpression) != nil
            } else {
                matched = lower.contains(p.needle)
            }
            if matched && !clues.contains(p.tag) {
                clues.append(p.tag)
            }
        }

        let agent = clues.first(where: { $0.hasPrefix("agent:") }).map { String($0.dropFirst(6)) }
        let model = clues.first(where: { $0.hasPrefix("model:") }).map { String($0.dropFirst(6)) }
        let branch = extractBranchClue(from: fullText)
        let workspace = extractWorkspaceClue(from: windowTitle)
        let surface = detectSurfaceType(bundleId: bundleId, appName: appName, clues: clues)

        return VisualSubContext(
            bundleId: bundleId,
            appName: appName,
            windowTitle: windowTitle,
            surfaceType: surface,
            clues: clues,
            activeAgent: agent,
            activeModel: model,
            activeBranch: branch,
            workspaceName: workspace,
            updatedAtMs: Int64(Date().timeIntervalSince1970 * 1000)
        )
    }

    private static func extractBranchClue(from text: String) -> String? {
        let branchRe = try? NSRegularExpression(pattern: #"\b((?:feat|fix|chore|poc|release)/[a-zA-Z0-9._\-]+|(?:feat|fix|poc)-[a-zA-Z0-9._\-]+|main|master)\b"#)
        let ns = text as NSString
        guard let m = branchRe?.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else {
            return nil
        }
        return ns.substring(with: m.range(at: 1))
    }

    private static func extractWorkspaceClue(from title: String) -> String? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        for sep in [" — ", " - ", " | "] {
            if let first = trimmed.components(separatedBy: sep).first, !first.isEmpty, first.count <= 48 {
                return first
            }
        }
        return String(trimmed.prefix(48))
    }
}

// MARK: - VisualContextEye (Lazy Vision, Native 2x Retina ROI, 0ms Hot-Path Cache)

/// Lightweight visual context observer for Context Command Routing.
/// - **Strictly lazy Vision initialization**: never creates any `VNRecognizeTextRequest` unless enabled
///   and an actual capture runs (avoiding ~140 MB RSS when Context Command Router is off).
/// - **Native 2× Retina clarity**: never downsamples ROI crops to 1× (1× slows `.accurate` OCR and hurts small fonts).
/// - **Zero hot-path latency**: updates an `NSLock`-protected cache asynchronously on app activation (300ms debounce),
///   so speech routing reads cached `VisualSubContext` in 0 ms.
/// - **Passive `/` menu learning**: when the user naturally types `/` in a focused app, debounces and captures
///   the completion popup with `.accurate` OCR + glyph correction to incrementally enrich `LazyProfileStore`.
final class VisualContextEye: @unchecked Sendable {
    private let stateLock = NSLock()
    private var enabled: Bool = false
    private var visionWarmed: Bool = false
    private var subContextCache: [String: VisualSubContext] = [:]
    private var lastFocusCaptureAt: [String: TimeInterval] = [:]
    private var lastSlashCaptureAt: [String: TimeInterval] = [:]

    private let ocrQueue = DispatchQueue(label: "io.pocketlake.cue.context.visual-eye", qos: .utility)
    private var workspaceObserver: NSObjectProtocol?
    private var focusDebounceWork: DispatchWorkItem?
    private var slashDebounceWork: DispatchWorkItem?

    private let permissionChecker: () -> Bool
    var excludedWindowIDsProvider: (() -> Set<CGWindowID>)?

    /// Invoked on a background queue whenever passive `/` menu OCR observes new commands.
    var onSlashCommandsObserved: ((_ context: VisualSubContext, _ observations: [SlashCommandObservation]) -> Void)?

    /// Normalized ROIs for lightweight focus context (TopBar + ComposerFooter).
    private static let focusROIs: [CGRect] = [
        CGRect(x: 0.0, y: 0.0, width: 1.0, height: 0.14),
        CGRect(x: 0.06, y: 0.78, width: 0.88, height: 0.22),
    ]

    /// Normalized ROI for passive `/` completion popups.
    private static let slashPopupROI = CGRect(x: 0.04, y: 0.24, width: 0.92, height: 0.66)

    init(permissionChecker: @escaping () -> Bool = { ScreenCaptureEngine.isPermissionGranted() }) {
        self.permissionChecker = permissionChecker
    }

    deinit {
        setEnabled(false)
    }

    var isEnabled: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return enabled
    }

    /// True only after Vision OCR has actually been invoked while enabled.
    var isVisionInitialized: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return visionWarmed
    }

    func setEnabled(_ active: Bool) {
        stateLock.lock()
        let changed = (enabled != active)
        enabled = active
        stateLock.unlock()

        guard changed else { return }
        if active {
            startObserving()
        } else {
            stopObserving()
        }
    }

    /// 0 ms lock-protected read for the speech hot path (never blocks on SCK or Vision).
    func cachedSubContext(for bundleId: String, appName: String = "") -> VisualSubContext {
        stateLock.lock()
        let cached = subContextCache[bundleId]
        stateLock.unlock()
        if let cached = cached {
            return cached
        }
        let surface = SlashOCRParser.detectSurfaceType(bundleId: bundleId, appName: appName, clues: [])
        return VisualSubContext(
            bundleId: bundleId,
            appName: appName,
            windowTitle: "",
            surfaceType: surface,
            clues: [],
            activeAgent: nil,
            activeModel: nil,
            activeBranch: nil,
            workspaceName: nil,
            updatedAtMs: 0
        )
    }

    /// Updates cached context directly (also useful for deterministic unit testing).
    func storeSubContext(_ context: VisualSubContext) {
        stateLock.lock()
        subContextCache[context.bundleId] = context
        stateLock.unlock()
    }

    /// Called passively from `SidecarCoordinator` when user types `/` in a focused app (never consumes `/`).
    func notifySlashKeyTyped(bundleId: String, appName: String, pid: pid_t) {
        guard isEnabled, pid > 0, !bundleId.isEmpty else { return }
        guard !Self.isIgnoredBundle(bundleId) else { return }
        guard permissionChecker() else { return }

        let now = ProcessInfo.processInfo.systemUptime
        stateLock.lock()
        let lastSlash = lastSlashCaptureAt[bundleId] ?? 0
        stateLock.unlock()
        if (now - lastSlash) < 2.0 {
            return
        }

        ocrQueue.async { [weak self] in
            guard let self = self, self.isEnabled else { return }
            self.slashDebounceWork?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self = self, self.isEnabled else { return }
                self.captureSlashPopupAsync(pid: pid, bundleId: bundleId, appName: appName)
            }
            self.slashDebounceWork = work
            self.ocrQueue.asyncAfter(deadline: .now() + .milliseconds(380), execute: work)
        }
    }

    /// Manually schedules a debounced focus refresh (e.g. when window title or app focus shifts).
    func scheduleFocusRefresh(pid: pid_t, bundleId: String, appName: String) {
        guard isEnabled, pid > 0, !bundleId.isEmpty else { return }
        guard !Self.isIgnoredBundle(bundleId) else { return }
        guard permissionChecker() else { return }

        ocrQueue.async { [weak self] in
            guard let self = self, self.isEnabled else { return }
            self.focusDebounceWork?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self = self, self.isEnabled else { return }
                self.captureFocusContextAsync(pid: pid, bundleId: bundleId, appName: appName)
            }
            self.focusDebounceWork = work
            self.ocrQueue.asyncAfter(deadline: .now() + .milliseconds(300), execute: work)
        }
    }

    // MARK: - Private Lifecycle & Capture

    private func startObserving() {
        let install = { [weak self] in
            guard let self = self else { return }
            if self.workspaceObserver == nil {
                self.workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
                    forName: NSWorkspace.didActivateApplicationNotification,
                    object: nil,
                    queue: nil
                ) { [weak self] note in
                    guard let self = self, self.isEnabled else { return }
                    guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
                    self.scheduleFocusRefresh(
                        pid: app.processIdentifier,
                        bundleId: app.bundleIdentifier ?? "",
                        appName: app.localizedName ?? ""
                    )
                }
            }
            if let front = NSWorkspace.shared.frontmostApplication {
                self.scheduleFocusRefresh(
                    pid: front.processIdentifier,
                    bundleId: front.bundleIdentifier ?? "",
                    appName: front.localizedName ?? ""
                )
            }
        }
        if Thread.isMainThread {
            install()
        } else {
            DispatchQueue.main.async(execute: install)
        }
    }

    private func stopObserving() {
        ocrQueue.async { [weak self] in
            self?.focusDebounceWork?.cancel()
            self?.focusDebounceWork = nil
            self?.slashDebounceWork?.cancel()
            self?.slashDebounceWork = nil
        }
        let teardown = { [weak self] in
            guard let self = self else { return }
            if let obs = self.workspaceObserver {
                NSWorkspace.shared.notificationCenter.removeObserver(obs)
                self.workspaceObserver = nil
            }
        }
        if Thread.isMainThread {
            teardown()
        } else {
            DispatchQueue.main.async(execute: teardown)
        }
    }

    private func captureFocusContextAsync(pid: pid_t, bundleId: String, appName: String) {
        let now = ProcessInfo.processInfo.systemUptime
        stateLock.lock()
        let lastCap = lastFocusCaptureAt[bundleId] ?? 0
        if (now - lastCap) < 1.5 {
            stateLock.unlock()
            return
        }
        lastFocusCaptureAt[bundleId] = now
        stateLock.unlock()

        let excluded = excludedWindowIDsProvider?() ?? []

        Task.detached(priority: .utility) { [weak self] in
            guard let self = self, self.isEnabled else { return }
            guard let win = await self.findPrimaryWindow(pid: pid, excludedIDs: excluded) else { return }
            let scale = self.nativeRetinaScale(for: win.frame)
            var collected: [OCRLine] = []
            for roi in Self.focusROIs {
                guard self.isEnabled else { return }
                if let img = try? await self.captureROIImage(window: win, normRect: roi, scale: scale),
                   let lines = try? self.recognizeText(cgImage: img, level: .fast) {
                    collected.append(contentsOf: lines)
                }
            }
            let subCtx = SlashOCRParser.inferSubContext(
                bundleId: bundleId,
                appName: appName,
                windowTitle: win.title ?? "",
                lines: collected
            )
            self.storeSubContext(subCtx)
        }
    }

    private func captureSlashPopupAsync(pid: pid_t, bundleId: String, appName: String) {
        let now = ProcessInfo.processInfo.systemUptime
        stateLock.lock()
        lastSlashCaptureAt[bundleId] = now
        stateLock.unlock()

        let excluded = excludedWindowIDsProvider?() ?? []

        Task.detached(priority: .utility) { [weak self] in
            guard let self = self, self.isEnabled else { return }
            guard let win = await self.findPrimaryWindow(pid: pid, excludedIDs: excluded) else { return }
            let scale = self.nativeRetinaScale(for: win.frame)
            guard let img = try? await self.captureROIImage(window: win, normRect: Self.slashPopupROI, scale: scale),
                  let lines = try? self.recognizeText(cgImage: img, level: .accurate) else {
                return
            }
            let observations = SlashOCRParser.parseSlashCommands(from: lines, source: "vision_ocr_slash_menu")
            guard !observations.isEmpty else { return }

            let base = self.cachedSubContext(for: bundleId, appName: appName)
            let enriched = base.updatedAtMs > 0
                ? base
                : SlashOCRParser.inferSubContext(
                    bundleId: bundleId,
                    appName: appName,
                    windowTitle: win.title ?? "",
                    lines: lines
                )
            self.storeSubContext(enriched)
            self.onSlashCommandsObserved?(enriched, observations)
        }
    }

    private func findPrimaryWindow(pid: pid_t, excludedIDs: Set<CGWindowID>) async -> SCWindow? {
        guard let shareable = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true) else {
            return nil
        }
        let candidates = shareable.windows.filter { w in
            w.owningApplication?.processID == pid
                && w.windowLayer == 0
                && !excludedIDs.contains(w.windowID)
                && w.frame.width >= 200
                && w.frame.height >= 150
        }
        return candidates.max(by: { ($0.frame.width * $0.frame.height) < ($1.frame.width * $1.frame.height) })
    }

    /// Always maintains at least native 2× Retina clarity (never downsamples to 1×).
    private func nativeRetinaScale(for windowFrame: CGRect) -> CGFloat {
        let resolve: () -> CGFloat = {
            let matched = NSScreen.screens.first(where: { $0.frame.intersects(windowFrame) }) ?? NSScreen.main
            return max(2.0, matched?.backingScaleFactor ?? 2.0)
        }
        if Thread.isMainThread {
            return resolve()
        }
        return DispatchQueue.main.sync(execute: resolve)
    }

    private func captureROIImage(window: SCWindow, normRect: CGRect, scale: CGFloat) async throws -> CGImage {
        let effectiveScale = max(2.0, scale)
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let cfg = SCStreamConfiguration()
        cfg.showsCursor = false
        cfg.capturesAudio = false

        let winW = max(1.0, window.frame.width)
        let winH = max(1.0, window.frame.height)
        let srcRect = CGRect(
            x: (normRect.origin.x * winW).rounded(.down),
            y: (normRect.origin.y * winH).rounded(.down),
            width: max(32.0, (normRect.width * winW).rounded(.up)),
            height: max(32.0, (normRect.height * winH).rounded(.up))
        )
        cfg.sourceRect = srcRect
        cfg.width = max(64, Int((srcRect.width * effectiveScale).rounded()))
        cfg.height = max(64, Int((srcRect.height * effectiveScale).rounded()))

        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
    }

    /// Lazily invokes Apple Vision OCR only when actually needed.
    private func recognizeText(cgImage: CGImage, level: VNRequestTextRecognitionLevel) throws -> [OCRLine] {
        stateLock.lock()
        visionWarmed = true
        stateLock.unlock()

        let request = VNRecognizeTextRequest()
        request.recognitionLevel = level
        request.usesLanguageCorrection = (level == .accurate)
        request.recognitionLanguages = (level == .fast) ? ["en-US"] : ["zh-Hans", "en-US"]
        if #available(macOS 13.0, *) {
            request.automaticallyDetectsLanguage = false
        }

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        try handler.perform([request])

        let observations = request.results ?? []
        var lines: [OCRLine] = []
        lines.reserveCapacity(observations.count)
        for obs in observations {
            guard let top = obs.topCandidates(1).first else { continue }
            let box = obs.boundingBox
            lines.append(OCRLine(
                text: top.string,
                confidence: top.confidence,
                x: Double(box.origin.x),
                y: Double(1.0 - box.origin.y - box.height),
                width: Double(box.width),
                height: Double(box.height)
            ))
        }
        lines.sort {
            if abs($0.y - $1.y) > 0.015 { return $0.y < $1.y }
            return $0.x < $1.x
        }
        return lines
    }

    private static func isIgnoredBundle(_ bundleId: String) -> Bool {
        let lower = bundleId.lowercased()
        return lower == "io.pocketlake.cue"
            || lower.contains("wetype")
            || lower == "com.apple.loginwindow"
            || lower == "com.apple.screensaver.engine"
    }
}
