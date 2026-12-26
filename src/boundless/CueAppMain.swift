import Cocoa
import Darwin

/// Entry point for `Cue.app` — the quiet optical-acoustic macOS Cue application.
/// Strict process, port, lock, and config isolation:
/// - Default lock: `/tmp/cue-app.lock` (gracefully replaces legacy `/tmp/superfn-boundless.lock`; NEVER touches `/tmp/m575-voice-helper.lock`!)
/// - Default port: `18775` (overridable via `--port` for parallel isolated development)
/// - Default config: `~/.config/cue/{config.json, magnifier.json, ui.json}` (auto-migrated losslessly from `~/.config/superfn-boundless/` on first run)
/// - Middle mouse button (`buttonNumber == 2`): 100% passthrough untouched.
@main
enum CueApp {
    static let defaultLockPath = CueAppPaths.defaultLockPath
    static let legacyLockPath = CueAppPaths.legacyLockPath
    static let defaultPort: UInt16 = CueAppPaths.defaultPort
    static let defaultConfigDir = CueAppPaths.defaultConfigDir

    private static var lockFD: Int32 = -1
    private static var coordinator: SidecarCoordinator?
    private static var magnifierEngine: BoundlessMagnifierEngine?
    private static var viewModel: BoundlessViewModel?
    private static var windowController: BoundlessWindowController?
    private static var httpServer: CueServer?
    private static var permissionRetryTimer: DispatchSourceTimer?

    @MainActor
    static func main() {
        var shouldReplace = false
        var customModelPath: String?
        var customPort: UInt16 = defaultPort
        var customLockPath: String = defaultLockPath
        var customConfigDir: String = defaultConfigDir
        var noPrompt = false
        var startExpanded = false
        var startOpenHub = false
        var startOrbMode: OrbDisplayMode? = nil
        var startPreviewOrb = false
        var startMagnifierOn: Bool? = nil

        var args = CommandLine.arguments.dropFirst()
        while let arg = args.first {
            args = args.dropFirst()
            switch arg {
            case "--replace":
                shouldReplace = true
            case "--no-prompt":
                noPrompt = true
            case "--expanded":
                startExpanded = true
            case "--open-hub":
                startOpenHub = true
            case "--show-orb":
                startPreviewOrb = true
            case "--orb-mode":
                if let raw = args.first {
                    startOrbMode = OrbDisplayMode(rawValue: raw)
                    args = args.dropFirst()
                }
            case "--magnifier-on":
                startMagnifierOn = true
            case "--magnifier-off":
                startMagnifierOn = false
            case "--model":
                if let p = args.first {
                    customModelPath = p
                    args = args.dropFirst()
                }
            case "--port":
                if let v = args.first, let p = UInt16(v) {
                    customPort = p
                    args = args.dropFirst()
                }
            case "--lock":
                if let p = args.first {
                    customLockPath = p
                    args = args.dropFirst()
                }
            case "--config-dir":
                if let p = args.first {
                    customConfigDir = p
                    args = args.dropFirst()
                }
            default:
                break
            }
        }

        // 1. Strictly isolated single-instance lock (smoothly detects & replaces legacy SuperFn lock when using default lock)
        let legacyLocks = (customLockPath == defaultLockPath) ? [legacyLockPath] : []
        let lockResult = CueLockManager.acquireSingleInstanceLock(
            lockPath: customLockPath,
            legacyLockPaths: legacyLocks,
            shouldReplace: shouldReplace
        )
        guard lockResult.acquired else {
            let holder = lockResult.blockingLockPath ?? customLockPath
            SidecarLogger.shared.info("Another Cue or legacy SuperFn instance is already running (\(holder)). Pass --replace to restart it.")
            exit(0)
        }
        lockFD = lockResult.fd
        if !lockResult.replacedPIDs.isEmpty {
            let pidList = lockResult.replacedPIDs.map(String.init).joined(separator: ", ")
            SidecarLogger.shared.info("Cue smoothly replaced previous instance PID(s): \(pidList)")
        }

        // 2. Configure NSApplication as borderless menu bar accessory
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)

        // 3. Lossless first-run migration from ~/.config/superfn-boundless/ -> ~/.config/cue/
        if customConfigDir == defaultConfigDir {
            _ = CueConfigMigrator.migrateLegacyConfigIfNeeded(
                newConfigDir: customConfigDir,
                legacyConfigDir: CueAppPaths.legacyConfigDir
            )
        }

        // 4. Load isolated configs + real on-device phoneme neural network (`voice_command_model.bin`)
        let sidecarConfigPath = customConfigDir + "/config.json"
        let magnifierConfigPath = customConfigDir + "/magnifier.json"
        let uiPrefsPath = customConfigDir + "/ui.json"

        var sidecarConfig = SidecarConfig.load(from: sidecarConfigPath)
        if !FileManager.default.fileExists(atPath: sidecarConfigPath) {
            sidecarConfig.executionMode = .live
            sidecarConfig.workbenchPort = Int(customPort)
            sidecarConfig.enableHudPill = false
            sidecarConfig.save(to: sidecarConfigPath)
        } else {
            sidecarConfig.workbenchPort = Int(customPort)
        }

