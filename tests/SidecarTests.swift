import Foundation
import CoreGraphics

// MARK: - Lightweight Standalone Test Harness

private var passedTests = 0
private var failedTests = 0

private func check(_ condition: @autoclosure () -> Bool, _ message: String, file: String = #file, line: Int = #line) {
    if condition() {
        passedTests += 1
    } else {
        failedTests += 1
        fputs("[FAIL] \(URL(fileURLWithPath: file).lastPathComponent):\(line) — \(message)\n", stderr)
    }
}

private func checkEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String = "", file: String = #file, line: Int = #line) {
    if actual == expected {
        passedTests += 1
    } else {
        failedTests += 1
        let prefix = message.isEmpty ? "" : "\(message): "
        fputs("[FAIL] \(URL(fileURLWithPath: file).lastPathComponent):\(line) — \(prefix)expected \(expected), got \(actual)\n", stderr)
    }
}

// MARK: - Mocks for PostCommitRewriter

private final class MockKeyPoster: KeyEventPosting {
    var events: [KeyStrokeRecord] = []
    var sleptMs: [Int] = []

    func postKeyTap(keyCode: CGKeyCode, flags: CGEventFlags) {
        events.append(KeyStrokeRecord(keyCode: keyCode, flagsRaw: flags.rawValue))
    }

    func sleepMs(_ ms: Int) {
        sleptMs.append(ms)
    }
}

private final class MockPasteboard: PasteboardControlling {
    var content: String?
    var setCount = 0

    func setString(_ text: String) {
        content = text
        setCount += 1
    }

    func getString() -> String? {
        content
    }
}

private final class MockFrontmostApp: FrontmostAppQuerying {
    var pid: pid_t
    init(pid: pid_t) { self.pid = pid }
    func currentFrontmostPid() -> pid_t { pid }
}

// MARK: - Test Vector Codable Schema

private struct ParityTestVector: Codable {
    let text: String
    let durationMs: Double
    let hadSelection: Bool
    let inTextField: Bool
    let expectedCommand: String
    let phonemeIds: [Int]
    let contextFeatures: [Float]
    let logits: [Float]
    let probs: [Float]
    let predId: Int
    let predCommand: String
    let predProb: Float
}

// MARK: - 1. PrefixSuffixDiff Tests

