import Cocoa
import Darwin

/// Entry point for `VoiceCommandSidecar.app`.
/// - Independent single-instance lock `/tmp/voice-command-sidecar.lock` (NEVER touches PID 49284 / m575-voice-helper!).
/// - Always starts local WorkbenchServer (`http://127.0.0.1:18765` & `ws://127.0.0.1:18765/ws`) immediately so the NSH
///   Workbench UI can connect, inspect live permissions/hardware, run the neural playground, and trigger System Settings.
@main
enum VoiceCommandSidecarApp {
    static let lockPath = "/tmp/voice-command-sidecar.lock"
    private static var lockFD: Int32 = -1
    private static var coordinator: SidecarCoordinator?
    private static var workbenchServer: WorkbenchServer?
    private static var permissionRetryTimer: DispatchSourceTimer?

    static func main() {
        var shouldReplace = false
        var customModelPath: String?
        var customConfigPath: String?
        var customAXTimeoutSec: Int?
        var customPort: UInt16?
        var noPrompt = false

        var args = CommandLine.arguments.dropFirst()
        while let arg = args.first {
            args = args.dropFirst()
            switch arg {
            case "--replace":
                shouldReplace = true
            case "--no-prompt":
                noPrompt = true
            case "--model":
                if let p = args.first {
                    customModelPath = p
                    args = args.dropFirst()
                }
            case "--config":
                if let p = args.first {
                    customConfigPath = p
                    args = args.dropFirst()
                }
            case "--port":
                if let v = args.first, let p = UInt16(v) {
                    customPort = p
                    args = args.dropFirst()
                }
            case "--ax-timeout-sec":
                if let v = args.first, let sec = Int(v) {
                    customAXTimeoutSec = max(0, sec)
                    args = args.dropFirst()
                }
            default:
                break
            }
        }

        // 1. Independent single-instance lock (strictly isolated from m575-voice-helper / PID 49284!)
        if shouldReplace,
           let oldPidStr = try? String(contentsOfFile: lockPath, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
           let oldPid = pid_t(oldPidStr), oldPid > 1, oldPid != getpid() {
            kill(oldPid, SIGTERM)
            usleep(180_000)
        }

        lockFD = open(lockPath, O_CREAT | O_RDWR, 0o644)
        if lockFD < 0 || flock(lockFD, LOCK_EX | LOCK_NB) != 0 {
            SidecarLogger.shared.info("Another VoiceCommandSidecar instance is already running. Pass --replace to restart it.")
            exit(0)
        }
        _ = ftruncate(lockFD, 0)
        let pidData = "\(getpid())\n".data(using: .utf8)!
        _ = pidData.withUnsafeBytes { write(lockFD, $0.baseAddress, pidData.count) }

        // 2. Initialize NSApplication as background LSUIElement accessory
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)

        // 3. Load configuration & bundled on-device neural weights
        let resolvedConfigPath = customConfigPath ?? SidecarConfig.defaultPath
        let config = SidecarConfig.load(from: resolvedConfigPath)
        let axTimeoutSec = customAXTimeoutSec ?? config.axPermissionTimeoutSec
        let port = customPort ?? UInt16(clamping: config.workbenchPort)

        guard let modelURL = resolveModelURL(explicitPath: customModelPath) else {
            SidecarLogger.shared.error("Could not locate voice_command_model.bin in app bundle or resources/.")
            exit(1)
        }

        let model: PhonemeNeuralNet
        do {
            model = try PhonemeNeuralNet(contentsOf: modelURL)
            SidecarLogger.shared.info("Loaded neural model from \(modelURL.path) (vocab=\(model.vocabSize), d=\(model.dModel), classes=\(model.numCommands))")
        } catch {
            SidecarLogger.shared.error("Failed to load neural model: \(error.localizedDescription)")
            exit(1)
        }

        // 4. Create coordinator + start local WorkbenchServer IMMEDIATELY
        let coord = SidecarCoordinator(
            config: config,
            model: model,
            modelPath: modelURL.path,
            configPath: resolvedConfigPath
        )
        self.coordinator = coord

        let server = WorkbenchServer(port: port, coordinator: coord)
        self.workbenchServer = server
        _ = server.start()

        // 5. Attach CGEventTap immediately if permissions ready; otherwise poll cleanly without exiting while UI is connected
        if AXIsProcessTrusted() && coord.start() {
            SidecarLogger.shared.info("VoiceCommandSidecar started immediately (PID \(getpid()), port=\(port), lock=\(lockPath)).")
            server.broadcastHealthNow()
        } else {
            if !AXIsProcessTrusted() && !noPrompt {
                SidecarLogger.shared.warn("Accessibility permission not yet granted; prompting macOS dialog and polling...")
                let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
                _ = AXIsProcessTrustedWithOptions(opts)
            } else {
                SidecarLogger.shared.warn("CGEventTap not yet permitted (waiting for Accessibility); WorkbenchServer remains online on 127.0.0.1:\(port).")
            }

            let waitStart = ProcessInfo.processInfo.systemUptime
            let timer = DispatchSource.makeTimerSource(queue: .main)
            timer.schedule(deadline: .now() + 1.0, repeating: 1.0)
            timer.setEventHandler {
                if AXIsProcessTrusted() && coord.start() {
                    SidecarLogger.shared.info("Accessibility / EventTap permissions granted; SidecarCoordinator is now active (PID \(getpid())).")
                    server.broadcastHealthNow()
                    permissionRetryTimer?.cancel()
                    permissionRetryTimer = nil
                    return
                }
                if axTimeoutSec > 0 && customAXTimeoutSec != nil {
                    let elapsed = ProcessInfo.processInfo.systemUptime - waitStart
                    if elapsed >= TimeInterval(axTimeoutSec) {
                        SidecarLogger.shared.warn("Permission poll window (\(axTimeoutSec)s) elapsed; continuing to serve Workbench UI.")
                        permissionRetryTimer?.cancel()
                        permissionRetryTimer = nil
                    }
                }
            }
            permissionRetryTimer = timer
            timer.resume()
        }

        // 6. Clean signal handling
        signal(SIGINT, SIG_IGN)
        signal(SIGTERM, SIG_IGN)
        let sigInt = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
        sigInt.setEventHandler {
            SidecarLogger.shared.info("VoiceCommandSidecar exiting on SIGINT (PID \(getpid())).")
            permissionRetryTimer?.cancel()
            server.stop()
            coord.stop()
            exit(0)
        }
        sigInt.resume()

        let sigTerm = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        sigTerm.setEventHandler {
            SidecarLogger.shared.info("VoiceCommandSidecar exiting on SIGTERM (PID \(getpid())).")
            permissionRetryTimer?.cancel()
            server.stop()
            coord.stop()
            exit(0)
        }
        sigTerm.resume()

        app.run()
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
