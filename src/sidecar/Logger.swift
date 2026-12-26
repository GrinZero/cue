import Darwin
import Foundation

final class SidecarLogger: @unchecked Sendable {
    static let shared = SidecarLogger()

    static func resolveDefaultLogPath(environment: [String: String] = ProcessInfo.processInfo.environment) -> String {
        if let custom = environment["CUE_LOG"], !custom.isEmpty {
            return custom
        }
        return NSHomeDirectory() + "/Library/Logs/cue.log"
    }

    private let queue = DispatchQueue(label: "com.yuanxinsuo.VoiceCommandSidecar.logger")
    let fileURL: URL
    private let dateFormatter: DateFormatter
    private var fileHandle: FileHandle?
    private let echoStdout: Bool

    init(logFilePath: String? = nil, echoStdout: Bool? = nil) {
        self.echoStdout = echoStdout ?? (isatty(STDOUT_FILENO) != 0)
        let resolvedPath = logFilePath ?? Self.resolveDefaultLogPath()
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
            self?.writeLineLocked(level: level, message: message, flushImmediately: false)
        }
    }

    /// Synchronously writes and flushes a diagnostic line to disk (safe for signal / shutdown / uncaught-exception paths
    /// so exit reasons are never lost before process termination).
    func logSync(_ level: String, _ message: String) {
        queue.sync {
            self.writeLineLocked(level: level, message: message, flushImmediately: true)
        }
    }

    private func writeLineLocked(level: String, message: String, flushImmediately: Bool) {
        let line = "[\(dateFormatter.string(from: Date()))] [\(level)] \(message)\n"
        if echoStdout {
            fputs(line, stdout)
            fflush(stdout)
        }
        if let data = line.data(using: .utf8) {
            if fileHandle == nil {
                fileHandle = try? FileHandle(forWritingTo: fileURL)
                _ = try? fileHandle?.seekToEnd()
            }
            if let handle = fileHandle {
                _ = try? handle.write(contentsOf: data)
                if flushImmediately {
                    try? handle.synchronize()
                }
            }
        }
    }

    func info(_ msg: String) { log("INFO", msg) }
    func warn(_ msg: String) { log("WARN", msg) }
    func error(_ msg: String) { log("ERROR", msg) }
    func debug(_ msg: String) { log("DEBUG", msg) }
}
