import Cocoa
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
    var onKeyTap: ((CGKeyCode, CGEventFlags) -> Void)?

    func postKeyTap(keyCode: CGKeyCode, flags: CGEventFlags) {
        events.append(KeyStrokeRecord(keyCode: keyCode, flagsRaw: flags.rawValue))
        onKeyTap?(keyCode, flags)
    }

    func sleepMs(_ ms: Int) {
        sleptMs.append(ms)
    }
}

private final class MockPasteboard: PasteboardControlling {
    var items: [[NSPasteboard.PasteboardType: Data]] = []
    var changeCount: Int = 10
    var setCount = 0
    var restoreCount = 0

    var content: String? {
        get {
            guard let d = items.first?[.string] else { return nil }
            return String(data: d, encoding: .utf8)
        }
        set {
            if let s = newValue, let d = s.data(using: .utf8) {
                items = [[.string: d]]
            } else {
                items = []
            }
            changeCount += 1
        }
    }

    func setString(_ text: String) {
        if let d = text.data(using: .utf8) {
            items = [[.string: d]]
        }
        changeCount += 1
        setCount += 1
    }

    func getString() -> String? { content }

    func saveSnapshot() -> PasteboardSnapshot {
        PasteboardSnapshot(items: items, changeCount: changeCount)
    }

    func restoreSnapshot(_ snapshot: PasteboardSnapshot) {
        guard snapshot.canRestoreSafely else { return }
        items = snapshot.items
        changeCount += 1
        restoreCount += 1
    }
}

private final class MockTargetVerifier: TargetElementVerifying {
    var verificationResult: TargetVerificationResult = .verified
    var liveValue: String?
    var restoredRanges: [CFRange] = []

    func verifyTarget(snapshot: AXTextSnapshot, expectedValue: String, expectedCaretUTF16: Int) -> TargetVerificationResult {
        verificationResult
    }

    func readCurrentValue(for snapshot: AXTextSnapshot) -> String? {
        liveValue
    }

    func restoreSelectedRange(_ range: CFRange, for snapshot: AXTextSnapshot) {
        restoredRanges.append(range)
    }
}

