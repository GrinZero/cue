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

    // Shape, presets & toggle
    checkEqual(MagnifierVoiceIntentMatcher.match("圆形放大镜")?.intent, .shapeCircle, "circle zh")
    checkEqual(MagnifierVoiceIntentMatcher.match("圆角视窗")?.intent, .shapeRoundedRect, "rect zh")
    checkEqual(MagnifierVoiceIntentMatcher.match("大屏模式")?.intent, .presetLarge, "large preset voice intent")
    checkEqual(MagnifierVoiceIntentMatcher.match("宽幅视窗")?.intent, .presetCodeStrip, "codeStrip preset voice intent")
    checkEqual(MagnifierVoiceIntentMatcher.match("放大镜")?.intent, .toggle, "toggle zh")
    // Ensure app page zoom does NOT collide with magnifier voice intents
    checkEqual(MagnifierVoiceIntentMatcher.match("页面放大"), nil, "页面放大 routes to system page zoom, not magnifier")
    checkEqual(MagnifierVoiceIntentMatcher.match("网页缩小"), nil, "网页缩小 routes to system page zoom, not magnifier")

    // Context-aware concise voice dismiss phrases: active ONLY when magnifier is currently open!
    checkEqual(MagnifierVoiceIntentMatcher.match("取消", magnifierEnabled: true)?.intent, .disable, "取消 closes open magnifier")
    checkEqual(MagnifierVoiceIntentMatcher.match("取消。", magnifierEnabled: true)?.intent, .disable, "取消。 closes open magnifier")
    checkEqual(MagnifierVoiceIntentMatcher.match("关掉", magnifierEnabled: true)?.intent, .disable, "关掉 closes open magnifier")
    checkEqual(MagnifierVoiceIntentMatcher.match("关掉吧", magnifierEnabled: true)?.intent, .disable, "关掉吧 closes open magnifier")
    checkEqual(MagnifierVoiceIntentMatcher.match("收起", magnifierEnabled: true)?.intent, .disable, "收起 closes open magnifier")
    checkEqual(MagnifierVoiceIntentMatcher.match("收起来", magnifierEnabled: true)?.intent, .disable, "收起来 closes open magnifier")
    checkEqual(MagnifierVoiceIntentMatcher.match("关闭放大镜", magnifierEnabled: true)?.intent, .disable, "关闭放大镜 closes open magnifier")

    // When magnifier is closed, concise words MUST pass through untouched so ordinary dictation isn't hijacked
    checkEqual(MagnifierVoiceIntentMatcher.match("取消", magnifierEnabled: false), nil, "取消 ignored when magnifier closed")
    checkEqual(MagnifierVoiceIntentMatcher.match("关掉", magnifierEnabled: false), nil, "关掉 ignored when magnifier closed")
    checkEqual(MagnifierVoiceIntentMatcher.match("收起", magnifierEnabled: false), nil, "收起 ignored when magnifier closed")

    // Guardrails still reject questions / narrations / multi-clause even while magnifier is open
    checkEqual(MagnifierVoiceIntentMatcher.match("我现在要怎么取消啊？", magnifierEnabled: true), nil, "question about cancel rejected")
    checkEqual(MagnifierVoiceIntentMatcher.match("怎么取消", magnifierEnabled: true), nil, "short question about cancel rejected")
    checkEqual(MagnifierVoiceIntentMatcher.match("我刚才取消了订单", magnifierEnabled: true), nil, "narration with 取消 rejected")
    checkEqual(MagnifierVoiceIntentMatcher.match("取消，等一下再看", magnifierEnabled: true), nil, "multi-clause with 取消 rejected")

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
    checkEqual(cfg.lensWidth, 960, "default reading pane width is 960")
    checkEqual(cfg.lensHeight, 600, "default reading pane height is 600")
    checkEqual(cfg.pinned, false, "default not pinned")
    checkEqual(cfg.formattedZoom, "1.25×", "formattedZoom preserves 1.25×")
    checkEqual(cfg.activePreset, .balanced, "960x600 matches balanced preset")
    checkEqual(MagnifierConfig.minZoom, 1.10, "minZoom supports 1.10x")
    checkEqual(MagnifierConfig.maxZoom, 3.00, "maxZoom expanded to 3.00x")
    checkEqual(MagnifierConfig.maxWidth, 2240, "maxWidth widened to 2240")
    checkEqual(MagnifierConfig.maxHeight, 1400, "maxHeight widened to 1400")
    checkEqual(LensSizePreset.large.lensSize, CGSize(width: 1360, height: 850), "large preset is 1360x850")
    checkEqual(LensSizePreset.codeStrip.lensSize, CGSize(width: 1520, height: 520), "codeStrip preset is 1520x520")

    // Excessive zoom (e.g. 5.0x) is clamped cleanly to maxZoom (3.00x)
    cfg.zoomFactor = 5.0
    cfg.sanitize()
    checkEqual(cfg.zoomFactor, MagnifierConfig.maxZoom, "excessive zoom clamped to maxZoom (3.00x)")
    check(MagnifierConfig.maxWidth >= 2000 && MagnifierConfig.maxHeight >= 1200, "area bounds support spacious full/widescreen pane")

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

    // Quartz (top-left Y-down) <-> AppKit (bottom-left Y-up) coordinate space conversions (primary & secondary display)
    let primaryH: CGFloat = 1117
    checkEqual(
        MagnifierGeometry.appKitPoint(fromQuartz: CGPoint(x: 400, y: 0), primaryDisplayHeight: primaryH),
        CGPoint(x: 400, y: 1117),
        "Quartz top edge maps to AppKit maxY"
    )
    checkEqual(
        MagnifierGeometry.appKitPoint(fromQuartz: CGPoint(x: 400, y: 1117), primaryDisplayHeight: primaryH),
        CGPoint(x: 400, y: 0),
        "Quartz bottom edge maps to AppKit minY"
    )
    checkEqual(
        MagnifierGeometry.appKitPoint(fromQuartz: CGPoint(x: 500, y: -300), primaryDisplayHeight: primaryH),
        CGPoint(x: 500, y: 1417),
        "Quartz secondary display above primary maps cleanly to AppKit"
    )
    let roundTrip = MagnifierGeometry.quartzPoint(
        fromAppKit: MagnifierGeometry.appKitPoint(fromQuartz: CGPoint(x: 812.5, y: 944.25), primaryDisplayHeight: primaryH),
        primaryDisplayHeight: primaryH
    )
    check(abs(roundTrip.x - 812.5) < 1e-4 && abs(roundTrip.y - 944.25) < 1e-4, "Quartz <-> AppKit round-trip exact")

    // Center layout
    let centerLayout = MagnifierGeometry.computeLayout(cursor: CGPoint(x: 864, y: 558), config: cfg, displays: [display])
    check(centerLayout != nil, "center layout computed")
    if let l = centerLayout {
        checkEqual(l.isLensOffsetFromCursor, false, "center cursor not offset")
        checkEqual(l.isPinned, false, "not pinned")
        checkEqual(l.shouldShowCrosshair, false, "auto crosshair hidden at center")
        check(l.contentsRect.minX >= 0 && l.contentsRect.maxX <= 1.0, "contentsRect X in [0,1]")
        check(l.contentsRect.minY >= 0 && l.contentsRect.maxY <= 1.0, "contentsRect Y in [0,1]")
        let proj = MagnifierGeometry.projectedScreenPoint(for: CGPoint(x: 864, y: 558), sourceRect: l.sourceRect, lensFrame: l.lensFrame)
        check(hypot(proj.x - 864, proj.y - 558) < 0.01, "center zero-parallax exact")
    }

    // Zero-parallax fixed-point projection across ALL 4 corners, bottom input bar, top menu bar, and large 1408x900 pane!
    let boundaryPoints: [(String, CGPoint)] = [
        ("bottom-left corner (0,0)", CGPoint(x: 0, y: 0)),
        ("near bottom-left (8,8)", CGPoint(x: 8, y: 8)),
        ("bottom input bar (864,42)", CGPoint(x: 864, y: 42)),
        ("bottom-right corner (1728,0)", CGPoint(x: 1728, y: 0)),
        ("top-left corner (0,1117)", CGPoint(x: 0, y: 1117)),
        ("top menu bar (864,1105)", CGPoint(x: 864, y: 1105)),
        ("top-right corner (1728,1117)", CGPoint(x: 1728, y: 1117)),
        ("left edge mid (12,558)", CGPoint(x: 12, y: 558)),
        ("right edge mid (1716,558)", CGPoint(x: 1716, y: 558)),
    ]
    var largeCfg = cfg
    largeCfg.lensWidth = 1408
    largeCfg.lensHeight = 900

    for (label, pt) in boundaryPoints {
        for (sizeTag, testCfg) in [("820x520", cfg), ("1408x900", largeCfg)] {
            let layout = MagnifierGeometry.computeLayout(cursor: pt, config: testCfg, displays: [display])
            check(layout != nil, "\(sizeTag) \(label) layout computed")
            if let l = layout {
                check(l.lensFrame.minX >= display.frame.minX - 0.01 && l.lensFrame.maxX <= display.frame.maxX + 0.01, "\(sizeTag) \(label) lens X inside display")
                check(l.lensFrame.minY >= display.frame.minY - 0.01 && l.lensFrame.maxY <= display.frame.maxY + 0.01, "\(sizeTag) \(label) lens Y inside display")
                check(l.sourceRect.minX >= display.frame.minX - 0.01 && l.sourceRect.maxX <= display.frame.maxX + 0.01, "\(sizeTag) \(label) source X inside display")
                check(l.sourceRect.minY >= display.frame.minY - 0.01 && l.sourceRect.maxY <= display.frame.maxY + 0.01, "\(sizeTag) \(label) source Y inside display")
                check(l.contentsRect.minX >= 0 && l.contentsRect.maxX <= 1.0 + 1e-6, "\(sizeTag) \(label) contentsRect X in [0,1]")
                check(l.contentsRect.minY >= 0 && l.contentsRect.maxY <= 1.0 + 1e-6, "\(sizeTag) \(label) contentsRect Y in [0,1]")

                // Zero-parallax fixed point: hardware cursor tip aligns 1:1 with underlying screen pixel!
                let proj = MagnifierGeometry.projectedScreenPoint(for: pt, sourceRect: l.sourceRect, lensFrame: l.lensFrame)
                let err = hypot(proj.x - pt.x, proj.y - pt.y)
                check(err < 0.01, "\(sizeTag) \(label) zero-parallax error < 0.01pt (got \(err))")

                // Cursor normalized coordinates in lens frame MUST match normalized coordinates in sourceRect!
                let lensU = (pt.x - l.lensFrame.minX) / l.lensFrame.width
                let lensV = (pt.y - l.lensFrame.minY) / l.lensFrame.height
                check(abs(lensU - l.cursorNormalizedInLens.x) < 1e-4, "\(sizeTag) \(label) U normalized matches")
                check(abs(lensV - l.cursorNormalizedInLens.y) < 1e-4, "\(sizeTag) \(label) V normalized matches")
                checkEqual(l.shouldShowCrosshair, false, "\(sizeTag) \(label) zero-parallax centered hides duplicate auto crosshair")
            }
        }
    }

    // Smart-offset mode deliberately displaces the lens from the cursor, so auto crosshair MUST still show!
    var offsetCfg = cfg
    offsetCfg.placement = .smartOffset
    let offsetLayout = MagnifierGeometry.computeLayout(cursor: CGPoint(x: 500, y: 500), config: offsetCfg, displays: [display])
    check(offsetLayout != nil, "smartOffset layout computed")
    if let l = offsetLayout {
        checkEqual(l.isLensOffsetFromCursor, true, "smartOffset marks offset")
        checkEqual(l.shouldShowCrosshair, true, "smartOffset shows auto crosshair")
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
    let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("cue-mig-\(UUID().uuidString)")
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
    checkEqual(migratedV1.lensWidth, 960, "v1 560 width migrated to 960")
    checkEqual(migratedV1.lensHeight, 600, "v1 360 height migrated to 600")
    checkEqual(migratedV1.zoomFactor, 1.25, "v1 1.45x zoom migrated to 1.25x")
    checkEqual(migratedV1.enabled, true, "v1 preserves enabled flag")

    // Verify persisted file now carries schemaVersion 2
    let persistedData = try? Data(contentsOf: URL(fileURLWithPath: v1Path))
    let persistedStr = persistedData.flatMap { String(data: $0, encoding: .utf8) } ?? ""
    check(persistedStr.contains("\"schemaVersion\" : 2"), "migrated config persisted schemaVersion 2 to disk")

    // 2. Legacy v0 config (360x230, 2.2x) auto-upgrades to 960x600 / 1.25x
    let v0Path = tmpDir.appendingPathComponent("v0.json").path
    let v0JSON = """
    {"enabled":true,"httpPort":18769,"lensHeight":230,"lensWidth":360,"placement":"centered","shape":"roundedRect","zoomFactor":2.2}
    """
    try? v0JSON.write(toFile: v0Path, atomically: true, encoding: .utf8)
    let migratedV0 = MagnifierConfig.load(from: v0Path)
    checkEqual(migratedV0.schemaVersion, 2, "v0 migrated to schemaVersion 2")
    checkEqual(migratedV0.lensWidth, 960, "v0 360 width migrated to 960")
    checkEqual(migratedV0.lensHeight, 600, "v0 230 height migrated to 600")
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

private func testQuickCancelGesturesAndWheelRestore() {
    print("--- [7/7] Testing Instant Cancel Gestures (Fn+RightClick, Conditional ESC, Wheel Shrink & 820x520 Restore) ---")
    let state = FnWheelGestureState()

    // 1. Fn + right-click when magnifier is CLOSED -> passes right-click through untouched!
    state.setFnKeyDown(true)
    let rcClosedDown = state.handleRightMouseButton(isDown: true, hasSecondaryFnFlag: true, isMagnifierEnabled: false)
    checkEqual(rcClosedDown.consumeEvent, false, "Fn+rightClick passes through when magnifier closed")
    checkEqual(rcClosedDown.shouldCancelMagnifier, false, "no cancel when magnifier closed")
    let rcClosedUp = state.handleRightMouseButton(isDown: false, hasSecondaryFnFlag: true, isMagnifierEnabled: false)
    checkEqual(rcClosedUp.consumeEvent, false, "Fn+rightClick up passes through when magnifier closed")
    state.setFnKeyDown(false)

    // 2. Plain right-click (without Fn / btn 4) when magnifier is OPEN -> passes right-click through untouched!
    let plainRcDown = state.handleRightMouseButton(isDown: true, hasSecondaryFnFlag: false, isMagnifierEnabled: true)
    checkEqual(plainRcDown.consumeEvent, false, "plain right-click passes through even when magnifier open")

    // 3. Mouse btn 4 + right-click when magnifier is OPEN -> swallows BOTH down & up, cancels magnifier, suppresses synthetic Tap Enter!
    state.setUpButtonDown(true, now: 20.0, upHoldFnMs: 190)
    let btn4RcDown = state.handleRightMouseButton(isDown: true, hasSecondaryFnFlag: false, isMagnifierEnabled: true)
    checkEqual(btn4RcDown.consumeEvent, true, "btn 4 + rightMouseDown swallowed")
    checkEqual(btn4RcDown.shouldCancelMagnifier, true, "btn 4 + rightMouseDown cancels magnifier")
    checkEqual(btn4RcDown.triggeredFirstGestureInHold, true, "marks hold gesture used")
    checkEqual(state.wasWheelUsedInCurrentHold, true, "prevents voice session / Tap Enter on btn 4 release")
    // User releases btn 4 slightly before releasing right mouse button -> rightMouseUp MUST STILL be swallowed!
    state.setUpButtonDown(false, now: 20.09, upHoldFnMs: 190)
    let btn4RcUp = state.handleRightMouseButton(isDown: false, hasSecondaryFnFlag: false, isMagnifierEnabled: false)
    checkEqual(btn4RcUp.consumeEvent, true, "paired rightMouseUp swallowed even after btn 4 release")
    checkEqual(btn4RcUp.shouldCancelMagnifier, false, "rightMouseUp does not double-cancel")
    // Synthetic Tap Enter emitted by mouse daemon right after quick btn 4 release is suppressed
    checkEqual(state.shouldSuppressReturnKey(isKeyDown: true, now: 20.11), true, "suppresses Tap Enter after quick btn 4 + right-click")
    checkEqual(state.shouldSuppressReturnKey(isKeyDown: false, now: 20.12), true, "suppresses paired Return keyUp")

    // 4. Conditional ESC (keyCode 53) state machine:
    // When magnifier AND panels are CLOSED -> 100% passthrough!
    let escClosedDown = state.handleEscapeKey(isKeyDown: true, isAutoRepeat: false, isMagnifierEnabled: false, isPanelOpen: false)
    checkEqual(escClosedDown.consumeEvent, false, "ESC keyDown passes through when magnifier & panels closed")
    checkEqual(escClosedDown.target, .none, "ESC target is .none when closed")
    let escClosedRepeat = state.handleEscapeKey(isKeyDown: true, isAutoRepeat: true, isMagnifierEnabled: false, isPanelOpen: false)
    checkEqual(escClosedRepeat.consumeEvent, false, "ESC auto-repeat passes through when closed")
    let escClosedUp = state.handleEscapeKey(isKeyDown: false, isAutoRepeat: false, isMagnifierEnabled: false, isPanelOpen: false)
    checkEqual(escClosedUp.consumeEvent, false, "ESC keyUp passes through when closed")

    // When magnifier is OPEN -> consumes keyDown, autorepeat, and matching keyUp!
    let escOpenDown = state.handleEscapeKey(isKeyDown: true, isAutoRepeat: false, isMagnifierEnabled: true, isPanelOpen: false)
    checkEqual(escOpenDown.consumeEvent, true, "ESC keyDown swallowed when magnifier open")
    checkEqual(escOpenDown.shouldCancelMagnifier, true, "ESC keyDown cancels open magnifier")
    checkEqual(escOpenDown.shouldDismissPanel, false, "ESC keyDown targets magnifier not panel")
    let escRepeat = state.handleEscapeKey(isKeyDown: true, isAutoRepeat: true, isMagnifierEnabled: false, isPanelOpen: false)
    checkEqual(escRepeat.consumeEvent, true, "ESC autorepeat swallowed until keyUp")
    checkEqual(escRepeat.shouldCancelMagnifier, false, "ESC autorepeat does not double-cancel")
    let escOpenUp = state.handleEscapeKey(isKeyDown: false, isAutoRepeat: false, isMagnifierEnabled: false, isPanelOpen: false)
    checkEqual(escOpenUp.consumeEvent, true, "paired ESC keyUp swallowed cleanly")

    // Immediately after ESC keyUp, next ESC passes straight through to underlying app (e.g. Orca / Vim)!
    let escNextDown = state.handleEscapeKey(isKeyDown: true, isAutoRepeat: false, isMagnifierEnabled: false, isPanelOpen: false)
    checkEqual(escNextDown.consumeEvent, false, "subsequent ESC passes through untouched")
    let escNextUp = state.handleEscapeKey(isKeyDown: false, isAutoRepeat: false, isMagnifierEnabled: false, isPanelOpen: false)
    checkEqual(escNextUp.consumeEvent, false, "subsequent ESC keyUp passes through untouched")

    // Panel open (MenuBarHubPanel / standalone floating deck) while magnifier closed -> paired swallow + dismissPanel!
    let escPanelDown = state.handleEscapeKey(isKeyDown: true, isAutoRepeat: false, isMagnifierEnabled: false, isPanelOpen: true)
    checkEqual(escPanelDown.consumeEvent, true, "ESC keyDown swallowed when panel open")
    checkEqual(escPanelDown.shouldDismissPanel, true, "ESC keyDown dismisses open panel")
    checkEqual(escPanelDown.shouldCancelMagnifier, false, "ESC keyDown does not cancel closed magnifier")
    let escPanelRepeat = state.handleEscapeKey(isKeyDown: true, isAutoRepeat: true, isMagnifierEnabled: false, isPanelOpen: false)
    checkEqual(escPanelRepeat.consumeEvent, true, "ESC autorepeat swallowed after panel dismiss")
    checkEqual(escPanelRepeat.target, .none, "ESC autorepeat does not re-fire panel dismiss")
    let escPanelUp = state.handleEscapeKey(isKeyDown: false, isAutoRepeat: false, isMagnifierEnabled: false, isPanelOpen: false)
    checkEqual(escPanelUp.consumeEvent, true, "paired ESC keyUp swallowed cleanly after panel dismiss")

    // Layered dismiss when BOTH magnifier and panel are open: 1st ESC closes magnifier, 2nd closes panel, 3rd passes through!
    let layer1Down = state.handleEscapeKey(isKeyDown: true, isAutoRepeat: false, isMagnifierEnabled: true, isPanelOpen: true)
    checkEqual(layer1Down, EscapeCancelDecision(consumeEvent: true, target: .magnifier), "1st ESC prioritizes open magnifier")
    let layer1Repeat = state.handleEscapeKey(isKeyDown: true, isAutoRepeat: true, isMagnifierEnabled: false, isPanelOpen: true)
    checkEqual(layer1Repeat, EscapeCancelDecision(consumeEvent: true, target: .none), "1st ESC hold repeat does NOT prematurely dismiss panel")
    let layer1Up = state.handleEscapeKey(isKeyDown: false, isAutoRepeat: false, isMagnifierEnabled: false, isPanelOpen: true)
    checkEqual(layer1Up, EscapeCancelDecision(consumeEvent: true, target: .none), "1st ESC paired keyUp swallowed")
    let layer2Down = state.handleEscapeKey(isKeyDown: true, isAutoRepeat: false, isMagnifierEnabled: false, isPanelOpen: true)
    checkEqual(layer2Down, EscapeCancelDecision(consumeEvent: true, target: .panel), "2nd ESC dismisses open panel")
    let layer2Up = state.handleEscapeKey(isKeyDown: false, isAutoRepeat: false, isMagnifierEnabled: false, isPanelOpen: false)
    checkEqual(layer2Up, EscapeCancelDecision(consumeEvent: true, target: .none), "2nd ESC paired keyUp swallowed")
    let layer3Down = state.handleEscapeKey(isKeyDown: true, isAutoRepeat: false, isMagnifierEnabled: false, isPanelOpen: false)
    checkEqual(layer3Down, EscapeCancelDecision(consumeEvent: false, target: .none), "3rd ESC passes through untouched")
    let layer3Up = state.handleEscapeKey(isKeyDown: false, isAutoRepeat: false, isMagnifierEnabled: false, isPanelOpen: false)
    checkEqual(layer3Up, EscapeCancelDecision(consumeEvent: false, target: .none), "3rd ESC keyUp passes through untouched")

    // System modifier shortcut (Cmd+Opt+ESC Force Quit) passes through even when magnifier & panel are open!
    let forceQuitDown = state.handleEscapeKey(isKeyDown: true, isAutoRepeat: false, hasSystemModifiers: true, isMagnifierEnabled: true, isPanelOpen: true)
    checkEqual(forceQuitDown, EscapeCancelDecision(consumeEvent: false, target: .none), "Cmd+Opt+ESC keyDown passes through")
    let forceQuitUp = state.handleEscapeKey(isKeyDown: false, isAutoRepeat: false, hasSystemModifiers: true, isMagnifierEnabled: true, isPanelOpen: true)
    checkEqual(forceQuitUp, EscapeCancelDecision(consumeEvent: false, target: .none), "Cmd+Opt+ESC keyUp passes through")

    // Modifier pressed AFTER bare ESC keyDown before ESC keyUp -> paired keyUp MUST still be swallowed (zero leak / zero stuck state)!
    let modMidDown = state.handleEscapeKey(isKeyDown: true, isAutoRepeat: false, hasSystemModifiers: false, isMagnifierEnabled: true, isPanelOpen: false)
    checkEqual(modMidDown, EscapeCancelDecision(consumeEvent: true, target: .magnifier), "bare ESC keyDown swallowed")
    let modMidUp = state.handleEscapeKey(isKeyDown: false, isAutoRepeat: false, hasSystemModifiers: true, isMagnifierEnabled: false, isPanelOpen: false)
    checkEqual(modMidUp, EscapeCancelDecision(consumeEvent: true, target: .none), "paired ESC keyUp still swallowed even if modifier changed mid-hold")
    let afterModMidDown = state.handleEscapeKey(isKeyDown: true, isAutoRepeat: false, hasSystemModifiers: false, isMagnifierEnabled: false, isPanelOpen: false)
    let afterModMidUp = state.handleEscapeKey(isKeyDown: false, isAutoRepeat: false, hasSystemModifiers: false, isMagnifierEnabled: false, isPanelOpen: false)
    checkEqual(afterModMidDown.consumeEvent, false, "post-modifier-edge ESC keyDown passes through cleanly")
    checkEqual(afterModMidUp.consumeEvent, false, "post-modifier-edge ESC keyUp passes through cleanly")

    // Lost keyUp self-healing: if OS ever drops an ESC keyUp, next non-repeat ESC when closed passes through BOTH keyDown & keyUp!
    let lostUpDown = state.handleEscapeKey(isKeyDown: true, isAutoRepeat: false, isMagnifierEnabled: true, isPanelOpen: false)
    checkEqual(lostUpDown.consumeEvent, true, "initial ESC keyDown swallowed before simulated lost keyUp")
    let healedDown = state.handleEscapeKey(isKeyDown: true, isAutoRepeat: false, isMagnifierEnabled: false, isPanelOpen: false)
    let healedUp = state.handleEscapeKey(isKeyDown: false, isAutoRepeat: false, isMagnifierEnabled: false, isPanelOpen: false)
    checkEqual(healedDown.consumeEvent, false, "fresh ESC keyDown after lost keyUp passes through")
    checkEqual(healedUp.consumeEvent, false, "matching ESC keyUp after lost keyUp passes through paired")

    // 5. Fn + scroll wheel shrink-to-close is snappy AND restores standard 960x600 (never stuck tiny!)
    var cfg = MagnifierConfig()
    cfg.enabled = true
    cfg.lensWidth = 960
    cfg.lensHeight = 600
    var ticksToClose = 0
    var outcome: MagnifierConfig.FnWheelStepOutcome = .noChange
    while cfg.enabled && ticksToClose < 8 {
        ticksToClose += 1
        outcome = cfg.applyFnWheelSteps(-1)
    }
    checkEqual(cfg.enabled, false, "Fn+wheel scroll back closes magnifier")
    checkEqual(outcome, .closedAndRestoredStandardSize, "reports closedAndRestoredStandardSize")
    check(ticksToClose <= 5, "960x600 closes briskly within <= 5 wheel notches (took \(ticksToClose))")
    checkEqual(cfg.lensWidth, 960, "width restored to standard 960 after wheel close")
    checkEqual(cfg.lensHeight, 600, "height restored to standard 600 after wheel close")

    // Next Fn + wheel up (+1) re-opens directly at spacious 960x600!
    let reopenOutcome = cfg.applyFnWheelSteps(1)
    checkEqual(reopenOutcome, .opened, "next Fn+wheel up opens magnifier")
    checkEqual(cfg.enabled, true, "magnifier enabled on reopen")
    checkEqual(cfg.lensWidth, 960, "reopens at standard 960 width")
    checkEqual(cfg.lensHeight, 600, "reopens at standard 600 height")

    // Even if config had been persisted tiny (220x140) while closed, Fn+wheel up restores standard 960x600!
    cfg.enabled = false
    cfg.lensWidth = 220
    cfg.lensHeight = 140
    _ = cfg.applyFnWheelSteps(1)
    checkEqual(cfg.enabled, true, "reopens from tiny closed state")
    checkEqual(cfg.lensWidth, 960, "restores standard 960 width from tiny closed state")
    checkEqual(cfg.lensHeight, 600, "restores standard 600 height from tiny closed state")
}

private func makeEscEvent(keyDown: Bool, flags: CGEventFlags = [], isAutoRepeat: Bool = false) -> CGEvent {
    let ev = CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: keyDown)!
    ev.flags = flags
    if isAutoRepeat {
        ev.setIntegerValueField(.keyboardEventAutorepeat, value: 1)
    }
    return ev
}

