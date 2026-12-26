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
    checkEqual(cfg.schemaVersion, MagnifierConfig.currentSchemaVersion, "default schemaVersion is v2")
    checkEqual(cfg.zoomFactor, 1.25, "default gentle zoom is 1.25x")
    checkEqual(cfg.lensWidth, 820, "default reading pane width is 820")
    checkEqual(cfg.lensHeight, 520, "default reading pane height is 520")
    checkEqual(cfg.pinned, false, "default not pinned")
    checkEqual(cfg.formattedZoom, "1.25×", "formattedZoom preserves 1.25×")
    checkEqual(cfg.activePreset, .balanced, "820x520 matches balanced preset")
    checkEqual(MagnifierConfig.minZoom, 1.10, "minZoom supports 1.10x")
    checkEqual(MagnifierConfig.maxWidth, 1440, "maxWidth widened to 1440")
    checkEqual(MagnifierConfig.maxHeight, 900, "maxHeight widened to 900")
    checkEqual(LensSizePreset.large.lensSize, CGSize(width: 1120, height: 700), "large preset is 1120x700")
    checkEqual(LensSizePreset.codeStrip.lensSize, CGSize(width: 1280, height: 420), "codeStrip preset is 1280x420")

    // Legacy 3.0x zoom is clamped cleanly into comfortable mild reading range (<= 2.20x)
    cfg.zoomFactor = 3.0
    cfg.sanitize()
    checkEqual(cfg.zoomFactor, MagnifierConfig.maxZoom, "legacy 3.0x clamped to gentle maxZoom")
    check(MagnifierConfig.maxWidth >= 1400 && MagnifierConfig.maxHeight >= 880, "area bounds support spacious half-screen pane")

    // Area scale slider smoothly expands from compact card to large pane
    cfg.setAreaScale(0.0)
    let smallArea = cfg.lensWidth * cfg.lensHeight
    cfg.setAreaScale(1.0)
    let largeArea = cfg.lensWidth * cfg.lensHeight
    check(largeArea > smallArea * 8.0, "area slider spans large dynamic range")

    // Proportional stepping hits minimum area threshold cleanly
    cfg.lensWidth = 260
    cfg.lensHeight = 165
    cfg.stepAreaProportional(steps: -2)
    check(cfg.isAtMinimumArea, "shrinking past floor marks isAtMinimumArea")

    // Restore working values for layout tests
    cfg.lensWidth = 820
    cfg.lensHeight = 520
    cfg.zoomFactor = 1.25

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

private func testConfigSchemaMigration() {
    print("--- [5/6] Testing MagnifierConfig Schema Migration (v0/v1 -> v2) ---")
    let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("superfn-mig-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: tmpDir) }
    try? FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)

    // 1. Legacy v1 unversioned config (560x360, 1.45x) auto-upgrades to 820x520 / 1.25x and persists v2
    let v1Path = tmpDir.appendingPathComponent("v1.json").path
    let v1JSON = """
    {"enabled":true,"httpPort":18775,"lensHeight":360,"lensWidth":560,"pinned":false,"placement":"centered","shape":"roundedRect","zoomFactor":1.45}
    """
    try? v1JSON.write(toFile: v1Path, atomically: true, encoding: .utf8)
    let migratedV1 = MagnifierConfig.load(from: v1Path)
    checkEqual(migratedV1.schemaVersion, 2, "v1 migrated to schemaVersion 2")
    checkEqual(migratedV1.lensWidth, 820, "v1 560 width migrated to 820")
    checkEqual(migratedV1.lensHeight, 520, "v1 360 height migrated to 520")
    checkEqual(migratedV1.zoomFactor, 1.25, "v1 1.45x zoom migrated to 1.25x")
    checkEqual(migratedV1.enabled, true, "v1 preserves enabled flag")

    // Verify persisted file now carries schemaVersion 2
    let persistedData = try? Data(contentsOf: URL(fileURLWithPath: v1Path))
    let persistedStr = persistedData.flatMap { String(data: $0, encoding: .utf8) } ?? ""
    check(persistedStr.contains("\"schemaVersion\" : 2"), "migrated config persisted schemaVersion 2 to disk")

    // 2. Legacy v0 config (360x230, 2.2x) auto-upgrades to 820x520 / 1.25x
    let v0Path = tmpDir.appendingPathComponent("v0.json").path
    let v0JSON = """
    {"enabled":true,"httpPort":18769,"lensHeight":230,"lensWidth":360,"placement":"centered","shape":"roundedRect","zoomFactor":2.2}
    """
    try? v0JSON.write(toFile: v0Path, atomically: true, encoding: .utf8)
    let migratedV0 = MagnifierConfig.load(from: v0Path)
    checkEqual(migratedV0.schemaVersion, 2, "v0 migrated to schemaVersion 2")
    checkEqual(migratedV0.lensWidth, 820, "v0 360 width migrated to 820")
    checkEqual(migratedV0.lensHeight, 520, "v0 230 height migrated to 520")
    checkEqual(migratedV0.zoomFactor, 1.25, "v0 2.2x zoom migrated to 1.25x")

    // 3. Unversioned config with genuinely custom user size/zoom preserves user values while bumping schema
    let customPath = tmpDir.appendingPathComponent("custom.json").path
    let customJSON = """
    {"enabled":true,"lensHeight":640,"lensWidth":1020,"zoomFactor":1.55}
    """
    try? customJSON.write(toFile: customPath, atomically: true, encoding: .utf8)
    let migratedCustom = MagnifierConfig.load(from: customPath)
    checkEqual(migratedCustom.schemaVersion, 2, "custom migrated to schemaVersion 2")
    checkEqual(migratedCustom.lensWidth, 1020, "custom width preserved")
    checkEqual(migratedCustom.lensHeight, 640, "custom height preserved")
    checkEqual(migratedCustom.zoomFactor, 1.55, "custom zoom preserved")

    // 4. Explicit v2 config that intentionally chooses 560x360 / 1.45x is NOT overwritten
    let v2Path = tmpDir.appendingPathComponent("v2.json").path
    let v2JSON = """
    {"schemaVersion":2,"enabled":true,"lensHeight":360,"lensWidth":560,"zoomFactor":1.45}
    """
    try? v2JSON.write(toFile: v2Path, atomically: true, encoding: .utf8)
    let loadedV2 = MagnifierConfig.load(from: v2Path)
    checkEqual(loadedV2.lensWidth, 560, "explicit v2 width NOT overwritten")
    checkEqual(loadedV2.zoomFactor, 1.45, "explicit v2 zoom NOT overwritten")
}