private func makeSnapshot(
    pid: pid_t = 100,
    beforeValue: String? = "前缀：",
    beforeSelectedText: String? = nil,
    beforeRange: CFRange? = nil,
    placeholderCandidates: [String] = []
) -> AXTextSnapshot {
    AXTextSnapshot(
        timestamp: 1.0,
        appPid: pid,
        bundleId: "com.test.editor",
        appName: "TestEditor",
        focusedElement: nil,
        role: beforeValue != nil ? "AXTextArea" : nil,
        beforeValue: beforeValue,
        beforeSelectedText: beforeSelectedText,
        beforeRange: beforeRange,
        placeholderCandidates: placeholderCandidates
    )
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

// MARK: - 1. PrefixSuffixDiff & P0-2 Cursor Consistency Tests

private func testPrefixSuffixDiff() {
    print("--- [1/6] Testing PrefixSuffixDiff (including P0-2 cursor/context invariants) ---")

    // Append at end with Chinese punctuation & collapsed caret check
    let d1 = PrefixSuffixDiff.compute(
        beforeValue: "前缀：",
        beforeRange: CFRange(location: 3, length: 0),
        afterValue: "前缀：粘贴。",
        afterRange: CFRange(location: 6, length: 0)
    )
    checkEqual(d1.isIntegrityValid, true, "append integrity valid")
    checkEqual(d1.insertedText, "粘贴。", "append Chinese command")
    checkEqual(d1.charCount, 3, "append charCount")
    checkEqual(d1.insertedUTF16Range, NSRange(location: 3, length: 3), "append utf16 range")
    checkEqual(d1.replacedOriginalSelection, false, "append not selection replace")

    // Insertion into empty box
    let d2 = PrefixSuffixDiff.compute(
        beforeValue: "",
        beforeRange: CFRange(location: 0, length: 0),
        afterValue: "帮我复制一下。",
        afterRange: CFRange(location: 7, length: 0)
    )
    checkEqual(d2.isIntegrityValid, true, "empty box valid")
    checkEqual(d2.insertedText, "帮我复制一下。", "empty box insert")
    checkEqual(d2.charCount, 7, "empty box charCount")

    // Valid in-place insertion inside `abc|abc`
    let d3 = PrefixSuffixDiff.compute(
        beforeValue: "abcabc",
        beforeRange: CFRange(location: 3, length: 0),
        afterValue: "abc粘贴。abc",
        afterRange: CFRange(location: 6, length: 0)
    )
    checkEqual(d3.isIntegrityValid, true, "in-place abc|abc valid")
    checkEqual(d3.insertedText, "粘贴。", "in-place abc|abc insertedText")
    checkEqual(d3.deletedText, "", "in-place abc|abc deletedText empty")
    checkEqual(d3.charCount, 3, "in-place abc|abc charCount")

    // P0-2 REGRESSION: Codex exact case `abc|abc` (caret at 3) -> user moved caret to end (6) -> `abcabc粘贴。`
    let dMoved = PrefixSuffixDiff.compute(
        beforeValue: "abcabc",
        beforeRange: CFRange(location: 3, length: 0),
        afterValue: "abcabc粘贴。",
        afterRange: CFRange(location: 9, length: 0)
    )
    checkEqual(dMoved.isIntegrityValid, false, "P0-2 cursor moved mid-speech MUST fail integrity")
    checkEqual(dMoved.integrityFailureReason, "surrounding_text_mismatch", "P0-2 failure reason")
    checkEqual(dMoved.charCount, 0, "P0-2 invalid diff charCount must be 0")

    // P0-2 REGRESSION: In-place text matches, but post-commit caret was moved away (`afterRange.location != 6`)
    let dCaretMoved = PrefixSuffixDiff.compute(
        beforeValue: "abcabc",
        beforeRange: CFRange(location: 3, length: 0),
        afterValue: "abc粘贴。abc",
        afterRange: CFRange(location: 9, length: 0)
    )
    checkEqual(dCaretMoved.isIntegrityValid, false, "P0-2 caret moved after commit MUST fail integrity")
    check(dCaretMoved.integrityFailureReason?.hasPrefix("caret_position_mismatch") == true, "P0-2 caret mismatch reason")

    // Selection replacement: user selected `[原始选中代码]` and spoke "复制。"
    let beforeCode = "前面[原始选中代码]后面"
    let selRange = CFRange(location: 2, length: 8)
    let afterCode = "前面复制。后面"
    let d4 = PrefixSuffixDiff.compute(
        beforeValue: beforeCode,
        beforeRange: selRange,
        afterValue: afterCode,
        afterRange: CFRange(location: 5, length: 0)
    )
    checkEqual(d4.isIntegrityValid, true, "selection replacement valid")
    checkEqual(d4.insertedText, "复制。", "selection replacement insertedText")
    checkEqual(d4.deletedText, "[原始选中代码]", "selection replacement deletedText")
    checkEqual(d4.charCount, 3, "selection replacement charCount")
    checkEqual(d4.replacedOriginalSelection, true, "selection replacement flag")
    checkEqual(PrefixSuffixDiff.extractSelectedText(from: beforeCode, range: selRange), "[原始选中代码]", "UTF-16 extraction")

    // Emoji / surrogate pair grapheme cluster count
    let d6 = PrefixSuffixDiff.compute(
        beforeValue: "hi ",
        beforeRange: CFRange(location: 3, length: 0),
        afterValue: "hi 🚀粘贴。",
        afterRange: CFRange(location: 8, length: 0)
    )
    checkEqual(d6.isIntegrityValid, true, "emoji insert valid")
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

    // REGRESSION (Orca Session #4): Empty Chromium contenteditable exposes AXDescription as AXValue
    let orcaPlaceholder = "有问题尽管问，@ 或 /"
    let dOrca = PrefixSuffixDiff.compute(
        beforeValue: orcaPlaceholder,
        beforeRange: CFRange(location: 0, length: 0),
        afterValue: "粘贴。",
        afterRange: CFRange(location: 3, length: 0),
        placeholderCandidates: [orcaPlaceholder]
    )
    checkEqual(dOrca.isIntegrityValid, true, "Orca placeholder replacement is valid")
    checkEqual(dOrca.insertedText, "粘贴。", "Orca placeholder extracts '粘贴。'")
    checkEqual(dOrca.charCount, 3, "Orca placeholder charCount == 3")
    checkEqual(dOrca.insertedUTF16Range, NSRange(location: 0, length: 3), "Orca placeholder UTF-16 range")
    checkEqual(dOrca.replacedOriginalSelection, false, "Orca placeholder is not selection replace")

    // Placeholder match with nil beforeRange + NBSP whitespace quirk
    let dPhNilRange = PrefixSuffixDiff.compute(
        beforeValue: "请输入\u{00A0}内容",
        beforeRange: nil,
        afterValue: "粘贴。",
        afterRange: CFRange(location: 3, length: 0),
        placeholderCandidates: ["请输入 内容"]
    )
    checkEqual(dPhNilRange.isIntegrityValid, true, "placeholder match with nil range valid")
    checkEqual(dPhNilRange.insertedText, "粘贴。", "placeholder match with nil range extracts text")

    // Placeholder disappears leaving empty field -> empty diff (no false rewrite)
    let dPhCleared = PrefixSuffixDiff.compute(
        beforeValue: orcaPlaceholder,
        beforeRange: CFRange(location: 0, length: 0),
        afterValue: "",
        afterRange: CFRange(location: 0, length: 0),
        placeholderCandidates: [orcaPlaceholder]
    )
    checkEqual(dPhCleared, .empty, "placeholder cleared to empty returns empty diff")

    // User literally typed the placeholder string & WeType inserted in-place keeping it -> strict diff wins
    let dPhKept = PrefixSuffixDiff.compute(
        beforeValue: orcaPlaceholder,
        beforeRange: CFRange(location: 0, length: 0),
        afterValue: "粘贴。" + orcaPlaceholder,
        afterRange: CFRange(location: 3, length: 0),
        placeholderCandidates: [orcaPlaceholder]
    )
    checkEqual(dPhKept.isIntegrityValid, true, "strict diff wins when placeholder text kept")
    checkEqual(dPhKept.insertedText, "粘贴。", "strict diff extracts only inserted prefix")

    // Non-placeholder 13-char real text replaced -> MUST STILL FAIL CLOSED!
    let dRealMismatch = PrefixSuffixDiff.compute(
        beforeValue: "这是用户真正输入的十三字文",
        beforeRange: CFRange(location: 0, length: 0),
        afterValue: "粘贴。",
        afterRange: CFRange(location: 3, length: 0),
        placeholderCandidates: [orcaPlaceholder]
    )
    checkEqual(dRealMismatch.isIntegrityValid, false, "non-placeholder mismatch MUST fail closed")
    checkEqual(dRealMismatch.integrityFailureReason, "surrounding_text_mismatch", "mismatch reason preserved")

    // Real text appended (Orca Session #6) still extracts cleanly
    let dRealAppend = PrefixSuffixDiff.compute(
        beforeValue: "我刚才试着测试一下这个框",
        beforeRange: CFRange(location: 12, length: 0),
        afterValue: "我刚才试着测试一下这个框有一点。",
        afterRange: CFRange(location: 16, length: 0),
        placeholderCandidates: [orcaPlaceholder]
    )
    checkEqual(dRealAppend.isIntegrityValid, true, "Session #6 append valid")
    checkEqual(dRealAppend.insertedText, "有一点。", "Session #6 append insertedText")
}

// MARK: - 2. Neural Model Parity, P0-1 Blind-Review Regression, CRC32 & Latency Tests

private func testNeuralModelAndP0_1(modelPath: String, vectorsPath: String) {
    print("--- [2/6] Testing PhonemeNeuralNet, P0-1 Guardrail & Latency ---")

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
        if case .crcMismatch = err { passedTests += 1 } else { check(false, "Expected crcMismatch, got \(err)") }
    } catch {
        check(false, "Unexpected error: \(error)")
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

    // 2C. PyTorch <-> Swift numerical parity across all exported vectors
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

    // 2D. P0-1 REGRESSION: Every single Codex blind-review false positive + failure/status/narration cases -> PASS_DICTATION & 0 keys!
    let p01Negatives = [
        "火车。",
        "还没发送。",
        "他说发出去。",
        "粘贴后发送失败。",
        "我刚刚粘贴并发送了。",
        "复制完保存报错。",
        "贴图没反应。",
        "撤销不了。",
        "全选之后怎么没用",
        "截图失败了。",
        "发送不出去。",
        "保存不了。",
        "粘贴吗？",
        "货车。",
    ]
    for txt in p01Negatives {
        for dur in [850.0, 1600.0, 2400.0] {
            let dec = net.predict(text: txt, durationMs: dur, hadSelection: false, inTextField: true)
            checkEqual(dec.command, .passDictation, "P0-1 '\(txt)' @ \(Int(dur))ms must PASS_DICTATION")

            // End-to-end check into mock rewriter: 0 keys posted!
            let kp = MockKeyPoster(), pb = MockPasteboard(), tv = MockTargetVerifier()
            let rw = PostCommitRewriter(keyPoster: kp, pasteboard: pb, targetVerifier: tv, backspaceDelayMs: 0, postBackspaceSettleMs: 0, restorePollStepMs: 0)
            let snap = makeSnapshot(beforeValue: "", beforeRange: CFRange(location: 0, length: 0))
            let diff = PrefixSuffixDiff.compute(beforeValue: "", beforeRange: CFRange(location: 0, length: 0), afterValue: txt)
            let res = rw.execute(command: dec.command, snapshot: snap, diff: diff, expectedAfterValue: txt)
            checkEqual(res.executed, false, "P0-1 '\(txt)' must not execute")
            checkEqual(kp.events.count, 0, "P0-1 '\(txt)' must send 0 keys")
        }
    }

    // 2E. Direct CommandGuardrail defense-in-depth checks (blocks even if an external classifier proposes a command!)
    check(CommandGuardrail.rejectionReason(for: "粘贴后发送失败。", candidate: .pasteAndSend) != nil, "Guardrail blocks failure suffix")
    check(CommandGuardrail.rejectionReason(for: "火车。", candidate: .enter) != nil, "Guardrail blocks 火车 -> ENTER")
    check(CommandGuardrail.rejectionReason(for: "还没发送。", candidate: .enter) != nil, "Guardrail blocks 还没发送")
    check(CommandGuardrail.rejectionReason(for: "他说发出去。", candidate: .pasteAndSend) != nil, "Guardrail blocks third-person narration")
    check(CommandGuardrail.rejectionReason(for: "我刚刚粘贴并发送了。", candidate: .pasteAndSend) != nil, "Guardrail blocks past-tense narration")
    check(CommandGuardrail.rejectionReason(for: "粘贴。", candidate: .paste) == nil, "Guardrail allows 粘贴。")
    check(CommandGuardrail.rejectionReason(for: "帮我复制一下。", candidate: .copy) == nil, "Guardrail allows 帮我复制一下。")
    check(CommandGuardrail.rejectionReason(for: "F3", candidate: .pinImage) == nil, "Guardrail allows F3")
    check(CommandGuardrail.rejectionReason(for: "铁图。", candidate: .pinImage) == nil, "Guardrail allows ASR homophone 铁图。")
    check(CommandGuardrail.rejectionReason(for: "粘贴并发送。", candidate: .pasteAndSend) == nil, "Guardrail allows 粘贴并发送。")

    // 2F. Latency benchmark (500 utterances -> P50 and P95 < 2.0ms)
    let benchInputs = [
        ("粘贴。", 550.0, false, true),
        ("帮我复制一下。", 850.0, true, true),
        ("F3", 450.0, false, false),
        ("铁图", 520.0, false, false),
        ("粘贴后发送失败。", 1400.0, false, true),
        ("粘贴并发送。", 1100.0, false, true),
    ]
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

// MARK: - 3. PostCommitRewriter (P0-2 Target Verification + P0-3 Selection Restore & Read-Back)

private func testPostCommitRewriter() {
    print("--- [3/6] Testing PostCommitRewriter (P0-2 & P0-3) ---")

    // 3A. PASS_DICTATION -> completely silent
    do {
        let kp = MockKeyPoster(), pb = MockPasteboard(), tv = MockTargetVerifier()
        let rw = PostCommitRewriter(keyPoster: kp, pasteboard: pb, targetVerifier: tv, backspaceDelayMs: 0, postBackspaceSettleMs: 0, restorePollStepMs: 0)
        let snap = makeSnapshot(beforeValue: "前缀：", beforeRange: CFRange(location: 3, length: 0))
        let diff = PrefixSuffixDiff.compute(beforeValue: "前缀：", beforeRange: CFRange(location: 3, length: 0), afterValue: "前缀：今天天气不错。")
        let res = rw.execute(command: .passDictation, snapshot: snap, diff: diff, expectedAfterValue: "前缀：今天天气不错。")
        checkEqual(res.executed, false, "PASS_DICTATION not executed")
        checkEqual(kp.events.count, 0, "PASS_DICTATION sends 0 keys")
        checkEqual(pb.setCount, 0, "PASS_DICTATION touches 0 pasteboard")
    }

    // 3B. PASTE -> 3x Backspace (clean [] flags) + Cmd+V
    do {
        let kp = MockKeyPoster(), pb = MockPasteboard(), tv = MockTargetVerifier()
        let rw = PostCommitRewriter(keyPoster: kp, pasteboard: pb, targetVerifier: tv, backspaceDelayMs: 0, postBackspaceSettleMs: 0, restorePollStepMs: 0)
        let snap = makeSnapshot(beforeValue: "前缀：", beforeRange: CFRange(location: 3, length: 0))
        let diff = PrefixSuffixDiff.compute(beforeValue: "前缀：", beforeRange: CFRange(location: 3, length: 0), afterValue: "前缀：粘贴。", afterRange: CFRange(location: 6, length: 0))
        let res = rw.execute(command: .paste, snapshot: snap, diff: diff, expectedAfterValue: "前缀：粘贴。")
        checkEqual(res.executed, true, "PASTE executed")
        checkEqual(res.backspacesSent, 3, "PASTE backspaces")
        checkEqual(kp.events.count, 4, "PASTE total keys")
        checkEqual(kp.events[3], KeyStrokeRecord(keyCode: VirtualKey.ansiV, flagsRaw: CGEventFlags.maskCommand.rawValue), "PASTE Cmd+V")
    }

    // 3C. P0-2 REGRESSION: Switched focused control inside SAME app (same PID) -> abort with 0 backspaces!
    do {
        let kp = MockKeyPoster(), pb = MockPasteboard(), tv = MockTargetVerifier()
        tv.verificationResult = .failed("focused_element_changed_within_app")
        let rw = PostCommitRewriter(keyPoster: kp, pasteboard: pb, targetVerifier: tv, backspaceDelayMs: 0, postBackspaceSettleMs: 0, restorePollStepMs: 0)
        let snap = makeSnapshot(beforeValue: "前缀：", beforeRange: CFRange(location: 3, length: 0))
        let diff = PrefixSuffixDiff.compute(beforeValue: "前缀：", beforeRange: CFRange(location: 3, length: 0), afterValue: "前缀：粘贴。")
        let res = rw.execute(command: .paste, snapshot: snap, diff: diff, expectedAfterValue: "前缀：粘贴。")
        checkEqual(res.executed, false, "P0-2 same-app focus switch aborts")
        checkEqual(res.abortReason, "focused_element_changed_within_app", "P0-2 abort reason")
        checkEqual(kp.events.count, 0, "P0-2 same-app focus switch sends 0 keys")
    }

    // 3D. P0-2 REGRESSION: Invalid diff (`abc|abc` cursor moved to end) -> abort with 0 backspaces!
    do {
        let kp = MockKeyPoster(), pb = MockPasteboard(), tv = MockTargetVerifier()
        let rw = PostCommitRewriter(keyPoster: kp, pasteboard: pb, targetVerifier: tv, backspaceDelayMs: 0, postBackspaceSettleMs: 0, restorePollStepMs: 0)
        let snap = makeSnapshot(beforeValue: "abcabc", beforeRange: CFRange(location: 3, length: 0))
        let diff = PrefixSuffixDiff.compute(beforeValue: "abcabc", beforeRange: CFRange(location: 3, length: 0), afterValue: "abcabc粘贴。", afterRange: CFRange(location: 9, length: 0))
        let res = rw.execute(command: .paste, snapshot: snap, diff: diff, expectedAfterValue: "abcabc粘贴。")
        checkEqual(res.executed, false, "P0-2 invalid diff aborts")
        checkEqual(kp.events.count, 0, "P0-2 invalid diff sends 0 keys")
    }

    // 3E. P0-3 REGRESSION: Selected `[code]` in `A[code]B`, spoke "保存。" -> MUST restore `[code]`, read-back verify `A[code]B`, preserve original clipboard, AND THEN fire ⌘S!
    do {
        let kp = MockKeyPoster(), pb = MockPasteboard(), tv = MockTargetVerifier()
        let fakePng = Data([0x89, 0x50, 0x4E, 0x47])
        pb.items = [[.png: fakePng]]
        tv.liveValue = "A保存。B"
        // Simulate editor updating its AXValue when ⌘V restores `[code]`
        kp.onKeyTap = { code, flags in
            if code == VirtualKey.ansiV && flags.contains(.maskCommand) {
                tv.liveValue = "A[code]B"
            }
        }
        let rw = PostCommitRewriter(keyPoster: kp, pasteboard: pb, targetVerifier: tv, backspaceDelayMs: 0, postBackspaceSettleMs: 0, restorePollStepMs: 0)
        let origRange = CFRange(location: 1, length: 6)
        let snap = makeSnapshot(beforeValue: "A[code]B", beforeSelectedText: "[code]", beforeRange: origRange)
        let diff = PrefixSuffixDiff.compute(beforeValue: "A[code]B", beforeRange: origRange, afterValue: "A保存。B", afterRange: CFRange(location: 4, length: 0))
        let res = rw.execute(command: .save, snapshot: snap, diff: diff, expectedAfterValue: "A保存。B")

        checkEqual(res.executed, true, "P0-3 SAVE executed after verified restore")
        checkEqual(res.restoredSelection, true, "P0-3 SAVE restoredSelection=true")
        checkEqual(kp.events.count, 5, "P0-3 SAVE keys: 3x bs + Cmd+V restore + Cmd+S")
        checkEqual(kp.events[3], KeyStrokeRecord(keyCode: VirtualKey.ansiV, flagsRaw: CGEventFlags.maskCommand.rawValue), "P0-3 restore Cmd+V precedes Cmd+S")
        checkEqual(kp.events[4], KeyStrokeRecord(keyCode: VirtualKey.ansiS, flagsRaw: CGEventFlags.maskCommand.rawValue), "P0-3 Cmd+S fires after restore")
        checkEqual(pb.items.first?[.png], fakePng, "P0-3 original PNG clipboard preserved!")
        checkEqual(pb.restoreCount, 1, "P0-3 clipboard restored once")
        checkEqual(tv.restoredRanges.count, 1, "P0-3 original selection range re-selected")
    }

    // 3F. P0-3 REGRESSION: Selected `[code]` in `A[code]B`, spoke "保存。", but read-back FAILS (editor still `AB`) -> MUST ABORT `⌘S`!
    do {
        let kp = MockKeyPoster(), pb = MockPasteboard(), tv = MockTargetVerifier()
        pb.content = "user_clip"
        tv.liveValue = "AB" // Paste failed to restore `[code]`!
        let rw = PostCommitRewriter(keyPoster: kp, pasteboard: pb, targetVerifier: tv, backspaceDelayMs: 0, postBackspaceSettleMs: 0, restorePollStepMs: 0)
        let origRange = CFRange(location: 1, length: 6)
        let snap = makeSnapshot(beforeValue: "A[code]B", beforeSelectedText: "[code]", beforeRange: origRange)
        let diff = PrefixSuffixDiff.compute(beforeValue: "A[code]B", beforeRange: origRange, afterValue: "A保存。B", afterRange: CFRange(location: 4, length: 0))
        let res = rw.execute(command: .save, snapshot: snap, diff: diff, expectedAfterValue: "A保存。B")

        checkEqual(res.executed, false, "P0-3 SAVE MUST abort when restore verification fails")
        checkEqual(res.abortReason, "selection_restore_verification_failed", "P0-3 abort reason")
        checkEqual(kp.events.contains(KeyStrokeRecord(keyCode: VirtualKey.ansiS, flagsRaw: CGEventFlags.maskCommand.rawValue)), false, "P0-3 Cmd+S MUST NOT fire on truncated doc!")
        checkEqual(pb.content, "user_clip", "P0-3 clipboard still restored on abort")
    }

    // 3G. P0-3 REGRESSION: Selected `[code]` + PNG on clipboard + spoke "贴图。" (F3) -> restores `[code]`, restores PNG to clipboard, THEN fires F3!
    do {
        let kp = MockKeyPoster(), pb = MockPasteboard(), tv = MockTargetVerifier()
        let fakePng = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A])
        pb.items = [[.png: fakePng]]
        var clipboardAtF3: Data?
        kp.onKeyTap = { code, flags in
            if code == VirtualKey.ansiV && flags.contains(.maskCommand) {
                tv.liveValue = "A[code]B"
            } else if code == VirtualKey.f3Key {
                clipboardAtF3 = pb.items.first?[.png]
            }
        }
        let rw = PostCommitRewriter(keyPoster: kp, pasteboard: pb, targetVerifier: tv, backspaceDelayMs: 0, postBackspaceSettleMs: 0, restorePollStepMs: 0)
        let origRange = CFRange(location: 1, length: 6)
        let snap = makeSnapshot(beforeValue: "A[code]B", beforeSelectedText: "[code]", beforeRange: origRange)
        let diff = PrefixSuffixDiff.compute(beforeValue: "A[code]B", beforeRange: origRange, afterValue: "A贴图。B", afterRange: CFRange(location: 4, length: 0))
        let res = rw.execute(command: .pinImage, snapshot: snap, diff: diff, expectedAfterValue: "A贴图。B")

        checkEqual(res.executed, true, "P0-3 F3 executed after verified restore")
        checkEqual(res.restoredSelection, true, "P0-3 F3 restored selection")
        checkEqual(clipboardAtF3, fakePng, "P0-3 PNG clipboard was restored BEFORE F3 fired!")
        checkEqual(kp.events.last, KeyStrokeRecord(keyCode: VirtualKey.f3Key, flagsRaw: CGEventFlags.maskSecondaryFn.rawValue), "P0-3 F3 fires last")
    }

    // 3H. COPY with prior selection -> writes original selection to pasteboard (does NOT overwrite with old clipboard!), restores text & verifies!
    do {
        let kp = MockKeyPoster(), pb = MockPasteboard(), tv = MockTargetVerifier()
        kp.onKeyTap = { code, flags in
            if code == VirtualKey.ansiV && flags.contains(.maskCommand) {
                tv.liveValue = "A[code]B"
            }
        }
        let rw = PostCommitRewriter(keyPoster: kp, pasteboard: pb, targetVerifier: tv, backspaceDelayMs: 0, postBackspaceSettleMs: 0, restorePollStepMs: 0)
        let origRange = CFRange(location: 1, length: 6)
        let snap = makeSnapshot(beforeValue: "A[code]B", beforeSelectedText: "[code]", beforeRange: origRange)
        let diff = PrefixSuffixDiff.compute(beforeValue: "A[code]B", beforeRange: origRange, afterValue: "A复制。B", afterRange: CFRange(location: 4, length: 0))
        let res = rw.execute(command: .copy, snapshot: snap, diff: diff, expectedAfterValue: "A复制。B")

        checkEqual(res.executed, true, "COPY executed")
        checkEqual(res.restoredSelection, true, "COPY restoredSelection=true")
        checkEqual(pb.content, "[code]", "COPY kept copied text on pasteboard")
        checkEqual(kp.events.count, 4, "COPY: 3x bs + Cmd+V restore")
    }

    // 3I. CUT with prior selection (selection-replacing!) -> puts selection on clipboard + 3x bs, does NOT restore selection!
    do {
        let kp = MockKeyPoster(), pb = MockPasteboard(), tv = MockTargetVerifier()
        let rw = PostCommitRewriter(keyPoster: kp, pasteboard: pb, targetVerifier: tv, backspaceDelayMs: 0, postBackspaceSettleMs: 0, restorePollStepMs: 0)
        let origRange = CFRange(location: 1, length: 6)
        let snap = makeSnapshot(beforeValue: "A[code]B", beforeSelectedText: "[code]", beforeRange: origRange)
        let diff = PrefixSuffixDiff.compute(beforeValue: "A[code]B", beforeRange: origRange, afterValue: "A剪切。B", afterRange: CFRange(location: 4, length: 0))
        let res = rw.execute(command: .cut, snapshot: snap, diff: diff, expectedAfterValue: "A剪切。B")

        checkEqual(res.executed, true, "CUT executed")
        checkEqual(res.restoredSelection, false, "CUT intentionally does NOT restore selection")
        checkEqual(pb.content, "[code]", "CUT copied selection to pasteboard")
        checkEqual(kp.events.count, 3, "CUT: exactly 3x bs")
    }

    // 3J. Remaining shortcuts: PASTE_AND_SEND, SCREENSHOT (desktop), REDO, NEWLINE, SELECT_ALL, UNDO, ENTER
    do {
        let kp = MockKeyPoster(), pb = MockPasteboard(), tv = MockTargetVerifier()
        let rw = PostCommitRewriter(keyPoster: kp, pasteboard: pb, targetVerifier: tv, backspaceDelayMs: 0, postBackspaceSettleMs: 0, restorePollStepMs: 0)

        let snapDesktop = makeSnapshot(pid: 0, beforeValue: nil, beforeSelectedText: nil, beforeRange: nil)
        let rF1 = rw.execute(command: .screenshot, snapshot: snapDesktop, diff: .empty, expectedAfterValue: nil)
        checkEqual(rF1.executed, true, "Desktop F1 executed")
        checkEqual(kp.events, [KeyStrokeRecord(keyCode: VirtualKey.f1Key, flagsRaw: CGEventFlags.maskSecondaryFn.rawValue)], "Desktop F1 key")

        kp.events.removeAll()
        let snapText = makeSnapshot(beforeValue: "", beforeRange: CFRange(location: 0, length: 0))
        let diffPS = PrefixSuffixDiff.compute(beforeValue: "", beforeRange: CFRange(location: 0, length: 0), afterValue: "粘贴并发送。", afterRange: CFRange(location: 6, length: 0))
        _ = rw.execute(command: .pasteAndSend, snapshot: snapText, diff: diffPS, expectedAfterValue: "粘贴并发送。")
        checkEqual(kp.events.count, 8, "PASTE_AND_SEND: 6 bs + Cmd+V + Return")
        checkEqual(kp.events[6], KeyStrokeRecord(keyCode: VirtualKey.ansiV, flagsRaw: CGEventFlags.maskCommand.rawValue), "PASTE_AND_SEND Cmd+V")
        checkEqual(kp.events[7], KeyStrokeRecord(keyCode: VirtualKey.returnKey, flagsRaw: 0), "PASTE_AND_SEND Return")
    }

    // 3K. Clipboard Guard: PASTE restores t=0ms clipboard when WeType mutated it mid-session
    do {
        let kp = MockKeyPoster(), pb = MockPasteboard(), tv = MockTargetVerifier()
        pb.content = "原始剪贴板内容"
        let t0Snap = pb.saveSnapshot()

        // Simulate WeType polluting clipboard with spoken command text "粘贴。"
        pb.setString("粘贴。")
        check(pb.changeCount != t0Snap.changeCount, "simulated WeType clipboard mutation changes changeCount")

        var clipboardAtCmdV: String?
        kp.onKeyTap = { code, flags in
            if code == VirtualKey.ansiV && flags.contains(.maskCommand) {
                clipboardAtCmdV = pb.getString()
            }
        }
        let rw = PostCommitRewriter(keyPoster: kp, pasteboard: pb, targetVerifier: tv, backspaceDelayMs: 0, postBackspaceSettleMs: 0, restorePollStepMs: 0)
        let snap = makeSnapshot(beforeValue: "有问题尽管问，@ 或 /", beforeRange: CFRange(location: 0, length: 0), placeholderCandidates: ["有问题尽管问，@ 或 /"])
        let diff = PrefixSuffixDiff.compute(
            beforeValue: "有问题尽管问，@ 或 /",
            beforeRange: CFRange(location: 0, length: 0),
            afterValue: "粘贴。",
            afterRange: CFRange(location: 3, length: 0),
            placeholderCandidates: ["有问题尽管问，@ 或 /"]
        )
        let res = rw.execute(command: .paste, snapshot: snap, diff: diff, expectedAfterValue: "粘贴。", initialClipboard: t0Snap)

        checkEqual(res.executed, true, "clipboard guard PASTE executed")
        checkEqual(res.restoredClipboard, true, "clipboard guard marked restoredClipboard=true")
        checkEqual(clipboardAtCmdV, "原始剪贴板内容", "PASTE sent original t=0ms clipboard, NOT WeType's '粘贴。'!")
        checkEqual(kp.events.count, 4, "clipboard guard PASTE: 3x bs + Cmd+V")
    }

    // 3L. Clipboard Guard: PASTE_AND_SEND restores multi-UTI (text + PNG + fileURL) snapshot before Cmd+V+Return
    do {
        let kp = MockKeyPoster(), pb = MockPasteboard(), tv = MockTargetVerifier()
        let fakePng = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        let fakeURL = Data("file:///tmp/demo.png".utf8)
        pb.items = [[.png: fakePng, .fileURL: fakeURL, .string: Data("demo".utf8)]]
        pb.changeCount = 42
        let t0Snap = pb.saveSnapshot()

        // WeType overwrites clipboard with spoken command
        pb.setString("粘贴并发送。")

        var pngAtCmdV: Data?
        var urlAtCmdV: Data?
        kp.onKeyTap = { code, flags in
            if code == VirtualKey.ansiV && flags.contains(.maskCommand) {
                pngAtCmdV = pb.items.first?[.png]
                urlAtCmdV = pb.items.first?[.fileURL]
            }
        }
        let rw = PostCommitRewriter(keyPoster: kp, pasteboard: pb, targetVerifier: tv, backspaceDelayMs: 0, postBackspaceSettleMs: 0, restorePollStepMs: 0)
        let snap = makeSnapshot(beforeValue: "", beforeRange: CFRange(location: 0, length: 0))
        let diff = PrefixSuffixDiff.compute(beforeValue: "", beforeRange: CFRange(location: 0, length: 0), afterValue: "粘贴并发送。", afterRange: CFRange(location: 6, length: 0))
        let res = rw.execute(command: .pasteAndSend, snapshot: snap, diff: diff, expectedAfterValue: "粘贴并发送。", initialClipboard: t0Snap)

        checkEqual(res.executed, true, "multi-UTI PASTE_AND_SEND executed")
        checkEqual(res.restoredClipboard, true, "multi-UTI restoredClipboard=true")
        checkEqual(pngAtCmdV, fakePng, "multi-UTI PNG restored before Cmd+V+Return")
        checkEqual(urlAtCmdV, fakeURL, "multi-UTI fileURL restored before Cmd+V+Return")
    }

    // 3M. Clipboard Guard: PIN_IMAGE (F3) with overwritten selection restores t=0ms PNG (not dirty WeType text!)
    do {
        let kp = MockKeyPoster(), pb = MockPasteboard(), tv = MockTargetVerifier()
        let fakePng = Data([0x89, 0x50, 0x4E, 0x47, 0xAA, 0xBB])
        pb.items = [[.png: fakePng]]
        pb.changeCount = 77
        let t0Snap = pb.saveSnapshot()

        // WeType polluted clipboard before F3 ran
        pb.setString("贴图。")

        var pngAtF3: Data?
        kp.onKeyTap = { code, flags in
            if code == VirtualKey.ansiV && flags.contains(.maskCommand) {
                tv.liveValue = "A[code]B"
            } else if code == VirtualKey.f3Key {
                pngAtF3 = pb.items.first?[.png]
            }
        }
        let rw = PostCommitRewriter(keyPoster: kp, pasteboard: pb, targetVerifier: tv, backspaceDelayMs: 0, postBackspaceSettleMs: 0, restorePollStepMs: 0)
        let origRange = CFRange(location: 1, length: 6)
        let snap = makeSnapshot(beforeValue: "A[code]B", beforeSelectedText: "[code]", beforeRange: origRange)
        let diff = PrefixSuffixDiff.compute(beforeValue: "A[code]B", beforeRange: origRange, afterValue: "A贴图。B", afterRange: CFRange(location: 4, length: 0))
        let res = rw.execute(command: .pinImage, snapshot: snap, diff: diff, expectedAfterValue: "A贴图。B", initialClipboard: t0Snap)

        checkEqual(res.executed, true, "F3 with dirty clipboard executed")
        checkEqual(res.restoredClipboard, true, "F3 used clean t=0ms clipboard snapshot")
        checkEqual(pngAtF3, fakePng, "F3 received clean t=0ms PNG, NOT WeType dirty text!")
    }

    // 3N. Clipboard Guard: Unchanged changeCount does NOT trigger redundant restore; truncated empty snapshot never wipes!
    do {
        let kp = MockKeyPoster(), pb = MockPasteboard(), tv = MockTargetVerifier()
        pb.content = "保持原样"
        let t0Snap = pb.saveSnapshot()
        let rw = PostCommitRewriter(keyPoster: kp, pasteboard: pb, targetVerifier: tv, backspaceDelayMs: 0, postBackspaceSettleMs: 0, restorePollStepMs: 0)
        let snap = makeSnapshot(beforeValue: "", beforeRange: CFRange(location: 0, length: 0))
        let diff = PrefixSuffixDiff.compute(beforeValue: "", beforeRange: CFRange(location: 0, length: 0), afterValue: "粘贴。", afterRange: CFRange(location: 3, length: 0))
        let res = rw.execute(command: .paste, snapshot: snap, diff: diff, expectedAfterValue: "粘贴。", initialClipboard: t0Snap)
        checkEqual(res.restoredClipboard, false, "unchanged changeCount does not restore clipboard")
        checkEqual(pb.restoreCount, 0, "restoreCount remains 0 when clipboard untouched")

        let truncatedEmpty = PasteboardSnapshot(items: [], changeCount: 1, wasTruncated: true, totalBytes: 0)
        checkEqual(truncatedEmpty.canRestoreSafely, false, "truncated empty snapshot refuses to wipe clipboard")
    }
}

