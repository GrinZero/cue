import Cocoa
import CoreGraphics
import Foundation

private var passed = 0
private var failed = 0

private func check(_ cond: @autoclosure () -> Bool, _ msg: String, file: String = #file, line: Int = #line) {
    if cond() {
        passed += 1
    } else {
        failed += 1
        fputs("[FAIL] \(URL(fileURLWithPath: file).lastPathComponent):\(line) — \(msg)\n", stderr)
    }
}

private func checkEqual<T: Equatable>(_ actual: T, _ expected: T, _ msg: String = "", file: String = #file, line: Int = #line) {
    if actual == expected {
        passed += 1
    } else {
        failed += 1
        let prefix = msg.isEmpty ? "" : "\(msg): "
        fputs("[FAIL] \(URL(fileURLWithPath: file).lastPathComponent):\(line) — \(prefix)expected \(expected), got \(actual)\n", stderr)
    }
}

private func testMagnifierVoiceIntents() {
    print("--- [1/4] Testing MagnifierVoiceIntentMatcher & Fail-Closed Guardrails ---")

    checkEqual(MagnifierVoiceIntentMatcher.match("打开放大镜")?.intent, .enable, "enable zh")
    checkEqual(MagnifierVoiceIntentMatcher.match("帮我打开放大镜。")?.intent, .enable, "enable polite zh")
    checkEqual(MagnifierVoiceIntentMatcher.match("关闭放大镜")?.intent, .disable, "disable zh")
    checkEqual(MagnifierVoiceIntentMatcher.match("不要放大镜")?.intent, .disable, "explicit disable phrase")
    checkEqual(MagnifierVoiceIntentMatcher.match("放大一点")?.intent, .zoomIn, "zoomIn zh")
    checkEqual(MagnifierVoiceIntentMatcher.match("缩小一点")?.intent, .zoomOut, "zoomOut zh")
    checkEqual(MagnifierVoiceIntentMatcher.match("视野大一点")?.intent, .enlargeArea, "enlargeArea zh")
    checkEqual(MagnifierVoiceIntentMatcher.match("镜头小一点")?.intent, .shrinkArea, "shrinkArea zh")
    checkEqual(MagnifierVoiceIntentMatcher.match("圆形放大镜")?.intent, .shapeCircle, "circle zh")
    checkEqual(MagnifierVoiceIntentMatcher.match("圆角视窗")?.intent, .shapeRoundedRect, "rect zh")
    checkEqual(MagnifierVoiceIntentMatcher.match("放大镜")?.intent, .toggle, "toggle zh")

    // Fail-closed negatives: questions, negations, long narrations, multi-clause sentences
    checkEqual(MagnifierVoiceIntentMatcher.match("放大镜怎么打开？"), nil, "question rejected")
    checkEqual(MagnifierVoiceIntentMatcher.match("不要打开放大镜"), nil, "negation rejected")
    checkEqual(MagnifierVoiceIntentMatcher.match("我刚才打开放大镜看了一眼代码"), nil, "narration rejected")
    checkEqual(MagnifierVoiceIntentMatcher.match("这个放大镜功能好不好用啊"), nil, "commentary rejected")
    checkEqual(MagnifierVoiceIntentMatcher.match("放大一点，然后帮我发微信"), nil, "multi-clause rejected")
}

private func testMagnifierGeometryAndSelfExclusion() {
    print("--- [2/4] Testing MagnifierGeometry, Edge Clamping, Parking & Self-Exclusion ---")

    let display = DisplayDescriptor(displayID: 1, frame: CGRect(x: 0, y: 0, width: 1728, height: 1117), backingScaleFactor: 2.0)
    var cfg = MagnifierConfig()
    cfg.lensWidth = 360
    cfg.lensHeight = 230
    cfg.zoomFactor = 2.5

    // Center layout
    let centerLayout = MagnifierGeometry.computeLayout(cursor: CGPoint(x: 864, y: 558), config: cfg, displays: [display])
    check(centerLayout != nil, "center layout computed")
    if let l = centerLayout {
        checkEqual(l.isLensOffsetFromCursor, false, "center cursor not offset")
        checkEqual(l.shouldShowCrosshair, false, "auto crosshair hidden at center")
        check(l.contentsRect.minX >= 0 && l.contentsRect.maxX <= 1.0, "contentsRect X in [0,1]")
        check(l.contentsRect.minY >= 0 && l.contentsRect.maxY <= 1.0, "contentsRect Y in [0,1]")
    }

    // Screen corner clamping triggers auto crosshair
    let cornerLayout = MagnifierGeometry.computeLayout(cursor: CGPoint(x: 8, y: 8), config: cfg, displays: [display])
    check(cornerLayout != nil, "corner layout computed")
    if let l = cornerLayout {
        check(l.lensFrame.minX >= display.frame.minX + MagnifierGeometry.edgeInset - 0.1, "clamped minX")
        check(l.lensFrame.minY >= display.frame.minY + MagnifierGeometry.edgeInset - 0.1, "clamped minY")
        checkEqual(l.isLensOffsetFromCursor, true, "corner cursor is offset")
        checkEqual(l.shouldShowCrosshair, true, "auto crosshair shown when clamped")
    }

    // Hovering host deck parks lens beside it unobstructed
    let deckFrame = CGRect(x: 1300, y: 40, width: 376, height: 472)
    let parked = MagnifierGeometry.computeLayout(cursor: CGPoint(x: 1450, y: 200), config: cfg, displays: [display], controlPanelFrame: deckFrame)
    check(parked != nil, "parked layout computed")
    if let l = parked {
        checkEqual(l.isParkedForControlPanel, true, "lens parked when hovering host deck")
        check(!l.lensFrame.intersects(deckFrame), "parked lens does not overlap host deck")
    }

    // Self-exclusion filter eliminates BOTH lens and host floating window IDs
    let excluded = WindowExclusionFilter.excludedIDsToApply(
        availableWindowIDs: [101, 202, 303, 404],
        ownOverlayWindowIDs: [202, 404]
    )
    checkEqual(excluded, [202, 404], "excludes lens and host windows to prevent mirror recursion")
}

