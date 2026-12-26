import Foundation

struct L1ConnectivityTestResult: Codable, Equatable, Sendable {
    let ok: Bool
    let statusCode: Int
    let latencyMs: Double
    let message: String
    let replyPreview: String?
}

/// Optional L1 AI Decision API client configured via `~/.config/voice-mouse/config.json`.
/// Disabled by default (0 network calls). When enabled and the local neural model falls in the
/// ambiguous probability band, sends a strict low-timeout classification request and validates
/// the returned action against the closed `VoiceCommand` allowlist.
final class L1DecisionClient: @unchecked Sendable {
    private let lock = NSLock()
    private var config: L1DecisionConfig

    init(config: L1DecisionConfig) {
        self.config = config
    }

    func updateConfig(_ newConfig: L1DecisionConfig) {
        lock.lock()
        config = newConfig
        lock.unlock()
    }

    private func currentConfig() -> L1DecisionConfig {
        lock.lock()
        defer { lock.unlock() }
        return config
    }

    var isEnabled: Bool {
        let cfg = currentConfig()
        guard cfg.enabled else { return false }
        guard cfg.resolvedApiKey() != nil else { return false }
        return Self.normalizedEndpointURL(from: cfg.endpoint) != nil
    }

    static func normalizedEndpointURL(from raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasSuffix("/chat/completions") {
            return URL(string: trimmed)
        }
        if trimmed.hasSuffix("/v1") || trimmed.hasSuffix("/v1/") {
            let base = trimmed.hasSuffix("/") ? String(trimmed.dropLast()) : trimmed
            return URL(string: "\(base)/chat/completions")
        }
        return URL(string: trimmed)
    }

    func shouldConsult(for neuralDecision: CommandDecision) -> Bool {
        let cfg = currentConfig()
        guard isEnabled else { return false }
        guard neuralDecision.command == .passDictation else { return false }
        var maxCmdProb: Float = 0
        for i in 1..<neuralDecision.probabilities.count {
            if neuralDecision.probabilities[i] > maxCmdProb {
                maxCmdProb = neuralDecision.probabilities[i]
            }
        }
        return maxCmdProb >= cfg.minProbToQuery && maxCmdProb < cfg.maxProbToQuery
    }

    /// Parses a structured JSON response like `{"command":"PASTE","confidence":0.95}` strictly
    /// against the closed `VoiceCommand` allowlist. Never accepts arbitrary keycodes or scripts.
    static func parseAllowedResponse(_ jsonString: String, minConfidence: Float = 0.85) -> (VoiceCommand, Float)? {
        guard let data = jsonString.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let cmdStr = obj["command"] as? String,
              let cmd = VoiceCommand.fromCanonicalName(cmdStr) else {
            return nil
        }
        let conf: Float
        if let n = obj["confidence"] as? NSNumber {
            conf = n.floatValue
        } else {
            conf = 1.0
        }
        if cmd != .passDictation && conf < minConfidence {
            return (.passDictation, conf)
        }
        return (cmd, conf)
    }

    /// Synchronous bounded HTTP call (runs on worker queue, never on main/event-tap thread).
    func decideSync(
        utterance: String,
        durationMs: Double,
        hadSelection: Bool,
        inTextField: Bool
    ) -> (VoiceCommand, Float)? {
        let cfg = currentConfig()
        guard cfg.enabled,
              let url = Self.normalizedEndpointURL(from: cfg.endpoint),
              let apiKey = cfg.resolvedApiKey() else {
            return nil
        }

        let allowedList = VoiceCommand.allCases.map(\.canonicalName).joined(separator: ", ")
        let systemPrompt = """
        You classify a short macOS voice utterance into exactly one enum from: [\(allowedList)].
        Return strict JSON only: {"command":"<ENUM>","confidence":0.0-1.0}.
        If the utterance is normal chat, a question, negated, or mentions a command word as text, return PASS_DICTATION.
        """
        let userPayload = "utterance=\(utterance)\nduration_ms=\(Int(durationMs))\nhad_selection=\(hadSelection)\nin_text_field=\(inTextField)"

        let reqBody: [String: Any] = [
            "model": cfg.model,
            "temperature": 0.0,
            "max_tokens": 40,
            "response_format": ["type": "json_object"],
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": userPayload],
            ],
        ]

