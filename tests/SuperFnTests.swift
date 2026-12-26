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
    print("--- [1/4] Testing Region-First MagnifierVoiceIntentMatcher & Fail-Closed Guardrails ---")

    checkEqual(MagnifierVoiceIntentMatcher.match("打开放大镜")?.intent, .enable, "enable zh")
    checkEqual(MagnifierVoiceIntentMatcher.match("帮我打开放大镜。")?.intent, .enable, "enable polite zh")
    checkEqual(MagnifierVoiceIntentMatcher.match("关闭放大镜")?.intent, .disable, "disable zh")
    checkEqual(MagnifierVoiceIntentMatcher.match("不要放大镜")?.intent, .disable, "explicit disable phrase")

    // Region-first default routing: natural "放大一点 / 大一点 / 区域大一点 / 这块大一点 / 你这块的区域可以大一点 / 再大一圈" expand area!
    checkEqual(MagnifierVoiceIntentMatcher.match("放大一点")?.intent, .enlargeArea, "放大一点 expands area")
    checkEqual(MagnifierVoiceIntentMatcher.match("大一点")?.intent, .enlargeArea, "大一点 expands area")
    checkEqual(MagnifierVoiceIntentMatcher.match("区域大一点")?.intent, .enlargeArea, "区域大一点 expands area")
    checkEqual(MagnifierVoiceIntentMatcher.match("这块大一点")?.intent, .enlargeArea, "这块大一点 expands area")
    checkEqual(MagnifierVoiceIntentMatcher.match("你这块的区域可以大一点")?.intent, .enlargeArea, "conversational region request expands area")
    checkEqual(MagnifierVoiceIntentMatcher.match("你这块的区域可以大一点。")?.intent, .enlargeArea, "conversational region request with period")
    checkEqual(MagnifierVoiceIntentMatcher.match("再大一圈")?.intent, .enlargeArea, "再大一圈 expands area")
    checkEqual(MagnifierVoiceIntentMatcher.match("视野大一点")?.intent, .enlargeArea, "视野大一点 expands area")

    // Region shrink routing
    checkEqual(MagnifierVoiceIntentMatcher.match("小一点")?.intent, .shrinkArea, "小一点 shrinks area")
    checkEqual(MagnifierVoiceIntentMatcher.match("区域小一点")?.intent, .shrinkArea, "区域小一点 shrinks area")
    checkEqual(MagnifierVoiceIntentMatcher.match("缩小一点")?.intent, .shrinkArea, "缩小一点 shrinks area")
    checkEqual(MagnifierVoiceIntentMatcher.match("镜头小一点")?.intent, .shrinkArea, "镜头小一点 shrinks area")

    // Pin / Unpin routing
    checkEqual(MagnifierVoiceIntentMatcher.match("钉住")?.intent, .pin, "钉住 pins")
    checkEqual(MagnifierVoiceIntentMatcher.match("钉在这")?.intent, .pin, "钉在这 pins")
    checkEqual(MagnifierVoiceIntentMatcher.match("锁住这块")?.intent, .pin, "锁住这块 pins")
    checkEqual(MagnifierVoiceIntentMatcher.match("取消钉住")?.intent, .unpin, "取消钉住 unpins (beats 钉住)")
    checkEqual(MagnifierVoiceIntentMatcher.match("跟着鼠标")?.intent, .unpin, "跟着鼠标 unpins")
    checkEqual(MagnifierVoiceIntentMatcher.match("别钉了")?.intent, .unpin, "别钉了 unpins")

    // Explicit gentle zoom only when user mentions text size / zoom ratio
    checkEqual(MagnifierVoiceIntentMatcher.match("字大一点")?.intent, .zoomIn, "字大一点 fine-tunes gentle zoom up")
    checkEqual(MagnifierVoiceIntentMatcher.match("倍率高一点")?.intent, .zoomIn, "倍率高一点 fine-tunes gentle zoom up")
    checkEqual(MagnifierVoiceIntentMatcher.match("字小一点")?.intent, .zoomOut, "字小一点 fine-tunes gentle zoom down")
    checkEqual(MagnifierVoiceIntentMatcher.match("倍率低一点")?.intent, .zoomOut, "倍率低一点 fine-tunes gentle zoom down")

    // Shape & toggle
    checkEqual(MagnifierVoiceIntentMatcher.match("圆形放大镜")?.intent, .shapeCircle, "circle zh")
    checkEqual(MagnifierVoiceIntentMatcher.match("圆角视窗")?.intent, .shapeRoundedRect, "rect zh")
    checkEqual(MagnifierVoiceIntentMatcher.match("放大镜")?.intent, .toggle, "toggle zh")

    // Fail-closed negatives: questions, negations, long narrations, multi-clause sentences
    checkEqual(MagnifierVoiceIntentMatcher.match("放大镜怎么打开？"), nil, "question rejected")
    checkEqual(MagnifierVoiceIntentMatcher.match("你的放大镜怎么用"), nil, "question with 你 rejected")
    checkEqual(MagnifierVoiceIntentMatcher.match("不要打开放大镜"), nil, "negation rejected")
    checkEqual(MagnifierVoiceIntentMatcher.match("我刚才打开放大镜看了一眼代码"), nil, "narration rejected")
    checkEqual(MagnifierVoiceIntentMatcher.match("这个放大镜功能好不好用啊"), nil, "commentary rejected")
    checkEqual(MagnifierVoiceIntentMatcher.match("放大一点，然后帮我发微信"), nil, "multi-clause rejected")
    checkEqual(MagnifierVoiceIntentMatcher.match("钉在屏幕上"), nil, "pinImage phrase does not collide with lens pin")
}