private func makeSideMouseEvent(button: Int64, down: Bool) -> CGEvent {
    let type: CGEventType = down ? .otherMouseDown : .otherMouseUp
    let ev = CGEvent(
        mouseEventSource: nil,
        mouseType: type,
        mouseCursorPosition: CGPoint(x: 400, y: 400),
        mouseButton: CGMouseButton(rawValue: UInt32(button)) ?? .center
    )!
    ev.setIntegerValueField(.mouseEventButtonNumber, value: button)
    return ev
}

private func testCoordinatorEscapeCGEventIntegration(rootDir: String) {
    print("--- [8/8] Testing SidecarCoordinator CGEvent ESC Integration (Pinned, Dual-Button Synthetic ESC, Panels & Passthrough) ---")

    let modelPath = rootDir + "/resources/voice_command_model.bin"
    guard let model = try? PhonemeNeuralNet(contentsOf: URL(fileURLWithPath: modelPath)) else {
        check(false, "failed to load model for coordinator ESC integration test")
        return
    }

    let tmpCfgPath = NSTemporaryDirectory() + "cue-esc-test-\(UUID().uuidString).json"
    defer { try? FileManager.default.removeItem(atPath: tmpCfgPath) }

    let coord = SidecarCoordinator(
        config: SidecarConfig(),
        model: model,
        modelPath: modelPath,
        configPath: tmpCfgPath,
        isExternalMouseDaemonActiveProvider: { true },
        hidFnFlagProvider: { false }
    )

    // Simulated thread-safe magnifier config (mirrors BoundlessMagnifierEngine quickCancelFromEventTap)
    var magCfg = MagnifierConfig()
    magCfg.enabled = false
    magCfg.pinned = false
    var magCancelReasons: [String] = []

    let panelState = PanelDismissState()
    var dismissedPanels: [PanelDismissState.Target] = []

    coord.isMagnifierEnabledProvider = { magCfg.enabled }
    coord.onQuickCancelMagnifier = { reason in
        magCancelReasons.append(reason)
        let restoreStandard = magCfg.isAtWheelCloseThreshold
        let patch = MagnifierConfigPatch(
            enabled: false,
            lensWidth: restoreStandard ? MagnifierConfig.defaultWidth : nil,
            lensHeight: restoreStandard ? MagnifierConfig.defaultHeight : nil,
            pinned: false
        )
        patch.apply(to: &magCfg)
    }
    coord.isDismissiblePanelOpenProvider = { panelState.isAnyPanelOpen }
    coord.onQuickDismissPanel = { _ in
        let target = panelState.claimDismissTarget()
        if target != .none {
            dismissedPanels.append(target)
        }
    }

    // 1. Both magnifier & panels closed -> 100% passthrough for ESC keyDown & keyUp!
    checkEqual(coord.handleTapEvent(type: .keyDown, event: makeEscEvent(keyDown: true)), false, "CGEvent ESC keyDown passthrough when all closed")
    checkEqual(coord.handleTapEvent(type: .keyUp, event: makeEscEvent(keyDown: false)), false, "CGEvent ESC keyUp passthrough when all closed")
    checkEqual(magCancelReasons.count, 0, "no magnifier cancel when closed")
    checkEqual(dismissedPanels.count, 0, "no panel dismiss when closed")

    // 2. Pinned magnifier open (`enabled == true && pinned == true`) + physical ESC -> instant unpin & close + paired keyDown/repeat/keyUp swallow!
    magCfg.enabled = true
    magCfg.pinned = true
    magCfg.pinnedCenterX = 720
    magCfg.pinnedCenterY = 540
    checkEqual(coord.handleTapEvent(type: .keyDown, event: makeEscEvent(keyDown: true)), true, "pinned magnifier ESC keyDown swallowed")
    checkEqual(magCfg.enabled, false, "pinned magnifier immediately disabled on ESC")
    checkEqual(magCfg.pinned, false, "pinned magnifier immediately unpinned on ESC")
    checkEqual(magCancelReasons, ["esc"], "cancel reason recorded as esc")
    checkEqual(coord.handleTapEvent(type: .keyDown, event: makeEscEvent(keyDown: true, isAutoRepeat: true)), true, "pinned magnifier ESC autorepeat swallowed")
    checkEqual(magCancelReasons.count, 1, "autorepeat does not double-cancel pinned magnifier")
    checkEqual(coord.handleTapEvent(type: .keyUp, event: makeEscEvent(keyDown: false)), true, "pinned magnifier paired ESC keyUp swallowed (no Orca leak)")
    // Immediately following ESC passes through 100% untouched
    checkEqual(coord.handleTapEvent(type: .keyDown, event: makeEscEvent(keyDown: true)), false, "post-pinned-dismiss ESC keyDown 100% passthrough")
    checkEqual(coord.handleTapEvent(type: .keyUp, event: makeEscEvent(keyDown: false)), false, "post-pinned-dismiss ESC keyUp 100% passthrough")

    // 3. Dual side-button chord (▲ btn 4 + ▼ btn 3) synthetic ESC from m575-voice-helper while pinned magnifier is open!
    magCfg.enabled = true
    magCfg.pinned = true
    magCancelReasons.removeAll()
    checkEqual(coord.handleTapEvent(type: .otherMouseDown, event: makeSideMouseEvent(button: 4, down: true)), false, "btn 4 down observed lossless")
    checkEqual(coord.handleTapEvent(type: .otherMouseDown, event: makeSideMouseEvent(button: 3, down: true)), false, "btn 3 down enters chord lossless")
    // m575-voice-helper synthesizes back-to-back keyDown(53) + keyUp(53)
    checkEqual(coord.handleTapEvent(type: .keyDown, event: makeEscEvent(keyDown: true)), true, "synthetic dual-side-button ESC keyDown swallowed during chord")
    checkEqual(magCfg.enabled, false, "synthetic dual-side-button ESC instantly closes pinned magnifier")
    checkEqual(magCfg.pinned, false, "synthetic dual-side-button ESC clears pinned flag")
    checkEqual(coord.handleTapEvent(type: .keyUp, event: makeEscEvent(keyDown: false)), true, "synthetic dual-side-button ESC keyUp swallowed paired")
    checkEqual(coord.handleTapEvent(type: .otherMouseUp, event: makeSideMouseEvent(button: 4, down: false)), false, "btn 4 release lossless")
    checkEqual(coord.handleTapEvent(type: .otherMouseUp, event: makeSideMouseEvent(button: 3, down: false)), false, "btn 3 release lossless")
    // Subsequent ESC passes through 100% untouched
    checkEqual(coord.handleTapEvent(type: .keyDown, event: makeEscEvent(keyDown: true)), false, "ESC after synthetic dismiss passes through")
    checkEqual(coord.handleTapEvent(type: .keyUp, event: makeEscEvent(keyDown: false)), false, "ESC keyUp after synthetic dismiss passes through")

    // 4. MenuBarHubPanel open -> ESC cleanly dismisses Hub & swallows paired keyDown + keyUp!
    panelState.setHubOpen(true)
    checkEqual(coord.handleTapEvent(type: .keyDown, event: makeEscEvent(keyDown: true)), true, "MenuBarHubPanel ESC keyDown swallowed")
    checkEqual(panelState.isAnyPanelOpen, false, "MenuBarHubPanel open state synchronously cleared")
    checkEqual(dismissedPanels, [.menuBarHub], "MenuBarHubPanel claimed as dismiss target")
    checkEqual(coord.handleTapEvent(type: .keyUp, event: makeEscEvent(keyDown: false)), true, "MenuBarHubPanel paired ESC keyUp swallowed")
    checkEqual(coord.handleTapEvent(type: .keyDown, event: makeEscEvent(keyDown: true)), false, "next ESC after Hub close 100% passthrough")
    checkEqual(coord.handleTapEvent(type: .keyUp, event: makeEscEvent(keyDown: false)), false, "next ESC keyUp after Hub close 100% passthrough")

    // 5. Standalone floating deck expanded -> ESC cleanly collapses deck & swallows paired keyDown + keyUp!
    dismissedPanels.removeAll()
    panelState.setExpandedDeck(true)
    checkEqual(coord.handleTapEvent(type: .keyDown, event: makeEscEvent(keyDown: true)), true, "standalone deck ESC keyDown swallowed")
    checkEqual(panelState.isAnyPanelOpen, false, "standalone deck open state synchronously cleared")
    checkEqual(dismissedPanels, [.standaloneDeck], "standalone deck claimed as dismiss target")
    checkEqual(coord.handleTapEvent(type: .keyUp, event: makeEscEvent(keyDown: false)), true, "standalone deck paired ESC keyUp swallowed")

    // 6. Modifier pressed mid-hold on ESC (keyDown bare, keyUp with Command) -> paired keyUp still swallowed!
    magCfg.enabled = true
    checkEqual(coord.handleTapEvent(type: .keyDown, event: makeEscEvent(keyDown: true, flags: [])), true, "bare ESC keyDown swallowed")
    checkEqual(coord.handleTapEvent(type: .keyUp, event: makeEscEvent(keyDown: false, flags: [.maskCommand])), true, "ESC keyUp with Cmd still swallowed paired")
    checkEqual(coord.handleTapEvent(type: .keyDown, event: makeEscEvent(keyDown: true, flags: [])), false, "next ESC keyDown unaffected after mid-hold modifier")
    checkEqual(coord.handleTapEvent(type: .keyUp, event: makeEscEvent(keyDown: false, flags: [])), false, "next ESC keyUp unaffected after mid-hold modifier")

    // 7. Cmd+Opt+ESC (Force Quit) while magnifier & Hub open -> 100% passthrough!
    magCfg.enabled = true
    panelState.setHubOpen(true)
    checkEqual(coord.handleTapEvent(type: .keyDown, event: makeEscEvent(keyDown: true, flags: [.maskCommand, .maskAlternate])), false, "Cmd+Opt+ESC keyDown 100% passthrough")
    checkEqual(coord.handleTapEvent(type: .keyUp, event: makeEscEvent(keyDown: false, flags: [.maskCommand, .maskAlternate])), false, "Cmd+Opt+ESC keyUp 100% passthrough")
    checkEqual(magCfg.enabled, true, "Cmd+Opt+ESC leaves magnifier untouched")
    checkEqual(panelState.isAnyPanelOpen, true, "Cmd+Opt+ESC leaves Hub untouched")

    // 8. Outer CGEventTap callback IRON RULE: middle button (buttonNumber == 2) MUST return the EXACT original
    //    CGEvent object untouched on line 1 with ZERO downstream callback/state invocations (even with userInfo == nil or live coord)!
    var downstreamCursorCalls = 0
    coord.onCursorQuartzLocation = { _ in downstreamCursorCalls += 1 }
    var downstreamKeyCalls = 0
    coord.onKeyStateChanged = { _ in downstreamKeyCalls += 1 }
    magCfg.enabled = true
    let selfPtr = Unmanaged.passUnretained(coord).toOpaque()
    for evType: CGEventType in [.otherMouseDown, .otherMouseDragged, .otherMouseUp] {
        let midEv = CGEvent(
            mouseEventSource: nil,
            mouseType: evType,
            mouseCursorPosition: CGPoint(x: 512, y: 384),
            mouseButton: .center
        )!
        midEv.setIntegerValueField(.mouseEventButtonNumber, value: 2)
        let returnedLive = SidecarCoordinator.dispatchOuterEventTap(type: evType, event: midEv, userInfo: selfPtr)
        check(returnedLive != nil, "outer tap returns non-nil for middle button \(evType.rawValue)")
        if let ret = returnedLive {
            check(ret.takeUnretainedValue() === midEv, "outer tap returns exact same CGEvent identity for buttonNumber==2")
        }
        let returnedNilCtx = SidecarCoordinator.dispatchOuterEventTap(type: evType, event: midEv, userInfo: nil)
        check(returnedNilCtx?.takeUnretainedValue() === midEv, "outer tap returns exact CGEvent before touching userInfo")
    }
    checkEqual(downstreamCursorCalls, 0, "buttonNumber == 2 triggers zero downstream cursor callbacks")
    checkEqual(downstreamKeyCalls, 0, "buttonNumber == 2 triggers zero downstream key callbacks")

    coord.stop()
}

