import Darwin
import Foundation

/// Canonical runtime paths for Cue (`Cue.app`) and legacy migration compatibility.
/// Iron rule: NEVER touches `/tmp/m575-voice-helper.lock` or `~/.local/bin/m575-voice-helper`.
public enum CueAppPaths {
    public static let defaultLockPath = "/tmp/cue-app.lock"
    public static let legacyLockPath = "/tmp/superfn-boundless.lock"
    public static let protectedLiveDaemonLockPath = "/tmp/m575-voice-helper.lock"
    public static let defaultPort: UInt16 = 18775
    public static let defaultConfigDir = NSHomeDirectory() + "/.config/cue"
    public static let legacyConfigDir = NSHomeDirectory() + "/.config/superfn-boundless"
}

/// Lossless one-time config migration from `~/.config/superfn-boundless/` to `~/.config/cue/`.
/// Keeps the legacy directory untouched as a safe backup.
public enum CueConfigMigrator {
    public static let migratableFiles = ["config.json", "magnifier.json", "ui.json"]

    @discardableResult
    public static func migrateLegacyConfigIfNeeded(
        newConfigDir: String = CueAppPaths.defaultConfigDir,
        legacyConfigDir: String = CueAppPaths.legacyConfigDir,
        fileManager: FileManager = .default
    ) -> [String] {
        guard !fileManager.fileExists(atPath: newConfigDir) else {
            return []
        }

        var isLegacyDir: ObjCBool = false
        guard fileManager.fileExists(atPath: legacyConfigDir, isDirectory: &isLegacyDir),
              isLegacyDir.boolValue else {
            return []
        }

        do {
            try fileManager.createDirectory(atPath: newConfigDir, withIntermediateDirectories: true)
        } catch {
            SidecarLogger.shared.warn("Failed to create Cue config dir \(newConfigDir): \(error.localizedDescription)")
            return []
        }

        var migrated: [String] = []
        for filename in migratableFiles {
            let src = (legacyConfigDir as NSString).appendingPathComponent(filename)
            let dst = (newConfigDir as NSString).appendingPathComponent(filename)
            guard fileManager.fileExists(atPath: src), !fileManager.fileExists(atPath: dst) else {
                continue
            }
            do {
                try fileManager.copyItem(atPath: src, toPath: dst)
                migrated.append(filename)
            } catch {
                SidecarLogger.shared.warn("Failed to migrate \(filename) from \(legacyConfigDir): \(error.localizedDescription)")
            }
        }

        if !migrated.isEmpty {
            SidecarLogger.shared.info(
                "Migrated Cue config (\(migrated.joined(separator: ", "))) from \(legacyConfigDir) -> \(newConfigDir)"
            )
        }
        return migrated
    }
}

/// Single-instance lock acquisition with graceful takeover of legacy `SuperFn` (`/tmp/superfn-boundless.lock`)
/// so old and new instances can never listen to `Fn` simultaneously.
public enum CueLockManager {
    public struct LockAcquisitionResult: Equatable, Sendable {
        public let fd: Int32
        public let blockingLockPath: String?
        public let replacedPIDs: [pid_t]

        public var acquired: Bool { fd >= 0 }
    }

    public static func isProtectedLiveDaemonLock(_ path: String) -> Bool {
        let standardized = (path as NSString).standardizingPath
        return standardized == CueAppPaths.protectedLiveDaemonLockPath
    }

    public static func readLockPID(at path: String) -> pid_t? {
        guard let raw = try? String(contentsOfFile: path, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines),
            let pid = pid_t(raw),
            pid > 1,
            pid != getpid() else {
            return nil
        }
        return pid
    }

    public static func isLockHeldByAnotherProcess(at path: String) -> Bool {
        guard FileManager.default.fileExists(atPath: path) else { return false }
        let fd = open(path, O_RDWR)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        if flock(fd, LOCK_EX | LOCK_NB) == 0 {
            _ = flock(fd, LOCK_UN)
            return false
        }
        return true
    }

    private static func isProtectedMouseDaemonProcess(_ pid: pid_t) -> Bool {
        var buffer = [CChar](repeating: 0, count: 4096)
        let len = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard len > 0 else { return false }
        let path = String(cString: buffer)
        return path.contains("m575-voice-helper")
    }

    @discardableResult
    public static func terminateLockHolder(at path: String, waitTimeoutMs: Int = 1500) -> pid_t? {
        guard !isProtectedLiveDaemonLock(path) else { return nil }
        guard isLockHeldByAnotherProcess(at: path),
              let oldPid = readLockPID(at: path) else {
            return nil
        }
        guard !isProtectedMouseDaemonProcess(oldPid) else {
            SidecarLogger.shared.warn("Refusing to terminate protected live mouse daemon PID \(oldPid).")
            return nil
        }

        _ = kill(oldPid, SIGTERM)
        let deadline = Date().addingTimeInterval(Double(max(100, waitTimeoutMs)) / 1000.0)
        while Date() < deadline {
            if !isLockHeldByAnotherProcess(at: path) && kill(oldPid, 0) != 0 {
                break
            }
            usleep(20_000)
        }
        return oldPid
    }

    public static func acquireSingleInstanceLock(
        lockPath: String,
        legacyLockPaths: [String] = [],
        shouldReplace: Bool
    ) -> LockAcquisitionResult {
        guard !isProtectedLiveDaemonLock(lockPath) else {
            return LockAcquisitionResult(fd: -1, blockingLockPath: lockPath, replacedPIDs: [])
        }

        let safeLegacyPaths = legacyLockPaths.filter {
            $0 != lockPath && !isProtectedLiveDaemonLock($0)
        }

        var replacedPIDs: [pid_t] = []
        if shouldReplace {
            for path in safeLegacyPaths + [lockPath] {
                if let pid = terminateLockHolder(at: path) {
                    replacedPIDs.append(pid)
                }
            }
            for legacyPath in safeLegacyPaths {
                if FileManager.default.fileExists(atPath: legacyPath),
                   !isLockHeldByAnotherProcess(at: legacyPath) {
                    try? FileManager.default.removeItem(atPath: legacyPath)
                }
            }
        } else {
            for legacyPath in safeLegacyPaths {
                if isLockHeldByAnotherProcess(at: legacyPath) {
                    return LockAcquisitionResult(fd: -1, blockingLockPath: legacyPath, replacedPIDs: [])
                }
            }
        }

        let fd = open(lockPath, O_CREAT | O_RDWR, 0o644)
        if fd < 0 || flock(fd, LOCK_EX | LOCK_NB) != 0 {
            if fd >= 0 { close(fd) }
            return LockAcquisitionResult(fd: -1, blockingLockPath: lockPath, replacedPIDs: replacedPIDs)
        }

        _ = ftruncate(fd, 0)
        let pidData = "\(getpid())\n".data(using: .utf8)!
        _ = pidData.withUnsafeBytes { write(fd, $0.baseAddress, pidData.count) }

        return LockAcquisitionResult(fd: fd, blockingLockPath: nil, replacedPIDs: replacedPIDs)
    }
}
