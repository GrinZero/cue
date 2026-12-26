import CryptoKit
import Foundation
import Network

/// Zero-dependency local HTTP/1.1 + RFC 6455 WebSocket bridge on `127.0.0.1:<port>` (default 18765)
/// powered by Apple's `Network.framework`. Connects the NSH Desktop Workbench directly to the live
/// native Swift `SidecarCoordinator` and `PhonemeNeuralNet` engine.
final class WorkbenchServer: @unchecked Sendable {
    let port: UInt16
    private let coordinator: SidecarCoordinator
    private let queue = DispatchQueue(label: "com.yuanxinsuo.VoiceCommandSidecar.workbench-server", qos: .userInteractive)
    private let wsLock = NSLock()

    private var listener: NWListener?
    private var wsClients: [ObjectIdentifier: NWConnection] = [:]
    private var healthTimer: DispatchSourceTimer?

    init(port: UInt16 = 18765, coordinator: SidecarCoordinator) {
        self.port = port
        self.coordinator = coordinator
    }

    func start() -> Bool {
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        params.requiredLocalEndpoint = NWEndpoint.hostPort(
            host: NWEndpoint.Host("127.0.0.1"),
            port: NWEndpoint.Port(rawValue: port)!
        )

        do {
            let l = try NWListener(using: params)
            l.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    SidecarLogger.shared.info("WorkbenchServer listening on http://127.0.0.1:\(self.port) & ws://127.0.0.1:\(self.port)/ws")
                case .failed(let err):
                    SidecarLogger.shared.error("WorkbenchServer failed: \(err.localizedDescription)")
                default:
                    break
                }
            }
            l.newConnectionHandler = { [weak self] conn in
                self?.handleConnection(conn)
            }
            l.start(queue: queue)
            self.listener = l

            // Wire real-time coordinator events to WebSocket broadcast
            coordinator.onKeyStateChanged = { [weak self] state in
                self?.broadcast(type: "key_state", payload: state)
            }
            coordinator.onSessionRecorded = { [weak self] rec in
                self?.broadcast(type: "session", payload: rec)
            }
            coordinator.onGrayZoneRecorded = { [weak self] entry in
                self?.broadcast(type: "grayzone", payload: entry)
            }
            coordinator.onConfigChanged = { [weak self] cfg in
                self?.broadcast(type: "config", payload: cfg)
            }

            // Periodic health heartbeat (every 2.5s) to keep Bluetooth/WeType/Permission indicators fresh
            let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
            timer.schedule(deadline: .now() + 2.5, repeating: 2.5)
            timer.setEventHandler { [weak self] in
                guard let self = self, self.hasWebSocketClients() else { return }
                let snap = self.coordinator.buildHealthSnapshot(port: Int(self.port))
                self.broadcast(type: "health", payload: snap)
            }
            healthTimer = timer
            timer.resume()