private func testPrefixSuffixDiff() {
    print("--- [1/4] Testing PrefixSuffixDiff ---")

    // Append at end with Chinese punctuation
    let d1 = PrefixSuffixDiff.compute(
        beforeValue: "前缀：",
        beforeRange: CFRange(location: 3, length: 0),
        afterValue: "前缀：粘贴。"
    )
    checkEqual(d1.insertedText, "粘贴。", "append Chinese command")
    checkEqual(d1.charCount, 3, "append charCount")
    checkEqual(d1.insertedUTF16Range, NSRange(location: 3, length: 3), "append utf16 range")
    checkEqual(d1.replacedOriginalSelection, false, "append not selection replace")

    // Insertion into empty box
    let d2 = PrefixSuffixDiff.compute(
        beforeValue: "",
        beforeRange: CFRange(location: 0, length: 0),
        afterValue: "帮我复制一下。"
    )
    checkEqual(d2.insertedText, "帮我复制一下。", "empty box insert")
    checkEqual(d2.charCount, 7, "empty box charCount")

    // Mid-sentence insertion with English + digits
    let d3 = PrefixSuffixDiff.compute(
        beforeValue: "hello world",
        beforeRange: CFRange(location: 6, length: 0),
        afterValue: "hello F3 world"
    )
    checkEqual(d3.insertedText, "F3 ", "mid-sentence insert")
    checkEqual(d3.charCount, 3, "mid-sentence charCount")
    checkEqual(d3.insertedUTF16Range, NSRange(location: 6, length: 3), "mid-sentence range")

    // Selection replacement: user selected code and spoke "复制。"
    let beforeCode = "前面[原始选中代码]后面"
    let selRange = CFRange(location: 2, length: 8) // "[原始选中代码]"
    let afterCode = "前面复制。后面"
    let d4 = PrefixSuffixDiff.compute(beforeValue: beforeCode, beforeRange: selRange, afterValue: afterCode)
    checkEqual(d4.insertedText, "复制。", "selection replacement insertedText")
    checkEqual(d4.deletedText, "[原始选中代码]", "selection replacement deletedText")
    checkEqual(d4.charCount, 3, "selection replacement charCount")
    checkEqual(d4.replacedOriginalSelection, true, "selection replacement flag")
    checkEqual(PrefixSuffixDiff.extractSelectedText(from: beforeCode, range: selRange), "[原始选中代码]", "UTF-16 fallback extraction")

    // Selection replacement where selected text overlaps with prefix/suffix chars
    let d5 = PrefixSuffixDiff.compute(
        beforeValue: "复制一段复制文字",
        beforeRange: CFRange(location: 4, length: 4), // "复制文字"
        afterValue: "复制一段复制。"
    )
    checkEqual(d5.insertedText, "复制。", "overlapping selection replacement")
    checkEqual(d5.deletedText, "复制文字", "overlapping selection deletedText")
    checkEqual(d5.charCount, 3, "overlapping selection charCount")

    // Emoji / surrogate pair grapheme cluster count (Swift Character count == Backspace count)
    let d6 = PrefixSuffixDiff.compute(
        beforeValue: "hi ",
        beforeRange: CFRange(location: 3, length: 0),
        afterValue: "hi 🚀粘贴。"
    )
    checkEqual(d6.insertedText, "🚀粘贴。", "emoji insert")
    checkEqual(d6.charCount, 4, "emoji grapheme count should be 4")
    checkEqual(d6.insertedUTF16Range.length, 5, "emoji UTF-16 length should be 5 (2+3)")

    // Unchanged text -> empty diff
    let d7 = PrefixSuffixDiff.compute(
        beforeValue: "保持不变",
        beforeRange: CFRange(location: 0, length: 4),
        afterValue: "保持不变"
    )
    checkEqual(d7, .empty, "unchanged text returns empty diff")
}

// MARK: - 2. Neural Model Parity, CRC32 & Latency Tests

