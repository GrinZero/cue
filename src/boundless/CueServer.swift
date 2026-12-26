import Cocoa
import Foundation
import Network

public struct CueUIControlRequest: Codable, Sendable {
    public var expanded: Bool?
    public var tab: BoundlessDeckTab?
    public var hubOpen: Bool?
    public var hubTab: MenuBarHubTab?
    public var orbMode: OrbDisplayMode?
    public var previewOrb: Bool?
    public var playgroundText: String?
    public var demoListening: Bool?
    public var demoBanner: String?
    public var previewLensAtX: Double?
    public var previewLensAtY: Double?
}

struct MagnifierLayoutDebugResponse: Codable, Sendable {
    let active: Bool
    let trackingMode: String
    let isPinned: Bool
    let isUsingVisualCursor: Bool
    let isPushingEdge: Bool
    let pushEdgeMask: UInt8
    let lensX: Double
    let lensY: Double
    let lensW: Double
    let lensH: Double
    let sourceX: Double
    let sourceY: Double
    let sourceW: Double
    let sourceH: Double
    let realCursorX: Double
    let realCursorY: Double
    let visualCursorX: Double
    let visualCursorY: Double
    let safeZoneLocalX: Double
    let safeZoneLocalY: Double
    let safeZoneLocalW: Double
    let safeZoneLocalH: Double
}

struct CueStatusResponse: Codable, Sendable {
    let app: String
    let pid: Int32
    let port: Int
    let lockPath: String
    let health: HealthSnapshot
    let magnifier: MagnifierRuntimeSnapshot
}

/// Lightweight local HTTP/1.1 control & telemetry bridge for Cue on `127.0.0.1:18775`.
/// Strictly isolated from legacy/parallel ports (`18765`, `8795`, `18769`).
final class CueServer: @unchecked Sendable {
    let port: UInt16
    let lockPath: String
    private let coordinator: SidecarCoordinator
    private let magnifierEngine: BoundlessMagnifierEngine
    private weak var viewModel: BoundlessViewModel?
    private let queue = DispatchQueue(label: "io.grinzero.cue.server", qos: .userInteractive)
    private var listener: NWListener?

    init(
        port: UInt16 = CueAppPaths.defaultPort,
        lockPath: String = CueAppPaths.defaultLockPath,
        coordinator: SidecarCoordinator,
        magnifierEngine: BoundlessMagnifierEngine,
        viewModel: BoundlessViewModel?
    ) {
        self.port = port
        self.lockPath = lockPath
        self.coordinator = coordinator
        self.magnifierEngine = magnifierEngine
        self.viewModel = viewModel
    }

    func start() -> Bool {
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        guard let nwPort = NWEndpoint.Port(rawValue: port) else { return false }
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: NWEndpoint.Host("127.0.0.1"), port: nwPort)