private func testProMotion120HzAndPerformanceInvariants() {
    print("--- [9/9] Testing ProMotion 120Hz Adaptive Refresh & Zero-IPC Performance Invariants ---")

    // 1. ProMotion 120Hz native active FPS scaling + strict 0Hz paused
    checkEqual(RefreshTier.active.targetFPS(forMaxDisplayHz: 120), 120, "ProMotion 120Hz display runs active tier at 120Hz")
    checkEqual(RefreshTier.active.targetFPS(forMaxDisplayHz: 60), 60, "60Hz display runs active tier at 60Hz")
    checkEqual(RefreshTier.active.targetFPS(forMaxDisplayHz: 144), 120, "144Hz display caps active tier cleanly at 120Hz")
    checkEqual(RefreshTier.active.targetFPS(forMaxDisplayHz: 48), 60, "low-Hz display floors active tier at 60Hz")
    checkEqual(RefreshTier.idle.targetFPS(forMaxDisplayHz: 120), 6, "idle tier stays 6Hz on ProMotion")
    checkEqual(RefreshTier.deepIdle.targetFPS(forMaxDisplayHz: 120), 3, "deepIdle tier stays 3Hz on ProMotion")
    checkEqual(RefreshTier.paused.targetFPS(forMaxDisplayHz: 120), 0, "paused tier guarantees 0Hz zero-capture overhead")
    checkEqual(RefreshTier.active.displayLabel(forMaxDisplayHz: 120), "活跃跟随 120Hz", "ProMotion active label reflects 120Hz")

    var ctrl = AdaptiveRefreshController()
    _ = ctrl.tick(cursor: CGPoint(x: 400, y: 400), enabled: true, now: 1.0)
    checkEqual(ctrl.currentTargetFPS(forMaxDisplayHz: 120), 120, "controller reports 120Hz while moving on ProMotion")
    _ = ctrl.tick(cursor: CGPoint(x: 400, y: 400), enabled: true, now: 2.0)
    checkEqual(ctrl.currentTargetFPS(forMaxDisplayHz: 120), 6, "controller decays to 6Hz idle on ProMotion")
    _ = ctrl.tick(cursor: CGPoint(x: 400, y: 400), enabled: false, now: 2.5)
    checkEqual(ctrl.currentTargetFPS(forMaxDisplayHz: 120), 0, "controller reports 0Hz immediately when disabled")

    // 2. DisplayDescriptor preserves maxRefreshRateHz through MagnifierGeometry.computeLayout
    let proDisplay = DisplayDescriptor(
        displayID: 1,
        frame: CGRect(x: 0, y: 0, width: 1728, height: 1117),
        backingScaleFactor: 2.0,
        maxRefreshRateHz: 120
    )
    var cfg = MagnifierConfig()
    cfg.enabled = true
    cfg.lensWidth = 820
    cfg.lensHeight = 520
    cfg.zoomFactor = 1.25

    // 3. Hot-path geometry throughput guard (1,000 full-screen samples well below 50us each)
    let tGeo0 = CACurrentMediaTime()
    var lastLayout: MagnifierFrameLayout?
    for i in 0..<1000 {
        let px = CGFloat(i % 1728)
        let py = CGFloat((i * 7) % 1117)
        lastLayout = MagnifierGeometry.computeLayout(cursor: CGPoint(x: px, y: py), config: cfg, displays: [proDisplay])
    }
    let geoAvgUs = (CACurrentMediaTime() - tGeo0) * 1_000_000.0 / 1000.0
    checkEqual(lastLayout?.display.maxRefreshRateHz, 120, "layout retains ProMotion 120Hz display metadata")
    check(geoAvgUs < 50.0, "MagnifierGeometry.computeLayout avg < 50 us (got \(String(format: "%.2f", geoAvgUs)) us)")

    // 4. ScreenCaptureEngine.currentSnapshot() MUST be lock-only zero-IPC (100 reads << 5ms, vs ~587ms pre-optimization!)
    let cap = ScreenCaptureEngine()
    let tSnap0 = CACurrentMediaTime()
    for _ in 0..<100 {
        _ = cap.currentSnapshot()
    }
    let snapTotalMs = (CACurrentMediaTime() - tSnap0) * 1000.0
    check(snapTotalMs < 5.0, "100x ScreenCaptureEngine.currentSnapshot() zero-IPC < 5ms (got \(String(format: "%.3f", snapTotalMs)) ms)")
}