private func testNeuralModel(modelPath: String, vectorsPath: String) {
    print("--- [2/4] Testing PhonemeTokenizer & PhonemeNeuralNet (PyTorch Parity + Latency) ---")

    let modelURL = URL(fileURLWithPath: modelPath)
    let rawData: Data
    do {
        rawData = try Data(contentsOf: modelURL)
    } catch {
        check(false, "Could not read model file at \(modelPath): \(error)")
        return
    }

    // 2A. Verify CRC32 tamper detection (Fail-Closed)
    var corrupted = rawData
    corrupted[corrupted.count - 5] ^= 0xFF
    do {
        _ = try PhonemeNeuralNet(data: corrupted)
        check(false, "Corrupted model data should fail CRC32 check")
    } catch let err as ModelLoadError {
        if case .crcMismatch = err {
            passedTests += 1
        } else {
            check(false, "Expected crcMismatch error, got \(err)")
        }
    } catch {
        check(false, "Unexpected error type: \(error)")
    }

    // 2B. Load valid model
    let net: PhonemeNeuralNet
    do {
        net = try PhonemeNeuralNet(data: rawData)
        passedTests += 1
    } catch {
        check(false, "Failed to load valid VCM1 model: \(error)")
        return
    }

    // 2C. Load PyTorch reference vectors and verify bit-for-bit phoneme & numerical parity
    let vectors: [ParityTestVector]
    do {
        let vdata = try Data(contentsOf: URL(fileURLWithPath: vectorsPath))
        vectors = try JSONDecoder().decode([ParityTestVector].self, from: vdata)
    } catch {
        check(false, "Failed to load test vectors at \(vectorsPath): \(error)")
        return
    }

    var maxLogitDiff: Float = 0
    var maxProbDiff: Float = 0
    for vec in vectors {
        let ph = net.tokenizer.textToPhonemes(vec.text)
        checkEqual(ph, vec.phonemeIds, "phoneme parity for '\(vec.text)'")

        let ctx = PhonemeTokenizer.extractContextFeatures(
            text: vec.text,
            durationMs: vec.durationMs,
            hadSelection: vec.hadSelection,
            inTextField: vec.inTextField,
            phonemeLen: ph.count
        )
        for i in 0..<ctx.count {
            check(abs(ctx[i] - vec.contextFeatures[i]) < 1e-4, "ctx[\(i)] parity for '\(vec.text)'")
        }

        let logits = net.forwardLogits(phonemeIds: ph, context: ctx)
        let probs = PhonemeNeuralNet.softmax(logits)
        for i in 0..<logits.count {
            let ld = abs(logits[i] - vec.logits[i])
            let pd = abs(probs[i] - vec.probs[i])
            if ld > maxLogitDiff { maxLogitDiff = ld }
            if pd > maxProbDiff { maxProbDiff = pd }
        }
        check(maxLogitDiff < 2e-3, "logits parity for '\(vec.text)' (diff=\(maxLogitDiff))")
        check(maxProbDiff < 1e-3, "probs parity for '\(vec.text)' (diff=\(maxProbDiff))")

        let decision = net.predict(
            text: vec.text,
            durationMs: vec.durationMs,
            hadSelection: vec.hadSelection,
            inTextField: vec.inTextField,
            confidenceThreshold: 0.88
        )
        checkEqual(decision.command.canonicalName, vec.expectedCommand, "decision for '\(vec.text)' (raw=\(decision.rawTopCommand.canonicalName) p=\(decision.rawTopProb))")
    }
    print(String(format: "  PyTorch <-> Swift parity verified across %d vectors: maxLogitDiff=%.6f, maxProbDiff=%.6f", vectors.count, maxLogitDiff, maxProbDiff))

    // 2D. Latency benchmark (500 utterances -> assert P50 and P95 < 2.0ms)
    let benchInputs = [
        ("粘贴。", 550.0, false, true),
        ("帮我复制一下。", 850.0, true, true),
        ("F3", 450.0, false, false),
        ("铁图", 520.0, false, false),
        ("我刚试了粘贴还是不行。", 1800.0, false, true),
        ("粘贴并发送。", 1100.0, false, true),
    ]
    // Warmup
    for _ in 0..<20 {
        _ = net.predict(text: "粘贴。", durationMs: 550, hadSelection: false, inTextField: true)
    }
    var latencies: [Double] = []
    latencies.reserveCapacity(500)
    for i in 0..<500 {
        let inp = benchInputs[i % benchInputs.count]
        let dec = net.predict(text: inp.0, durationMs: inp.1, hadSelection: inp.2, inTextField: inp.3)
        latencies.append(dec.latencyMs)
    }
    latencies.sort()
    let p50 = latencies[latencies.count / 2]
    let p95 = latencies[Int(Double(latencies.count) * 0.95)]
    let avg = latencies.reduce(0, +) / Double(latencies.count)
    print(String(format: "  Pure-Swift Neural Inference Latency (500 runs): avg=%.3f ms, P50=%.3f ms, P95=%.3f ms", avg, p50, p95))
    check(p50 < 2.0, "P50 latency (\(p50)ms) must be < 2.0ms")
    check(p95 < 2.0, "P95 latency (\(p95)ms) must be < 2.0ms")
}

// MARK: - 3. PostCommitRewriter State Machine Tests