            return true
        } catch {
            SidecarLogger.shared.error("Failed to create WorkbenchServer listener on 127.0.0.1:\(port): \(error.localizedDescription)")
            return false
        }
    }

    func stop() {
        healthTimer?.cancel()
        healthTimer = nil
        listener?.cancel()
        listener = nil

        wsLock.lock()
        let clients = Array(wsClients.values)
        wsClients.removeAll()
        wsLock.unlock()
        for c in clients {
            c.cancel()
        }
    }

    func broadcastHealthNow() {
        let snap = coordinator.buildHealthSnapshot(port: Int(port))
        broadcast(type: "health", payload: snap)
    }

    func broadcast<T: Codable>(type: String, payload: T) {
        let envelope = WSEnvelope(type: type, payload: payload)
        guard let jsonData = try? JSONEncoder().encode(envelope) else { return }
        let frame = Self.makeWebSocketTextFrame(jsonData)

        wsLock.lock()
        let clients = Array(wsClients.values)
        wsLock.unlock()

        for conn in clients {
            conn.send(content: frame, completion: .contentProcessed { [weak self] err in
                if err != nil {
                    self?.removeWSClient(conn)
                }
            })
        }
    }

    private func hasWebSocketClients() -> Bool {
        wsLock.lock()
        defer { wsLock.unlock() }
        return !wsClients.isEmpty
    }

    private func addWSClient(_ conn: NWConnection) {
        wsLock.lock()
        wsClients[ObjectIdentifier(conn)] = conn
        wsLock.unlock()
    }

    private func removeWSClient(_ conn: NWConnection) {
        wsLock.lock()
        wsClients.removeValue(forKey: ObjectIdentifier(conn))
        wsLock.unlock()
        conn.cancel()
    }

    // MARK: - HTTP / WebSocket Connection Handling

    private func handleConnection(_ conn: NWConnection) {
        conn.start(queue: queue)
        readHTTPRequest(conn: conn, buffer: Data())
    }

    private func readHTTPRequest(conn: NWConnection, buffer: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self = self else { return }
            if error != nil {
                conn.cancel()
                return
            }
            var acc = buffer
            if let data = data, !data.isEmpty {
                acc.append(data)
            }
            guard !acc.isEmpty else {
                if isComplete { conn.cancel() }
                return
            }

            let sep = Data("\r\n\r\n".utf8)
            guard let headerEndRange = acc.range(of: sep) else {
                if acc.count > 1_048_576 || isComplete {
                    conn.cancel()
                    return
                }
                self.readHTTPRequest(conn: conn, buffer: acc)
                return
            }

            let headerData = acc[..<headerEndRange.lowerBound]
            guard let headerStr = String(data: headerData, encoding: .utf8) else {
                conn.cancel()
                return
            }

            let lines = headerStr.components(separatedBy: "\r\n")
            guard let requestLine = lines.first else {
                conn.cancel()
                return
            }
            let parts = requestLine.split(separator: " ")
            guard parts.count >= 2 else {
                conn.cancel()
                return
            }
            let method = String(parts[0]).uppercased()
            let rawPath = String(parts[1])
            let path = rawPath.split(separator: "?", maxSplits: 1).first.map(String.init) ?? rawPath

            var headers: [String: String] = [:]
            for line in lines.dropFirst() {
                if let colon = line.firstIndex(of: ":") {
                    let k = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                    let v = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                    headers[k] = v
                }
            }

            // Check WebSocket upgrade
            if method == "GET" && path == "/ws",
               let upgrade = headers["upgrade"], upgrade.lowercased() == "websocket",
               let wsKey = headers["sec-websocket-key"] {
                self.performWebSocketUpgrade(conn: conn, clientKey: wsKey)
                return
            }

            let contentLength = Int(headers["content-length"] ?? "0") ?? 0
            let bodyStart = headerEndRange.upperBound
            let currentBodyLen = acc.count - bodyStart
            if currentBodyLen < contentLength && !isComplete {
                self.readHTTPRequest(conn: conn, buffer: acc)
                return
            }

            let body = contentLength > 0
                ? Data(acc[bodyStart..<min(acc.count, bodyStart + contentLength)])
                : Data()

            DispatchQueue.global(qos: .userInitiated).async {
                let (status, responseBody) = self.routeHTTP(method: method, path: path, body: body)
                self.sendHTTPResponse(conn: conn, status: status, body: responseBody)
            }
        }
    }

    /// Exposed internally so unit tests can exercise HTTP routes deterministically without sockets.
    func routeHTTP(method: String, path: String, body: Data) -> (Int, Data) {
        if method == "OPTIONS" {
            return (204, Data())
        }

        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        switch (method, path) {
        case ("GET", "/api/health"):
            let snap = coordinator.buildHealthSnapshot(port: Int(port))
            return (200, (try? encoder.encode(snap)) ?? Data("{}".utf8))

        case ("GET", "/api/state"):
            let state = coordinator.buildFullState(port: Int(port))
            return (200, (try? encoder.encode(state)) ?? Data("{}".utf8))

        case ("GET", "/api/config"):
            let cfg = coordinator.currentConfig()
            return (200, (try? encoder.encode(cfg)) ?? Data("{}".utf8))

        case ("POST", "/api/config"):
            guard let updated = try? decoder.decode(SidecarConfig.self, from: body) else {
                return (400, Data("{\"error\":\"Invalid SidecarConfig JSON\"}".utf8))
            }
            let applied = coordinator.updateConfig(updated, persist: true)
            return (200, (try? encoder.encode(applied)) ?? Data("{}".utf8))

        case ("POST", "/api/playground/predict"):
            guard let req = try? decoder.decode(PlaygroundRequest.self, from: body) else {
                return (400, Data("{\"error\":\"Invalid PlaygroundRequest JSON\"}".utf8))
            }
            let result = coordinator.predictPlayground(
                text: req.text,
                durationMs: req.durationMs ?? 650,
                hadSelection: req.hadSelection ?? false,
                inTextField: req.inTextField ?? true
            )
            return (200, (try? encoder.encode(result)) ?? Data("{}".utf8))

        case ("POST", "/api/l1/test"):
            let cfgToTest: L1DecisionConfig
            if !body.isEmpty, let decoded = try? decoder.decode(L1DecisionConfig.self, from: body) {
                cfgToTest = decoded
            } else {
                cfgToTest = coordinator.currentConfig().l1Decision
            }
            let result = L1DecisionClient.testConnectivity(config: cfgToTest)
            return (200, (try? encoder.encode(result)) ?? Data("{}".utf8))

        case ("POST", "/api/system/open-settings"):
            let req = (try? decoder.decode(OpenSettingsRequest.self, from: body))
            let ok = HardwareProbe.openSystemSettings(pane: req?.pane ?? "accessibility")
            return (200, Data("{\"ok\":\(ok)}".utf8))

        case ("POST", "/api/sessions/clear"):
            coordinator.clearSessions()
            return (200, Data("{\"ok\":true}".utf8))

        case ("POST", "/api/grayzone/add-sample"):
            guard let req = try? decoder.decode(AddSampleRequest.self, from: body) else {
                return (400, Data("{\"error\":\"Invalid AddSampleRequest JSON\"}".utf8))
            }
            let ok = coordinator.appendTrainingCandidate(id: req.id, text: req.text, targetCommand: req.targetCommand)
            return (200, Data("{\"ok\":\(ok),\"path\":\"\(SidecarConfig.trainingCandidatesPath)\"}".utf8))

        default:
            return (404, Data("{\"error\":\"Not found\"}".utf8))
        }
    }

    private func sendHTTPResponse(conn: NWConnection, status: Int, body: Data) {
        let reason: String
        switch status {
        case 200: reason = "OK"
        case 204: reason = "No Content"
        case 400: reason = "Bad Request"
        case 404: reason = "Not Found"
        default: reason = "OK"
        }
        var header = "HTTP/1.1 \(status) \(reason)\r\n"
        header += "Content-Type: application/json; charset=utf-8\r\n"
        header += "Content-Length: \(body.count)\r\n"
        header += "Access-Control-Allow-Origin: *\r\n"
        header += "Access-Control-Allow-Methods: GET, POST, OPTIONS\r\n"
        header += "Access-Control-Allow-Headers: Content-Type\r\n"
        header += "Connection: close\r\n\r\n"

        var packet = Data(header.utf8)
        packet.append(body)
        conn.send(content: packet, completion: .contentProcessed { _ in
            conn.cancel()
        })
    }

    // MARK: - RFC 6455 WebSocket Upgrade & Framing

    private func performWebSocketUpgrade(conn: NWConnection, clientKey: String) {
        let magic = clientKey.trimmingCharacters(in: .whitespacesAndNewlines) + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
        let digest = Insecure.SHA1.hash(data: Data(magic.utf8))
        let accept = Data(digest).base64EncodedString()

        let handshake =
            "HTTP/1.1 101 Switching Protocols\r\n" +
            "Upgrade: websocket\r\n" +
            "Connection: Upgrade\r\n" +
            "Sec-WebSocket-Accept: \(accept)\r\n\r\n"

        conn.send(content: Data(handshake.utf8), completion: .contentProcessed { [weak self] err in
            guard let self = self else { return }
            if err != nil {
                conn.cancel()
                return
            }
            self.addWSClient(conn)

            // Push initial full state immediately upon connect
            let initial = self.coordinator.buildFullState(port: Int(self.port))
            if let data = try? JSONEncoder().encode(WSEnvelope(type: "init", payload: initial)) {
                conn.send(content: Self.makeWebSocketTextFrame(data), completion: .contentProcessed { _ in })
            }
            self.readWebSocketLoop(conn: conn)
        })
    }

    private func readWebSocketLoop(conn: NWConnection) {
        conn.receive(minimumIncompleteLength: 2, maximumLength: 4096) { [weak self] data, _, isComplete, error in
            guard let self = self else { return }
            if error != nil || isComplete {
                self.removeWSClient(conn)
                return
            }
            if let data = data, data.count >= 2 {
                let opcode = data[0] & 0x0F
                if opcode == 0x8 {
                    // Close frame
                    self.removeWSClient(conn)
                    return
                }
                if opcode == 0x9 {
                    // Ping -> reply Pong
                    let pong = Data([0x8A, 0x00])
                    conn.send(content: pong, completion: .contentProcessed { _ in })
                }
            }
            self.readWebSocketLoop(conn: conn)
        }
    }

    static func makeWebSocketTextFrame(_ payload: Data) -> Data {
        var frame = Data()
        frame.append(0x81) // FIN + text frame
        let len = payload.count
        if len < 126 {
            frame.append(UInt8(len))
        } else if len <= 0xFFFF {
            frame.append(126)
            frame.append(UInt8((len >> 8) & 0xFF))
            frame.append(UInt8(len & 0xFF))
        } else {
            frame.append(127)
            let len64 = UInt64(len)
            for shift in stride(from: 56, through: 0, by: -8) {
                frame.append(UInt8((len64 >> shift) & 0xFF))
            }
        }
        frame.append(payload)
        return frame
    }
}