        var magConfig = MagnifierConfig.load(from: magnifierConfigPath)
        if !FileManager.default.fileExists(atPath: magnifierConfigPath) {
            magConfig.enabled = false // Start calm & unobtrusive until toggled or spoken
            magConfig.lensWidth = MagnifierConfig.defaultWidth
            magConfig.lensHeight = MagnifierConfig.defaultHeight
            magConfig.zoomFactor = MagnifierConfig.defaultZoom
            magConfig.shape = .roundedRect
            magConfig.pinned = false
            magConfig.httpPort = Int(customPort)
            magConfig.save(to: magnifierConfigPath)
        }
        if let overrideOn = startMagnifierOn {
            magConfig.enabled = overrideOn
        }

        guard let modelURL = resolveModelURL(explicitPath: customModelPath) else {
            SidecarLogger.shared.error("Could not locate voice_command_model.bin.")
            exit(1)
        }

        let model: PhonemeNeuralNet
        do {
            model = try PhonemeNeuralNet(contentsOf: modelURL)
            SidecarLogger.shared.info("Cue loaded neural model \(modelURL.path) (vocab=\(model.vocabSize), classes=\(model.numCommands))")
        } catch {
            SidecarLogger.shared.error("Failed to load neural model: \(error.localizedDescription)")
            exit(1)
        }

        // 4. Initialize core engines
        let coord = SidecarCoordinator(
            config: sidecarConfig,
            model: model,
            modelPath: modelURL.path,
            configPath: sidecarConfigPath
        )
        self.coordinator = coord

        let magEngine = BoundlessMagnifierEngine(
            config: magConfig,
            configPath: magnifierConfigPath,
            lockPath: customLockPath,
            port: customPort
        )
        self.magnifierEngine = magEngine

        // 5. Initialize Boundless UI (ViewModel + On-Demand Orb + Expressive Menu Bar Hub)
        let vm = BoundlessViewModel(
            coordinator: coord,
            magnifierEngine: magEngine,
            port: Int(customPort),
            uiPrefsPath: uiPrefsPath,
            initialOrbMode: startOrbMode
        )
        self.viewModel = vm

        let winCtrl = BoundlessWindowController(viewModel: vm)
        self.windowController = winCtrl

        magEngine.hostPanelFrameProvider = { [weak winCtrl] in
            winCtrl?.visibleContentFrame
        }
        magEngine.additionalExcludedWindowIDsProvider = { [weak winCtrl] in
            var ids = Set<CGWindowID>()
            if let id = winCtrl?.windowID, id > 0 { ids.insert(id) }
            if let hubId = winCtrl?.hubWindowID, hubId > 0 { ids.insert(hubId) }
            return ids
        }
        winCtrl.onQuitRequested = {
            Self.shutdownAndExit()
        }

        winCtrl.show()
        if startExpanded {
            vm.setExpanded(true, tab: .intent)
        }
        if startPreviewOrb {
            vm.previewOrbBriefly(duration: 10.0)
        }
        if startOpenHub {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                winCtrl.openMenuBarHub(tab: .hub)
            }
        }

        // 6. Start Magnifier Engine & Local HTTP API
        magEngine.start()

        let server = CueServer(
            port: customPort,
            lockPath: customLockPath,
            coordinator: coord,
            magnifierEngine: magEngine,
            viewModel: vm
        )
        self.httpServer = server
        _ = server.start()

        // 7. Attach lossless CGEventTap (btn 2 100% untouched!)
        if AXIsProcessTrusted() && coord.start() {
            SidecarLogger.shared.info("Cue active (PID \(getpid()), port=\(customPort), lock=\(customLockPath)).")
            vm.refreshHealth()
        } else {
            if !AXIsProcessTrusted() && !noPrompt {
                let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
                _ = AXIsProcessTrustedWithOptions(opts)
            }
            let timer = DispatchSource.makeTimerSource(queue: .main)
            timer.schedule(deadline: .now() + 1.5, repeating: 1.5)
            timer.setEventHandler {
                if AXIsProcessTrusted() && coord.start() {
                    SidecarLogger.shared.info("Accessibility granted; Cue EventTap now active.")
                    vm.refreshHealth()
                    permissionRetryTimer?.cancel()
                    permissionRetryTimer = nil
                }
            }
            permissionRetryTimer = timer
            timer.resume()
        }

        // 8. Clean signal handling
        signal(SIGINT, SIG_IGN)
        signal(SIGTERM, SIG_IGN)
        let sigInt = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
        sigInt.setEventHandler { Self.shutdownAndExit() }
        sigInt.resume()

        let sigTerm = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        sigTerm.setEventHandler { Self.shutdownAndExit() }
        sigTerm.resume()

        app.run()
    }

    @MainActor
    private static func shutdownAndExit() {
        SidecarLogger.shared.info("Cue exiting cleanly (PID \(getpid())).")
        permissionRetryTimer?.cancel()
        httpServer?.stop()
        magnifierEngine?.stop()
        coordinator?.stop()
        exit(0)
    }

    private static func resolveModelURL(explicitPath: String?) -> URL? {
        if let p = explicitPath, FileManager.default.fileExists(atPath: p) {
            return URL(fileURLWithPath: p)
        }
        if let bundled = Bundle.main.url(forResource: "voice_command_model", withExtension: "bin") {
            return bundled
        }
        let execDir = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
        let bundleRes = execDir.deletingLastPathComponent().appendingPathComponent("Resources/voice_command_model.bin")
        if FileManager.default.fileExists(atPath: bundleRes.path) {
            return bundleRes
        }
        let cwdRes = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("resources/voice_command_model.bin")
        if FileManager.default.fileExists(atPath: cwdRes.path) {
            return cwdRes
        }
        return nil
    }
}