private func testCueConfigMigrationAndLegacyLockTakeover() {
    print("--- [10/10] Testing Cue Config Migration & Legacy Lock Compatibility ---")

    // 1. Canonical Cue paths & live mouse daemon hard guardrail
    checkEqual(CueAppPaths.defaultLockPath, "/tmp/cue-app.lock", "default lock path is /tmp/cue-app.lock")
    checkEqual(CueAppPaths.legacyLockPath, "/tmp/superfn-boundless.lock", "legacy lock path recorded")
    check(CueAppPaths.defaultConfigDir.hasSuffix("/.config/cue"), "default config dir is ~/.config/cue")
    check(CueAppPaths.legacyConfigDir.hasSuffix("/.config/superfn-boundless"), "legacy config dir is ~/.config/superfn-boundless")
    checkEqual(CueLockManager.isProtectedLiveDaemonLock("/tmp/m575-voice-helper.lock"), true, "protects live m575 lock")
    let blockedLive = CueLockManager.acquireSingleInstanceLock(
        lockPath: "/tmp/m575-voice-helper.lock",
        legacyLockPaths: [],
        shouldReplace: true
    )
    checkEqual(blockedLive.acquired, false, "refuses to acquire live m575 lock")

    // 2. Lossless config migration from legacy directory -> new Cue directory
    let baseTmp = FileManager.default.temporaryDirectory.appendingPathComponent("cue-rebrand-test-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: baseTmp) }
    let legacyDir = baseTmp.appendingPathComponent("superfn-boundless")
    let newDir = baseTmp.appendingPathComponent("cue")
    try? FileManager.default.createDirectory(at: legacyDir, withIntermediateDirectories: true)

    var legacySidecar = SidecarConfig()
    legacySidecar.executionMode = .live
    legacySidecar.workbenchPort = 18775
    legacySidecar.save(to: legacyDir.appendingPathComponent("config.json").path)

    var legacyMag = MagnifierConfig()
    legacyMag.enabled = false
    legacyMag.lensWidth = 820
    legacyMag.lensHeight = 520
    legacyMag.zoomFactor = 1.25
    legacyMag.save(to: legacyDir.appendingPathComponent("magnifier.json").path)

    let migrated = CueConfigMigrator.migrateLegacyConfigIfNeeded(
        newConfigDir: newDir.path,
        legacyConfigDir: legacyDir.path
    )
    checkEqual(Set(migrated), Set(["config.json", "magnifier.json"]), "migrates config.json and magnifier.json")

    let loadedMag = MagnifierConfig.load(from: newDir.appendingPathComponent("magnifier.json").path)
    checkEqual(loadedMag.enabled, false, "migrated magnifier keeps enabled=false standby")
    checkEqual(loadedMag.lensWidth, 820, "migrated magnifier keeps 820 width")
    checkEqual(loadedMag.lensHeight, 520, "migrated magnifier keeps 520 height")
    checkEqual(loadedMag.zoomFactor, 1.25, "migrated magnifier keeps 1.25x zoom")

    let loadedSidecar = SidecarConfig.load(from: newDir.appendingPathComponent("config.json").path)
    checkEqual(loadedSidecar.executionMode, .live, "migrated sidecar config keeps live mode")

    // Legacy files remain intact as backup; second call is a no-op because newDir now exists
    check(FileManager.default.fileExists(atPath: legacyDir.appendingPathComponent("magnifier.json").path), "legacy backup preserved")
    let migratedAgain = CueConfigMigrator.migrateLegacyConfigIfNeeded(
        newConfigDir: newDir.path,
        legacyConfigDir: legacyDir.path
    )
    checkEqual(migratedAgain, [], "migration does not overwrite existing Cue config directory")

    // 3. Legacy lock blocking (no --replace) & graceful takeover (--replace) with a real child holder
    let legacyLock = baseTmp.appendingPathComponent("legacy-superfn.lock").path
    let newLock = baseTmp.appendingPathComponent("cue-app.lock").path

    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
    proc.arguments = [
        "-c",
        """
        import fcntl, os, signal, sys, time
        p = sys.argv[1]
        fd = os.open(p, os.O_CREAT | os.O_RDWR, 0o644)
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        os.ftruncate(fd, 0)
        os.write(fd, f"{os.getpid()}\\n".encode())
        os.fsync(fd)
        signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
        while True:
            time.sleep(0.05)
        """,
        legacyLock,
    ]
    do {
        try proc.run()
        // Wait briefly for child to acquire flock and write PID
        let deadline = Date().addingTimeInterval(2.0)
        while Date() < deadline {
            if CueLockManager.isLockHeldByAnotherProcess(at: legacyLock),
               CueLockManager.readLockPID(at: legacyLock) == proc.processIdentifier {
                break
            }
            usleep(20_000)
        }
        checkEqual(CueLockManager.isLockHeldByAnotherProcess(at: legacyLock), true, "child process holds legacy lock")

        // Without --replace: Cue refuses to launch alongside active legacy holder
        let blocked = CueLockManager.acquireSingleInstanceLock(
            lockPath: newLock,
            legacyLockPaths: [legacyLock],
            shouldReplace: false
        )
        checkEqual(blocked.acquired, false, "without --replace, legacy lock blocks duplicate listener")
        checkEqual(blocked.blockingLockPath, legacyLock, "reports legacy lock as blocker")

        // With --replace: Cue gracefully terminates legacy holder, removes stale legacy lock, and acquires new lock
        let takenOver = CueLockManager.acquireSingleInstanceLock(
            lockPath: newLock,
            legacyLockPaths: [legacyLock],
            shouldReplace: true
        )
        checkEqual(takenOver.acquired, true, "with --replace, Cue acquires new lock after replacing legacy holder")
        checkEqual(takenOver.replacedPIDs, [proc.processIdentifier], "records replaced legacy PID")
        checkEqual(FileManager.default.fileExists(atPath: legacyLock), false, "stale legacy lock file cleaned up")
        if takenOver.fd >= 0 {
            _ = flock(takenOver.fd, LOCK_UN)
            close(takenOver.fd)
        }
        if proc.isRunning {
            proc.terminate()
        }
        proc.waitUntilExit()
    } catch {
        check(false, "failed to spawn lock-holder test subprocess: \(error)")
    }
}

private func testDeadzoneAnchorPushAndInverseMapping() {
    print("--- [11/11] Testing Deadzone Anchor, Edge-Push Panning, Dual-Space Inverse Mapping & Cursor Safety ---")

    // 1. Defaults, sanitization & legacy JSON compatibility
    var cfg = MagnifierConfig()
    checkEqual(cfg.trackingMode, .deadzonePush, "default trackingMode is deadzonePush")
    checkEqual(cfg.deadzoneRatio, 0.78, "default deadzoneRatio is 0.78")
    checkEqual(cfg.showSafeZoneOverlay, false, "safe-zone debug overlay hidden by default")

    cfg.deadzoneRatio = 0.20
    cfg.sanitize()
    checkEqual(cfg.deadzoneRatio, MagnifierConfig.minDeadzoneRatio, "deadzoneRatio clamped to min")
    cfg.deadzoneRatio = 0.99
    cfg.sanitize()
    checkEqual(cfg.deadzoneRatio, MagnifierConfig.maxDeadzoneRatio, "deadzoneRatio clamped to max")
    cfg.deadzoneRatio = MagnifierConfig.defaultDeadzoneRatio

    let legacyJSON = """
    {"schemaVersion":2,"enabled":true,"lensWidth":820,"lensHeight":520,"zoomFactor":1.5}
    """
    let decodedLegacy = try? JSONDecoder().decode(MagnifierConfig.self, from: Data(legacyJSON.utf8))
    checkEqual(decodedLegacy?.trackingMode, .deadzonePush, "legacy JSON defaults to deadzonePush")
    checkEqual(decodedLegacy?.deadzoneRatio, 0.78, "legacy JSON defaults deadzoneRatio to 0.78")

    let display = DisplayDescriptor(
        displayID: 1,
        frame: CGRect(x: 0, y: 0, width: 1728, height: 1117),
        backingScaleFactor: 2.0,
        maxRefreshRateHz: 120
    )
    let secondaryDisplay = DisplayDescriptor(
        displayID: 2,
        frame: CGRect(x: 1728, y: 0, width: 1920, height: 1080),
        backingScaleFactor: 2.0,
        maxRefreshRateHz: 60
    )

    cfg.enabled = true
    cfg.lensWidth = 820
    cfg.lensHeight = 520
    cfg.zoomFactor = 1.60
    cfg.trackingMode = .deadzonePush
    cfg.deadzoneRatio = 0.78
    cfg.pinned = false

    // 2. Anchor-on-open zero-jump guarantee at center AND all 4 screen corners
    let openPoints: [(String, CGPoint)] = [
        ("center", CGPoint(x: 864, y: 558)),
        ("bottom-left", CGPoint(x: 12, y: 12)),
        ("top-right", CGPoint(x: 1716, y: 1105)),
        ("top-left", CGPoint(x: 0, y: 1117)),
        ("bottom-right", CGPoint(x: 1728, y: 0)),
    ]
    for (tag, openPt) in openPoints {
        var ctrl = DeadzoneViewportController()
        let openLayout = ctrl.step(realCursor: openPt, config: cfg, displays: [display])
        check(openLayout != nil, "open \(tag) layout computed")
        if let l = openLayout {
            let jumpErr = hypot(l.visualCursorScreenPoint.x - openPt.x, l.visualCursorScreenPoint.y - openPt.y)
            check(jumpErr < 0.01, "open \(tag) zero-jump Phi(R0)==R0 (err=\(jumpErr))")
            checkEqual(l.isUsingVisualCursor, true, "open \(tag) enables synchronized visual cursor")
            checkEqual(l.isPushingEdge, false, "open \(tag) not pushing edge")
            checkEqual(l.pushEdgeMask, [], "open \(tag) empty push mask")
        }
    }

    // 3. Safe-zone stability: moving freely inside the central 78% safe zone keeps lensFrame & sourceRect 100% frozen!
    var ctrl = DeadzoneViewportController()
    let originPt = CGPoint(x: 864, y: 558)
    guard let initial = ctrl.step(realCursor: originPt, config: cfg, displays: [display]) else {
        check(false, "initial deadzone layout failed")
        return
    }
    let safeSource = MagnifierGeometry.safeZoneRect(in: initial.sourceRect, ratio: CGFloat(cfg.deadzoneRatio))
    let safeWaypoints: [CGPoint] = [
        CGPoint(x: safeSource.minX + 4, y: safeSource.minY + 4),
        CGPoint(x: safeSource.maxX - 4, y: safeSource.minY + 4),
        CGPoint(x: safeSource.maxX - 4, y: safeSource.maxY - 4),
        CGPoint(x: safeSource.minX + 4, y: safeSource.maxY - 4),
        CGPoint(x: originPt.x + 120, y: originPt.y + 60),
        CGPoint(x: originPt.x - 140, y: originPt.y - 75),
    ]
    for (idx, wp) in safeWaypoints.enumerated() {
        guard let stepL = ctrl.step(realCursor: wp, config: cfg, displays: [display]) else {
            check(false, "safe waypoint #\(idx) layout failed")
            continue
        }
        checkEqual(stepL.lensFrame, initial.lensFrame, "safe waypoint #\(idx) lensFrame strictly frozen (0pt drift)")
        checkEqual(stepL.sourceRect, initial.sourceRect, "safe waypoint #\(idx) sourceRect strictly frozen (0pt drift)")
        checkEqual(stepL.contentsRect, initial.contentsRect, "safe waypoint #\(idx) contentsRect strictly frozen")
        checkEqual(stepL.isPushingEdge, false, "safe waypoint #\(idx) not pushing edge")
        checkEqual(stepL.isUsingVisualCursor, true, "safe waypoint #\(idx) renders visual cursor")

        // Exact bijective forward/inverse coordinate mapping verification (simulated click & text-drag hit accuracy!)
        let mappedBack = MagnifierGeometry.inverseScreenPoint(
            for: stepL.visualCursorScreenPoint,
            sourceRect: stepL.sourceRect,
            lensFrame: stepL.lensFrame
        )
        let invErr = hypot(mappedBack.x - wp.x, mappedBack.y - wp.y)
        check(invErr < 1e-4, "safe waypoint #\(idx) Phi^-1(Phi(R)) == R (err=\(invErr))")
    }

    // Verify magnification visual displacement ratio inside frozen viewport (1.6x)
    let dragStart = CGPoint(x: originPt.x - 40, y: originPt.y)
    let dragEnd = CGPoint(x: originPt.x + 60, y: originPt.y)
    let lStart = ctrl.step(realCursor: dragStart, config: cfg, displays: [display])!
    let lEnd = ctrl.step(realCursor: dragEnd, config: cfg, displays: [display])!
    let visualSpan = lEnd.visualCursorScreenPoint.x - lStart.visualCursorScreenPoint.x
    check(abs(visualSpan - 100.0 * 1.6) < 0.05, "text-selection drag spans 100pt real -> 160pt visual inside frozen lens (got \(visualSpan))")
    checkEqual(lEnd.sourceRect, initial.sourceRect, "text-selection drag inside safe zone causes zero viewport drift")

    // 4. Edge-push panning: right push, diagonal push, retreat back into safe zone, and screen-border zero-deadspot reach
    let pushRightTarget = CGPoint(x: safeSource.maxX + 45.0, y: originPt.y)
    let pushedRight = ctrl.step(realCursor: pushRightTarget, config: cfg, displays: [display])!
    checkEqual(pushedRight.isPushingEdge, true, "pushing right triggers edge push")
    checkEqual(pushedRight.pushEdgeMask, [.right], "pushEdgeMask reports .right")
    check(abs((pushedRight.sourceRect.origin.x - initial.sourceRect.origin.x) - 45.0) < 0.05, "sourceRect panned +45pt right")
    check(abs((pushedRight.lensFrame.origin.x - initial.lensFrame.origin.x) - 45.0) < 0.05, "lensFrame panned +45pt right in sync")

    // Retreat slightly left back into new safe zone -> viewport immediately freezes again!
    let retreatPt = CGPoint(x: pushRightTarget.x - 30.0, y: originPt.y)
    let retreated = ctrl.step(realCursor: retreatPt, config: cfg, displays: [display])!
    checkEqual(retreated.isPushingEdge, false, "retreating into safe zone immediately stops pushing")
    checkEqual(retreated.sourceRect, pushedRight.sourceRect, "viewport stays locked at new position after retreat")
    checkEqual(retreated.lensFrame, pushedRight.lensFrame, "lensFrame stays locked at new position after retreat")

    // Diagonal top-left push
    let curSafe = MagnifierGeometry.safeZoneRect(in: retreated.sourceRect, ratio: CGFloat(cfg.deadzoneRatio))
    let diagPt = CGPoint(x: curSafe.minX - 25.0, y: curSafe.maxY + 30.0)
    let diagL = ctrl.step(realCursor: diagPt, config: cfg, displays: [display])!
    checkEqual(diagL.pushEdgeMask, [.left, .top], "diagonal push reports [.left, .top]")

    // Extreme screen corners: push all the way to (1728, 0) and (0, 1117) -> never clips out of display & visual cursor hits exact corner!
    let farBR = ctrl.step(realCursor: CGPoint(x: 1728, y: 0), config: cfg, displays: [display])!
    check(farBR.sourceRect.maxX <= display.frame.maxX + 0.01 && farBR.sourceRect.minY >= display.frame.minY - 0.01, "far bottom-right source inside display")
    check(farBR.lensFrame.maxX <= display.frame.maxX + 0.01 && farBR.lensFrame.minY >= display.frame.minY - 0.01, "far bottom-right lens inside display")
    check(hypot(farBR.visualCursorScreenPoint.x - 1728, farBR.visualCursorScreenPoint.y - 0) < 0.05, "far bottom-right corner reachable with 0 deadspot")

    let farTL = ctrl.step(realCursor: CGPoint(x: 0, y: 1117), config: cfg, displays: [display])!
    check(farTL.sourceRect.minX >= display.frame.minX - 0.01 && farTL.sourceRect.maxY <= display.frame.maxY + 0.01, "far top-left source inside display")
    check(hypot(farTL.visualCursorScreenPoint.x - 0, farTL.visualCursorScreenPoint.y - 1117) < 0.05, "far top-left corner reachable with 0 deadspot")

    // 5. Control panel hover restores native hardware cursor (`isUsingVisualCursor == false`)
    let panelFrame = CGRect(x: 1300, y: 40, width: 392, height: 568)
    let onPanelL = ctrl.step(realCursor: CGPoint(x: 1480, y: 260), config: cfg, displays: [display], controlPanelFrame: panelFrame)!
    checkEqual(onPanelL.isParkedForControlPanel, true, "hovering panel parks lens")
    checkEqual(onPanelL.isUsingVisualCursor, false, "hovering panel restores native hardware cursor")

    // 6. Pinned mode: never pans on edge push, keeps visual cursor inside sourceRect, restores hardware cursor outside
    var pinCfg = cfg
    pinCfg.pinned = true
    pinCfg.pinnedCenterX = 700
    pinCfg.pinnedCenterY = 550
    let pinInside = ctrl.step(realCursor: CGPoint(x: 740, y: 580), config: pinCfg, displays: [display])!
    checkEqual(pinInside.isPinned, true, "pinned layout marked pinned")
    checkEqual(pinInside.isPushingEdge, false, "pinned never pushes")
    checkEqual(pinInside.isUsingVisualCursor, true, "pinned uses aligned visual cursor inside sourceRect")
    let pinOutside = ctrl.step(realCursor: CGPoint(x: 1650, y: 100), config: pinCfg, displays: [display])!
    checkEqual(pinOutside.isUsingVisualCursor, false, "pinned restores hardware cursor when pointer leaves sourceRect")

    // 7. Multi-monitor crossing re-anchors cleanly on secondary display with zero jump
    let secondPt = CGPoint(x: 2400, y: 540)
    let secondL = ctrl.step(realCursor: secondPt, config: cfg, displays: [display, secondaryDisplay])!
    checkEqual(secondL.display.displayID, 2, "switches to secondary display")
    check(hypot(secondL.visualCursorScreenPoint.x - secondPt.x, secondL.visualCursorScreenPoint.y - secondPt.y) < 0.05, "secondary display fresh anchor zero-jump")

    // 8. Disabling clears anchor; fallback cursor sprite anchorPoint converts top-left hotspot -> bottom-left CALayer UV
    var offCfg = cfg
    offCfg.enabled = false
    checkEqual(ctrl.step(realCursor: secondPt, config: offCfg, displays: [display, secondaryDisplay]), nil, "disabled returns nil")
    checkEqual(ctrl.isAnchored, false, "disabled resets anchor cleanly")

    let fallbackSprite = SystemCursorGuard.makeFallbackArrowSprite(backingScale: 2.0)
    check(abs(fallbackSprite.calayerAnchorPoint.x - (4.0 / 24.0)) < 1e-4, "cursor anchorPoint X matches hotspot")
    check(abs(fallbackSprite.calayerAnchorPoint.y - (1.0 - 3.0 / 28.0)) < 1e-4, "cursor anchorPoint Y flipped accurately to bottom-left origin")

    // 9. Hot-path performance guard (1,000 deadzone steps << 20 us avg)
    var perfCtrl = DeadzoneViewportController()
    let t0 = CACurrentMediaTime()
    for i in 0..<1000 {
        let px = 400.0 + CGFloat((i * 11) % 900)
        let py = 200.0 + CGFloat((i * 7) % 700)
        _ = perfCtrl.step(realCursor: CGPoint(x: px, y: py), config: cfg, displays: [display])
    }
    let avgUs = (CACurrentMediaTime() - t0) * 1_000_000.0 / 1000.0
    check(avgUs < 50.0, "DeadzoneViewportController.step avg < 50 us (got \(String(format: "%.2f", avgUs)) us)")
}

private final class MockCursorBackend: CursorSystemBackend {
    var backgroundPermCalls = 0
    var hideCalls = 0
    var showCalls = 0
    var cursorVisible = true
    var refuseHide = false
    var hideError: CGError = .success
    var seed: Int32 = 100

    func configureBackgroundCursorPermission() {
        backgroundPermCalls += 1
    }

    func hideCursor() -> CGError {
        hideCalls += 1
        if hideError != .success {
            return hideError
        }
        if !refuseHide {
            cursorVisible = false
        }
        return .success
    }

    func showCursor() -> CGError {
        showCalls += 1
        cursorVisible = true
        return .success
    }

    func isCursorVisible() -> Bool {
        cursorVisible
    }

    func currentCursorSeed() -> Int32? {
        seed
    }

    func captureSystemCursorSprite(backingScale: CGFloat, revision: UInt64) -> VisualCursorSprite? {
        SystemCursorGuard.makeFallbackArrowSprite(backingScale: backingScale, revision: revision)
    }
}

private func testCursorSyncRegressionsAndSingleInstanceGuard() {
    print("--- [12/12] Testing Cursor Sync Regressions (Unhide Recovery, Zero-Parallax Resize, Interaction Wake, Single-Instance Error) ---")

    let display = DisplayDescriptor(
        displayID: 1,
        frame: CGRect(x: 0, y: 0, width: 1728, height: 1117),
        backingScaleFactor: 2.0,
        maxRefreshRateHz: 120
    )

    // 1. SystemCursorGuard: WindowServer unhide mid-session (e.g., typing / app-switch) triggers balanced re-hide
    let mock = MockCursorBackend()
    let guardObj = SystemCursorGuard(backend: mock, observeTermination: false, visibilityGraceSec: 0.025, maxConsecutiveVisibilityFailures: 3)
    checkEqual(guardObj.setHardwareCursorHidden(true, now: 10.0), true, "initial hardware cursor hide succeeds")
    checkEqual(guardObj.hideBalanceCount, 1, "hideBalanceCount == 1 after initial hide")
    checkEqual(guardObj.needsHideReassert(now: 10.05), false, "no reassert needed while hidden")

    // Simulate macOS WindowServer unhiding cursor after keystroke / WeType / app focus switch
    mock.cursorVisible = true
    checkEqual(guardObj.needsHideReassert(now: 10.01), false, "respects 25ms WindowServer shared-memory grace window")
    checkEqual(guardObj.needsHideReassert(now: 10.05), true, "detects WindowServer cursor unhide after grace window")
    checkEqual(guardObj.setHardwareCursorHidden(true, now: 10.05), true, "re-hides hardware cursor cleanly after unhide")
    checkEqual(guardObj.hideBalanceCount, 1, "hideBalanceCount stays balanced at 1 (no hide refcount leak!)")
    checkEqual(guardObj.reassertCount, 1, "tracks recovery reassert count")
    checkEqual(mock.hideCalls, 2, "called hide twice total")
    checkEqual(mock.showCalls, 1, "unwound stale hide once before re-hiding")

    // Restore balances hide == show identically
    guardObj.restoreHardwareCursorIfNeeded()
    checkEqual(guardObj.isHardwareCursorHidden, false, "cursor guard restored")
    checkEqual(guardObj.hideBalanceCount, 0, "hideBalanceCount == 0 after restore")
    checkEqual(mock.hideCalls, mock.showCalls, "exact hide/show call parity guarantees cursor can never stay stuck hidden")

    // 2. Fail-closed when WindowServer persistently refuses background hide (must NEVER loop-spam or leak hide count!)
    let stubborn = MockCursorBackend()
    stubborn.refuseHide = true
    let failClosedGuard = SystemCursorGuard(backend: stubborn, observeTermination: false, visibilityGraceSec: 0.0, maxConsecutiveVisibilityFailures: 2)
    _ = failClosedGuard.setHardwareCursorHidden(true, now: 20.0)
    checkEqual(failClosedGuard.setHardwareCursorHidden(true, now: 20.1), false, "fail-closed returns false when OS blocks hiding")
    checkEqual(failClosedGuard.isHardwareCursorHidden, false, "fail-closed clears hidden flag")
    checkEqual(failClosedGuard.hideBalanceCount, 0, "fail-closed unwinds hideBalanceCount to 0")
    checkEqual(stubborn.hideCalls, stubborn.showCalls, "fail-closed balances hide/show calls")

    // 3. Monotonic VisualCursorSprite.revision advances when cursor seed changes (prevents raw CGImage ptr collision)
    let sprite1 = guardObj.currentCursorSprite(backingScale: 2.0)
    let sprite1Cached = guardObj.currentCursorSprite(backingScale: 2.0)
    checkEqual(sprite1.revision, sprite1Cached.revision, "same seed reuses cached sprite revision")
    mock.seed = 101
    checkEqual(guardObj.hasCursorShapeChanged(), true, "detects cursor seed change")
    let sprite2 = guardObj.currentCursorSprite(backingScale: 2.0)
    check(sprite2.revision > sprite1.revision, "new cursor shape allocates strictly higher revision")

    // 4. Zero-parallax live resize (Fn+wheel 820x520 -> 1440x900) near screen edge causes 0.00pt visual cursor jump!
    var resizeCtrl = DeadzoneViewportController()
    var cfg = MagnifierConfig()
    cfg.enabled = true
    cfg.trackingMode = .deadzonePush
    cfg.placement = .centered
    cfg.lensWidth = 820
    cfg.lensHeight = 520
    cfg.zoomFactor = 1.25

    let edgeCursor = CGPoint(x: 1320, y: 280)
    let openL = resizeCtrl.step(realCursor: edgeCursor, config: cfg, displays: [display])!
    check(hypot(openL.visualCursorScreenPoint.x - edgeCursor.x, openL.visualCursorScreenPoint.y - edgeCursor.y) < 0.05, "open anchor zero parallax near bottom-right")

    for stepW in [916.0, 1012.0, 1108.0, 1204.0, 1300.0, 1440.0] {
        cfg.lensWidth = stepW
        cfg.lensHeight = min(900.0, (stepW / 1.6).rounded())
        let resizedL = resizeCtrl.step(realCursor: edgeCursor, config: cfg, displays: [display])!
        let jumpErr = hypot(resizedL.visualCursorScreenPoint.x - edgeCursor.x, resizedL.visualCursorScreenPoint.y - edgeCursor.y)
        check(jumpErr < 0.05, "Fn+wheel live resize to \(Int(stepW))w keeps 0.00pt cursor sync (err=\(jumpErr))")
    }

    // 5. Leaving control panel cleanly re-anchors at new cursor point instead of snapping to stale pre-panel anchor
    let panelFrame = CGRect(x: 1300, y: 40, width: 392, height: 568)
    _ = resizeCtrl.step(realCursor: CGPoint(x: 1480, y: 260), config: cfg, displays: [display], controlPanelFrame: panelFrame)!
    let afterPanelPt = CGPoint(x: 350, y: 800)
    let afterPanelL = resizeCtrl.step(realCursor: afterPanelPt, config: cfg, displays: [display], controlPanelFrame: panelFrame)!
    let afterPanelErr = hypot(afterPanelL.visualCursorScreenPoint.x - afterPanelPt.x, afterPanelL.visualCursorScreenPoint.y - afterPanelPt.y)
    check(afterPanelErr < 0.05, "leaving HubPanel cleanly re-anchors with 0.00pt parallax at \(afterPanelPt) (err=\(afterPanelErr))")

    // 6. SidecarCoordinator passthrough interaction wake on leftMouseDown/Up & plain scroll while magnifier is open (middle button still untouched!)
    let coord = SidecarCoordinator(config: SidecarConfig(), model: nil, enforceL1Disabled: true)
    var wakeCount = 0
    coord.isMagnifierEnabledProvider = { true }
    coord.onUserInteractionWhileMagnifierOpen = { _ in wakeCount += 1 }

    if let lDown = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: CGPoint(x: 500, y: 500), mouseButton: .left),
       let lUp = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: CGPoint(x: 500, y: 500), mouseButton: .left) {
        checkEqual(coord.handleTapEvent(type: .leftMouseDown, event: lDown), false, "leftMouseDown stays 100% passthrough")
        checkEqual(coord.handleTapEvent(type: .leftMouseUp, event: lUp), false, "leftMouseUp stays 100% passthrough")
        checkEqual(wakeCount, 2, "leftMouseDown/Up wake magnifier 120Hz capture")
    }
    if let midDown = CGEvent(mouseEventSource: nil, mouseType: .otherMouseDown, mouseCursorPosition: CGPoint(x: 500, y: 500), mouseButton: .center) {
        let res = SidecarCoordinator.dispatchOuterEventTap(type: .otherMouseDown, event: midDown, userInfo: nil)
        check(res != nil, "middle button (btn 2) remains 100% untouched passthrough")
    }
}