private func testPostCommitRewriter() {
    print("--- [3/4] Testing PostCommitRewriter ---")

    // 3A. PASS_DICTATION -> completely silent
    do {
        let kp = MockKeyPoster(), pb = MockPasteboard(), app = MockFrontmostApp(pid: 100)
        let rw = PostCommitRewriter(keyPoster: kp, pasteboard: pb, appQuery: app, backspaceDelayMs: 0, postBackspaceSettleMs: 0)
        let res = rw.execute(command: .passDictation, snapshotPid: 100, beforeSelectedText: nil, insertedText: "今天天气不错。")
        checkEqual(res.executed, false, "PASS_DICTATION not executed")
        checkEqual(kp.events.count, 0, "PASS_DICTATION sends 0 keys")
        checkEqual(pb.setCount, 0, "PASS_DICTATION touches 0 pasteboard")
        checkEqual(res.hudMessage, nil, "PASS_DICTATION shows no HUD")
    }

    // 3B. PASTE -> 3x Backspace (empty flags) + Cmd+V
    do {
        let kp = MockKeyPoster(), pb = MockPasteboard(), app = MockFrontmostApp(pid: 100)
        let rw = PostCommitRewriter(keyPoster: kp, pasteboard: pb, appQuery: app, backspaceDelayMs: 0, postBackspaceSettleMs: 0)
        let res = rw.execute(command: .paste, snapshotPid: 100, beforeSelectedText: nil, insertedText: "粘贴。")
        checkEqual(res.executed, true, "PASTE executed")
        checkEqual(res.backspacesSent, 3, "PASTE backspaces")
        checkEqual(kp.events.count, 4, "PASTE total keys (3 bs + Cmd+V)")
        for i in 0..<3 {
            checkEqual(kp.events[i], KeyStrokeRecord(keyCode: VirtualKey.deleteKey, flagsRaw: 0), "PASTE bs[\(i)] clean flags")
        }
        checkEqual(kp.events[3], KeyStrokeRecord(keyCode: VirtualKey.ansiV, flagsRaw: CGEventFlags.maskCommand.rawValue), "PASTE Cmd+V")
        checkEqual(res.hudMessage, "⚡ 粘贴 ⌘V", "PASTE HUD")
    }

    // 3C. COPY with prior selection -> writes original selection to pasteboard, 3x Backspace, pastes back original selection!
    do {
        let kp = MockKeyPoster(), pb = MockPasteboard(), app = MockFrontmostApp(pid: 100)
        let rw = PostCommitRewriter(keyPoster: kp, pasteboard: pb, appQuery: app, backspaceDelayMs: 0, postBackspaceSettleMs: 0)
        let orig = "let x = computeAnswer()"
        let res = rw.execute(command: .copy, snapshotPid: 100, beforeSelectedText: orig, insertedText: "复制。")
        checkEqual(res.executed, true, "COPY w/ sel executed")
        checkEqual(res.restoredSelection, true, "COPY w/ sel restoredSelection")
        checkEqual(pb.content, orig, "COPY w/ sel wrote original selection to pasteboard")
        checkEqual(kp.events.count, 4, "COPY w/ sel keys: 3 bs + Cmd+V restore")
        checkEqual(kp.events[3], KeyStrokeRecord(keyCode: VirtualKey.ansiV, flagsRaw: CGEventFlags.maskCommand.rawValue), "COPY w/ sel restores via Cmd+V")
    }

    // 3D. COPY without prior selection -> sends Cmd+C
    do {
        let kp = MockKeyPoster(), pb = MockPasteboard(), app = MockFrontmostApp(pid: 100)
        let rw = PostCommitRewriter(keyPoster: kp, pasteboard: pb, appQuery: app, backspaceDelayMs: 0, postBackspaceSettleMs: 0)
        let res = rw.execute(command: .copy, snapshotPid: 100, beforeSelectedText: nil, insertedText: "")
        checkEqual(res.executed, true, "COPY no-sel executed")
        checkEqual(res.restoredSelection, false, "COPY no-sel restoredSelection=false")
        checkEqual(kp.events, [KeyStrokeRecord(keyCode: VirtualKey.ansiC, flagsRaw: CGEventFlags.maskCommand.rawValue)], "COPY no-sel sends Cmd+C")
    }

    // 3E. CUT with prior selection -> writes original selection to pasteboard + 3x Backspace (no redundant Cmd+X!)
    do {
        let kp = MockKeyPoster(), pb = MockPasteboard(), app = MockFrontmostApp(pid: 100)
        let rw = PostCommitRewriter(keyPoster: kp, pasteboard: pb, appQuery: app, backspaceDelayMs: 0, postBackspaceSettleMs: 0)
        let orig = "secret_snippet"
        let res = rw.execute(command: .cut, snapshotPid: 100, beforeSelectedText: orig, insertedText: "剪切。")
        checkEqual(res.executed, true, "CUT w/ sel executed")
        checkEqual(pb.content, orig, "CUT w/ sel put original selection in pasteboard")
        checkEqual(kp.events.count, 3, "CUT w/ sel sends exactly 3x Backspace")
    }

    // 3F. PIN_IMAGE (F3) & SCREENSHOT (F1) with .maskSecondaryFn
    do {
        let kp = MockKeyPoster(), pb = MockPasteboard(), app = MockFrontmostApp(pid: 100)
        let rw = PostCommitRewriter(keyPoster: kp, pasteboard: pb, appQuery: app, backspaceDelayMs: 0, postBackspaceSettleMs: 0)
        _ = rw.execute(command: .pinImage, snapshotPid: 100, beforeSelectedText: nil, insertedText: "F3")
        checkEqual(kp.events.count, 3, "F3 in text field: 2x bs + F3")
        checkEqual(kp.events[2], KeyStrokeRecord(keyCode: VirtualKey.f3Key, flagsRaw: CGEventFlags.maskSecondaryFn.rawValue), "F3 keyCode 99 + maskSecondaryFn")

        kp.events.removeAll()
        _ = rw.execute(command: .screenshot, snapshotPid: 0, beforeSelectedText: nil, insertedText: "")
        checkEqual(kp.events, [KeyStrokeRecord(keyCode: VirtualKey.f1Key, flagsRaw: CGEventFlags.maskSecondaryFn.rawValue)], "F1 desktop: keyCode 122 + maskSecondaryFn")
    }

    // 3G. PASTE_AND_SEND, REDO, NEWLINE, SAVE, SELECT_ALL, UNDO, ENTER
    do {
        let kp = MockKeyPoster(), pb = MockPasteboard(), app = MockFrontmostApp(pid: 100)
        let rw = PostCommitRewriter(keyPoster: kp, pasteboard: pb, appQuery: app, backspaceDelayMs: 0, postBackspaceSettleMs: 0)

        _ = rw.execute(command: .pasteAndSend, snapshotPid: 100, beforeSelectedText: nil, insertedText: "粘贴并发送。")
        checkEqual(kp.events.count, 8, "PASTE_AND_SEND: 6 bs + Cmd+V + Return")
        checkEqual(kp.events[6], KeyStrokeRecord(keyCode: VirtualKey.ansiV, flagsRaw: CGEventFlags.maskCommand.rawValue), "PASTE_AND_SEND Cmd+V")
        checkEqual(kp.events[7], KeyStrokeRecord(keyCode: VirtualKey.returnKey, flagsRaw: 0), "PASTE_AND_SEND Return")

        kp.events.removeAll()
        _ = rw.execute(command: .redo, snapshotPid: 100, beforeSelectedText: nil, insertedText: "重做")
        checkEqual(kp.events.last, KeyStrokeRecord(keyCode: VirtualKey.ansiZ, flagsRaw: CGEventFlags([.maskCommand, .maskShift]).rawValue), "REDO Cmd+Shift+Z")

        kp.events.removeAll()
        _ = rw.execute(command: .newline, snapshotPid: 100, beforeSelectedText: nil, insertedText: "换行")
        checkEqual(kp.events.last, KeyStrokeRecord(keyCode: VirtualKey.returnKey, flagsRaw: CGEventFlags.maskShift.rawValue), "NEWLINE Shift+Return")

        kp.events.removeAll()
        _ = rw.execute(command: .save, snapshotPid: 100, beforeSelectedText: nil, insertedText: "保存")
        checkEqual(kp.events.last, KeyStrokeRecord(keyCode: VirtualKey.ansiS, flagsRaw: CGEventFlags.maskCommand.rawValue), "SAVE Cmd+S")

        kp.events.removeAll()
        _ = rw.execute(command: .selectAll, snapshotPid: 100, beforeSelectedText: nil, insertedText: "全选")
        checkEqual(kp.events.last, KeyStrokeRecord(keyCode: VirtualKey.ansiA, flagsRaw: CGEventFlags.maskCommand.rawValue), "SELECT_ALL Cmd+A")

        kp.events.removeAll()
        _ = rw.execute(command: .undo, snapshotPid: 100, beforeSelectedText: nil, insertedText: "撤销")
        checkEqual(kp.events.last, KeyStrokeRecord(keyCode: VirtualKey.ansiZ, flagsRaw: CGEventFlags.maskCommand.rawValue), "UNDO Cmd+Z")

        kp.events.removeAll()
        _ = rw.execute(command: .enter, snapshotPid: 100, beforeSelectedText: nil, insertedText: "回车")
        checkEqual(kp.events.last, KeyStrokeRecord(keyCode: VirtualKey.returnKey, flagsRaw: 0), "ENTER Return")
    }

    // 3H. Safety abort when frontmost app PID changed before deletion
    do {
        let kp = MockKeyPoster(), pb = MockPasteboard(), app = MockFrontmostApp(pid: 999)
        let rw = PostCommitRewriter(keyPoster: kp, pasteboard: pb, appQuery: app, backspaceDelayMs: 0, postBackspaceSettleMs: 0)
        let res = rw.execute(command: .paste, snapshotPid: 100, beforeSelectedText: nil, insertedText: "粘贴。")
        checkEqual(res.executed, false, "Focus-changed abort prevents rewrite")
        checkEqual(res.abortReason, "frontmost_app_changed", "Focus-changed abort reason")
        checkEqual(kp.events.count, 0, "Focus-changed abort sends 0 keys")
    }
}