        guard let bodyData = try? JSONSerialization.data(withJSONObject: reqBody) else {
            return nil
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = Double(max(150, cfg.timeoutMs)) / 1000.0
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = bodyData

        let sem = DispatchSemaphore(value: 0)
        final class Box: @unchecked Sendable {
            var result: (VoiceCommand, Float)?
        }
        let box = Box()

        let task = URLSession.shared.dataTask(with: request) { data, response, error in
            defer { sem.signal() }
            guard error == nil,
                  let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode),
                  let data = data,
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let choices = root["choices"] as? [[String: Any]],
                  let first = choices.first,
                  let message = first["message"] as? [String: Any],
                  let content = message["content"] as? String else {
                return
            }
            box.result = Self.parseAllowedResponse(content)
        }
        task.resume()

        let waitResult = sem.wait(timeout: .now() + .milliseconds(max(150, cfg.timeoutMs)))
        if waitResult == .timedOut {
            task.cancel()
            SidecarLogger.shared.warn("L1 Decision API timed out after \(cfg.timeoutMs)ms; falling back to PASS_DICTATION.")
            return nil
        }
        return box.result
    }

    /// Real connectivity test triggered explicitly from the NSH Workbench UI.
    static func testConnectivity(config: L1DecisionConfig) -> L1ConnectivityTestResult {
        let t0 = DispatchTime.now().uptimeNanoseconds
        guard let url = normalizedEndpointURL(from: config.endpoint) else {
            return L1ConnectivityTestResult(ok: false, statusCode: 0, latencyMs: 0, message: "API Base URL 格式无效", replyPreview: nil)
        }
        guard let apiKey = config.resolvedApiKey() else {
            return L1ConnectivityTestResult(ok: false, statusCode: 0, latencyMs: 0, message: "未配置 API Key（请填写密钥或设置环境变量 \(config.apiKeyEnv)）", replyPreview: nil)
        }

        let reqBody: [String: Any] = [
            "model": config.model,
            "temperature": 0.0,
            "max_tokens": 32,
            "messages": [
                ["role": "system", "content": "Return JSON only: {\"command\":\"PASTE\",\"confidence\":0.99}"],
                ["role": "user", "content": "utterance=帮我贴一下"],
            ],
        ]
        guard let bodyData = try? JSONSerialization.data(withJSONObject: reqBody) else {
            return L1ConnectivityTestResult(ok: false, statusCode: 0, latencyMs: 0, message: "请求序列化失败", replyPreview: nil)
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 8.0
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = bodyData

        let sem = DispatchSemaphore(value: 0)
        final class TestBox: @unchecked Sendable {
            var res = L1ConnectivityTestResult(ok: false, statusCode: 0, latencyMs: 0, message: "请求超时 (8s)", replyPreview: nil)
        }
        let box = TestBox()

        let task = URLSession.shared.dataTask(with: request) { data, response, error in
            defer { sem.signal() }
            let elapsedMs = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1_000_000.0
            if let error = error {
                box.res = L1ConnectivityTestResult(
                    ok: false,
                    statusCode: 0,
                    latencyMs: elapsedMs,
                    message: "网络错误: \(error.localizedDescription)",
                    replyPreview: nil
                )
                return
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let rawStr = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            if (200..<300).contains(status) {
                var preview = rawStr.prefix(120).description
                if let data = data,
                   let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let choices = root["choices"] as? [[String: Any]],
                   let first = choices.first,
                   let msg = first["message"] as? [String: Any],
                   let content = msg["content"] as? String {
                    preview = content.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                box.res = L1ConnectivityTestResult(
                    ok: true,
                    statusCode: status,
                    latencyMs: elapsedMs,
                    message: "连通成功 (\(config.model))",
                    replyPreview: preview
                )
            } else {
                box.res = L1ConnectivityTestResult(
                    ok: false,
                    statusCode: status,
                    latencyMs: elapsedMs,
                    message: "HTTP \(status): \(rawStr.prefix(140))",
                    replyPreview: nil
                )
            }
        }
        task.resume()
        _ = sem.wait(timeout: .now() + .seconds(8))
        return box.res
    }
}