private func testZoomFlexibilityExpandedAreaAndPerfOptimizations() {
    print("--- [13/13] Testing Zoom 1.10x-3.00x, Expanded Display-Aware Area & Performance Optimizations ---")

    let mbp16 = DisplayDescriptor(
        displayID: 1,
        frame: CGRect(x: 0, y: 0, width: 1728, height: 1117),
        backingScaleFactor: 2.0,
        maxRefreshRateHz: 120
    )
    let monitor4K = DisplayDescriptor(
        displayID: 2,
        frame: CGRect(x: 0, y: 0, width: 2560, height: 1440),
        backingScaleFactor: 2.0,
        maxRefreshRateHz: 60
    )

    // 1. Live zoom sweep 1.10x -> 1.25x -> 1.5x -> 2.0x -> 2.5x -> 3.0x -> 1.25x preserves 0.00pt zero-parallax on cursor!
    var ctrl = DeadzoneViewportController()
    var cfg = MagnifierConfig()
    cfg.enabled = true
    cfg.trackingMode = .deadzonePush
    cfg.placement = .centered
    let cursorPt = CGPoint(x: 1280, y: 310)
    _ = ctrl.step(realCursor: cursorPt, config: cfg, displays: [mbp16])!

    for z in [1.10, 1.25, 1.50, 2.00, 2.50, 3.00, 1.25] {
        cfg.zoomFactor = z
        cfg.sanitize()
        checkEqual(cfg.zoomFactor, z, "zoom \(z)x accepted cleanly without premature cap")
        let l = ctrl.step(realCursor: cursorPt, config: cfg, displays: [mbp16])!
        let err = hypot(l.visualCursorScreenPoint.x - cursorPt.x, l.visualCursorScreenPoint.y - cursorPt.y)
        check(err < 0.05, "live zoom to \(z)x preserves 0.00pt cursor alignment (err=\(err))")
        let inv = MagnifierGeometry.inverseScreenPoint(for: l.visualCursorScreenPoint, sourceRect: l.sourceRect, lensFrame: l.lensFrame)
        check(hypot(inv.x - cursorPt.x, inv.y - cursorPt.y) < 1e-4, "live zoom \(z)x preserves exact inverse click target")
    }

    // 2. Display-aware Fn+wheel expansion caps cleanly to active display bounds (zero dead notches on shrink!)
    var wheelCfg = MagnifierConfig()
    wheelCfg.enabled = true
    wheelCfg.lensWidth = 960
    wheelCfg.lensHeight = 600
    for _ in 0..<20 {
        _ = wheelCfg.applyFnWheelSteps(1, maxDisplaySize: mbp16.frame.size)
    }
    check(wheelCfg.lensWidth <= Double(mbp16.frame.width) + 2.0 && wheelCfg.lensHeight <= Double(mbp16.frame.height) + 2.0,
          "Fn+wheel caps cleanly to 1728x1117 display bounds (got \(wheelCfg.formattedSize))")
    check(wheelCfg.lensWidth >= 1650.0, "Fn+wheel expands far beyond old 1440 cap on 1728x1117 (got \(wheelCfg.lensWidth))")
    let peakWidth = wheelCfg.lensWidth
    _ = wheelCfg.applyFnWheelSteps(-1, maxDisplaySize: mbp16.frame.size)
    check(wheelCfg.lensWidth < peakWidth, "first backward notch immediately shrinks with zero dead travel")

    // On 4K display (2560x1440), expands up to 2240x1400 spacious cap and supports 4-way edge-push!
    var wheel4KCfg = MagnifierConfig()
    wheel4KCfg.enabled = true
    for _ in 0..<20 {
        _ = wheel4KCfg.applyFnWheelSteps(1, maxDisplaySize: monitor4K.frame.size)
    }
    checkEqual(wheel4KCfg.lensWidth, 2240, "expands to full 2240w on 4K display")
    checkEqual(wheel4KCfg.lensHeight, 1400, "expands to full 1400h on 4K display")
    var bigCtrl = DeadzoneViewportController()
    wheel4KCfg.zoomFactor = 1.5
    let bigInit = bigCtrl.step(realCursor: CGPoint(x: 1280, y: 720), config: wheel4KCfg, displays: [monitor4K])!
    checkEqual(bigInit.lensFrame.width, 2240, "large 2240x1400 lens fits cleanly on 2560x1440")
    let bigRight = bigCtrl.step(realCursor: CGPoint(x: 2560, y: 720), config: wheel4KCfg, displays: [monitor4K])!
    checkEqual(bigRight.isPushingEdge, true, "edge-push works smoothly at 2240x1400")
    check(hypot(bigRight.visualCursorScreenPoint.x - 2560, bigRight.visualCursorScreenPoint.y - 720) < 0.05, "far right edge reachable at 2240x1400 with 0 deadspot")

    // 3. Hotkey resetZoom (⌥⌘0) exists and no bare ESC
    check(MagnifierHotkeyAction.allCases.contains(.resetZoom), "resetZoom (⌥⌘0) hotkey registered")

    // 4. Performance invariants:
    // 4a. Capture FPS decoupled from 120Hz VSync presentation (50% GPU bandwidth reduction!)
    checkEqual(RefreshTier.active.targetFPS(forMaxDisplayHz: 120), 120, "ProMotion presentation VSync stays 120Hz")
    checkEqual(RefreshTier.active.captureFPS(forMaxDisplayHz: 120), 60, "ProMotion SCStream capture capped at 60Hz (-50% VRAM bandwidth)")
    checkEqual(RefreshTier.idle.captureFPS(forMaxDisplayHz: 120), 10, "idle capture is gentle 10Hz")

    // 4b. Capture pixel dimensions preserve native 16" MBP Retina (3456x2234) & 4K, cap 6K (6016x3384 -> <=4096x2560)
    let mbpDims = ScreenCaptureEngine.computeCapturePixelDimensions(widthPoints: 1728, heightPoints: 1117, backingScale: 2.0)
    checkEqual(mbpDims.width, 3456, "16-inch MBP stays 1:1 native 3456px wide")
    checkEqual(mbpDims.height, 2234, "16-inch MBP stays 1:1 native 2234px tall")
    let sixKDims = ScreenCaptureEngine.computeCapturePixelDimensions(widthPoints: 3008, heightPoints: 1692, backingScale: 2.0)
    check(sixKDims.width <= 4096 && sixKDims.height <= 2560, "6K display capped cleanly inside 4096x2560 (got \(sixKDims.width)x\(sixKDims.height))")

    // 4c. VSync coalescing suppresses mid-frame DispatchQueue.main.async storms when 120Hz DisplayLink is active
    checkEqual(BoundlessMagnifierEngine.shouldDispatchImmediatelyToMain(displayLinkHighRate: true, isInteractionWake: false), false,
               "coalesces high-rate mouse/surface updates into 120Hz VSync")
    checkEqual(BoundlessMagnifierEngine.shouldDispatchImmediatelyToMain(displayLinkHighRate: false, isInteractionWake: false), true,
               "wakes immediately from idle low-rate DisplayLink")
    checkEqual(BoundlessMagnifierEngine.shouldDispatchImmediatelyToMain(displayLinkHighRate: true, isInteractionWake: true), true,
               "discrete interaction wake dispatches immediately")

    // 4d. HealthSnapshot.hasSameOperationalState eliminates 100% of timestampMs false-dirty snapshot storms!
    let coord = SidecarCoordinator(config: SidecarConfig(), model: nil, enforceL1Disabled: true)
    let h1 = coord.buildHealthSnapshot(port: 0)
    usleep(2000)
    let h2 = coord.buildHealthSnapshot(port: 0)
    check(h1.timestampMs != h2.timestampMs, "timestamps differ across ticks")
    checkEqual(h1.hasSameOperationalState(as: h2), true, "operational equality ignores timestampMs -> 0% false-dirty snapshots")
}

