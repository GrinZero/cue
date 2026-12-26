import Foundation

/// Optional L1 AI Decision API client configured via `~/.config/voice-mouse/config.json`.
/// Disabled by default (0 network calls). When enabled and the local neural model falls in the
/// ambiguous probability band, sends a strict low-timeout classification request and validates
/// the returned action against the closed `VoiceCommand` allowlist.
final class L1DecisionClient: Sendable {
    private let config: L1DecisionConfig

    init(config: L1DecisionConfig) {
        self.config = config
    }

    var isEnabled: Bool {
        guard config.enabled else { return false }
        guard let key = ProcessInfo.processInfo.environment[config.apiKeyEnv], !key.isEmpty else {
            return false
        }
        return URL(string: config.endpoint) != nil
    }

    func shouldConsult(for neuralDecision: CommandDecision) -> Bool {
        guard isEnabled else { return false }
        // Only consult when neural model didn't already trigger with high confidence,
        // yet saw a non-trivial command signal in the ambiguous band.
        guard neuralDecision.command == .passDictation else { return false }
        var maxCmdProb: Float = 0
        for i in 1..<neuralDecision.probabilities.count {
            if neuralDecision.probabilities[i] > maxCmdProb {
                maxCmdProb = neuralDecision.probabilities[i]
            }
        }
        return maxCmdProb >= config.minProbToQuery && maxCmdProb < config.maxProbToQuery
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
        guard isEnabled,
              let url = URL(string: config.endpoint),
              let apiKey = ProcessInfo.processInfo.environment[config.apiKeyEnv],
              !apiKey.isEmpty else {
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
            "model": config.model,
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
        request.timeoutInterval = Double(max(150, config.timeoutMs)) / 1000.0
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

        let waitResult = sem.wait(timeout: .now() + .milliseconds(max(150, config.timeoutMs)))
        if waitResult == .timedOut {
            task.cancel()
            SidecarLogger.shared.warn("L1 Decision API timed out after \(config.timeoutMs)ms; falling back to PASS_DICTATION.")
            return nil
        }
        return box.result
    }
}
