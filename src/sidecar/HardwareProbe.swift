import Cocoa
import ApplicationServices
import Carbon
import Darwin
import Foundation
import IOKit
import IOKit.hid

/// Strictly READ-ONLY macOS hardware, input method, permission, and legacy daemon probe.
/// NEVER opens HID devices for write, NEVER modifies hardware DPI, and NEVER touches PID 49284.
enum HardwareProbe {
    static let legacyLockPath = "/tmp/m575-voice-helper.lock"

    /// Read-only IORegistry enumeration of connected HID mice / Logitech peripherals.
    static func connectedMouseDevices() -> [HardwareDeviceInfo] {
        var iterator: io_iterator_t = 0
        let matching = IOServiceMatching("IOHIDDevice")
        let kr = IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator)
        guard kr == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }

        var results: [HardwareDeviceInfo] = []
        var seenKeys = Set<String>()

        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }

            let product = registryString(service, key: "Product") ?? ""
            let manufacturer = registryString(service, key: "Manufacturer") ?? ""
            let transport = registryString(service, key: "Transport") ?? "HID"
            let vendorId = registryInt(service, key: "VendorID") ?? 0
            let productId = registryInt(service, key: "ProductID") ?? 0
            let battery = registryInt(service, key: "BatteryPercent")

            let primaryUsagePage = registryInt(service, key: "PrimaryUsagePage") ?? 0
            let primaryUsage = registryInt(service, key: "PrimaryUsage") ?? 0

            // Include pointing devices (UsagePage 1, Usage 2 = Mouse) or known Logitech devices (0x046D)
            let isPointing = (primaryUsagePage == 1 && primaryUsage == 2)
            let isLogitech = (vendorId == 0x046D) || manufacturer.localizedCaseInsensitiveContains("Logitech")
            let isM575 = (vendorId == 0x046D && productId == 0xB027) || product.localizedCaseInsensitiveContains("M575")

            // Skip built-in FIFO internal trackpad unless no external mice exist? Keep Logitech & external Bluetooth/USB mice!
            guard isM575 || isLogitech || (isPointing && transport != "FIFO") else {
                continue
            }

            let resolvedProduct: String
            if !product.isEmpty {
                resolvedProduct = product
            } else if isM575 {
                resolvedProduct = "ERGO M575"
            } else if isLogitech {
                resolvedProduct = String(format: "Logitech HID (0x%04X)", productId)
            } else {
                resolvedProduct = "HID Mouse"
            }

            let dedupKey = "\(vendorId):\(productId):\(resolvedProduct)"
            if seenKeys.contains(dedupKey) {
                continue
            }
            seenKeys.insert(dedupKey)

            results.append(HardwareDeviceInfo(
                product: resolvedProduct,
                manufacturer: manufacturer.isEmpty ? (vendorId == 0x046D ? "Logitech" : "Unknown") : manufacturer,
                vendorId: vendorId,
                productId: productId,
                vendorIdHex: String(format: "%04X", vendorId),
                productIdHex: String(format: "%04X", productId),
                transport: transport,
                batteryPercent: battery,
                isM575: isM575,
                connected: true
            ))
        }

        // Put ERGO M575 first
        results.sort { lhs, rhs in
            if lhs.isM575 != rhs.isM575 { return lhs.isM575 }
            return lhs.product < rhs.product
        }
        return results
    }

    /// Read-only check for WeType (`微信输入法`) process & installation status.
    static func probeWeType() -> (installed: Bool, running: Bool) {
        let installedPaths = [
            "/Library/Input Methods/WeType.app",
            NSHomeDirectory() + "/Library/Input Methods/WeType.app",
        ]
        let installed = installedPaths.contains { FileManager.default.fileExists(atPath: $0) }

        // Fast path: check NSWorkspace runningApplications first (microseconds, zero full-PID proc_pidpath crawl)
        let workspaceRunning = NSWorkspace.shared.runningApplications.contains { app in
            if let bid = app.bundleIdentifier, bid.localizedCaseInsensitiveContains("wetype") {
                return true
            }
            if let name = app.localizedName,
               name.localizedCaseInsensitiveContains("WeType") || name.contains("微信输入法") {
                return true
            }
            return false
        }
        if workspaceRunning {
            return (true, true)
        }

        // Fallback via libproc (catches headless Input Method daemons not listed in NSWorkspace) using zero-alloc C matching.
        let running = isProcessRunning(matchingSubstrings: ["WeType.app", "/WeType", "微信输入法"])
        return (installed || running, running)
    }

    /// Kernel-atomic non-blocking `flock` check to verify whether another live process currently holds `path`.
    /// Immune to stale PID files and macOS PID reuse.
    static func isLockFileActivelyHeld(at path: String) -> Bool {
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

    /// Read-only check of an external legacy mouse daemon (`/tmp/m575-voice-helper.lock`).
    /// Requires the lock file to be actively `flock`-held so stale lock files never falsely report running.
    static func probeLegacyDaemon(lockPath: String = legacyLockPath) -> (pid: Int?, running: Bool) {
        guard isLockFileActivelyHeld(at: lockPath) else {
            return (nil, false)
        }
        guard let raw = try? String(contentsOfFile: lockPath, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines),
              let pid = pid_t(raw), pid > 1 else {
            return (nil, true)
        }
        // `kill(pid, 0)` only checks existence without sending any signal
        let alive = (kill(pid, 0) == 0 || errno == EPERM)
        return (Int(pid), alive)
    }

    static func openSystemSettings(pane: String) -> Bool {
        let urlString: String
        switch pane.lowercased() {
        case "input-monitoring", "input_monitoring", "listen":
            urlString = "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"
        default:
            urlString = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        }
        guard let url = URL(string: urlString) else { return false }
        var ok = false
        if Thread.isMainThread {
            ok = NSWorkspace.shared.open(url)
        } else {
            DispatchQueue.main.sync {
                ok = NSWorkspace.shared.open(url)
            }
        }
        return ok
    }

    // MARK: - Private IORegistry & libproc helpers

    private static func registryString(_ service: io_object_t, key: String) -> String? {
        guard let cf = IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() else {
            return nil
        }
        return cf as? String
    }

    private static func registryInt(_ service: io_object_t, key: String) -> Int? {
        guard let cf = IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() else {
            return nil
        }
        if let n = cf as? NSNumber {
            return n.intValue
        }
        return nil
    }

    private static func isProcessRunning(matchingSubstrings needles: [String]) -> Bool {
        let byteCount = proc_listpids(UInt32(PROC_ALL_PIDS), 0, nil, 0)
        guard byteCount > 0 else { return false }
        let count = Int(byteCount) / MemoryLayout<pid_t>.size
        var pids = [pid_t](repeating: 0, count: count + 16)
        let actualBytes = pids.withUnsafeMutableBytes { buf in
            proc_listpids(UInt32(PROC_ALL_PIDS), 0, buf.baseAddress, Int32(buf.count))
        }
        guard actualBytes > 0 else { return false }
        let actualCount = Int(actualBytes) / MemoryLayout<pid_t>.size

        var pathBuf = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let cNeedles: [[CChar]] = needles.map { Array($0.utf8CString) }
        return pathBuf.withUnsafeMutableBufferPointer { buf -> Bool in
            guard let base = buf.baseAddress else { return false }
            let bufSize = UInt32(buf.count)
            for i in 0..<actualCount {
                let pid = pids[i]
                if pid <= 0 { continue }
                let len = proc_pidpath(pid, base, bufSize)
                if len > 0 {
                    for needle in cNeedles {
                        let matched = needle.withUnsafeBufferPointer { nBuf -> Bool in
                            guard let nPtr = nBuf.baseAddress else { return false }
                            return strcasestr(base, nPtr) != nil
                        }
                        if matched {
                            return true
                        }
                    }
                }
            }
            return false
        }
    }
}