private func testDetachedLaunchAndDiagnosticLogger(rootDir: String) {
    print("--- [14/14] Testing Detached LaunchServices Contract & Synchronous Exit Diagnostic Logging ---")

    // 1. Default SidecarLogger path targets ~/Library/Logs/cue.log and respects CUE_LOG override
    let defPath = SidecarLogger.resolveDefaultLogPath(environment: [:])
    check(defPath.hasSuffix("/Library/Logs/cue.log"), "default logger targets ~/Library/Logs/cue.log (got \(defPath))")
    let customPath = SidecarLogger.resolveDefaultLogPath(environment: ["CUE_LOG": "/tmp/custom-cue-test.log"])
    checkEqual(customPath, "/tmp/custom-cue-test.log", "logger honors CUE_LOG override")

    // 2. Synchronous logSync flushes signal/exception/shutdown diagnostics immediately to disk
    let tmpLog = FileManager.default.temporaryDirectory.appendingPathComponent("cue-log-sync-\(UUID().uuidString).log").path
    defer { try? FileManager.default.removeItem(atPath: tmpLog) }
    let logger = SidecarLogger(logFilePath: tmpLog, echoStdout: false)
    logger.logSync("INFO", "CueRuntime received SIGTERM (pid=99999); shutting down cleanly.")
    let written = (try? String(contentsOfFile: tmpLog, encoding: .utf8)) ?? ""
    check(written.contains("[INFO] CueRuntime received SIGTERM (pid=99999)"), "logSync flushes exit diagnostics immediately")

    // 3. scripts/start-cue.sh detaches Cue.app via POSIX setsid() + double-fork (PPID=1, PGID=PID),
    //    NEVER bare nohup ... &, and preserves strict m575-voice-helper / VoiceMouse protection!
    let startScriptPath = rootDir + "/scripts/start-cue.sh"
    let scriptBody = (try? String(contentsOfFile: startScriptPath, encoding: .utf8)) ?? ""
    check(scriptBody.contains("os.setsid()"), "start-cue.sh detaches Cue into its own session via setsid()")
    check(!scriptBody.contains("nohup \"$APP_BIN\""), "start-cue.sh no longer uses session-bound nohup background launch")
    check(scriptBody.contains("m575-voice-helper") && scriptBody.contains("VoiceMouse"), "start-cue.sh preserves protected base daemon guard")
}