// MARK: - 4. P1-1 WeType Commit Stabilization State Machine Tests (All 4 Codex Scenarios!)

private func testP1_1WeTypeCommitStabilization() {
    print("--- [4/6] Testing P1-1 WeType Commit Stabilization (4 Codex Scenarios) ---")

    let snap = makeSnapshot(beforeValue: "前缀：", beforeRange: CFRange(location: 3, length: 0))

    // Scenario 1: Overlay visible until 450ms; value changes "前缀：粘贴" -> "前缀：粘贴。" at 450ms -> `.confirmed` with 3 chars!
    do {
        var nowMs = 0
        let hooks = CommitPollHooks(
            nowSec: { Double(nowMs) / 1000.0 },
            readValue: { nowMs < 450 ? "前缀：粘贴" : "前缀：粘贴。" },
            readRange: { nowMs < 450 ? CFRange(location: 5, length: 0) : CFRange(location: 6, length: 0) },
            isOverlayVisible: { nowMs < 450 },
            sleepStepMs: { step in nowMs += step }
        )
        let res = AXHelper.waitForWeTypeCommit(snapshot: snap, isCancelled: { false }, hooks: hooks)
        checkEqual(res.status, .confirmed, "P1-1 Case 1: overlay hides + cloud finalizes -> .confirmed")
        checkEqual(res.diff.insertedText, "粘贴。", "P1-1 Case 1: exact final text")
        checkEqual(res.diff.charCount, 3, "P1-1 Case 1: 3 chars")
        check(res.waitMs >= 520, "P1-1 Case 1 waited past 450ms+80ms (actual=\(res.waitMs)ms)")
    }

    // Scenario 2: Overlay NEVER detected; draft "粘贴" at 0ms -> cloud finalizes "粘贴。" at 450ms -> MUST NOT preempt at 100ms!
    do {
        var nowMs = 0
        let hooks = CommitPollHooks(
            nowSec: { Double(nowMs) / 1000.0 },
            readValue: { nowMs < 450 ? "前缀：粘贴" : "前缀：粘贴。" },
            readRange: { nowMs < 450 ? CFRange(location: 5, length: 0) : CFRange(location: 6, length: 0) },
            isOverlayVisible: { false },
            sleepStepMs: { step in nowMs += step }
        )
        let res = AXHelper.waitForWeTypeCommit(snapshot: snap, isCancelled: { false }, hooks: hooks)
        checkEqual(res.status, .confirmed, "P1-1 Case 2: no-overlay cloud finalization -> .confirmed")
        checkEqual(res.diff.insertedText, "粘贴。", "P1-1 Case 2: captured full final '粘贴。' not 2-char draft!")
        checkEqual(res.diff.charCount, 3, "P1-1 Case 2: 3 chars")
    }

    // Scenario 3: Overlay STAYS visible through timeout while showing "粘贴" -> MUST return `.unconfirmedDraft` (NO rewrite!)
    do {
        var nowMs = 0
        let hooks = CommitPollHooks(
            nowSec: { Double(nowMs) / 1000.0 },
            readValue: { "前缀：粘贴" },
            readRange: { CFRange(location: 5, length: 0) },
            isOverlayVisible: { true },
            sleepStepMs: { step in nowMs += step }
        )
        let res = AXHelper.waitForWeTypeCommit(snapshot: snap, isCancelled: { false }, hooks: hooks)
        checkEqual(res.status, .unconfirmedDraft, "P1-1 Case 3: overlay still open at timeout -> .unconfirmedDraft")
        checkEqual(res.diff, .empty, "P1-1 Case 3: unconfirmed draft yields empty diff")
        checkEqual(res.overlayDismissed, false, "P1-1 Case 3: overlayDismissed=false")
    }

    // Scenario 4: Overlay NEVER detected; first text "粘贴。" arrives late at 440ms -> MUST NOT exit empty at 230ms!
    do {
        var nowMs = 0
        let hooks = CommitPollHooks(
            nowSec: { Double(nowMs) / 1000.0 },
            readValue: { nowMs < 440 ? "前缀：" : "前缀：粘贴。" },
            readRange: { nowMs < 440 ? CFRange(location: 3, length: 0) : CFRange(location: 6, length: 0) },
            isOverlayVisible: { false },
            sleepStepMs: { step in nowMs += step }
        )
        let res = AXHelper.waitForWeTypeCommit(snapshot: snap, isCancelled: { false }, hooks: hooks)
        checkEqual(res.status, .confirmed, "P1-1 Case 4: late first text at 440ms -> .confirmed")
        checkEqual(res.diff.insertedText, "粘贴。", "P1-1 Case 4: captured late text")
        checkEqual(res.diff.charCount, 3, "P1-1 Case 4: 3 chars")
    }

    // Scenario 5: Orca empty-box placeholder ("有问题尽管问，@ 或 /") -> WeType commits "粘贴。" (3 chars < 13 chars)
    do {
        let placeholder = "有问题尽管问，@ 或 /"
        let orcaSnap = makeSnapshot(
            beforeValue: placeholder,
            beforeRange: CFRange(location: 0, length: 0),
            placeholderCandidates: [placeholder]
        )
        var nowMs = 0
        let hooks = CommitPollHooks(
            nowSec: { Double(nowMs) / 1000.0 },
            readValue: { nowMs < 350 ? placeholder : "粘贴。" },
            readRange: { nowMs < 350 ? CFRange(location: 0, length: 0) : CFRange(location: 3, length: 0) },
            isOverlayVisible: { nowMs < 350 },
            sleepStepMs: { step in nowMs += step }
        )
        let res = AXHelper.waitForWeTypeCommit(snapshot: orcaSnap, isCancelled: { false }, hooks: hooks)
        checkEqual(res.status, .confirmed, "Orca Session #4 replay: .confirmed")
        checkEqual(res.diff.isIntegrityValid, true, "Orca Session #4 replay: diff integrity valid")
        checkEqual(res.diff.insertedText, "粘贴。", "Orca Session #4 replay: extracted '粘贴。'")
        checkEqual(res.diff.charCount, 3, "Orca Session #4 replay: charCount == 3")
    }
}

