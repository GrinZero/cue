import Cocoa
import Darwin

/// Entry point for `VoiceCommandSidecar.app`.
/// - Independent single-instance lock `/tmp/voice-command-sidecar.lock` (NEVER touches PID 49284 / m575-voice-helper!).
/// - P1-3: If launched before Accessibility / Input Monitoring permission is granted, keeps the app
///   event loop alive and polls until permission is granted (up to `--ax-timeout-sec`, default 300s),
///   automatically attaching the `CGEventTap` the moment the user checks the box in System Settings.
@main
enum VoiceCommandSidecarApp {
    static let lockPath = "/tmp/voice-command-sidecar.lock"
    private static var lockFD: Int32 = -1
    private static var coordinator: SidecarCoordinator?
    private static var permissionRetryTimer: DispatchSourceTimer?

    static func main() {
        var shouldReplace = false
        var customModelPath: String?
        var customConfigPath: String?
        var customAXTimeoutSec: Int?

        var args = CommandLine.arguments.dropFirst()
        while let arg = args.first {
            args = args.dropFirst()
            switch arg {
            case "--replace":
                shouldReplace = true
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
            case "--ax-timeout-sec":
                if let v = args.first, let sec = Int(v) {
                    customAXTimeoutSec = max(0, sec)
                    args = args.dropFirst()
                }
            default:
                break
            }
        }

        // 1. Independent single-instance lock (strictly isolated from m575-voice-helper!)
        if shouldReplace,
           let oldPidStr = try? String(contentsOfFile: lockPath, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
           let oldPid = pid_t(oldPidStr), oldPid > 1, oldPid != getpid() {
            kill(oldPid, SIGTERM)
            usleep(150_000)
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
        let config = SidecarConfig.load(from: customConfigPath ?? SidecarConfig.defaultPath)
        let axTimeoutSec = customAXTimeoutSec ?? config.axPermissionTimeoutSec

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

        // 4. Create coordinator and attach immediately if permissions ready; otherwise poll cleanly (P1-3)
        let coord = SidecarCoordinator(config: config, model: model)
        self.coordinator = coord

        if AXIsProcessTrusted() && coord.start() {
            SidecarLogger.shared.info("VoiceCommandSidecar started immediately (PID \(getpid()), lock=\(lockPath)).")
        } else {
            if !AXIsProcessTrusted() {
                SidecarLogger.shared.warn("Accessibility permission not yet granted; prompting macOS dialog and polling (timeout=\(axTimeoutSec)s)...")
                let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
                _ = AXIsProcessTrustedWithOptions(opts)
            } else {
                SidecarLogger.shared.warn("CGEventTap not yet permitted (check Input Monitoring / Accessibility); polling (timeout=\(axTimeoutSec)s)...")
            }

            let waitStart = ProcessInfo.processInfo.systemUptime
            let timer = DispatchSource.makeTimerSource(queue: .main)
            timer.schedule(deadline: .now() + 1.0, repeating: 1.0)
            timer.setEventHandler {
                if AXIsProcessTrusted() && coord.start() {
                    SidecarLogger.shared.info("Accessibility / EventTap permissions granted; SidecarCoordinator is now active (PID \(getpid())).")
                    permissionRetryTimer?.cancel()
                    permissionRetryTimer = nil
                    return
                }
                if axTimeoutSec > 0 {
                    let elapsed = ProcessInfo.processInfo.systemUptime - waitStart
                    if elapsed >= TimeInterval(axTimeoutSec) {
                        SidecarLogger.shared.error("Timed out after \(axTimeoutSec)s waiting for Accessibility / Input Monitoring permission. Exiting.")
                        permissionRetryTimer?.cancel()
                        permissionRetryTimer = nil
                        exit(1)
                    }
                }
            }
            permissionRetryTimer = timer
            timer.resume()
        }

        // 5. Clean signal handling
        signal(SIGINT, SIG_IGN)
        signal(SIGTERM, SIG_IGN)
        let sigInt = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
        sigInt.setEventHandler {
            SidecarLogger.shared.info("VoiceCommandSidecar exiting on SIGINT (PID \(getpid())).")
            permissionRetryTimer?.cancel()
            coord.stop()
            exit(0)
        }
        sigInt.resume()

        let sigTerm = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        sigTerm.setEventHandler {
            SidecarLogger.shared.info("VoiceCommandSidecar exiting on SIGTERM (PID \(getpid())).")
            permissionRetryTimer?.cancel()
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