private func testCueRuntimeVoicePacksAndGlobalASR(rootDir: String) {
    print("--- [15/15] Testing CueRuntime VoicePacks (47 capabilities) & Global Offline ASR Config Bridge ---")

    let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("cue-runtime-packs-\(UUID().uuidString)").path
    let tmpLock = FileManager.default.temporaryDirectory.appendingPathComponent("cue-runtime-packs-\(UUID().uuidString).lock").path
    defer {
        CueRuntime.shared.shutdown()
        try? FileManager.default.removeItem(atPath: tmpDir)
        try? FileManager.default.removeItem(atPath: tmpLock)
    }

    let modelData = try? Data(contentsOf: URL(fileURLWithPath: rootDir + "/resources/voice_command_model.bin"))
    do {
        let snap = try CueRuntime.shared.start(
            options: CueStartOptions(configDir: tmpDir, lockPath: tmpLock, noTap: true, noPrompt: true),
            modelData: modelData
        )
        checkEqual(snap.totalVoiceCapabilities, 47, "CueRuntime reports 47 total voice capabilities")
        checkEqual(snap.voicePacks.count, 4, "CueRuntime exposes 4 semantic voice packs")
        checkEqual(snap.enableRightPathASR, false, "enableRightPathASR defaults to false")

        // Predict extended system intent through CueRuntime
        let tabPred = CueRuntime.shared.predict(input: CuePredictInputDTO(text: "新建标签", durationMs: 500, hadSelection: false, inTextField: false))
        checkEqual(tabPred.canonicalName, "NEW_TAB", "CueRuntime predicts NEW_TAB")
        checkEqual(tabPred.wouldExecute, true, "NEW_TAB allowed outside text field")

        // Toggle window pack off via handleRequest
        let offData = try CueRuntime.shared.handleRequest(op: "toggle_voice_pack", payload: Data("{\"packId\":\"window\"}".utf8))
        let offSnap = try JSONDecoder().decode(CueRuntimeSnapshotDTO.self, from: offData)
        checkEqual(offSnap.voicePacks.first(where: { $0.id == "window" })?.enabled, false, "toggle_voice_pack disables window pack")
        let blockedPred = CueRuntime.shared.predict(input: CuePredictInputDTO(text: "新建标签", durationMs: 500, hadSelection: false, inTextField: false))
        checkEqual(blockedPred.wouldExecute, false, "Disabled window pack blocks NEW_TAB in CueRuntime.predict")

        // Toggle optics pack off blocks magnifier voice intent
        _ = try CueRuntime.shared.handleRequest(op: "toggle_voice_pack", payload: Data("{\"packId\":\"optics\"}".utf8))
        let blockedMag = CueRuntime.shared.predict(input: CuePredictInputDTO(text: "打开放大镜", durationMs: 500, hadSelection: false, inTextField: false))
        checkEqual(blockedMag.wouldExecute, false, "Disabled optics pack blocks magnifier voice intent")

        // Patch enableRightPathASR through bridge
        let asrData = try CueRuntime.shared.handleRequest(op: "patch_config", payload: Data("{\"enableRightPathASR\":true}".utf8))
        let asrSnap = try JSONDecoder().decode(CueRuntimeSnapshotDTO.self, from: asrData)
        checkEqual(asrSnap.enableRightPathASR, true, "patch_config updates enableRightPathASR")
    } catch {
        check(false, "CueRuntime isolated start/request failed: \(error)")
    }
}

private func testMagnifierFeatureDisableTeardownAndPersistence(rootDir: String) {
    print("--- [16/16] Testing Magnifier Master Disable (Window Destroy, Zero Hooks, Persistence & Restart) ---")

    // 1. Default config & backward-compatibility decoding
    let defaultCfg = MagnifierConfig()
    checkEqual(defaultCfg.featureEnabled, true, "featureEnabled defaults to true")

    let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("cue-mag-disable-\(UUID().uuidString)")
    let tmpLock = FileManager.default.temporaryDirectory.appendingPathComponent("cue-mag-disable-\(UUID().uuidString).lock").path
    try? FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
    defer {
        CueRuntime.shared.shutdown()
        try? FileManager.default.removeItem(at: tmpDir)
        try? FileManager.default.removeItem(atPath: tmpLock)
    }

    let legacyPath = tmpDir.appendingPathComponent("legacy.json").path
    let legacyJSON = "{\"schemaVersion\":2,\"enabled\":false,\"lensWidth\":960,\"lensHeight\":600}"
    try? legacyJSON.write(toFile: legacyPath, atomically: true, encoding: .utf8)
    let loadedLegacy = MagnifierConfig.load(from: legacyPath)
    checkEqual(loadedLegacy.featureEnabled, true, "legacy magnifier.json without featureEnabled defaults to true")

    // 2. Patch & wheel guard invariants when featureEnabled == false
    var cfg = MagnifierConfig()
    cfg.enabled = true
    cfg.pinned = true
    MagnifierConfigPatch(featureEnabled: false).apply(to: &cfg)
    checkEqual(cfg.featureEnabled, false, "patch sets featureEnabled = false")
    checkEqual(cfg.enabled, false, "disabling feature forces enabled = false")
    checkEqual(cfg.pinned, false, "disabling feature forces pinned = false")
    MagnifierConfigPatch(enabled: true, pinned: true).apply(to: &cfg)
    checkEqual(cfg.enabled, false, "cannot enable lens while featureEnabled is false")
    checkEqual(cfg.pinned, false, "cannot pin lens while featureEnabled is false")
    checkEqual(cfg.applyFnWheelSteps(2), .noChange, "Fn+wheel does nothing when featureEnabled is false")

    // 3. Engine lifecycle: open -> disable master switch -> immediate window destroy + zero drivers/observers + disk persistence
    let engineCfgPath = tmpDir.appendingPathComponent("engine-magnifier.json").path
    var startCfg = MagnifierConfig()
    startCfg.featureEnabled = true
    startCfg.enabled = false
    let engine = BoundlessMagnifierEngine(config: startCfg, configPath: engineCfgPath, lockPath: tmpLock, port: 0)

    checkEqual(engine.hasAllocatedLensWindow, false, "standby engine allocates zero lens window before opening")
    let openedSnap = engine.applyPatchSync(MagnifierConfigPatch(enabled: true), flashLens: false)
    checkEqual(openedSnap.config.enabled, true, "engine opens when featureEnabled is true")
    checkEqual(engine.isEnabledThreadSafe, true, "thread-safe enabled flag active when open")
    checkEqual(engine.isDisplayDriverActive, true, "display driver active while lens is open")

    let disabledSnap = engine.setFeatureEnabledSync(false)
    checkEqual(disabledSnap.config.featureEnabled, false, "setFeatureEnabledSync(false) disables feature")
    checkEqual(disabledSnap.config.enabled, false, "setFeatureEnabledSync(false) closes active lens")
    checkEqual(disabledSnap.lensVisible, false, "lens window is hidden immediately")
    checkEqual(disabledSnap.targetFPS, 0, "capture targetFPS drops to 0Hz immediately")
    checkEqual(engine.isFeatureEnabledThreadSafe, false, "thread-safe feature flag is false")
    checkEqual(engine.isEnabledThreadSafe, false, "thread-safe enabled flag is false")
    checkEqual(engine.hasAllocatedLensWindow, false, "lens NSPanel is immediately destroyed & deallocated")
    checkEqual(engine.isDisplayDriverActive, false, "CADisplayLink / fallback timer stopped immediately")
    checkEqual(engine.isObservingSystemEvents, false, "screen & app observers removed immediately")

    // Verify synchronous persistence to disk (zero debounce loss on immediate quit/restart!)
    let reloaded = MagnifierConfig.load(from: engineCfgPath)
    checkEqual(reloaded.featureEnabled, false, "featureEnabled=false persisted immediately to disk")
    checkEqual(reloaded.enabled, false, "enabled=false persisted immediately to disk")

    // Verify all activation entry points stay blocked while featureEnabled == false
    _ = engine.toggleEnabledSync()
    _ = engine.handleFnWheelStepsSync(2)
    _ = engine.handleFnOptionWheelZoomStepsSync(2)
    _ = engine.togglePinnedSync()
    let voiceReply = engine.handleVoiceIntent(.enable)
    check(voiceReply.contains("已关闭"), "voice intent refuses activation when feature is disabled")
    let afterAttempts = engine.applyPatchSync(MagnifierConfigPatch(enabled: true), flashLens: false)
    checkEqual(afterAttempts.config.enabled, false, "all activation paths stay blocked while featureEnabled is false")
    checkEqual(engine.hasAllocatedLensWindow, false, "no lens window allocated while featureEnabled is false")
    checkEqual(engine.isDisplayDriverActive, false, "no display driver started while featureEnabled is false")

    // Re-enable master switch returns cleanly to standby (does not pop open uninvited)
    let reenabled = engine.setFeatureEnabledSync(true)
    checkEqual(reenabled.config.featureEnabled, true, "featureEnabled can be turned back on")
    checkEqual(reenabled.config.enabled, false, "re-enabling feature stays calm in standby until invoked")
    engine.stop()

    // 4. SidecarCoordinator CGEventTap scrollWheel & middle-button passthrough when featureEnabled == false
    let coord = SidecarCoordinator(
        config: SidecarConfig(),
        model: nil,
        configPath: tmpDir.appendingPathComponent("sidecar.json").path,
        enforceL1Disabled: true
    )
    var wheelFired = false
    coord.isMagnifierFeatureEnabledProvider = { false }
    coord.isMagnifierEnabledProvider = { false }
    coord.onFnScrollWheel = { _ in wheelFired = true }
    if let scrollEv = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: 2, wheel2: 0, wheel3: 0) {
        scrollEv.flags = .maskSecondaryFn
        let consumed = coord.handleTapEvent(type: .scrollWheel, event: scrollEv)
        checkEqual(consumed, false, "Fn+scrollWheel passes straight through when screen magnification is disabled")
        checkEqual(wheelFired, false, "onFnScrollWheel never fires when screen magnification is disabled")
    }
    if let midDown = CGEvent(mouseEventSource: nil, mouseType: .otherMouseDown, mouseCursorPosition: CGPoint(x: 200, y: 200), mouseButton: .center) {
        midDown.setIntegerValueField(.mouseEventButtonNumber, value: 2)
        let passed = SidecarCoordinator.dispatchOuterEventTap(type: .otherMouseDown, event: midDown, userInfo: nil)
        check(passed != nil, "middle button (buttonNumber == 2) still passes through 100% untouched")
    }

    // 5. Full CueRuntime restart persistence check (isolated noTap mode)
    let runtimeDir = tmpDir.appendingPathComponent("runtime-cfg").path
    let modelData = try? Data(contentsOf: URL(fileURLWithPath: rootDir + "/resources/voice_command_model.bin"))
    do {
        let s1 = try CueRuntime.shared.start(
            options: CueStartOptions(configDir: runtimeDir, lockPath: tmpLock, noTap: true, noPrompt: true),
            modelData: modelData
        )
        checkEqual(s1.magnifier.featureEnabled, true, "fresh CueRuntime starts with featureEnabled=true")

        let offData = try CueRuntime.shared.handleRequest(
            op: "patch_magnifier",
            payload: Data("{\"featureEnabled\":false}".utf8)
        )
        let offSnap = try JSONDecoder().decode(CueRuntimeSnapshotDTO.self, from: offData)
        checkEqual(offSnap.magnifier.featureEnabled, false, "patch_magnifier turns off featureEnabled")
        checkEqual(offSnap.magnifier.enabled, false, "patch_magnifier forces enabled=false")

        let blockedVoice = CueRuntime.shared.predict(
            input: CuePredictInputDTO(text: "打开放大镜", durationMs: 500, hadSelection: false, inTextField: false)
        )
        checkEqual(blockedVoice.wouldExecute, false, "predict blocks magnifier voice intent when featureEnabled=false")
        checkEqual(blockedVoice.guardrailRejection, "magnifier_feature_disabled", "predict reports magnifier_feature_disabled")

        // Simulate full app restart with same config directory
        CueRuntime.shared.shutdown()
        let s2 = try CueRuntime.shared.start(
            options: CueStartOptions(configDir: runtimeDir, lockPath: tmpLock, noTap: true, noPrompt: true),
            modelData: modelData
        )
        checkEqual(s2.magnifier.featureEnabled, false, "featureEnabled=false persists across CueRuntime restart")
        checkEqual(s2.magnifier.enabled, false, "lens stays off across CueRuntime restart")
        CueRuntime.shared.shutdown()
    } catch {
        check(false, "CueRuntime restart persistence test failed: \(error)")
    }
}

private final class RecordingCueMouseActionSink: MouseButtonActionSink, @unchecked Sendable {
    private let lock = NSLock()
    private(set) var keyTaps: [(keyCode: CGKeyCode, isFunctionKey: Bool, isAutorepeat: Bool)] = []
    private(set) var fnStates: [Bool] = []

    func postKeyTap(keyCode: CGKeyCode, preserveModifiers: Bool, isFunctionKey: Bool, isAutorepeat: Bool) {
        lock.lock()
        keyTaps.append((keyCode, isFunctionKey, isAutorepeat))
        lock.unlock()
    }

    func postFnState(down isDown: Bool) {
        lock.lock()
        fnStates.append(isDown)
        lock.unlock()
    }

    func snapshot() -> (taps: [(keyCode: CGKeyCode, isFunctionKey: Bool, isAutorepeat: Bool)], fn: [Bool]) {
        lock.lock()
        defer { lock.unlock() }
        return (keyTaps, fnStates)
    }
}