// MARK: - 5. P1-2 Fn Watchdog, Immediate Stop on Fn Up & tapDisabled Reset Tests

private func testP1_2WatchdogAndImmediateStop() {
    print("--- [5/6] Testing P1-2 Fn Watchdog, Immediate Mic Stop & tapDisabled Reset ---")

    // 5A. Fn Up immediately triggers `onImmediateStopAudio`
    do {
        var stoppedIds: [UInt64] = []
        var cancelAllCount = 0
        let state = FnSessionWatchdogState(
            maxHoldSeconds: 30.0,
            onImmediateStopAudio: { sid in stoppedIds.append(sid) },
            onCancelAllAudio: { cancelAllCount += 1 }
        )
        let s1 = state.handleFnDown()
        check(s1 != nil, "P1-2 Fn Down allocates session")
        checkEqual(state.isFnDown, true, "P1-2 isFnDown=true")
        check(state.handleFnDown() == nil, "P1-2 duplicate Fn Down ignored")

        let ended = state.handleFnUp()
        checkEqual(ended, s1, "P1-2 Fn Up ends session")
        checkEqual(state.isFnDown, false, "P1-2 isFnDown=false after Fn Up")
        checkEqual(stoppedIds, [s1!], "P1-2 immediate mic stop called on Fn Up")
        checkEqual(cancelAllCount, 0, "P1-2 normal Fn Up does not cancel-all")
    }

    // 5B. tapDisabled resets stuck `fnIsDown`, invalidates old session, stops audio, and accepts next Fn Down!
    do {
        var cancelAllCount = 0
        let state = FnSessionWatchdogState(
            maxHoldSeconds: 30.0,
            onImmediateStopAudio: { _ in },
            onCancelAllAudio: { cancelAllCount += 1 }
        )
        let s1 = state.handleFnDown()!
        state.resetAll(reason: "tap_disabled_test")
        checkEqual(state.isFnDown, false, "P1-2 tapDisabled clears fnIsDown")
        checkEqual(state.isSessionStillCurrent(s1), false, "P1-2 tapDisabled invalidates old session")
        checkEqual(cancelAllCount, 1, "P1-2 tapDisabled cancels all audio")

        let s2 = state.handleFnDown()
        check(s2 != nil && s2 != s1, "P1-2 fresh Fn Down succeeds after tapDisabled reset")
        _ = state.handleFnUp()
    }

    // 5C. Lost Fn Up -> watchdog fires, clears `fnIsDown`, invalidates session, stops audio!
    do {
        let sem = DispatchSemaphore(value: 0)
        var expiredId: UInt64 = 0
        var cancelAllCount = 0
        let state = FnSessionWatchdogState(
            maxHoldSeconds: 0.08,
            onImmediateStopAudio: { _ in },
            onCancelAllAudio: { cancelAllCount += 1 },
            onWatchdogExpired: { sid in
                expiredId = sid
                sem.signal()
            }
        )
        let s1 = state.handleFnDown()!
        let waited = sem.wait(timeout: .now() + .milliseconds(600))
        checkEqual(waited == .success, true, "P1-2 watchdog fired within 600ms")
        checkEqual(expiredId, s1, "P1-2 watchdog expired exact session")
        checkEqual(state.isFnDown, false, "P1-2 watchdog cleared fnIsDown")
        checkEqual(state.isSessionStillCurrent(s1), false, "P1-2 watchdog invalidated stale session")
        check(cancelAllCount >= 1, "P1-2 watchdog stopped microphone")
    }
}

