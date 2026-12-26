import Foundation

final class SidecarLogger: @unchecked Sendable {
    static let shared = SidecarLogger()

    private let queue = DispatchQueue(label: "com.yuanxinsuo.VoiceCommandSidecar.logger")
    private let fileURL: URL
    private let dateFormatter: DateFormatter
    private var fileHandle: FileHandle?
    private let echoStdout: Bool

    init(logFilePath: String? = nil, echoStdout: Bool = true) {
        self.echoStdout = echoStdout
        let resolvedPath = logFilePath ?? (NSHomeDirectory() + "/Library/Logs/voice-command-sidecar.log")
        self.fileURL = URL(fileURLWithPath: resolvedPath)

        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        self.dateFormatter = df

        let dir = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: fileURL.path) {
            FileManager.default.createFile(atPath: fileURL.path, contents: nil)
        }
        self.fileHandle = try? FileHandle(forWritingTo: fileURL)
        _ = try? self.fileHandle?.seekToEnd()
    }

    deinit {
        try? fileHandle?.close()
    }

    func log(_ level: String, _ message: String) {
        queue.async { [weak self] in
            guard let self = self else { return }
            let line = "[\(self.dateFormatter.string(from: Date()))] [\(level)] \(message)\n"
            if self.echoStdout {
                fputs(line, stdout)
                fflush(stdout)
            }
            if let data = line.data(using: .utf8) {
                if self.fileHandle == nil {
                    self.fileHandle = try? FileHandle(forWritingTo: self.fileURL)
                    _ = try? self.fileHandle?.seekToEnd()
                }
                if let handle = self.fileHandle {
                    _ = try? handle.write(contentsOf: data)
                }
            }
        }
    }

    func info(_ msg: String) { log("INFO", msg) }
    func warn(_ msg: String) { log("WARN", msg) }
    func error(_ msg: String) { log("ERROR", msg) }
    func debug(_ msg: String) { log("DEBUG", msg) }
}