// MARK: - 4. Config & L1 Decision Client Tests

private func testConfigAndL1() {
    print("--- [4/4] Testing SidecarConfig & L1DecisionClient ---")

    // Non-existent config falls back cleanly to defaults
    let defCfg = SidecarConfig.load(from: "/tmp/nonexistent-voice-mouse-config-99999.json")
    checkEqual(defCfg.confidenceThreshold, 0.88, "default threshold")
    checkEqual(defCfg.l1Decision.enabled, false, "L1 disabled by default")

    // Parse valid & invalid L1 responses
    let p1 = L1DecisionClient.parseAllowedResponse(#"{"command":"PASTE_AND_SEND","confidence":0.95}"#)
    checkEqual(p1?.0, .pasteAndSend, "L1 parses valid enum")

    let p2 = L1DecisionClient.parseAllowedResponse(#"{"command":"PASTE","confidence":0.50}"#, minConfidence: 0.85)
    checkEqual(p2?.0, .passDictation, "L1 low confidence downgrades to PASS_DICTATION")

    let p3 = L1DecisionClient.parseAllowedResponse(#"{"command":"RUN_SHELL_SCRIPT","confidence":1.0}"#)
    check(p3 == nil, "L1 rejects unknown command outside allowlist")
}

// MARK: - Main Entry

@main
enum SidecarTestRunner {
    static func main() {
        let args = CommandLine.arguments
        let rootDir = args.count > 1 ? args[1] : FileManager.default.currentDirectoryPath
        let modelPath = rootDir + "/resources/voice_command_model.bin"
        let vectorsPath = rootDir + "/resources/test_vectors.json"

        testPrefixSuffixDiff()
        testNeuralModel(modelPath: modelPath, vectorsPath: vectorsPath)
        testPostCommitRewriter()
        testConfigAndL1()

        print("==================================================")
        print("SidecarTests finished: \(passedTests) passed, \(failedTests) failed")
        print("==================================================")
        if failedTests > 0 {
            exit(1)
        }
    }
}