// MARK: - 6. Config, P1-3 AX Timeout Default & L1 Decision Client Tests

private func testConfigAndL1() {
    print("--- [6/6] Testing SidecarConfig (P1-3 defaults) & L1DecisionClient ---")

    let defCfg = SidecarConfig.load(from: "/tmp/nonexistent-cue-config-99999.json")
    checkEqual(defCfg.confidenceThreshold, 0.88, "default threshold")
    checkEqual(defCfg.l1Decision.enabled, false, "L1 disabled by default")
    checkEqual(defCfg.maxFnHoldSec, 30, "P1-2 default watchdog 30s")
    checkEqual(defCfg.axPermissionTimeoutSec, 300, "P1-3 default AX permission poll timeout 300s")
    checkEqual(defCfg.weTypeNoOverlayStableMs, 520, "P1-1 no-overlay stability window")

    let p1 = L1DecisionClient.parseAllowedResponse(#"{"command":"PASTE_AND_SEND","confidence":0.95}"#)
    checkEqual(p1?.0, .pasteAndSend, "L1 parses valid enum")

    let p2 = L1DecisionClient.parseAllowedResponse(#"{"command":"PASTE","confidence":0.50}"#, minConfidence: 0.85)
    checkEqual(p2?.0, .passDictation, "L1 low confidence downgrades to PASS_DICTATION")

    let p3 = L1DecisionClient.parseAllowedResponse(#"{"command":"RUN_SHELL_SCRIPT","confidence":1.0}"#)
    check(p3 == nil, "L1 rejects unknown command outside allowlist")
}

// MARK: - 7. Coordinator Inference, Phoneme Symbols, Degraded Model & Config Persistence Tests

private func testCoordinatorAndConfigPersistence(modelPath: String) {
    print("--- [7/7] Testing Coordinator Playground, Degraded Fail-Closed Mode & Config Persistence ---")

    guard let model = try? PhonemeNeuralNet(contentsOf: URL(fileURLWithPath: modelPath)) else {
        check(false, "Failed to load model for Coordinator test")
        return
    }

    let tmpCfgPath = NSTemporaryDirectory() + "cue-test-cfg-\(UUID().uuidString).json"
    defer { try? FileManager.default.removeItem(atPath: tmpCfgPath) }

    var cfg = SidecarConfig()
    cfg.executionMode = .preview
    cfg.mouse.upHoldFnMs = 215
    cfg.mouse.middleButtonPassthrough = false // must be forced back to true by sanitize!
    cfg.sanitize()
    checkEqual(cfg.mouse.middleButtonPassthrough, true, "Middle button passthrough iron rule locked true")
    checkEqual(cfg.save(to: tmpCfgPath), true, "Config saves atomically")

    let reloaded = SidecarConfig.load(from: tmpCfgPath)
    checkEqual(reloaded.mouse.upHoldFnMs, 215, "Config round-trip upHoldFnMs")
    checkEqual(reloaded.executionMode, .preview, "Config round-trip executionMode")
    checkEqual(reloaded.commandRules.count, 12, "All 12 commands populated in commandRules")

    let symbols = model.tokenizer.textToPhonemeSymbols("粘贴")
    check(!symbols.isEmpty, "textToPhonemeSymbols produces non-empty phoneme sequence")

    let coord = SidecarCoordinator(config: reloaded, model: model, modelPath: modelPath, configPath: tmpCfgPath, enforceL1Disabled: true)
    let health = coord.buildHealthSnapshot(port: 0)
    checkEqual(health.model.ready, true, "Health reports VCM1 model ready")
    checkEqual(health.model.numCommands, 13, "Health reports 13 classes")
    checkEqual(coord.currentConfig().l1Decision.enabled, false, "L1 external HTTPS client disabled by default in v1")

    let res1 = coord.predictPlayground(text: "帮我贴一下", durationMs: 650, hadSelection: false, inTextField: true)
    checkEqual(res1.decisionCommand, "PASTE", "Playground '帮我贴一下' -> PASTE")
    checkEqual(res1.probabilities.count, 13, "Playground returns all 13 probabilities")
    check(!res1.phonemes.isEmpty, "Playground returns phoneme sequence")

    let res2 = coord.predictPlayground(text: "粘贴后发送失败", durationMs: 900, hadSelection: false, inTextField: true)
    checkEqual(res2.decisionCommand, "PASS_DICTATION", "Playground '粘贴后发送失败' safely passes dictation")

    var nextCfg = reloaded
    nextCfg.executionMode = .live
    nextCfg.mouse.downHoldDeleteMs = 260
    _ = coord.updateConfig(nextCfg, persist: true)
    checkEqual(coord.currentConfig().executionMode, .live, "Coordinator live config updated to live")
    checkEqual(coord.currentConfig().mouse.downHoldDeleteMs, 260, "Coordinator mouse threshold updated")

    // Degraded mode when model is nil (e.g. corrupted weights): fail-closed to PASS_DICTATION without crashing
    let degradedCoord = SidecarCoordinator(
        config: reloaded,
        model: nil,
        modelPath: "embedded://corrupted.bin",
        modelByteCount: 64,
        modelError: "crc_mismatch",
        configPath: tmpCfgPath,
        enforceL1Disabled: true
    )
    checkEqual(degradedCoord.modelMetadata.ready, false, "Degraded coordinator marks model not ready")
    checkEqual(degradedCoord.modelMetadata.crcVerified, false, "Degraded coordinator marks CRC unverified")
    let degRes = degradedCoord.predictPlayground(text: "帮我贴一下", durationMs: 650, hadSelection: false, inTextField: true)
    checkEqual(degRes.decisionCommand, "PASS_DICTATION", "Degraded model fails closed to PASS_DICTATION")
    checkEqual(degRes.wouldExecute, false, "Degraded model refuses to execute shortcut")
    checkEqual(degRes.guardrailRejection, "model_unavailable", "Degraded model reports model_unavailable")
}

private func testExtendedSystemVoiceIntentsAndPacks() {
    print("--- [7/7] Testing Extended SystemVoiceIntent (22 intents), VoiceIntentPacks & P0 Safety Rewriter ---")

    // Total capability count = 12 VCM1 + 22 SystemVoiceIntent + 13 MagnifierVoiceIntent = 47
    checkEqual(VoiceIntentPack.totalVoiceCapabilityCount, 47, "Total local voice capabilities == 47")
    checkEqual(VoiceIntentPack.editing.commandCount, 17, "Editing pack has 17 commands (10 neural + 7 extended)")
    checkEqual(VoiceIntentPack.window.commandCount, 10, "Window pack has 10 commands")
    checkEqual(VoiceIntentPack.system.commandCount, 7, "System pack has 7 commands (2 neural + 5 extended)")
    checkEqual(VoiceIntentPack.optics.commandCount, 13, "Optics pack has 13 magnifier intents")

    // Positive matches across all domains (including polite prefixes & trailing punctuation)
    let positiveCases: [(String, SystemVoiceIntent)] = [
        ("清空输入框。", .clearAll),
        ("帮我全删了", .clearAll),
        ("删掉这行", .deleteLine),
        ("全选复制", .copyAll),
        ("查找一下", .find),
        ("查找替换", .findReplace),
        ("按ESC", .escape),
        ("打开表情", .emojiPicker),
        ("新建标签", .newTab),
        ("请帮我新建标签页。", .newTab),
        ("关闭标签", .closeTab),
        ("恢复标签", .reopenTab),
        ("下一个标签", .nextTab),
        ("上一个标签", .prevTab),
        ("刷新页面", .refreshPage),
        ("帮我刷新一下", .refreshPage),
        ("返回上一页", .goBack),
        ("下一页", .goForward),
        ("切回上个应用", .switchApp),
        ("最小化窗口", .minimizeWindow),
        ("聚焦搜索", .spotlight),
        ("新建窗口", .newWindow),
        ("页面放大", .pageZoomIn),
        ("页面缩小", .pageZoomOut),
        ("还原缩放", .pageZoomReset),
    ]
    for (phrase, expected) in positiveCases {
        checkEqual(SystemVoiceIntentMatcher.match(phrase)?.intent, expected, "SystemVoiceIntent '\(phrase)'")
    }

    // Fail-closed P0-1 negatives: questions, quotes, negations, narrations, multi-clause, bare generic words
    let negativeCases = [
        "怎么新建标签？",
        "不要关闭标签",
        "我刚才刷新了页面",
        "刷新，然后看看结果",
        "输入「全选复制」两个字",
        "这个查找功能不好用",
        "昨天不小心清空了",
        "取消",
        "关闭",
        "打开",
        "今天天气真不错我们去散步吧",
    ]
    for phrase in negativeCases {
        checkEqual(SystemVoiceIntentMatcher.match(phrase), nil, "P0-1 guardrail blocks '\(phrase)'")
    }

    // P0-2 & P0-3 PostCommitRewriter.executeSystemIntent safety tests
    do {
        // 1) Compound CLEAR_ALL replaces selection and sends ⌘A then ⌫
        let poster = MockKeyPoster()
        let pb = MockPasteboard()
        let verifier = MockTargetVerifier()
        let rewriter = PostCommitRewriter(keyPoster: poster, pasteboard: pb, targetVerifier: verifier, backspaceDelayMs: 0, postBackspaceSettleMs: 0, restorePollStepMs: 0)
        let snap = makeSnapshot(beforeValue: "旧内容", beforeRange: CFRange(location: 3, length: 0))
        let diff = PrefixSuffixDiff.compute(beforeValue: "旧内容", beforeRange: CFRange(location: 3, length: 0), afterValue: "旧内容清空。", afterRange: CFRange(location: 6, length: 0))
        let out = rewriter.executeSystemIntent(.clearAll, snapshot: snap, diff: diff, expectedAfterValue: "旧内容清空。")
        checkEqual(out.executed, true, "CLEAR_ALL executes")
        checkEqual(out.backspacesSent, 3, "CLEAR_ALL erases 3 chars")
        checkEqual(poster.events.count, 5, "3 backspaces + ⌘A + ⌫")
        checkEqual(poster.events[3].keyCode, 0, "Step 1 is ⌘A")
        checkEqual(poster.events[4].keyCode, 51, "Step 2 is ⌫")
    }

    do {
        // 2) Non-replacing COPY_ALL restores overwritten selection + read-back verifies before firing ⌘A + ⌘C
        let poster = MockKeyPoster()
        let pb = MockPasteboard()
        pb.content = "原剪贴板"
        let initialClip = pb.saveSnapshot()
        let verifier = MockTargetVerifier()
        verifier.liveValue = "选中段落"
        let rewriter = PostCommitRewriter(keyPoster: poster, pasteboard: pb, targetVerifier: verifier, backspaceDelayMs: 0, postBackspaceSettleMs: 0, restorePollStepMs: 0)
        let snap = makeSnapshot(beforeValue: "选中段落", beforeSelectedText: "选中段落", beforeRange: CFRange(location: 0, length: 4))
        let diff = PrefixSuffixDiff.compute(beforeValue: "选中段落", beforeRange: CFRange(location: 0, length: 4), afterValue: "全选复制", afterRange: CFRange(location: 4, length: 0))
        let out = rewriter.executeSystemIntent(.copyAll, snapshot: snap, diff: diff, expectedAfterValue: "全选复制", initialClipboard: initialClip)
        checkEqual(out.executed, true, "COPY_ALL restores selection and executes")
        checkEqual(out.restoredSelection, true, "COPY_ALL marks selection restored")
        checkEqual(pb.content, "原剪贴板", "Original clipboard restored prior to firing shortcut")
        checkEqual(poster.events.suffix(2).map(\.keyCode), [0, 8], "Fires ⌘A then ⌘C")
    }

    do {
        // 3) P0-2 target verification failure aborts with 0 backspaces
        let poster = MockKeyPoster()
        let pb = MockPasteboard()
        let verifier = MockTargetVerifier()
        verifier.verificationResult = .failed("frontmost_pid_changed")
        let rewriter = PostCommitRewriter(keyPoster: poster, pasteboard: pb, targetVerifier: verifier, backspaceDelayMs: 0, postBackspaceSettleMs: 0, restorePollStepMs: 0)
        let snap = makeSnapshot(beforeValue: "", beforeRange: CFRange(location: 0, length: 0))
        let diff = PrefixSuffixDiff.compute(beforeValue: "", beforeRange: CFRange(location: 0, length: 0), afterValue: "刷新页面", afterRange: CFRange(location: 4, length: 0))
        let out = rewriter.executeSystemIntent(.refreshPage, snapshot: snap, diff: diff, expectedAfterValue: "刷新页面")
        checkEqual(out.executed, false, "P0-2 aborts on PID mismatch")
        checkEqual(out.backspacesSent, 0, "P0-2 sends 0 backspaces")
        checkEqual(poster.events.count, 0, "P0-2 sends 0 keystrokes")
    }

    do {
        // 4) Pack enablement + global ASR persistence round-trip
        let tmpDir = NSTemporaryDirectory() + "sidecar-packs-\(UUID().uuidString)"
        let tmpCfg = tmpDir + "/config.json"
        defer { try? FileManager.default.removeItem(atPath: tmpDir) }
        var cfg = SidecarConfig()
        cfg.enableRightPathASR = true
        cfg.voicePacks[VoiceIntentPack.window.rawValue] = false
        cfg.sanitize()
        checkEqual(cfg.save(to: tmpCfg), true, "Config saves voicePacks & enableRightPathASR")
        let reloaded = SidecarConfig.load(from: tmpCfg)
        checkEqual(reloaded.enableRightPathASR, true, "Round-trip enableRightPathASR")
        checkEqual(reloaded.isPackEnabled(.window), false, "Round-trip disabled window pack")
        checkEqual(reloaded.isPackEnabled(.editing), true, "Round-trip enabled editing pack")

        let coord = SidecarCoordinator(config: reloaded, model: nil, enforceL1Disabled: true)
        let blocked = coord.predictPlayground(text: "新建标签", durationMs: 500, hadSelection: false, inTextField: true)
        checkEqual(blocked.wouldExecute, false, "Disabled window pack blocks NEW_TAB")
        checkEqual(blocked.ruleDisabled, true, "Disabled window pack marks ruleDisabled")
        let allowed = coord.predictPlayground(text: "聚焦搜索", durationMs: 500, hadSelection: false, inTextField: false)
        checkEqual(allowed.wouldExecute, true, "Enabled system pack allows global SPOTLIGHT outside text field")
        checkEqual(allowed.decisionCommand, "SPOTLIGHT", "SPOTLIGHT canonical match")
        let blockedNonText = coord.predictPlayground(text: "清空输入框", durationMs: 500, hadSelection: false, inTextField: false)
        checkEqual(blockedNonText.wouldExecute, false, "CLEAR_ALL blocked outside text field")
        checkEqual(blockedNonText.guardrailRejection, "requires_text_field", "CLEAR_ALL reports requires_text_field")
    }
}

// MARK: - 9. WeType 3.0.5 Coexistence & Built-in 3×2 Mouse Side-Button Engine Tests

private final class MockMouseActionSink: MouseButtonActionSink, @unchecked Sendable {
    struct TapEvent: Equatable {
        let keyCode: CGKeyCode
        let preserveModifiers: Bool
        let isFunctionKey: Bool
        let isAutorepeat: Bool
    }

    private let lock = NSLock()
    private(set) var taps: [TapEvent] = []
    private(set) var fnStates: [Bool] = []

    func postKeyTap(keyCode: CGKeyCode, preserveModifiers: Bool, isFunctionKey: Bool, isAutorepeat: Bool) {
        lock.lock()
        taps.append(TapEvent(
            keyCode: keyCode,
            preserveModifiers: preserveModifiers,
            isFunctionKey: isFunctionKey,
            isAutorepeat: isAutorepeat
        ))
        lock.unlock()
    }

    func postFnState(down isDown: Bool) {
        lock.lock()
        fnStates.append(isDown)
        lock.unlock()
    }

    func snapshot() -> (taps: [TapEvent], fnStates: [Bool]) {
        lock.lock()
        defer { lock.unlock() }
        return (taps, fnStates)
    }

    func clear() {
        lock.lock()
        taps.removeAll()
        fnStates.removeAll()
        lock.unlock()
    }
}

private func testWeTypeCoexistenceAndMouseSideButtonEngine() {
    print("--- [9/9] Testing WeType 3.0.5 Coexistence & Built-in 3x2 Mouse Side-Button Engine ---")

    // 1. CGEventTap mask MUST NOT include `.flagsChanged` (0x1000)
    let flagsMask = CGEventMask(1) << CGEventMask(CGEventType.flagsChanged.rawValue)
    checkEqual(
        SidecarCoordinator.eventTapMask & flagsMask,
        0,
        "SidecarCoordinator.eventTapMask omits .flagsChanged so WeType 3.0.5 never triggers competitor conflict"
    )

    // 2. HardwareProbe.probeLegacyDaemon requires an actively flock-held lock file (stale PID files return false!)
    do {
        let tmpLock = NSTemporaryDirectory() + "cue-stale-lock-\(UUID().uuidString).lock"
        defer { try? FileManager.default.removeItem(atPath: tmpLock) }
        try? "\(getpid())\n".write(toFile: tmpLock, atomically: true, encoding: .utf8)
        checkEqual(
            HardwareProbe.isLockFileActivelyHeld(at: tmpLock),
            false,
            "Unlocked stale PID file is NOT treated as active legacy daemon"
        )
        checkEqual(
            HardwareProbe.probeLegacyDaemon(lockPath: tmpLock).running,
            false,
            "probeLegacyDaemon returns running=false for unlocked stale lock file even if PID exists"
        )

        // Acquire an exclusive flock in-process (on a separate descriptor) — note flock is per-open-file-description!
        let fd = open(tmpLock, O_RDWR)
        check(fd >= 0, "opened temp lock file for flock test")
        if fd >= 0 {
            checkEqual(flock(fd, LOCK_EX | LOCK_NB), 0, "acquired exclusive flock on temp lock file")
            checkEqual(
                HardwareProbe.isLockFileActivelyHeld(at: tmpLock),
                true,
                "Actively flock-held lock file IS detected as held"
            )
            checkEqual(
                HardwareProbe.probeLegacyDaemon(lockPath: tmpLock).running,
                true,
                "probeLegacyDaemon returns running=true when lock file is actively flock-held"
            )
            _ = flock(fd, LOCK_UN)
            close(fd)
        }
    }

    // 3. AXHelper.prewarmManualAccessibility skips WeType cleanly
    checkEqual(
        AXHelper.prewarmManualAccessibility(for: 999_999, appName: "微信输入法", bundleId: "com.tencent.inputmethod.wetype"),
        .success,
        "AXHelper.prewarmManualAccessibility skips WeType without touching AX"
    )

    // 4. Built-in 3x2 MouseSideButtonController full gesture matrix + magnifier-gesture coordination
    let sink = MockMouseActionSink()
    var mouseCfg = MouseButtonConfig()
    mouseCfg.upHoldFnMs = 120
    mouseCfg.downHoldDeleteMs = 150
    mouseCfg.deleteRepeatMs = 40
    mouseCfg.chordHoldEscMs = 150

    let queue = DispatchQueue(label: "test.cue.mouse.engine")
    let ctrl = MouseSideButtonController(
        actionSink: sink,
        timerQueue: queue,
        configProvider: { mouseCfg }
    )
    var startedCount = 0
    var endedFlags: [Bool] = []
    ctrl.onFnHoldStarted = { startedCount += 1 }
    ctrl.onFnHoldEnded = { cancelled in endedFlags.append(cancelled) }

    // 4A. Quick Tap ▲ -> Return (36), zero Fn
    ctrl.handleMouseDown(isUpButton: true)
    usleep(30_000)
    ctrl.handleMouseUp(isUpButton: true)
    checkEqual(sink.snapshot().taps.map(\.keyCode), [36], "Tap ▲ emits Return (36)")
    checkEqual(sink.snapshot().fnStates, [], "Tap ▲ emits zero Fn")

    // 4B. Hold ▲ >= 120ms -> Fn DOWN, then Release -> Fn UP
    sink.clear()
    ctrl.handleMouseDown(isUpButton: true)
    usleep(170_000)
    checkEqual(sink.snapshot().fnStates, [true], "Hold ▲ emits Fn DOWN")
    checkEqual(startedCount, 1, "Hold ▲ triggers onFnHoldStarted")
    ctrl.handleMouseUp(isUpButton: true)
    checkEqual(sink.snapshot().fnStates, [true, false], "Release ▲ emits Fn UP")
    checkEqual(endedFlags, [false], "Release ▲ triggers onFnHoldEnded(cancelled: false)")

    // 4C. Hold ▲ + scroll wheel BEFORE 120ms -> cancels Fn timer AND suppresses Tap Enter on release!
    sink.clear()
    ctrl.handleMouseDown(isUpButton: true)
    usleep(35_000)
    ctrl.cancelActiveHoldForGesture()
    usleep(130_000)
    ctrl.handleMouseUp(isUpButton: true)
    checkEqual(sink.snapshot().fnStates, [], "btn 4 + wheel before 120ms emits ZERO Fn DOWN to WeType")
    checkEqual(sink.snapshot().taps, [], "btn 4 + wheel before 120ms emits ZERO stray Enter")

    // 4D. Hold ▲ + scroll wheel AFTER Fn DOWN -> immediately releases Fn UP & suppresses Enter on release!
    sink.clear()
    endedFlags.removeAll()
    ctrl.handleMouseDown(isUpButton: true)
    usleep(170_000)
    checkEqual(sink.snapshot().fnStates, [true], "Hold ▲ entered Fn DOWN before late wheel")
    ctrl.cancelActiveHoldForGesture()
    checkEqual(sink.snapshot().fnStates, [true, false], "Late wheel immediately emits Fn UP so WeType stops")
    checkEqual(endedFlags, [true], "Late wheel notifies onFnHoldEnded(cancelled: true)")
    ctrl.handleMouseUp(isUpButton: true)
    checkEqual(sink.snapshot().taps, [], "Release after late wheel emits zero Enter")

    // 4E. Tap ▼ -> Delete (51)
    sink.clear()
    ctrl.handleMouseDown(isUpButton: false)
    usleep(35_000)
    ctrl.handleMouseUp(isUpButton: false)
    checkEqual(sink.snapshot().taps.map(\.keyCode), [51], "Tap ▼ emits Delete (51)")

    // 4F. Hold ▼ >= 150ms -> Delete initial + autorepeat, stops on release
    sink.clear()
    ctrl.handleMouseDown(isUpButton: false)
    usleep(260_000)
    ctrl.handleMouseUp(isUpButton: false)
    let delTaps = sink.snapshot().taps
    check(delTaps.count >= 2, "Hold ▼ emits multiple Delete taps (got \(delTaps.count))")
    if delTaps.count >= 2 {
        checkEqual(delTaps[0].keyCode, 51, "Hold ▼ first tap is Delete")
        checkEqual(delTaps[0].isAutorepeat, false, "Hold ▼ first tap isAutorepeat=false")
        checkEqual(delTaps[1].isAutorepeat, true, "Hold ▼ repeat tap isAutorepeat=true")
    }

    // 4G. Tap Chord ▲+▼ -> F1 (122, isFunctionKey=true) exactly once
    sink.clear()
    ctrl.handleMouseDown(isUpButton: true)
    usleep(20_000)
    ctrl.handleMouseDown(isUpButton: false)
    usleep(30_000)
    ctrl.handleMouseUp(isUpButton: true)
    ctrl.handleMouseUp(isUpButton: false)
    checkEqual(sink.snapshot().taps.count, 1, "Tap Chord ▲+▼ emits exactly 1 tap across both releases")
    checkEqual(sink.snapshot().taps.first?.keyCode, 122, "Tap Chord ▲+▼ emits F1 (122)")
    checkEqual(sink.snapshot().taps.first?.isFunctionKey, true, "Tap Chord ▲+▼ sets isFunctionKey=true")

    // 4H. Hold Chord ▲+▼ >= 150ms -> ESC (53)
    sink.clear()
    ctrl.handleMouseDown(isUpButton: true)
    ctrl.handleMouseDown(isUpButton: false)
    usleep(200_000)
    ctrl.handleMouseUp(isUpButton: true)
    ctrl.handleMouseUp(isUpButton: false)
    checkEqual(sink.snapshot().taps.map(\.keyCode), [53], "Hold Chord ▲+▼ emits ESC (53)")

    // 4I. Reset during active Fn hold releases Fn UP (never leaves Fn stuck down!)
    sink.clear()
    ctrl.handleMouseDown(isUpButton: true)
    usleep(170_000)
    checkEqual(sink.snapshot().fnStates, [true], "Fn active before reset")
    ctrl.resetAll(reason: "test_reset")
    checkEqual(sink.snapshot().fnStates, [true, false], "resetAll immediately releases stuck Fn UP")

    // 5. External daemon coexistence: when external m575-voice-helper IS active, SidecarCoordinator yields (zero double-fire!)
    let coexistSink = MockMouseActionSink()
    let coexistCoord = SidecarCoordinator(
        config: SidecarConfig(),
        model: nil,
        enforceL1Disabled: true,
        mouseActionSink: coexistSink,
        isExternalMouseDaemonActiveProvider: { true },
        hidFnFlagProvider: { false }
    )
    let btn4Down = CGEvent(mouseEventSource: nil, mouseType: .otherMouseDown, mouseCursorPosition: .zero, mouseButton: .center)!
    btn4Down.setIntegerValueField(.mouseEventButtonNumber, value: 4)
    let btn4Up = CGEvent(mouseEventSource: nil, mouseType: .otherMouseUp, mouseCursorPosition: .zero, mouseButton: .center)!
    btn4Up.setIntegerValueField(.mouseEventButtonNumber, value: 4)
    checkEqual(coexistCoord.handleTapEvent(type: .otherMouseDown, event: btn4Down), false, "coexistence mode passes btn 4 down to external daemon")
    checkEqual(coexistCoord.handleTapEvent(type: .otherMouseUp, event: btn4Up), false, "coexistence mode passes btn 4 up to external daemon")
    checkEqual(coexistSink.snapshot().taps, [], "coexistence mode emits zero duplicate taps")
    checkEqual(coexistSink.snapshot().fnStates, [], "coexistence mode emits zero duplicate Fn events")
    coexistCoord.stop()
}

// MARK: - 10. Context-Aware Dynamic Voice Command Router (4 Modules + Atomic Paste + Redline Guard)

private func testContextVoiceRouterAndProfileStore(rootDir: String) {
    print("--- [10/10] Testing ContextVoiceRouter, LazyProfileStore, VisualContextEye, GhostTransformState & AtomicPaste ---")

    // 1. VisualContextEye lazy Vision init + OCR glyph correction + SubContext inference
    let eye = VisualContextEye(permissionChecker: { false })
    checkEqual(eye.isEnabled, false, "VisualContextEye starts disabled")
    checkEqual(eye.isVisionInitialized, false, "Vision stays lazy/uninitialized when disabled")

    checkEqual(
        SlashOCRParser.correctGlyphs(command: "/experimenta1", description: "Toggle experimental features"),
        "/experimental",
        "OCR 1->l correction via same-row description word"
    )
    checkEqual(
        SlashOCRParser.correctGlyphs(command: "/c1ear", description: "Clear current thread"),
        "/clear",
        "OCR 1->l correction via common slash stem"
    )
    checkEqual(
        SlashOCRParser.correctGlyphs(command: "/m0del", description: "Switch active AI model"),
        "/model",
        "OCR 0->o correction via description word"
    )
    checkEqual(
        SlashOCRParser.correctGlyphs(command: "/compact", description: "Compact context"),
        "/compact",
        "Clean command untouched by glyph corrector"
    )

    let mockOCRLines: [OCRLine] = [
        OCRLine(text: "/compact", confidence: 0.99, x: 0.05, y: 0.10, width: 0.20, height: 0.04),
        OCRLine(text: "Summarize conversation context", confidence: 0.98, x: 0.30, y: 0.105, width: 0.50, height: 0.04),
        OCRLine(text: "> /experimenta1 Toggle experimental features", confidence: 0.95, x: 0.05, y: 0.20, width: 0.70, height: 0.04),
        OCRLine(text: "/tmp/example/secret", confidence: 0.99, x: 0.05, y: 0.30, width: 0.40, height: 0.04),
        OCRLine(text: "/usage", confidence: 0.99, x: 0.05, y: 0.40, width: 0.15, height: 0.04),
        OCRLine(text: "Inspect quota and token usage", confidence: 0.97, x: 0.08, y: 0.44, width: 0.50, height: 0.03),
    ]
    let parsedObs = SlashOCRParser.parseSlashCommands(from: mockOCRLines, source: "vision_ocr_slash_menu")
    checkEqual(parsedObs.map(\.command), ["/compact", "/experimental", "/usage"], "OCR parser extracts two-column, corrected & subline commands while skipping paths")
    checkEqual(parsedObs.last?.description, "Inspect quota and token usage", "OCR parser pairs indented subline description")

    let orcaSubCtx = SlashOCRParser.inferSubContext(
        bundleId: "com.orca.app",
        appName: "Orca",
        windowTitle: "cue — feat-context-voice-router",
        lines: [
            OCRLine(text: "OpenAI Codex GPT-6 Astra", confidence: 0.99, x: 0.1, y: 0.05, width: 0.4, height: 0.04),
            OCRLine(text: "有问题尽管问，@ 或 /", confidence: 0.98, x: 0.1, y: 0.90, width: 0.4, height: 0.04),
        ]
    )
    checkEqual(orcaSubCtx.surfaceType, .guiComposer, "Orca classified as guiComposer")
    checkEqual(orcaSubCtx.activeAgent, "codex", "Orca subContext extracts codex agent")
    checkEqual(orcaSubCtx.activeModel, "gpt-6", "Orca subContext extracts gpt-6 model")
    checkEqual(orcaSubCtx.activeBranch, "feat-context-voice-router", "Orca subContext extracts git branch")

    let termSubCtx = SlashOCRParser.inferSubContext(
        bundleId: "com.apple.Terminal",
        appName: "Terminal",
        windowTitle: "codex — zsh",
        lines: [OCRLine(text: "82% context left · ? for shortcuts", confidence: 0.99, x: 0.1, y: 0.9, width: 0.5, height: 0.04)]
    )
    checkEqual(termSubCtx.surfaceType, .terminalTUI, "Terminal classified as terminalTUI")

    // 2. LazyProfileStore isolated temp dir: multi-source merge, CLI --help hardening (nullDevice + 3s timeout), habit promotion
    let tmpRoot = NSTemporaryDirectory() + "cue-context-tests-\(UUID().uuidString)"
    let tmpProfiles = tmpRoot + "/profiles"
    let tmpSkills = tmpRoot + "/skills"
    defer { try? FileManager.default.removeItem(atPath: tmpRoot) }

    do {
        try FileManager.default.createDirectory(atPath: tmpSkills + "/deploy-check", withIntermediateDirectories: true)
        let skillMD = """
        ---
        name: deploy-check
        description: Verify deployment readiness before release
        ---
        # Deploy Check
        """
        try skillMD.write(toFile: tmpSkills + "/deploy-check/SKILL.md", atomically: true, encoding: .utf8)
        try "# Ship notes\nGenerate release notes\n".write(toFile: tmpSkills + "/ship-notes.md", atomically: true, encoding: .utf8)
    } catch {
        check(false, "Failed setting up temp skills directory: \(error)")
    }

    let store = LazyProfileStore(
        profilesDirectory: tmpProfiles,
        localSkillDirectories: [tmpSkills],
        autoSubmitThreshold: 3
    )
    let ctxKey = LazyProfileStore.contextKey(bundleId: "com.orca.app", subContext: "agent:codex")
    let refreshed = store.refreshLocalSkillsSync(
        bundleId: "com.orca.app",
        appName: "Orca",
        subContext: "agent:codex",
        surfaceType: .guiComposer,
        persist: true
    )
    check(refreshed.commands.contains(where: { $0.trigger == "/compact" }), "Profile contains generic seed /compact")
    check(refreshed.commands.contains(where: { $0.trigger == "/deploy-check" }), "Profile merged SKILL.md frontmatter")
    check(refreshed.commands.contains(where: { $0.trigger == "/ship-notes" }), "Profile merged .md command file")

    // Merge OCR observation with monospace glyph error -> corrected before persistence
    let afterOCR = store.mergeObservedCommands(
        contextKey: ctxKey,
        appBundleId: "com.orca.app",
        appName: "Orca",
        subContext: "agent:codex",
        surfaceType: .guiComposer,
        observations: [
            SlashCommandObservation(command: "/experimenta1", description: "Toggle experimental flags", source: "vision_ocr_slash_menu", confidence: 0.94),
        ],
        persist: true
    )
    check(afterOCR.commands.contains(where: { $0.trigger == "/experimental" }), "LazyProfileStore corrected /experimenta1 -> /experimental on ingest")
    check(!afterOCR.commands.contains(where: { $0.trigger == "/experimenta1" }), "Uncorrected /experimenta1 not stored")

    // CLI --help probe: normal output + hanging stdin/sleep script timeout guard
    let goodCLI = tmpRoot + "/mock-cli.sh"
    let hangCLI = tmpRoot + "/hang-cli.sh"
    do {
        try """
        #!/bin/sh
        echo "Usage: mock [command]"
        echo "Commands:"
        echo "  summarize  Summarize thread quickly"
        echo "  audit      Run security audit"
        """.write(toFile: goodCLI, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: goodCLI)

        try """
        #!/bin/sh
        read ignored_input
        sleep 10
        """.write(toFile: hangCLI, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: hangCLI)
    } catch {
        check(false, "Failed creating mock CLI scripts: \(error)")
    }

    let cliCmds = LazyProfileStore.parseCLIHelp(executable: goodCLI, timeoutSec: 2.0)
    checkEqual(cliCmds.map(\.command), ["/summarize", "/audit"], "Hardened CLI --help parses Commands section")

    let hangStart = ProcessInfo.processInfo.systemUptime
    let hangCmds = LazyProfileStore.parseCLIHelp(executable: hangCLI, timeoutSec: 0.4)
    let hangElapsed = ProcessInfo.processInfo.systemUptime - hangStart
    checkEqual(hangCmds, [], "Hanging CLI --help gracefully returns empty array")
    check(hangElapsed < 1.8, "Hanging CLI --help aborted within hard timeout (elapsed=\(String(format: "%.2f", hangElapsed))s)")

    // Habit confirmation persistence & auto-promotion (safe promotes at 3; destructive NEVER promotes!)
    for i in 1...3 {
        let p = store.recordConfirmation(
            contextKey: ctxKey,
            appBundleId: "com.orca.app",
            appName: "Orca",
            subContext: "agent:codex",
            surfaceType: .guiComposer,
            trigger: "/compact",
            spokenPhrase: "压缩它",
            persist: true
        )
        let entry = p.commands.first(where: { $0.trigger == "/compact" })
        checkEqual(entry?.confirmedCount, i, "Safe /compact confirmation count == \(i)")
        checkEqual(entry?.executionPolicy, i >= 3 ? .autoSubmit : .confirmThenSubmit, "Safe /compact policy at count \(i)")
    }

    for _ in 1...5 {
        let p = store.recordConfirmation(
            contextKey: ctxKey,
            appBundleId: "com.orca.app",
            appName: "Orca",
            subContext: "agent:codex",
            surfaceType: .guiComposer,
            trigger: "/clear",
            spokenPhrase: "清空对话",
            persist: true
        )
        let clearEntry = p.commands.first(where: { $0.trigger == "/clear" })
        checkEqual(clearEntry?.risk, .destructive, "/clear risk remains destructive")
        checkEqual(clearEntry?.executionPolicy, .fillOnly, "Destructive /clear NEVER promotes out of fillOnly")
    }

    // Reload from disk in a fresh store instance to verify persistence isolation
    let reloadedStore = LazyProfileStore(profilesDirectory: tmpProfiles, localSkillDirectories: [tmpSkills])
    let reloaded = reloadedStore.loadProfileFromDisk(contextKey: ctxKey)
    check(reloaded != nil, "Profile persisted to isolated temp profilesDir")
    checkEqual(reloaded?.commands.first(where: { $0.trigger == "/compact" })?.executionPolicy, .autoSubmit, "Reloaded /compact retains autoSubmit promotion")
    checkEqual(reloaded?.commands.first(where: { $0.trigger == "/clear" })?.executionPolicy, .fillOnly, "Reloaded /clear retains fillOnly invariant")

    // 3. ContextVoiceRouter boundary cases (Layer 0.75)
    let router = ContextVoiceRouter()
    let activeProfile = reloaded ?? afterOCR

    // Empty box vs placeholder vs non-empty check
    let emptySnap = makeSnapshot(beforeValue: "")
    let placeholderSnap = makeSnapshot(beforeValue: "有问题尽管问，@ 或 /", placeholderCandidates: ["有问题尽管问，@ 或 /"])
    let nonEmptySnap = makeSnapshot(beforeValue: "已经写了一半的正文")
    checkEqual(ContextVoiceRouter.isComposerEmpty(snapshot: emptySnap), true, "Empty string composer is empty")
    checkEqual(ContextVoiceRouter.isComposerEmpty(snapshot: placeholderSnap), true, "Placeholder-only composer is empty")
    checkEqual(ContextVoiceRouter.isComposerEmpty(snapshot: nonEmptySnap), false, "Non-empty composer is NOT empty")

    // Promoted safe command -> directTransform
    let dDirect = router.route(utterance: "压缩它", profile: activeProfile, composerEmpty: true)
    checkEqual(dDirect.action, .directTransform, "Promoted 压缩它 -> directTransform")
    checkEqual(dDirect.renderedCommand, "/compact", "Promoted 压缩它 -> /compact")
    check(dDirect.latencyMs < 5.0, "Pass 1 lexical route stays fast (<5ms, got \(dDirect.latencyMs)ms)")

    // First-time unconfirmed safe command -> ghostConfirmSubmit
    let dFirst = router.route(utterance: "看看用量", profile: activeProfile, composerEmpty: true)
    checkEqual(dFirst.action, .ghostConfirmSubmit, "First-time 看看用量 -> ghostConfirmSubmit")
    checkEqual(dFirst.renderedCommand, "/usage", "First-time 看看用量 -> /usage")

    // Parameterized spoken command -> ghostConfirmSubmit with split args
    let dParam = router.route(utterance: "压缩一下，重点保留数据库迁移方案", profile: activeProfile, composerEmpty: true)
    checkEqual(dParam.action, .ghostConfirmSubmit, "Parameterized compact -> ghostConfirmSubmit")
    checkEqual(dParam.renderedCommand, "/compact 重点保留数据库迁移方案", "Parameterized compact renders args cleanly")
    checkEqual(dParam.extractedArgs, "重点保留数据库迁移方案", "Extracted args preserved")

    // Destructive commands -> ALWAYS ghostFillOnly (never auto-Enter)
    for phrase in ["清空对话", "重置会话", "退出会话"] {
        let dDestr = router.route(utterance: phrase, profile: activeProfile, composerEmpty: true)
        checkEqual(dDestr.action, .ghostFillOnly, "Destructive '\(phrase)' -> ghostFillOnly")
        checkEqual(dDestr.risk, .destructive, "Destructive '\(phrase)' risk == destructive")
    }

    // Zero false positives: non-empty box, prose, negation, question, non-arg command with trailing prose
    checkEqual(router.route(utterance: "压缩它", profile: activeProfile, composerEmpty: false).action, .passthrough, "Non-empty input box MUST passthrough")
    checkEqual(router.route(utterance: "帮我把这段 JSON 压缩一下，顺便看看内存用量怎么优化", profile: activeProfile, composerEmpty: true).action, .passthrough, "Prose prompt MUST passthrough")
    checkEqual(router.route(utterance: "不要清空对话", profile: activeProfile, composerEmpty: true).action, .passthrough, "Negation MUST passthrough")
    checkEqual(router.route(utterance: "用量统计接口报错是什么原因", profile: activeProfile, composerEmpty: true).action, .passthrough, "Question MUST passthrough")
    checkEqual(router.route(utterance: "看看用量，今天是不是超标了", profile: activeProfile, composerEmpty: true).action, .passthrough, "Command not accepting args MUST passthrough when spoken with clause")
    checkEqual(router.route(utterance: "/compact", profile: activeProfile, composerEmpty: true).action, .passthrough, "Literal /compact passthrough without double rewrite")

    // 4. GhostTransformState single conditional Tab / Esc / non-swallowing typing dismissal
    let gState = GhostTransformState()
    checkEqual(gState.handleKeyEvent(keyCode: 48, isKeyDown: true, isAutoRepeat: false, hasSystemModifiers: false), .passThrough, "Inactive GhostState passes Tab through")
    gState.activate()
    checkEqual(gState.handleKeyEvent(keyCode: 48, isKeyDown: true, isAutoRepeat: false, hasSystemModifiers: false), .confirmAndConsume, "Active GhostState consumes plain Tab down to confirm")
    checkEqual(gState.handleKeyEvent(keyCode: 48, isKeyDown: false, isAutoRepeat: false, hasSystemModifiers: false), .consumePairedKeyUp, "Paired Tab up consumed cleanly")
    checkEqual(gState.handleKeyEvent(keyCode: 48, isKeyDown: true, isAutoRepeat: false, hasSystemModifiers: false), .passThrough, "Subsequent Tab passes through after confirm")

    gState.activate()
    checkEqual(gState.handleKeyEvent(keyCode: 53, isKeyDown: true, isAutoRepeat: false, hasSystemModifiers: false), .dismissAndConsume, "Active GhostState consumes plain Esc down to dismiss")
    checkEqual(gState.handleKeyEvent(keyCode: 53, isKeyDown: false, isAutoRepeat: false, hasSystemModifiers: false), .consumePairedKeyUp, "Paired Esc up consumed cleanly")

    gState.activate()
    checkEqual(gState.handleKeyEvent(keyCode: 0, isKeyDown: true, isAutoRepeat: false, hasSystemModifiers: false), .dismissAndPassThrough, "Regular typing key dismisses Ghost Pill WITHOUT swallowing keystroke")
    checkEqual(gState.isActive, false, "GhostState deactivated after typing dismissal")

    // 5. PostCommitRewriter.replaceWithAtomicPaste (GUI & Terminal/TUI, ZERO Cmd+Z, clipboard restored, destructive never sends Return)
    let poster = MockKeyPoster()
    let pb = MockPasteboard()
    let verifier = MockTargetVerifier()
    pb.content = "USER_ORIGINAL_CLIPBOARD_2026"
    let t0Clip = pb.saveSnapshot()
    // Simulate WeType mutating clipboard during voice input
    pb.content = "压缩它"
    let atomicRewriter = PostCommitRewriter(keyPoster: poster, pasteboard: pb, targetVerifier: verifier, backspaceDelayMs: 0, postBackspaceSettleMs: 0)
    let guiSnap = makeSnapshot(beforeValue: "", beforeRange: CFRange(location: 0, length: 0))
    let guiDiff = PrefixSuffixDiff.compute(beforeValue: "", beforeRange: CFRange(location: 0, length: 0), afterValue: "压缩它", afterRange: CFRange(location: 3, length: 0))

    let guiRes = atomicRewriter.replaceWithAtomicPaste(
        text: "/compact",
        submitAfter: true,
        isDestructive: false,
        surfaceType: .guiComposer,
        snapshot: guiSnap,
        diff: guiDiff,
        expectedAfterValue: "压缩它",
        initialClipboard: t0Clip
    )
    checkEqual(guiRes.executed, true, "GUI atomic paste executed")
    checkEqual(guiRes.usedCmdZ, false, "GUI atomic paste NEVER uses Cmd+Z")
    checkEqual(guiRes.backspacesSent, 3, "GUI atomic paste sends exact 3 backspaces")
    checkEqual(guiRes.submitted, true, "Safe GUI atomic paste submits Return")
    checkEqual(guiRes.restoredClipboard, true, "GUI atomic paste restores clipboard")
    checkEqual(pb.content, "USER_ORIGINAL_CLIPBOARD_2026", "Clean t=0ms clipboard restored losslessly")
    check(!poster.events.contains(where: { $0.keyCode == VirtualKey.ansiZ }), "ZERO Cmd+Z emitted in GUI path")
    checkEqual(poster.events.filter { $0.keyCode == VirtualKey.deleteKey }.count, 3, "Exact 3 Delete taps emitted")
    checkEqual(poster.events.filter { $0.keyCode == VirtualKey.ansiV && $0.flags.contains(.maskCommand) }.count, 1, "Single atomic Cmd+V emitted")
    checkEqual(poster.events.last?.keyCode, VirtualKey.returnKey, "Return emitted last for safe submit")

    // Destructive fill-only in Terminal/TUI: even if submitAfter=true is passed, isDestructive=true MUST block Return!
    poster.events.removeAll()
    let tuiDiff = PrefixSuffixDiff.compute(beforeValue: "", beforeRange: CFRange(location: 0, length: 0), afterValue: "清空对话", afterRange: CFRange(location: 4, length: 0))
    let tuiRes = atomicRewriter.replaceWithAtomicPaste(
        text: "/clear",
        submitAfter: true,
        isDestructive: true,
        surfaceType: .terminalTUI,
        snapshot: guiSnap,
        diff: tuiDiff,
        expectedAfterValue: "清空对话",
        initialClipboard: nil
    )
    checkEqual(tuiRes.executed, true, "TUI destructive atomic paste executed")
    checkEqual(tuiRes.usedCmdZ, false, "TUI atomic paste NEVER uses Cmd+Z")
    checkEqual(tuiRes.submitted, false, "Destructive TUI atomic paste NEVER submits Return")
    checkEqual(tuiRes.backspacesSent, 4, "TUI destructive sends exact 4 backspaces")
    check(!poster.events.contains(where: { $0.keyCode == VirtualKey.ansiZ }), "ZERO Cmd+Z emitted in TUI path")
    check(!poster.events.contains(where: { $0.keyCode == VirtualKey.returnKey }), "ZERO Return emitted for destructive command")
    checkEqual(pb.content, "USER_ORIGINAL_CLIPBOARD_2026", "Clipboard preserved after TUI fill-only")

    // 6. Static WeType Redline Audit: 0 .flagsChanged registrations in CGEventTap across all new context modules
    let flagsBit: CGEventMask = CGEventMask(1) << CGEventMask(CGEventType.flagsChanged.rawValue)
    checkEqual(SidecarCoordinator.eventTapMask & flagsBit, 0, "SidecarCoordinator.eventTapMask strictly omits .flagsChanged (0x1000)")
    let contextDir = rootDir + "/src/sidecar/context"
    if let files = try? FileManager.default.contentsOfDirectory(atPath: contextDir) {
        for file in files where file.hasSuffix(".swift") {
            let content = (try? String(contentsOfFile: contextDir + "/" + file, encoding: .utf8)) ?? ""
            check(!content.contains("CGEvent.tapCreate"), "\(file) creates ZERO extra CGEventTap")
            check(!content.contains("CGEventType.flagsChanged"), "\(file) contains ZERO CGEventType.flagsChanged references")
        }
    } else {
        check(false, "Could not list src/sidecar/context for static redline audit")
    }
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
        testNeuralModelAndP0_1(modelPath: modelPath, vectorsPath: vectorsPath)
        testPostCommitRewriter()
        testP1_1WeTypeCommitStabilization()
        testP1_2WatchdogAndImmediateStop()
        testConfigAndL1()
        testCoordinatorAndConfigPersistence(modelPath: modelPath)
        testExtendedSystemVoiceIntentsAndPacks()
        testWeTypeCoexistenceAndMouseSideButtonEngine()
        testContextVoiceRouterAndProfileStore(rootDir: rootDir)

        print("==================================================")
        print("SidecarTests finished: \(passedTests) passed, \(failedTests) failed")
        print("==================================================")
        if failedTests > 0 {
            exit(1)
        }
    }
}