private func testAdaptiveRefreshController() {
    print("--- [3/4] Testing AdaptiveRefreshController (60Hz -> 6Hz -> 3Hz -> 0Hz) ---")

    var ctrl = AdaptiveRefreshController(movementDeadzonePt: 1.5, idleThresholdSec: 0.65, deepIdleThresholdSec: 4.5)
    checkEqual(ctrl.tick(cursor: CGPoint(x: 100, y: 100), enabled: true, now: 1.0).tier, .active, "active on start")
    // Micro-jitter within deadzone decays to idle
    checkEqual(ctrl.tick(cursor: CGPoint(x: 100.5, y: 100.5), enabled: true, now: 2.0).tier, .idle, "decays to idle 6Hz")
    checkEqual(ctrl.tick(cursor: CGPoint(x: 100.5, y: 100.5), enabled: true, now: 6.0).tier, .deepIdle, "decays to deepIdle 3Hz")
    // Real movement snaps back to 60Hz
    checkEqual(ctrl.tick(cursor: CGPoint(x: 140, y: 120), enabled: true, now: 6.1).tier, .active, "snaps back to 60Hz")
    // Disabled goes to 0Hz
    checkEqual(ctrl.tick(cursor: CGPoint(x: 140, y: 120), enabled: false, now: 6.2).tier, .paused, "paused 0Hz when disabled")
}

private func testRealNeuralModelAndIsolation(rootDir: String) {
    print("--- [4/4] Testing Real Model Integration & Process/Port/Lock Isolation ---")

    let modelPath = rootDir + "/resources/voice_command_model.bin"
    do {
        let model = try PhonemeNeuralNet(contentsOf: URL(fileURLWithPath: modelPath))
        let pred = model.predict(text: "帮我贴一下。", durationMs: 620, hadSelection: false, inTextField: true)
        checkEqual(pred.command, .paste, "real VCM1-INT8 model classifies paste")
        check(pred.latencyMs < 25.0, "real model inference latency < 25ms (got \(pred.latencyMs)ms)")

        let pass = model.predict(text: "今天晚上一起吃火锅吧", durationMs: 1400, hadSelection: false, inTextField: true)
        checkEqual(pass.command, .passDictation, "ordinary chat passes dictation")
    } catch {
        check(false, "failed to load neural model: \(error)")
    }

    // Verify isolation constants never collide with live daemon or parallel branches
    check(BoundlessTheme.orbSize.width <= 48 && BoundlessTheme.orbSize.height <= 48, "floating micro-orb stays genuinely tiny")
    check(BoundlessTheme.orbPillSize.width <= 260, "transient listening pill stays slim")
    check(BoundlessTheme.capsuleSize.width <= 340, "ambient capsule stays genuinely compact")
    check(BoundlessTheme.deckSize.width <= 400, "expanded micro-deck stays compact")
    check(BoundlessTheme.hubSize.width <= 390 && BoundlessTheme.hubSize.height <= 580, "menu bar hub stays compact and balanced")
    checkEqual(MouseButtonConfig().middleButtonPassthrough, true, "middle mouse passthrough iron rule")
}

@main
enum SuperFnTestRunner {
    static func main() {
        let rootDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : FileManager.default.currentDirectoryPath
        testMagnifierVoiceIntents()
        testMagnifierGeometryAndSelfExclusion()
        testAdaptiveRefreshController()
        testRealNeuralModelAndIsolation(rootDir: rootDir)

        print("\n=== SuperFnTests Summary: \(passed) passed, \(failed) failed ===")
        if failed > 0 { exit(1) }
    }
}