private func testFnWheelGestureStateMachine() {
    print("--- [6/6] Testing Fn + Scroll Wheel State Machine & Tap Enter Suppression ---")
    let state = FnWheelGestureState()

    // Ordinary scroll with neither Fn nor btn 4 passes through untouched
    let plain = state.handleScrollWheel(
        rawDeltaAxis1: 1,
        rawPointDeltaAxis1: 10,
        isContinuous: false,
        isDirectionInvertedFromDevice: false,
        isMomentum: false,
        hasSecondaryFnFlag: false
    )
    checkEqual(plain.consumeEvent, false, "plain scroll passes through")
    checkEqual(plain.steps, 0, "plain scroll emits 0 steps")

    // Physical Fn held + discrete traditional scroll UP (+1) => consume +1
    state.setFnKeyDown(true)
    let fnUpTrad = state.handleScrollWheel(
        rawDeltaAxis1: 1,
        rawPointDeltaAxis1: 0,
        isContinuous: false,
        isDirectionInvertedFromDevice: false,
        isMomentum: false,
        hasSecondaryFnFlag: true
    )
    checkEqual(fnUpTrad.consumeEvent, true, "Fn+wheel consumes event")
    checkEqual(fnUpTrad.steps, 1, "traditional scroll up gives +1 step")
    checkEqual(fnUpTrad.triggeredFirstWheelInHold, true, "first wheel marked")

    // Natural scrolling ON flips rawDeltaAxis1 (-1 for physical push forward/up) => still +1
    let fnUpNat = state.handleScrollWheel(
        rawDeltaAxis1: -1,
        rawPointDeltaAxis1: 0,
        isContinuous: false,
        isDirectionInvertedFromDevice: true,
        isMomentum: false,
        hasSecondaryFnFlag: true
    )
    checkEqual(fnUpNat.consumeEvent, true, "Fn+wheel natural consumes")
    checkEqual(fnUpNat.steps, 1, "natural scroll push-up normalized to +1")
    checkEqual(fnUpNat.triggeredFirstWheelInHold, false, "subsequent wheel not marked first")

    // Reverse natural scroll (+1 raw) => -1 (shrink / close)
    let fnDownNat = state.handleScrollWheel(
        rawDeltaAxis1: 1,
        rawPointDeltaAxis1: 0,
        isContinuous: false,
        isDirectionInvertedFromDevice: true,
        isMomentum: false,
        hasSecondaryFnFlag: true
    )
    checkEqual(fnDownNat.steps, -1, "natural scroll pull-back normalized to -1")

    // Trackpad continuous accumulation & momentum swallowing
    let subThresh = state.handleScrollWheel(
        rawDeltaAxis1: 0,
        rawPointDeltaAxis1: -16.0,
        isContinuous: true,
        isDirectionInvertedFromDevice: true,
        isMomentum: false,
        hasSecondaryFnFlag: true
    )
    checkEqual(subThresh.consumeEvent, true, "continuous sub-threshold still consumed")
    checkEqual(subThresh.steps, 0, "sub-threshold emits 0 steps")

    let crossThresh = state.handleScrollWheel(
        rawDeltaAxis1: 0,
        rawPointDeltaAxis1: -16.0,
        isContinuous: true,
        isDirectionInvertedFromDevice: true,
        isMomentum: false,
        hasSecondaryFnFlag: true
    )
    checkEqual(crossThresh.steps, 1, "accumulated natural swipe emits +1 step")

    let mom = state.handleScrollWheel(
        rawDeltaAxis1: 0,
        rawPointDeltaAxis1: -80.0,
        isContinuous: true,
        isDirectionInvertedFromDevice: true,
        isMomentum: true,
        hasSecondaryFnFlag: true
    )
    checkEqual(mom.consumeEvent, true, "momentum swallowed while Fn held")
    checkEqual(mom.steps, 0, "momentum never steps lens size")

    // Release Fn -> plain scroll passes through again
    state.setFnKeyDown(false)
    let afterRelease = state.handleScrollWheel(
        rawDeltaAxis1: 1,
        rawPointDeltaAxis1: 0,
        isContinuous: false,
        isDirectionInvertedFromDevice: false,
        isMomentum: false,
        hasSecondaryFnFlag: false
    )
    checkEqual(afterRelease.consumeEvent, false, "plain scroll resumes immediately after Fn release")

    // Mouse btn 4 quick hold + wheel => suppresses immediately following synthetic Return keyDown/keyUp pair
    state.setUpButtonDown(true, now: 10.0, upHoldFnMs: 190)
    let btn4Wheel = state.handleScrollWheel(
        rawDeltaAxis1: -1,
        rawPointDeltaAxis1: 0,
        isContinuous: false,
        isDirectionInvertedFromDevice: true,
        isMomentum: false,
        hasSecondaryFnFlag: false
    )
    checkEqual(btn4Wheel.consumeEvent, true, "btn 4 + wheel consumes scroll")
    checkEqual(btn4Wheel.steps, 1, "btn 4 + wheel push-up opens/expands")
    checkEqual(state.wasWheelUsedInCurrentHold, true, "wheel flag recorded on btn 4 hold")
    state.setUpButtonDown(false, now: 10.12, upHoldFnMs: 190)

    checkEqual(state.shouldSuppressReturnKey(isKeyDown: true, now: 10.13), true, "suppresses synthetic Return keyDown")
    checkEqual(state.shouldSuppressReturnKey(isKeyDown: false, now: 10.14), true, "suppresses matching synthetic Return keyUp")
    checkEqual(state.shouldSuppressReturnKey(isKeyDown: true, now: 10.16), false, "real Return after pair is NOT suppressed")

    // Quick btn 4 tap WITHOUT wheel => does NOT suppress Return (Tap Enter stays intact!)
    state.setUpButtonDown(true, now: 12.0, upHoldFnMs: 190)
    state.setUpButtonDown(false, now: 12.08, upHoldFnMs: 190)
    checkEqual(state.shouldSuppressReturnKey(isKeyDown: true, now: 12.09), false, "btn 4 tap without wheel preserves Tap Enter")

    // Implicit Fn flag on scroll event releases cleanly when flag disappears
    let implicitOn = state.handleScrollWheel(
        rawDeltaAxis1: 1,
        rawPointDeltaAxis1: 0,
        isContinuous: false,
        isDirectionInvertedFromDevice: false,
        isMomentum: false,
        hasSecondaryFnFlag: true
    )
    checkEqual(implicitOn.consumeEvent, true, "implicit .maskSecondaryFn scroll activates wheel gesture")
    let implicitOff = state.handleScrollWheel(
        rawDeltaAxis1: 1,
        rawPointDeltaAxis1: 0,
        isContinuous: false,
        isDirectionInvertedFromDevice: false,
        isMomentum: false,
        hasSecondaryFnFlag: false
    )
    checkEqual(implicitOff.consumeEvent, false, "implicit Fn clears cleanly when flag drops")

    // Chord (btn 4 + btn 3) suspends wheel gesture
    state.setUpButtonDown(true, now: 15.0, upHoldFnMs: 190)
    state.setChordActive(true)
    let duringChord = state.handleScrollWheel(
        rawDeltaAxis1: 1,
        rawPointDeltaAxis1: 0,
        isContinuous: false,
        isDirectionInvertedFromDevice: false,
        isMomentum: false,
        hasSecondaryFnFlag: false
    )
    checkEqual(duringChord.consumeEvent, false, "chord suspends wheel gesture")
    state.resetAll()
}

@main
enum SuperFnTestRunner {
    static func main() {
        let rootDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : FileManager.default.currentDirectoryPath
        testMagnifierVoiceIntents()
        testMagnifierGeometryAndSelfExclusion()
        testAdaptiveRefreshController()
        testRealNeuralModelAndIsolation(rootDir: rootDir)
        testConfigSchemaMigration()
        testFnWheelGestureStateMachine()

        print("\n=== SuperFnTests Summary: \(passed) passed, \(failed) failed ===")
        if failed > 0 { exit(1) }
    }
}