        do {
            let l = try NWListener(using: params)
            l.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    SidecarLogger.shared.info("CueServer listening on http://127.0.0.1:\(self.port)")
                case .failed(let err):
                    SidecarLogger.shared.error("CueServer failed: \(err.localizedDescription)")
                default:
                    break
                }
            }
            l.newConnectionHandler = { [weak self] conn in
                self?.handleConnection(conn)
            }
            l.start(queue: queue)
            self.listener = l
            return true
        } catch {
            SidecarLogger.shared.error("Failed to start CueServer on 127.0.0.1:\(port): \(error.localizedDescription)")
            return false
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    private func handleConnection(_ conn: NWConnection) {
        conn.start(queue: queue)
        readRequest(conn: conn, buffer: Data())
    }

    private func readRequest(conn: NWConnection, buffer: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self = self else { return }
            if error != nil {
                conn.cancel()
                return
            }
            var acc = buffer
            if let data = data, !data.isEmpty { acc.append(data) }
            guard !acc.isEmpty else {
                if isComplete { conn.cancel() }
                return
            }

            let sep = Data("\r\n\r\n".utf8)
            guard let headerEnd = acc.range(of: sep) else {
                if acc.count > 262_144 || isComplete { conn.cancel(); return }
                self.readRequest(conn: conn, buffer: acc)
                return
            }

            guard let headerStr = String(data: acc[..<headerEnd.lowerBound], encoding: .utf8) else {
                conn.cancel()
                return
            }
            let lines = headerStr.components(separatedBy: "\r\n")
            guard let first = lines.first else { conn.cancel(); return }
            let parts = first.split(separator: " ")
            guard parts.count >= 2 else { conn.cancel(); return }
            let method = String(parts[0]).uppercased()
            let rawPath = String(parts[1])
            let path = rawPath.split(separator: "?", maxSplits: 1).first.map(String.init) ?? rawPath

            var contentLength = 0
            for line in lines.dropFirst() {
                if let colon = line.firstIndex(of: ":") {
                    let k = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                    if k == "content-length" {
                        contentLength = Int(line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)) ?? 0
                    }
                }
            }
            let bodyStart = headerEnd.upperBound
            if acc.count - bodyStart < contentLength && !isComplete {
                self.readRequest(conn: conn, buffer: acc)
                return
            }
            let body = contentLength > 0 ? Data(acc[bodyStart..<min(acc.count, bodyStart + contentLength)]) : Data()

            DispatchQueue.global(qos: .userInitiated).async {
                let (status, respBody) = self.routeHTTP(method: method, path: path, body: body)
                self.sendResponse(conn: conn, status: status, body: respBody)
            }
        }
    }

    func routeHTTP(method: String, path: String, body: Data) -> (Int, Data) {
        if method == "OPTIONS" { return (204, Data()) }

        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        switch (method, path) {
        case ("GET", "/api/health"), ("GET", "/api/status"):
            let resp = CueStatusResponse(
                app: "Cue",
                pid: getpid(),
                port: Int(port),
                lockPath: lockPath,
                health: coordinator.buildHealthSnapshot(port: Int(port)),
                magnifier: magnifierEngine.buildSnapshot()
            )
            return (200, (try? encoder.encode(resp)) ?? Data("{}".utf8))

        case ("POST", "/api/playground"):
            guard let req = try? decoder.decode(PlaygroundRequest.self, from: body) else {
                return (400, Data("{\"error\":\"invalid_json\"}".utf8))
            }
            let res = coordinator.predictPlayground(
                text: req.text,
                durationMs: req.durationMs ?? 650,
                hadSelection: req.hadSelection ?? false,
                inTextField: req.inTextField ?? true
            )
            return (200, (try? encoder.encode(res)) ?? Data("{}".utf8))

        case ("POST", "/api/magnifier/patch"):
            guard let patch = try? decoder.decode(MagnifierConfigPatch.self, from: body) else {
                return (400, Data("{\"error\":\"invalid_patch\"}".utf8))
            }
            let snap = magnifierEngine.applyPatchSync(patch, flashLens: true)
            return (200, (try? encoder.encode(snap)) ?? Data("{}".utf8))

        case ("POST", "/api/magnifier/toggle"):
            let snap = magnifierEngine.toggleEnabledSync()
            return (200, (try? encoder.encode(snap)) ?? Data("{}".utf8))

        case ("GET", "/api/magnifier/layout"):
            guard let l = magnifierEngine.currentLayoutSnapshot() else {
                return (200, Data("{\"active\":false}".utf8))
            }
            let resp = MagnifierLayoutDebugResponse(
                active: true,
                trackingMode: l.trackingMode.rawValue,
                isPinned: l.isPinned,
                isUsingVisualCursor: l.isUsingVisualCursor,
                isPushingEdge: l.isPushingEdge,
                pushEdgeMask: l.pushEdgeMask.rawValue,
                lensX: Double(l.lensFrame.origin.x),
                lensY: Double(l.lensFrame.origin.y),
                lensW: Double(l.lensFrame.width),
                lensH: Double(l.lensFrame.height),
                sourceX: Double(l.sourceRect.origin.x),
                sourceY: Double(l.sourceRect.origin.y),
                sourceW: Double(l.sourceRect.width),
                sourceH: Double(l.sourceRect.height),
                realCursorX: Double(l.realCursorScreenPoint.x),
                realCursorY: Double(l.realCursorScreenPoint.y),
                visualCursorX: Double(l.visualCursorScreenPoint.x),
                visualCursorY: Double(l.visualCursorScreenPoint.y),
                safeZoneLocalX: Double(l.safeZoneInLens.origin.x),
                safeZoneLocalY: Double(l.safeZoneInLens.origin.y),
                safeZoneLocalW: Double(l.safeZoneInLens.width),
                safeZoneLocalH: Double(l.safeZoneInLens.height)
            )
            return (200, (try? encoder.encode(resp)) ?? Data("{}".utf8))

        case ("POST", "/api/ui"):
            guard let req = try? decoder.decode(CueUIControlRequest.self, from: body) else {
                return (400, Data("{\"error\":\"invalid_ui_request\"}".utf8))
            }
            let sem = DispatchSemaphore(value: 0)
            DispatchQueue.main.async {
                if let vm = self.viewModel {
                    if let orbMode = req.orbMode {
                        vm.setOrbDisplayMode(orbMode, persist: false)
                    }
                    if req.previewOrb == true {
                        vm.previewOrbBriefly(duration: 8.0)
                    }
                    if let hubOpen = req.hubOpen {
                        if hubOpen {
                            vm.openHub(tab: req.hubTab)
                        } else {
                            vm.closeHub()
                        }
                    } else if let hubTab = req.hubTab {
                        vm.hubTab = hubTab
                    }
                    if let exp = req.expanded {
                        vm.setExpanded(exp, tab: req.tab)
                    } else if let tab = req.tab {
                        vm.activeTab = tab
                    }
                    if let text = req.playgroundText {
                        vm.evaluatePlayground(text)
                    }
                    if let demo = req.demoListening {
                        vm.setDemoListeningState(demo, banner: req.demoBanner)
                    }
                }
                if let px = req.previewLensAtX, let py = req.previewLensAtY {
                    self.magnifierEngine.previewAtPointOnMain(CGPoint(x: px, y: py))
                }
                sem.signal()
            }
            _ = sem.wait(timeout: .now() + .seconds(2))
            return (200, Data("{\"ok\":true}".utf8))

        default:
            return (404, Data("{\"error\":\"not_found\"}".utf8))
        }
    }

    private func sendResponse(conn: NWConnection, status: Int, body: Data) {
        let reason: String
        switch status {
        case 200: reason = "OK"
        case 204: reason = "No Content"
        case 400: reason = "Bad Request"
        default: reason = "Not Found"
        }
        let header = [
            "HTTP/1.1 \(status) \(reason)",
            "Content-Type: application/json; charset=utf-8",
            "Content-Length: \(body.count)",
            "Connection: close",
            "",
            "",
        ].joined(separator: "\r\n")
        var payload = Data(header.utf8)
        payload.append(body)
        conn.send(content: payload, completion: .contentProcessed { _ in
            conn.cancel()
        })
    }
}