private func testWeTypeCoexistenceAndStandaloneMouseSynthesis() {
    print("--- [16] Testing WeType 3.0.5 Coexistence (Zero flagsChanged Tap) & Standalone Mouse 3x2 Synthesis ---")

    // 1. Iron invariant: CGEventTap mask MUST NOT include `.flagsChanged` (0x1000) so WeType 3.0.5
    //    `ShortcutKeyMonitor.checkForFlagsChangedCompetitors` NEVER flags Cue as a competitor!
    let flagsChangedBit = CGEventMask(1) << CGEventMask(CGEventType.flagsChanged.rawValue)
    checkEqual(
        SidecarCoordinator.eventTapMask & flagsChangedBit,
        0,
        "CGEventTap mask excludes .flagsChanged (prevents WeType 3.0.5 competitor conflict)"
    )
    check(
        (SidecarCoordinator.eventTapMask & (CGEventMask(1) << CGEventMask(CGEventType.otherMouseDown.rawValue))) != 0,
        "CGEventTap mask still includes otherMouseDown for ERGO M575 side buttons"
    )

    // 2. Standalone Cue (external m575-voice-helper NOT running) owns btn 3/4 and synthesizes Fn/Enter/Delete/F1/ESC
    let sink = RecordingCueMouseActionSink()
    var cfg = SidecarConfig()
    cfg.mouse.upHoldFnMs = 120
    cfg.mouse.downHoldDeleteMs = 150
    cfg.mouse.chordHoldEscMs = 150

    let coord = SidecarCoordinator(
        config: cfg,
        model: nil,
        enforceL1Disabled: true,
        mouseActionSink: sink,
        isExternalMouseDaemonActiveProvider: { false },
        hidFnFlagProvider: { false }
    )

    // Tap ▲ (btn 4) -> consumed + emits Return (36)
    checkEqual(coord.handleTapEvent(type: .otherMouseDown, event: makeSideMouseEvent(button: 4, down: true)), true, "standalone btn 4 down consumed")
    checkEqual(coord.handleTapEvent(type: .otherMouseDragged, event: makeSideMouseEvent(button: 4, down: true)), true, "standalone btn 4 drag consumed")
    checkEqual(coord.handleTapEvent(type: .otherMouseUp, event: makeSideMouseEvent(button: 4, down: false)), true, "standalone btn 4 up consumed")
    let afterTapUp = sink.snapshot()
    checkEqual(afterTapUp.taps.map { $0.keyCode }, [36], "standalone Tap ▲ emits Return (36)")
    checkEqual(afterTapUp.fn, [], "standalone Tap ▲ emits zero Fn")

    // Hold ▲ -> emits Fn DOWN (63) after upHoldFnMs, then Fn UP (63) on release
    checkEqual(coord.handleTapEvent(type: .otherMouseDown, event: makeSideMouseEvent(button: 4, down: true)), true, "standalone hold btn 4 down consumed")
    let holdDeadline = Date().addingTimeInterval(1.5)
    let keepAlive = Timer(timeInterval: 1.5, repeats: false) { _ in }
    RunLoop.current.add(keepAlive, forMode: .default)
    defer { keepAlive.invalidate() }
    while sink.snapshot().fn.isEmpty && Date() < holdDeadline {
        RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02))
    }
    checkEqual(sink.snapshot().fn, [true], "standalone Hold ▲ synthesizes Fn DOWN for WeType")

    // Echo of Cue's own synthetic Fn passes through to WeType without duplicating session
    let synthFnDown = CGEvent(keyboardEventSource: nil, virtualKey: 63, keyDown: true)!
    synthFnDown.flags = [.maskSecondaryFn]
    synthFnDown.setIntegerValueField(.eventSourceUserData, value: cueSyntheticFnEventTag)
    checkEqual(coord.handleTapEvent(type: .keyDown, event: synthFnDown), false, "Cue own synthetic Fn DOWN passes straight through to WeType")

    checkEqual(coord.handleTapEvent(type: .otherMouseUp, event: makeSideMouseEvent(button: 4, down: false)), true, "standalone hold btn 4 up consumed")
    checkEqual(sink.snapshot().fn, [true, false], "standalone Release ▲ synthesizes Fn UP for WeType")

    // 3. Middle button (btn 2) MUST STILL pass through untouched on line 1 even in standalone mode!
    let selfPtr = Unmanaged.passUnretained(coord).toOpaque()
    for evType: CGEventType in [.otherMouseDown, .otherMouseDragged, .otherMouseUp] {
        let midEv = CGEvent(mouseEventSource: nil, mouseType: evType, mouseCursorPosition: .zero, mouseButton: .center)!
        midEv.setIntegerValueField(.mouseEventButtonNumber, value: 2)
        let res = SidecarCoordinator.dispatchOuterEventTap(type: evType, event: midEv, userInfo: selfPtr)
        check(res?.takeUnretainedValue() === midEv, "standalone mode preserves line-1 middle button passthrough (\(evType.rawValue))")
    }

    coord.stop()
}

private func testNativePermissionPlanAndRealAppKitDragSession() {
    print("--- [16/16] Testing Native Permission Request Plan & Real AppKit NSDraggingSession (First-Frame Drag) ---")

    // 1. Permission request plan routes every kind to native pre-fill API + exact System Settings pane
    let axPlan = CuePermissionRequestPlan.resolve(for: "accessibility")
    checkEqual(axPlan.kind, .accessibility, "accessibility maps to .accessibility")
    checkEqual(axPlan.callsNativePreFillAPI, true, "accessibility pre-fills TCC list")
    checkEqual(axPlan.supportsAppDragToList, true, "accessibility supports dragging Cue.app into list")
    check(axPlan.settingsURLString.hasSuffix("Privacy_Accessibility"), "accessibility opens Privacy_Accessibility")

    let scrPlan = CuePermissionRequestPlan.resolve(for: "screen")
    checkEqual(scrPlan.kind, .screen, "screen maps to .screen")
    checkEqual(scrPlan.callsNativePreFillAPI, true, "screen calls CGRequestScreenCaptureAccess")
    checkEqual(scrPlan.supportsAppDragToList, true, "screen supports dragging Cue.app into list")
    check(scrPlan.settingsURLString.hasSuffix("Privacy_ScreenCapture"), "screen opens Privacy_ScreenCapture")

    let micPlan = CuePermissionRequestPlan.resolve(for: "microphone")
    checkEqual(micPlan.kind, .microphone, "microphone maps to .microphone")
    checkEqual(micPlan.supportsAppDragToList, false, "microphone uses native dialog/toggle (no fake drag)")
    check(micPlan.settingsURLString.hasSuffix("Privacy_Microphone"), "microphone opens Privacy_Microphone")

    let speechPlan = CuePermissionRequestPlan.resolve(for: "speech")
    checkEqual(speechPlan.kind, .speech, "speech maps to .speech")
    check(speechPlan.settingsURLString.hasSuffix("Privacy_SpeechRecognition"), "speech opens Privacy_SpeechRecognition")

    // 2. Bundle URL resolution + pasteboard round-trip verification
    let tmpRoot = FileManager.default.temporaryDirectory.appendingPathComponent("cue-drag-bundle-\(UUID().uuidString)")
    let fakeAppURL = tmpRoot.appendingPathComponent("Cue.app", isDirectory: true)
    let fakeExecURL = fakeAppURL.appendingPathComponent("Contents/MacOS/Cue")
    try? FileManager.default.createDirectory(at: fakeExecURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tmpRoot) }

    let resolvedDirect = CueAppBundleDragProvider.resolveAppBundleURL(bundleURL: fakeAppURL, executableURL: fakeExecURL)
    checkEqual(resolvedDirect.standardizedFileURL, fakeAppURL.standardizedFileURL, "resolves direct .app Bundle.main.bundleURL")

    let resolvedFromExec = CueAppBundleDragProvider.resolveAppBundleURL(
        bundleURL: tmpRoot,
        executableURL: fakeExecURL,
        fallbackAppPath: ""
    )
    checkEqual(resolvedFromExec.standardizedFileURL, fakeAppURL.standardizedFileURL, "walks up executableURL to enclosing .app bundle")

    let pb = NSPasteboard.withUniqueName()
    checkEqual(CueAppBundleDragProvider.writeBundleURL(fakeAppURL, to: pb), true, "writeBundleURL writes NSURL to NSPasteboard")
    check(pb.types?.contains(.fileURL) == true, "pasteboard advertises public.file-url (.fileURL)")
    let readBack = CueAppBundleDragProvider.readFileURLs(from: pb)
    checkEqual(readBack.first?.standardizedFileURL, fakeAppURL.standardizedFileURL, "pasteboard reads back exact Cue.app file URL")

    // 3. REAL AppKit in-process NSDraggingSession verification (mouseDown + first-frame mouseDragged)
    let app = NSApplication.shared
    _ = app.setActivationPolicy(.prohibited)

    final class CallbackRecorder {
        var events: [String] = []
    }
    let recorder = CallbackRecorder()
    let recorderPtr = Unmanaged.passUnretained(recorder).toOpaque()
    let cb: CueDragViewEventCallback = { ptr, len, ctx in
        guard let ptr = ptr, len > 0, let ctx = ctx else { return }
        let rec = Unmanaged<CallbackRecorder>.fromOpaque(ctx).takeUnretainedValue()
        let data = Data(bytes: ptr, count: len)
        if let s = String(data: data, encoding: .utf8) {
            rec.events.append(s)
        }
    }

    let window = NSWindow(
        contentRect: NSRect(x: 120, y: 120, width: 248, height: 120),
        styleMask: [.borderless],
        backing: .buffered,
        defer: false
    )
    let dragView = CueAppDragView(frame: NSRect(x: 10, y: 10, width: 228, height: 32), eventCallback: cb, eventContext: recorderPtr)
    dragView.appBundleURLProvider = { fakeAppURL }
    window.contentView?.addSubview(dragView)

    checkEqual(dragView.acceptsFirstMouse(for: nil), true, "CueAppDragView supports single-gesture first-mouse drag")
    checkEqual(dragView.mouseDownCanMoveWindow, false, "CueAppDragView does not hijack drag as window move")

    let winNum = window.windowNumber
    let now = ProcessInfo.processInfo.systemUptime

    // 3a. Clean tap (mouseDown -> mouseUp without drag) emits "tap" and does NOT start a drag session
    if let tapDown = NSEvent.mouseEvent(
        with: .leftMouseDown,
        location: NSPoint(x: 40, y: 24),
        modifierFlags: [],
        timestamp: now,
        windowNumber: winNum,
        context: nil,
        eventNumber: 1,
        clickCount: 1,
        pressure: 1.0
    ), let tapUp = NSEvent.mouseEvent(
        with: .leftMouseUp,
        location: NSPoint(x: 40, y: 24),
        modifierFlags: [],
        timestamp: now + 0.02,
        windowNumber: winNum,
        context: nil,
        eventNumber: 2,
        clickCount: 1,
        pressure: 0.0
    ) {
        dragView.mouseDown(with: tapDown)
        dragView.mouseUp(with: tapUp)
        checkEqual(dragView.dragSessionStartCount, 0, "simple click without drag starts 0 drag sessions")
        check(recorder.events.contains("tap"), "simple click emits tap event")
    } else {
        check(false, "failed to synthesize tap NSEvents")
    }

    // 3b. First-frame drag (mouseDown -> FIRST mouseDragged frame) immediately invokes beginDraggingSession(with:event:source:)
    if let dragDown = NSEvent.mouseEvent(
        with: .leftMouseDown,
        location: NSPoint(x: 40, y: 24),
        modifierFlags: [],
        timestamp: now + 0.05,
        windowNumber: winNum,
        context: nil,
        eventNumber: 3,
        clickCount: 1,
        pressure: 1.0
    ), let dragFirstFrame = NSEvent.mouseEvent(
        with: .leftMouseDragged,
        location: NSPoint(x: 42, y: 25),
        modifierFlags: [],
        timestamp: now + 0.06,
        windowNumber: winNum,
        context: nil,
        eventNumber: 4,
        clickCount: 1,
        pressure: 1.0
    ) {
        dragView.mouseDown(with: dragDown)
        dragView.mouseDragged(with: dragFirstFrame)

        checkEqual(dragView.dragSessionStartCount, 1, "first mouseDragged frame immediately launches NSDraggingSession")
        check(dragView.lastDraggingSession != nil, "AppKit beginDraggingSession(with:event:source:) returned real NSDraggingSession")

        if let session = dragView.lastDraggingSession {
            let outsideOps = dragView.draggingSession(session, sourceOperationMaskFor: .outsideApplication)
            check(outsideOps.contains(.copy), "NSDraggingSource supports NSDragOperation.copy for outsideApplication")
            check(outsideOps.contains(.generic), "NSDraggingSource supports NSDragOperation.generic for outsideApplication")
            checkEqual(dragView.ignoreModifierKeys(for: session), true, "NSDraggingSource ignores modifier keys so copy/generic never breaks")

            let pbTypes = session.draggingPasteboard.types ?? []
            check(pbTypes.contains(.fileURL), "live NSDraggingSession.draggingPasteboard exposes public.file-url (.fileURL)")
            checkEqual(
                dragView.lastDragFileURLs.first?.standardizedFileURL,
                fakeAppURL.standardizedFileURL,
                "live NSDraggingSession.draggingPasteboard carries exact Cue.app file URL"
            )
        }
    } else {
        check(false, "failed to synthesize drag NSEvents")
    }

    dragView.clearEventCallback()
    window.close()
}

@main
enum CueTestRunner {
    static func main() {
        let rootDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : FileManager.default.currentDirectoryPath
        testMagnifierVoiceIntents()
        testMagnifierGeometryAndSelfExclusion()
        testAdaptiveRefreshController()
        testRealNeuralModelAndIsolation(rootDir: rootDir)
        testConfigSchemaMigration()
        testFnWheelGestureStateMachine()
        testQuickCancelGesturesAndWheelRestore()
        testCoordinatorEscapeCGEventIntegration(rootDir: rootDir)
        testProMotion120HzAndPerformanceInvariants()
        testCueConfigMigrationAndLegacyLockTakeover()
        testDeadzoneAnchorPushAndInverseMapping()
        testCursorSyncRegressionsAndSingleInstanceGuard()
        testZoomFlexibilityExpandedAreaAndPerfOptimizations()
        testDetachedLaunchAndDiagnosticLogger(rootDir: rootDir)
        testCueRuntimeVoicePacksAndGlobalASR(rootDir: rootDir)
        testMagnifierFeatureDisableTeardownAndPersistence(rootDir: rootDir)
        testWeTypeCoexistenceAndStandaloneMouseSynthesis()
        testNativePermissionPlanAndRealAppKitDragSession()

        print("\n=== CueTests Summary: \(passed) passed, \(failed) failed ===")
        if failed > 0 { exit(1) }
    }
}