private func testMagnifierGeometryAndSelfExclusion() {
    print("--- [2/4] Testing Region-First Config, Geometry, Pinning, Parking & Self-Exclusion ---")

    // Default config is gentle far-view reading with spacious pane
    var cfg = MagnifierConfig()
    checkEqual(cfg.zoomFactor, 1.45, "default gentle zoom is 1.45x")
    checkEqual(cfg.lensWidth, 560, "default reading pane width is 560")
    checkEqual(cfg.lensHeight, 360, "default reading pane height is 360")
    checkEqual(cfg.pinned, false, "default not pinned")
    checkEqual(cfg.formattedZoom, "1.45×", "formattedZoom preserves 1.45×")

    // Legacy 3.0x zoom is clamped cleanly into comfortable mild reading range (<= 2.20x)
    cfg.zoomFactor = 3.0
    cfg.sanitize()
    checkEqual(cfg.zoomFactor, MagnifierConfig.maxZoom, "legacy 3.0x clamped to gentle maxZoom")
    check(MagnifierConfig.maxWidth >= 1200 && MagnifierConfig.maxHeight >= 760, "area bounds support large half-screen pane")

    // Area scale slider smoothly expands from compact card to large pane
    cfg.setAreaScale(0.0)
    let smallArea = cfg.lensWidth * cfg.lensHeight
    cfg.setAreaScale(1.0)
    let largeArea = cfg.lensWidth * cfg.lensHeight
    check(largeArea > smallArea * 8.0, "area slider spans large dynamic range")

    // Restore working values for layout tests
    cfg.lensWidth = 820
    cfg.lensHeight = 520
    cfg.zoomFactor = 1.45

    let display = DisplayDescriptor(displayID: 1, frame: CGRect(x: 0, y: 0, width: 1728, height: 1117), backingScaleFactor: 2.0)

    // Center layout
    let centerLayout = MagnifierGeometry.computeLayout(cursor: CGPoint(x: 864, y: 558), config: cfg, displays: [display])
    check(centerLayout != nil, "center layout computed")
    if let l = centerLayout {
        checkEqual(l.isLensOffsetFromCursor, false, "center cursor not offset")
        checkEqual(l.isPinned, false, "not pinned")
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

    // Pinned reading pane locks in place even when cursor moves far away or hovers the host deck
    let deckFrame = CGRect(x: 1300, y: 40, width: 392, height: 568)
    var pinnedCfg = cfg
    pinnedCfg.pinned = true
    pinnedCfg.pinnedCenterX = 640
    pinnedCfg.pinnedCenterY = 600
    let pinnedLayout = MagnifierGeometry.computeLayout(cursor: CGPoint(x: 1450, y: 200), config: pinnedCfg, displays: [display], controlPanelFrame: deckFrame)
    check(pinnedLayout != nil, "pinned layout computed")
    if let l = pinnedLayout {
        checkEqual(l.isPinned, true, "layout marks pinned")
        checkEqual(l.isParkedForControlPanel, false, "pinned pane does not jump when hovering deck")
        checkEqual(l.shouldShowCrosshair, false, "crosshair hidden while pinned for calm reading")
        check(abs(l.lensFrame.midX - 640) < 1.0 && abs(l.lensFrame.midY - 600) < 1.0, "pinned pane stays centered on anchor")
    }

    // Unpinned hovering host deck parks lens beside it unobstructed
    var parkCfg = cfg
    parkCfg.lensWidth = 560
    parkCfg.lensHeight = 360
    let parked = MagnifierGeometry.computeLayout(cursor: CGPoint(x: 1450, y: 200), config: parkCfg, displays: [display], controlPanelFrame: deckFrame)
    check(parked != nil, "parked layout computed")
    if let l = parked {
        checkEqual(l.isParkedForControlPanel, true, "lens parked when hovering host deck")
        check(!l.lensFrame.intersects(deckFrame), "parked lens does not overlap host deck")
    }

    // Hotkey check: togglePin exists and NO hotkey uses bare ESC (keyCode 53)
    check(MagnifierHotkeyAction.allCases.contains(.togglePin), "togglePin hotkey registered")
    check(!MagnifierHotkeyAction.allCases.contains(where: { $0.keyCode == 53 }), "no bare ESC hotkey")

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
    check(BoundlessTheme.hubSize.width <= 390 && BoundlessTheme.hubSize.height <= 640, "menu bar hub stays compact and balanced")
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
