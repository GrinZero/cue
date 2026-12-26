import Cocoa
import Darwin

/// Entry point for `VoiceCommandSidecar.app`.
/// Uses its own independent single-instance lock `/tmp/voice-command-sidecar.lock` and
/// NEVER touches `/tmp/m575-voice-helper.lock` or PID 49284.
@main
enum VoiceCommandSidecarApp {
    static let lockPath = "/tmp/voice-command-sidecar.lock"
    private static var lockFD: Int32 = -1
    private static var coordinator: SidecarCoordinator?

    static func main() {
        var shouldReplace = false
        var customModelPath: String?
        var customConfigPath: String?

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

        // 3. Check Accessibility permission
        if !AXIsProcessTrusted() {
            SidecarLogger.shared.warn("AXIsProcessTrusted() is false; prompting macOS Accessibility dialog.")
            let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(opts)
        }

        // 4. Load configuration & bundled on-device neural weights
        let config = SidecarConfig.load(from: customConfigPath ?? SidecarConfig.defaultPath)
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

        // 5. Start coordinator
        let coord = SidecarCoordinator(config: config, model: model)
        guard coord.start() else {
            SidecarLogger.shared.error("VoiceCommandSidecar failed to start coordinator.")
            exit(1)
        }
        self.coordinator = coord

        // 6. Clean signal handling
        signal(SIGINT, SIG_IGN)
        signal(SIGTERM, SIG_IGN)
        let sigInt = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
        sigInt.setEventHandler {
            SidecarLogger.shared.info("VoiceCommandSidecar exiting on SIGINT (PID \(getpid())).")
            coord.stop()
            exit(0)
        }
        sigInt.resume()

        let sigTerm = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        sigTerm.setEventHandler {
            SidecarLogger.shared.info("VoiceCommandSidecar exiting on SIGTERM (PID \(getpid())).")
            coord.stop()
            exit(0)
        }
        sigTerm.resume()

        SidecarLogger.shared.info("VoiceCommandSidecar started (PID \(getpid()), lock=\(lockPath)).")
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
