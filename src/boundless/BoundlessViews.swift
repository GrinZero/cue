import Cocoa
import SwiftUI

// MARK: - Root Container (Zero Window Chrome, Multicoated Floating Glass)

struct BoundlessRootView: View {
    @ObservedObject var viewModel: BoundlessViewModel

    var body: some View {
        let cornerRadius: CGFloat = viewModel.isExpanded ? 26 : 29

        ZStack {
            // Optical Glass Artifact Shell
            ZStack {
                OpticalBlurBackdrop(material: .hudWindow, blendingMode: .behindWindow, cornerRadius: cornerRadius)

                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(BoundlessTheme.glassVoid.opacity(viewModel.isExpanded ? 0.68 : 0.62))

                // Subtle top specular anti-reflective lens sheen
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(BoundlessTheme.topSpecularSheen)

                // Signature multicoated glass rim (1px iridescent prism bevel)
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        viewModel.isListeningFn
                            ? BoundlessTheme.activeListeningRimGradient
                            : BoundlessTheme.multicoatRimGradient,
                        lineWidth: viewModel.isListeningFn ? 1.5 : 1.0
                    )

                // Content morphs seamlessly inside the same glass body (Spatial Continuity)
                if viewModel.isExpanded {
                    MicroDeckView(viewModel: viewModel)
                        .transition(.opacity)
                } else {
                    AmbientCapsuleView(viewModel: viewModel)
                        .transition(.opacity)
                }
            }
            .frame(
                width: viewModel.isExpanded ? BoundlessTheme.deckSize.width : BoundlessTheme.capsuleSize.width,
                height: viewModel.isExpanded ? BoundlessTheme.deckSize.height : BoundlessTheme.capsuleSize.height
            )
            // Soft floating ambient optical shadow + subtle active aura
            .shadow(
                color: viewModel.isListeningFn
                    ? BoundlessTheme.focalAmber.opacity(0.32)
                    : (viewModel.magnifier.config.enabled ? BoundlessTheme.opticCyan.opacity(0.18) : Color.black.opacity(0.45)),
                radius: viewModel.isListeningFn ? 18 : 14,
                x: 0,
                y: 6
            )
            .shadow(color: Color.black.opacity(0.36), radius: 5, x: 0, y: 2)
            .animation(
                viewModel.reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.86),
                value: viewModel.isExpanded
            )
            .animation(
                viewModel.reduceMotion ? nil : .easeInOut(duration: 0.18),
                value: viewModel.isListeningFn
            )
        }
        .padding(BoundlessTheme.shadowPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.clear)
    }
}

// MARK: - Signature Element: Living Optical-Acoustic Fn Aperture Orb

struct OpticalApertureOrb: View {
    let isListening: Bool
    let isEnabled: Bool
    let isLiveMode: Bool
    let isMagnifierActive: Bool
    let reduceMotion: Bool
    var size: CGFloat = 40

    var body: some View {
        TimelineView(.animation(minimumInterval: reduceMotion ? 1.0 : (isListening ? 1.0 / 60.0 : 1.0 / 24.0))) { timeline in
            let t = reduceMotion ? 0.0 : timeline.date.timeIntervalSinceReferenceDate
            Canvas { ctx, canvasSize in
                let center = CGPoint(x: canvasSize.width * 0.5, y: canvasSize.height * 0.5)
                let radius = min(canvasSize.width, canvasSize.height) * 0.5

                // Outer acoustic halo when Fn is pressed
                if isListening {
                    let pulse = 0.5 + 0.5 * sin(t * 7.5)
                    let outerR = radius - 1.5
                    let haloRect = CGRect(x: center.x - outerR, y: center.y - outerR, width: outerR * 2, height: outerR * 2)
                    ctx.stroke(
                        Path(ellipseIn: haloRect),
                        with: .color(BoundlessTheme.focalAmber.opacity(0.45 + 0.45 * pulse)),
                        lineWidth: 2.0
                    )

                    // Fluid 3-arc rotating acoustic wave
                    for i in 0..<3 {
                        let baseAngle = t * 3.6 + Double(i) * (.pi * 2.0 / 3.0)
                        var arc = Path()
                        arc.addArc(
                            center: center,
                            radius: radius - 4.2,
                            startAngle: .radians(baseAngle),
                            endAngle: .radians(baseAngle + 1.05),
                            clockwise: false
                        )
                        let color = (i == 0) ? BoundlessTheme.focalAmber : BoundlessTheme.opticCyan
                        ctx.stroke(arc, with: .color(color.opacity(0.92)), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
                    }
                } else {
                    // Ambient precision camera aperture ring
                    let breathe = 0.5 + 0.5 * sin(t * 1.6)
                    let ringColor: Color = !isEnabled
                        ? BoundlessTheme.mistSlate.opacity(0.35)
                        : (isLiveMode ? BoundlessTheme.opticCyan : BoundlessTheme.focalAmber)

                    let outerR = radius - 2.0
                    ctx.stroke(
                        Path(ellipseIn: CGRect(x: center.x - outerR, y: center.y - outerR, width: outerR * 2, height: outerR * 2)),
                        with: .color(ringColor.opacity(isEnabled ? (0.38 + 0.24 * breathe) : 0.22)),
                        lineWidth: 1.15
                    )

                    // Slow orbiting optical multicoat glint
                    let angle = t * 0.65
                    var glint = Path()
                    glint.addArc(
                        center: center,
                        radius: outerR,
                        startAngle: .radians(angle),
                        endAngle: .radians(angle + 0.85),
                        clockwise: false
                    )
                    ctx.stroke(
                        glint,
                        with: .color(BoundlessTheme.prismEdge.opacity(isEnabled ? 0.82 : 0.25)),
                        style: StrokeStyle(lineWidth: 1.4, lineCap: .round)
                    )
                }

                // Inner dark optical glass pupil
                let innerR = radius - 6.5
                let pupilRect = CGRect(x: center.x - innerR, y: center.y - innerR, width: innerR * 2, height: innerR * 2)
                let fillTint: Color = isListening
                    ? BoundlessTheme.focalAmber.opacity(0.24)
                    : (isMagnifierActive ? BoundlessTheme.opticCyan.opacity(0.16) : BoundlessTheme.glassVoid.opacity(0.75))
                ctx.fill(Path(ellipseIn: pupilRect), with: .color(fillTint))
                ctx.stroke(Path(ellipseIn: pupilRect), with: .color(BoundlessTheme.prismEdge.opacity(0.22)), lineWidth: 0.75)
            }
            .overlay {
                Text("Fn")
                    .font(.system(size: size * 0.33, weight: .bold, design: .rounded))
                    .foregroundColor(
                        isListening
                            ? BoundlessTheme.focalAmber
                            : (isEnabled ? BoundlessTheme.porcelainInk : BoundlessTheme.mistSlate)
                    )
            }
        }
        .frame(width: size, height: size)
    }
}

// MARK: - State 0: Ambient Capsule (Tiny, Self-Explaining Floating Artifact)

struct AmbientCapsuleView: View {
    @ObservedObject var viewModel: BoundlessViewModel
    @State private var hoveringOptics: Bool = false

    var body: some View {
        HStack(spacing: 10) {
            // 1. Living Fn Aperture Orb — single click cycles Live / Preview / Pause
            Button(action: { viewModel.cycleCoreMode() }) {
                OpticalApertureOrb(
                    isListening: viewModel.isListeningFn,
                    isEnabled: viewModel.sidecarConfig.copilotEnabled,
                    isLiveMode: viewModel.sidecarConfig.executionMode == .live,
                    isMagnifierActive: viewModel.magnifier.config.enabled,
                    reduceMotion: viewModel.reduceMotion,
                    size: 40
                )
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("单击切换：实时执行 / 仅预览 / 暂停")

            // 2. Self-Explaining Intent Ribbon — click to fluidly expand Micro-Deck
            Button(action: { viewModel.setExpanded(true, tab: .intent) }) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        if viewModel.hasMissingPermission {
                            Circle()
                                .fill(BoundlessTheme.focalAmber)
                                .frame(width: 6, height: 6)
                        }
                        Text(viewModel.primaryStatusHeadline)
                            .font(BoundlessTheme.bodyTitle(12.8))
                            .foregroundColor(
                                viewModel.isListeningFn
                                    ? BoundlessTheme.focalAmber
                                    : BoundlessTheme.porcelainInk
                            )
                            .lineLimit(1)
                    }
                    Text(viewModel.secondaryStatusLine)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(BoundlessTheme.mistSlate)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("点击展开超级 Fn 光学微盘（可拖拽移动位置）")

            // Subtle hairline divider
            Rectangle()
                .fill(BoundlessTheme.prismEdge.opacity(0.16))
                .frame(width: 1, height: 26)

            // 3. Region-First Reading Pane Quick Pill (Click to toggle, scroll wheel anywhere on capsule to resize area!)
            Button(action: { viewModel.toggleMagnifier() }) {
                let magOn = viewModel.magnifier.config.enabled
                let magPinned = magOn && viewModel.magnifier.config.pinned
                let accent: Color = magPinned
                    ? BoundlessTheme.focalAmber
                    : (magOn ? BoundlessTheme.opticCyan : BoundlessTheme.mistSlate)
                HStack(spacing: 4) {
                    Image(systemName: magPinned ? "pin.fill" : (magOn ? "viewfinder" : "magnifyingglass"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(accent)
                    Text(viewModel.magnifier.config.formattedSize)
                        .font(BoundlessTheme.displayMetric(11.5))
                        .foregroundColor(magOn ? BoundlessTheme.porcelainInk : BoundlessTheme.mistSlate)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(
                    Capsule(style: .continuous)
                        .fill(
                            magOn
                                ? accent.opacity(hoveringOptics ? 0.24 : 0.16)
                                : Color.white.opacity(hoveringOptics ? 0.10 : 0.05)
                        )
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(
                                    magOn
                                        ? accent.opacity(0.55)
                                        : BoundlessTheme.prismEdge.opacity(0.16),
                                    lineWidth: 0.85
                                )
                        )
                )
                .contentShape(Capsule(style: .continuous))
            }
            .buttonStyle(.plain)
            .onHover { hoveringOptics = $0 }
            .help("单击开关阅读视窗 · 在微核上滚动滚轮直接调节区域大小")

            // 4. Progressive expand chevron
            Button(action: { viewModel.setExpanded(true) }) {
                Image(systemName: "chevron.up")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(BoundlessTheme.mistSlate)
                    .frame(width: 26, height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("展开光学微盘")
        }
        .padding(.leading, 9)
        .padding(.trailing, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - State 1: Progressive Boundless Micro-Deck

struct MicroDeckView: View {
    @ObservedObject var viewModel: BoundlessViewModel
    @State private var hoveredTab: BoundlessDeckTab? = nil
    @State private var hoveringCollapse: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            // Spatially continuous header (less chrome, pure optical signal)
            deckHeader
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 6)

            // Frameless underline tab bar (full-width reliable hit targets, zero box-in-box clutter)
            facetSelector
                .padding(.horizontal, 14)

            // Active facet body
            Group {
                switch viewModel.activeTab {
                case .intent:
                    IntentDeckView(viewModel: viewModel)
                case .optics:
                    OpticsDeckView(viewModel: viewModel)
                case .core:
                    CoreDeckView(viewModel: viewModel)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var deckHeader: some View {
        HStack(spacing: 10) {
            Button(action: { viewModel.cycleCoreMode() }) {
                OpticalApertureOrb(
                    isListening: viewModel.isListeningFn,
                    isEnabled: viewModel.sidecarConfig.copilotEnabled,
                    isLiveMode: viewModel.sidecarConfig.executionMode == .live,
                    isMagnifierActive: viewModel.magnifier.config.enabled,
                    reduceMotion: viewModel.reduceMotion,
                    size: 36
                )
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("单击切换：实时 / 预览 / 暂停")

            VStack(alignment: .leading, spacing: 2) {
                Text("Super Fn")
                    .font(.system(size: 14.5, weight: .bold, design: .rounded))
                    .foregroundColor(BoundlessTheme.porcelainInk)

                HStack(spacing: 5) {
                    Circle()
                        .fill(statusDotColor)
                        .frame(width: 5.5, height: 5.5)
                    Text(viewModel.pulseBanner ?? quietStatusLine)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(
                            viewModel.pulseBanner != nil
                                ? (viewModel.isPulseAmber ? BoundlessTheme.focalAmber : BoundlessTheme.opticCyan)
                                : BoundlessTheme.mistSlate
                        )
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            // Quick region-first reading pane toggle (quiet whisper pill, full capsule hit target)
            Button(action: { viewModel.toggleMagnifier() }) {
                let magOn = viewModel.magnifier.config.enabled
                let magPinned = magOn && viewModel.magnifier.config.pinned
                let accent: Color = magPinned ? BoundlessTheme.focalAmber : (magOn ? BoundlessTheme.opticCyan : BoundlessTheme.mistSlate)
                HStack(spacing: 4) {
                    Image(systemName: magPinned ? "pin.fill" : (magOn ? "viewfinder" : "magnifyingglass"))
                        .font(.system(size: 10.5, weight: .semibold))
                    Text(viewModel.magnifier.config.formattedSize)
                        .font(BoundlessTheme.displayMetric(11.5))
                }
                .foregroundColor(magOn ? accent : BoundlessTheme.porcelainInk.opacity(0.75))
                .padding(.horizontal, 9)
                .padding(.vertical, 5.5)
                .background(
                    Capsule(style: .continuous)
                        .fill(magOn ? accent.opacity(0.16) : Color.white.opacity(0.06))
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(magOn ? accent.opacity(0.45) : Color.clear, lineWidth: 0.8)
                )
                .contentShape(Capsule(style: .continuous))
            }
            .buttonStyle(.plain)
            .help("单击开关阅读视窗（⌥⌘Z）")

            // Clean borderless collapse trigger with generous 30×30 hit target
            Button(action: { viewModel.setExpanded(false) }) {
                Image(systemName: "chevron.down")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(hoveringCollapse ? BoundlessTheme.porcelainInk : BoundlessTheme.mistSlate)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(hoveringCollapse ? Color.white.opacity(0.09) : Color.clear))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .onHover { hoveringCollapse = $0 }
            .help("收起为无界微核")
        }
    }

    private var statusDotColor: Color {
        if viewModel.isListeningFn { return BoundlessTheme.focalAmber }
        if !viewModel.sidecarConfig.copilotEnabled { return BoundlessTheme.mistSlate.opacity(0.6) }
        return viewModel.sidecarConfig.executionMode == .live ? BoundlessTheme.opticCyan : BoundlessTheme.focalAmber
    }

    private var quietStatusLine: String {
        if !viewModel.sidecarConfig.copilotEnabled { return "已暂停" }
        if viewModel.magnifier.config.enabled {
            return viewModel.magnifier.config.pinned ? "已钉住 · \(viewModel.magnifier.config.formattedZoom)" : "实时 · \(viewModel.magnifier.config.formattedZoom)"
        }
        return viewModel.sidecarConfig.executionMode == .live ? "实时 · 本地音素" : "预览 · 仅识别"
    }

    private var facetSelector: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(BoundlessDeckTab.allCases, id: \.self) { tab in
                    let selected = (viewModel.activeTab == tab)
                    let hovered = (hoveredTab == tab)
                    Button(action: {
                        if viewModel.reduceMotion {
                            viewModel.activeTab = tab
                        } else {
                            withAnimation(.easeOut(duration: 0.16)) {
                                viewModel.activeTab = tab
                            }
                        }
                    }) {
                        VStack(spacing: 0) {
                            HStack(spacing: 5) {
                                Image(systemName: tab.symbolName)
                                    .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                                Text(tab.title)
                                    .font(.system(size: 12.5, weight: selected ? .semibold : .medium))
                                if tab == .core && viewModel.hasMissingPermission {
                                    Circle()
                                        .fill(BoundlessTheme.focalAmber)
                                        .frame(width: 5, height: 5)
                                }
                            }
                            .foregroundColor(
                                selected
                                    ? BoundlessTheme.porcelainInk
                                    : (hovered ? BoundlessTheme.porcelainInk.opacity(0.82) : BoundlessTheme.mistSlate)
                            )
                            .frame(maxWidth: .infinity)
                            .frame(height: 36)

                            // Crisp optical underline indicator (replaces heavy nested pill box)
                            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                                .fill(selected ? BoundlessTheme.opticCyan : Color.clear)
                                .frame(width: selected ? 44 : 0, height: 2)
                                .shadow(color: selected ? BoundlessTheme.opticCyan.opacity(0.55) : .clear, radius: 4, y: 0)
                        }
                        .frame(maxWidth: .infinity)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(hovered && !selected ? Color.white.opacity(0.045) : Color.clear)
                                .padding(.vertical, 3)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .onHover { inside in
                        hoveredTab = inside ? tab : (hoveredTab == tab ? nil : hoveredTab)
                    }
                }
            }

            // Single razor-thin baseline rule shared across header & content
            Rectangle()
                .fill(BoundlessTheme.prismEdge.opacity(0.10))
                .frame(height: 0.75)
        }
    }
}

// MARK: - Facet 1: Intent Deck (Command-First, Real Neural Engine + Magnifier Voice Intents)

struct IntentDeckView: View {
    @ObservedObject var viewModel: BoundlessViewModel

    private let quickSamples = ["区域大一点", "钉住这块", "打开放大镜", "帮我贴一下"]

    private let featuredCommands: [VoiceCommand] = [
        .paste, .copy, .pinImage, .screenshot,
        .enter, .pasteAndSend, .undo, .save,
        .selectAll, .cut, .newline, .redo,
    ]

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 10) {
                // Edge-state actionable prompt if Accessibility permission is missing
                if !viewModel.health.accessibilityGranted {
                    permissionCallout(
                        title: "辅助功能未授权 · 无法监听全局 Fn",
                        actionTitle: "前往授权",
                        action: { viewModel.openSystemSettings(pane: "accessibility") }
                    )
                }

                // 1. Live Neural Intent Playground (Command-First)
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "waveform")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(BoundlessTheme.focalAmber)

                        TextField(
                            "",
                            text: Binding(
                                get: { viewModel.playgroundText },
                                set: { viewModel.evaluatePlayground($0) }
                            ),
                            prompt: Text("输入口语试炼，如「区域大一点」「钉住这块」")
                                .foregroundColor(BoundlessTheme.mistSlate.opacity(0.85))
                        )
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(BoundlessTheme.porcelainInk)
                        .onTapGesture { viewModel.onRequestKeyboardFocus?() }
                        .onSubmit { viewModel.executePlaygroundIntent() }

                        if !viewModel.playgroundText.isEmpty {
                            Button(action: { viewModel.evaluatePlayground("") }) {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 12))
                                    .foregroundColor(BoundlessTheme.mistSlate)
                                    .frame(width: 22, height: 22)
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 9)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.black.opacity(0.30))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(BoundlessTheme.prismEdge.opacity(0.18), lineWidth: 0.85)
                            )
                    )

                    // One-click try chips
                    HStack(spacing: 6) {
                        ForEach(quickSamples, id: \.self) { phrase in
                            Button(action: { viewModel.evaluatePlayground(phrase) }) {
                                Text(phrase)
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundColor(BoundlessTheme.porcelainInk.opacity(0.85))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4.5)
                                    .background(
                                        Capsule(style: .continuous)
                                            .fill(Color.white.opacity(0.06))
                                    )
                                    .contentShape(Capsule(style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    // Live Neural Evaluation Card
                    if let eval = viewModel.playgroundResult {
                        evaluationCard(eval)
                    }
                }

                // 2. Execution Mode Bar
                HStack(spacing: 6) {
                    Text("触发方式")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(BoundlessTheme.mistSlate)
                    Spacer()
                    modePill("实时执行", active: viewModel.sidecarConfig.copilotEnabled && viewModel.sidecarConfig.executionMode == .live, tint: BoundlessTheme.opticCyan) {
                        viewModel.setExecutionMode(.live)
                    }
                    modePill("仅预览", active: viewModel.sidecarConfig.copilotEnabled && viewModel.sidecarConfig.executionMode == .preview, tint: BoundlessTheme.focalAmber) {
                        viewModel.setExecutionMode(.preview)
                    }
                    modePill("暂停", active: !viewModel.sidecarConfig.copilotEnabled, tint: BoundlessTheme.mistSlate) {
                        if viewModel.sidecarConfig.copilotEnabled { viewModel.toggleCopilotEnabled() }
                    }
                }

                // 3. Compact Intent Chip Matrix (12 System Intents + Built-in Optics Voice Intents)
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text("已武装语音意图")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(BoundlessTheme.mistSlate)
                        Spacer()
                        Text("单击开关 · 含光学镜片语音")
                            .font(.system(size: 10.5))
                            .foregroundColor(BoundlessTheme.mistSlate.opacity(0.8))
                    }

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                        ForEach(featuredCommands, id: \.self) { cmd in
                            let rule = viewModel.sidecarConfig.rule(for: cmd)
                            Button(action: { viewModel.toggleCommandRule(cmd) }) {
                                HStack(spacing: 4) {
                                    Text(shortChipTitle(for: cmd))
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundColor(rule.enabled ? BoundlessTheme.porcelainInk : BoundlessTheme.mistSlate.opacity(0.6))
                                        .lineLimit(1)
                                    Spacer(minLength: 2)
                                    Text(cmd.shortcutDisplay)
                                        .font(BoundlessTheme.monoCaption(9.5))
                                        .foregroundColor(rule.enabled ? BoundlessTheme.opticCyan : BoundlessTheme.mistSlate.opacity(0.5))
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(rule.enabled ? Color.white.opacity(0.08) : Color.black.opacity(0.18))
                                )
                                .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .help("例句：\(cmd.sampleTriggers.joined(separator: " / "))")
                        }
                    }
                }

                // 4. Last Live Session Pulse (Empty state is an invitation to act)
                VStack(alignment: .leading, spacing: 5) {
                    Text("最近脉搏")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(BoundlessTheme.mistSlate)

                    if let latest = viewModel.sessions.first {
                        HStack(spacing: 8) {
                            Text(latest.finalShortcut)
                                .font(BoundlessTheme.monoCaption(11))
                                .foregroundColor(BoundlessTheme.focalAmber)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(BoundlessTheme.focalAmber.opacity(0.15)))

                            VStack(alignment: .leading, spacing: 1) {
                                Text(latest.insertedText.isEmpty ? latest.actionResult : "「\(latest.insertedText)」 → \(latest.finalLabel)")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundColor(BoundlessTheme.porcelainInk)
                                    .lineLimit(1)
                                Text("\(latest.appName) · \(String(format: "%.1fms", latest.neuralLatencyMs)) · \(latest.actionKind)")
                                    .font(.system(size: 10))
                                    .foregroundColor(BoundlessTheme.mistSlate)
                            }
                            Spacer()
                        }
                        .padding(9)
                        .background(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(Color.white.opacity(0.05))
                        )
                    } else {
                        Text("按住键盘 Fn 或鼠标侧键直接说「贴图」「打开放大镜」；日常聊天保持原有输入法打字。")
                            .font(.system(size: 11.5))
                            .foregroundColor(BoundlessTheme.mistSlate)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .fill(Color.white.opacity(0.04))
                            )
                    }
                }
            }
            .padding(13)
        }
    }

    private func shortChipTitle(for cmd: VoiceCommand) -> String {
        switch cmd {
        case .enter: return "发送"
        case .pasteAndSend: return "贴并发送"
        default: return cmd.displayName
        }
    }

    private func evaluationCard(_ eval: UnifiedPlaygroundEvaluation) -> some View {
        let accent = eval.wouldExecute
            ? (eval.isMagnifierIntent ? BoundlessTheme.opticCyan : BoundlessTheme.focalAmber)
            : BoundlessTheme.mistSlate

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(eval.wouldExecute ? "\(eval.displayName) \(eval.shortcut)" : "静默放行 · 保持打字")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(eval.wouldExecute ? BoundlessTheme.porcelainInk : BoundlessTheme.mistSlate)

                Spacer()

                Text(String(format: "%.0f%% · %.2fms", eval.confidence * 100, eval.latencyMs))
                    .font(BoundlessTheme.monoCaption(10.5))
                    .foregroundColor(accent)

                if eval.isMagnifierIntent && eval.wouldExecute {
                    Button(action: { viewModel.executePlaygroundIntent() }) {
                        Text("立即生效")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(BoundlessTheme.glassVoid)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3.5)
                            .background(Capsule().fill(BoundlessTheme.opticCyan))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            // Confidence bar
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.08))
                    Capsule()
                        .fill(accent)
                        .frame(width: max(6, geo.size.width * CGFloat(min(1, max(0, eval.confidence)))))
                }
            }
            .frame(height: 4)

            if let reject = eval.guardrailRejection {
                Text("安全护栏已拦截：\(reject)")
                    .font(BoundlessTheme.monoCaption(10))
                    .foregroundColor(BoundlessTheme.focalAmber)
            } else if !eval.phonemes.isEmpty {
                Text("音素：\(eval.phonemes.prefix(10).joined(separator: " "))")
                    .font(BoundlessTheme.monoCaption(10))
                    .foregroundColor(BoundlessTheme.mistSlate)
                    .lineLimit(1)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(accent.opacity(0.10))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(accent.opacity(0.35), lineWidth: 0.85)
                )
        )
    }

    private func modePill(_ title: String, active: Bool, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: active ? .semibold : .medium))
                .foregroundColor(active ? BoundlessTheme.porcelainInk : BoundlessTheme.mistSlate)
                .padding(.horizontal, 9)
                .padding(.vertical, 4.5)
                .background(
                    Capsule(style: .continuous)
                        .fill(active ? tint.opacity(0.22) : Color.white.opacity(0.05))
                )
                .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Facet 2: Optics Deck (Region-First Viewfinder Pad + Primary Area Controls + Pin + Gentle Zoom)

struct OpticsDeckView: View {
    @ObservedObject var viewModel: BoundlessViewModel

    private let gentleZoomStops: [Double] = [1.25, 1.45, 1.65, 1.9]

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 10) {
                // Edge-state: Screen Recording permission callout
                if !viewModel.magnifier.permissionGranted {
                    permissionCallout(
                        title: "等待屏幕录制权限以启用阅读视窗",
                        actionTitle: "一键授权",
                        action: { viewModel.openSystemSettings(pane: "screen") }
                    )
                }

                // 1. Hero Interactive 1:1 Spatial Viewfinder Pad (Region footprint first!)
                SpatialLensSizerPad(
                    lensWidth: viewModel.magnifier.config.lensWidth,
                    lensHeight: viewModel.magnifier.config.lensHeight,
                    zoomFactor: viewModel.magnifier.config.zoomFactor,
                    shape: viewModel.magnifier.config.shape,
                    enabled: viewModel.magnifier.config.enabled,
                    pinned: viewModel.magnifier.config.pinned,
                    displayWidth: max(1200, viewModel.magnifier.activeDisplayWidth),
                    displayHeight: max(750, viewModel.magnifier.activeDisplayHeight),
                    onResize: { w, h in
                        viewModel.patchMagnifier(
                            MagnifierConfigPatch(enabled: true, lensWidth: w, lensHeight: h),
                            flash: true
                        )
                    }
                )

                // 2. Primary Region Footprint Controls: 4 Reading Presets + Open Proportional Slider
                VStack(alignment: .leading, spacing: 11) {
                    HStack(spacing: 6) {
                        ForEach(LensSizePreset.allCases, id: \.self) { preset in
                            let isActive = (viewModel.magnifier.config.activePreset == preset)
                            Button(action: { viewModel.applyMagnifierPreset(preset) }) {
                                VStack(spacing: 2) {
                                    Text(preset.shortLabel)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundColor(isActive ? BoundlessTheme.porcelainInk : BoundlessTheme.mistSlate)
                                    Text("\(Int(preset.lensSize.width))×\(Int(preset.lensSize.height))")
                                        .font(BoundlessTheme.monoCaption(9.5))
                                        .foregroundColor(isActive ? BoundlessTheme.opticCyan : BoundlessTheme.mistSlate.opacity(0.72))
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(isActive ? BoundlessTheme.opticCyan.opacity(0.18) : Color.white.opacity(0.045))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(isActive ? BoundlessTheme.opticCyan.opacity(0.45) : Color.clear, lineWidth: 0.8)
                                )
                                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .help("\(preset.subtitle)（\(Int(preset.lensSize.width))×\(Int(preset.lensSize.height)) pt）")
                        }
                    }

                    // Open borderless primary region-size slider
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text("区域画幅")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(BoundlessTheme.porcelainInk)
                            Spacer()
                            Text(viewModel.magnifier.config.formattedSize)
                                .font(BoundlessTheme.displayMetric(12.5))
                                .foregroundColor(BoundlessTheme.opticCyan)
                        }

                        HStack(spacing: 8) {
                            Button(action: { viewModel.stepMagnifierArea(deltaWidth: -100, deltaHeight: -64) }) {
                                Image(systemName: "minus")
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundColor(BoundlessTheme.porcelainInk)
                                    .frame(width: 26, height: 26)
                                    .background(Circle().fill(Color.white.opacity(0.07)))
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .help("缩小区域（⌥⌘[）")

                            Slider(
                                value: Binding(
                                    get: { viewModel.magnifier.config.areaScaleProgress },
                                    set: { viewModel.setMagnifierAreaScale($0) }
                                ),
                                in: 0.0...1.0
                            )
                            .tint(BoundlessTheme.opticCyan)

                            Button(action: { viewModel.stepMagnifierArea(deltaWidth: 100, deltaHeight: 64) }) {
                                Image(systemName: "plus")
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundColor(BoundlessTheme.porcelainInk)
                                    .frame(width: 26, height: 26)
                                    .background(Circle().fill(Color.white.opacity(0.07)))
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .help("扩大区域（⌥⌘]）")
                        }
                    }
                    .padding(.horizontal, 2)
                }

                // 3. Calm 2×2 Mode Cards (Pin-in-Place promoted right up front, concise single-line feel)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    opticalToggleCard(
                        icon: viewModel.magnifier.config.pinned ? "pin.fill" : "pin",
                        title: viewModel.magnifier.config.pinned ? "已钉住" : "钉在原地",
                        subtitle: viewModel.magnifier.config.pinned ? "点击恢复跟随" : "锁住这块阅读",
                        tooltip: "钉在原地 / 跟随鼠标（⌥⌘P）",
                        active: viewModel.magnifier.config.pinned,
                        accent: BoundlessTheme.focalAmber
                    ) {
                        viewModel.toggleMagnifierPinned()
                    }

                    opticalToggleCard(
                        icon: viewModel.magnifier.config.placement == .centered ? "scope" : "arrow.up.right.square",
                        title: viewModel.magnifier.config.pinned ? "跟随暂停" : viewModel.magnifier.config.placement.displayName,
                        subtitle: viewModel.magnifier.config.pinned ? "解钉后恢复" : "切换跟随",
                        tooltip: "跟随居中 / 偏置避让",
                        active: !viewModel.magnifier.config.pinned && viewModel.magnifier.config.placement == .smartOffset,
                        accent: BoundlessTheme.opticCyan
                    ) {
                        let next: LensPlacementMode = (viewModel.magnifier.config.placement == .centered) ? .smartOffset : .centered
                        viewModel.patchMagnifier(MagnifierConfigPatch(placement: next, pinned: false), flash: true)
                    }

                    opticalToggleCard(
                        icon: viewModel.magnifier.config.shape == .circle ? "circle" : "rectangle.roundedtop",
                        title: viewModel.magnifier.config.shape.displayName,
                        subtitle: "切换形态",
                        tooltip: "圆角视窗 / 圆形镜片",
                        active: viewModel.magnifier.config.shape == .circle,
                        accent: BoundlessTheme.opticCyan
                    ) {
                        let next: LensShape = (viewModel.magnifier.config.shape == .circle) ? .roundedRect : .circle
                        viewModel.patchMagnifier(MagnifierConfigPatch(shape: next), flash: true)
                    }

                    opticalToggleCard(
                        icon: "sparkles",
                        title: "文字锐化",
                        subtitle: viewModel.magnifier.config.crispPixelMode ? "像素锐利" : "丝滑插值",
                        tooltip: "切换像素锐化与平滑插值",
                        active: viewModel.magnifier.config.crispPixelMode,
                        accent: BoundlessTheme.opticCyan
                    ) {
                        viewModel.patchMagnifier(MagnifierConfigPatch(crispPixelMode: !viewModel.magnifier.config.crispPixelMode), flash: true)
                    }
                }

                // 4. Secondary Quiet Fine-Tune: Gentle Reading Magnification (borderless hairline separation)
                Rectangle()
                    .fill(BoundlessTheme.prismEdge.opacity(0.08))
                    .frame(height: 0.75)

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("轻度倍率")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(BoundlessTheme.mistSlate)
                        Spacer()
                        HStack(spacing: 4) {
                            ForEach(gentleZoomStops, id: \.self) { stop in
                                let close = abs(viewModel.magnifier.config.zoomFactor - stop) < 0.04
                                Button(action: {
                                    viewModel.patchMagnifier(MagnifierConfigPatch(enabled: true, zoomFactor: stop), flash: true)
                                }) {
                                    Text(MagnifierConfig.formatZoom(stop))
                                        .font(BoundlessTheme.displayMetric(10.5))
                                        .foregroundColor(close ? BoundlessTheme.glassVoid : BoundlessTheme.mistSlate)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(
                                            Capsule().fill(close ? BoundlessTheme.focalAmber : Color.white.opacity(0.05))
                                        )
                                        .contentShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    Slider(
                        value: Binding(
                            get: { viewModel.magnifier.config.zoomFactor },
                            set: { viewModel.patchMagnifier(MagnifierConfigPatch(enabled: true, zoomFactor: $0), flash: true) }
                        ),
                        in: MagnifierConfig.minZoom...MagnifierConfig.maxZoom,
                        step: 0.05
                    )
                    .tint(BoundlessTheme.mistSlate)
                }
                .padding(.horizontal, 2)

                // 5. Whisper Footer
                HStack {
                    Text(
                        viewModel.magnifier.config.enabled
                            ? "穿透 · \(viewModel.magnifier.targetFPS)Hz · ⌥⌘[ / ] 调区域 · ⌥⌘P 钉住"
                            : "已暂停 · 0% 额外 GPU"
                    )
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(BoundlessTheme.mistSlate.opacity(0.8))
                    .lineLimit(1)
                    Spacer()
                }
            }
            .padding(14)
        }
    }

    private func opticalToggleCard(
        icon: String,
        title: String,
        subtitle: String,
        tooltip: String,
        active: Bool,
        accent: Color = BoundlessTheme.opticCyan,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(active ? accent : BoundlessTheme.porcelainInk.opacity(0.82))
                    .frame(width: 20)
                VStack(alignment: .leading, spacing: 1.5) {
                    Text(title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(BoundlessTheme.porcelainInk)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 9.8))
                        .foregroundColor(active ? accent.opacity(0.92) : BoundlessTheme.mistSlate)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(active ? accent.opacity(0.14) : Color.white.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(active ? accent.opacity(0.42) : Color.clear, lineWidth: 0.8)
            )
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(tooltip)
    }
}

/// Interactive proportional 1:1 mini-screen pad so far-from-screen users can drag the exact
/// reading pane footprint (from small card up to large paragraph / half-screen window) directly.
struct SpatialLensSizerPad: View {
    let lensWidth: Double
    let lensHeight: Double
    let zoomFactor: Double
    let shape: LensShape
    let enabled: Bool
    let pinned: Bool
    let displayWidth: Double
    let displayHeight: Double
    let onResize: (Double, Double) -> Void

    @State private var dragBaseSize: CGSize?

    var body: some View {
        let coveragePct = Int(((lensWidth * lensHeight) / max(1.0, displayWidth * displayHeight) * 100.0).rounded())
        let accent: Color = pinned ? BoundlessTheme.focalAmber : BoundlessTheme.opticCyan

        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(pinned ? "已钉住阅读区 · 拖角可继续拉大" : "拖拽右下角自由拉大阅读区域")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(BoundlessTheme.porcelainInk)
                Spacer()
                Text("占屏 \(coveragePct)% · \(MagnifierConfig.formatZoom(zoomFactor))")
                    .font(BoundlessTheme.monoCaption(10.5))
                    .foregroundColor(accent)
            }

            GeometryReader { geo in
                let padW = geo.size.width
                let padH = geo.size.height
                let effW = (shape == .circle) ? min(MagnifierConfig.maxHeight, max(MagnifierConfig.minHeight, (lensWidth + lensHeight) * 0.5)) : lensWidth
                let effH = (shape == .circle) ? effW : lensHeight
                // True 1:1 display proportion so a 820×520 pane really looks like ~half the screen!
                let boxW = max(48, min(padW - 14, padW * CGFloat(effW / displayWidth)))
                let boxH = max(32, min(padH - 12, padH * CGFloat(effH / displayHeight)))

                ZStack {
                    // Subtle optical screen grid
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.black.opacity(0.34))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(BoundlessTheme.prismEdge.opacity(0.13), lineWidth: 0.8)
                        )

                    // Quadrant guide lines so half-screen / wide-strip footprints are immediately legible
                    Path { p in
                        for i in 1..<4 {
                            let x = padW * CGFloat(i) / 4.0
                            p.move(to: CGPoint(x: x, y: 6))
                            p.addLine(to: CGPoint(x: x, y: padH - 6))
                        }
                        for j in 1..<4 {
                            let y = padH * CGFloat(j) / 4.0
                            p.move(to: CGPoint(x: 6, y: y))
                            p.addLine(to: CGPoint(x: padW - 6, y: y))
                        }
                    }
                    .stroke(BoundlessTheme.prismEdge.opacity(0.065), lineWidth: 0.7)

                    // Live Proportional Reading Pane Silhouette
                    let radius: CGFloat = (shape == .circle) ? min(boxW, boxH) * 0.5 : 10
                    ZStack(alignment: .bottomTrailing) {
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .fill(enabled ? accent.opacity(0.19) : Color.white.opacity(0.08))
                            .overlay(
                                RoundedRectangle(cornerRadius: radius, style: .continuous)
                                    .strokeBorder(
                                        enabled ? accent : BoundlessTheme.mistSlate,
                                        lineWidth: pinned ? 1.7 : 1.4
                                    )
                            )
                            .overlay {
                                if enabled {
                                    VStack(spacing: 1) {
                                        Text("\(Int(effW.rounded()))×\(Int(effH.rounded()))")
                                            .font(BoundlessTheme.displayMetric(boxH > 54 ? 13 : 10.5))
                                            .foregroundColor(BoundlessTheme.porcelainInk)
                                        if boxH > 48 {
                                            Text(pinned ? "已钉住 · \(MagnifierConfig.formatZoom(zoomFactor))" : "轻放大 \(MagnifierConfig.formatZoom(zoomFactor))")
                                                .font(.system(size: 9.2, weight: .medium))
                                                .foregroundColor(accent.opacity(0.95))
                                        }
                                    }
                                } else {
                                    Text("已关")
                                        .font(BoundlessTheme.displayMetric(11))
                                        .foregroundColor(BoundlessTheme.mistSlate)
                                }
                            }

                        // Direct-manipulation corner resize handle
                        Circle()
                            .fill(BoundlessTheme.focalAmber)
                            .frame(width: 15, height: 15)
                            .overlay(
                                Image(systemName: "arrow.up.left.and.arrow.down.right")
                                    .font(.system(size: 7.5, weight: .bold))
                                    .foregroundColor(BoundlessTheme.glassVoid)
                            )
                            .offset(x: 5, y: 5)
                            .gesture(
                                DragGesture(minimumDistance: 1)
                                    .onChanged { val in
                                        if dragBaseSize == nil {
                                            dragBaseSize = CGSize(width: lensWidth, height: lensHeight)
                                        }
                                        let base = dragBaseSize ?? CGSize(width: lensWidth, height: lensHeight)
                                        let scaleX = displayWidth / Double(max(1, padW))
                                        let scaleY = displayHeight / Double(max(1, padH))
                                        let nextW = min(MagnifierConfig.maxWidth, max(MagnifierConfig.minWidth, base.width + Double(val.translation.width) * scaleX * 1.9))
                                        let nextH = min(MagnifierConfig.maxHeight, max(MagnifierConfig.minHeight, base.height + Double(val.translation.height) * scaleY * 1.9))
                                        onResize(nextW, nextH)
                                    }
                                    .onEnded { _ in
                                        dragBaseSize = nil
                                    }
                            )
                    }
                    .frame(width: boxW, height: boxH)
                }
            }
            .frame(height: 122)
        }
    }
}

// MARK: - Facet 3: Core Deck (AI Decision, Optional Peripherals, Self-Healing Permissions)

struct CoreDeckView: View {
    @ObservedObject var viewModel: BoundlessViewModel

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 10) {
                // 1. System Readiness & One-Click Self-Healing Permissions
                VStack(alignment: .leading, spacing: 7) {
                    Text("系统权限与引擎状态")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(BoundlessTheme.mistSlate)

                    statusRow(
                        title: "辅助功能 (Fn 全局监听 & 文本改写)",
                        ok: viewModel.health.accessibilityGranted,
                        detail: viewModel.health.accessibilityGranted ? "已授权 · EventTap 活跃" : "未授权",
                        actionLabel: viewModel.health.accessibilityGranted ? nil : "去开启",
                        action: { viewModel.openSystemSettings(pane: "accessibility") }
                    )
                    statusRow(
                        title: "屏幕录制 (ScreenCaptureKit 放大镜)",
                        ok: viewModel.magnifier.permissionGranted,
                        detail: viewModel.magnifier.permissionState.label,
                        actionLabel: viewModel.magnifier.permissionGranted ? nil : "去开启",
                        action: { viewModel.openSystemSettings(pane: "screen") }
                    )
                    statusRow(
                        title: "本地音素神经网络 (\(viewModel.health.model.format))",
                        ok: viewModel.health.model.ready,
                        detail: "\(viewModel.health.model.numCommands) 类意图 · CRC 校验通过",
                        actionLabel: nil,
                        action: {}
                    )
                }

                // 2. Optional Peripherals (Zero-Peripheral Ready, Fine-Tune Only When Detected)
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("外设触发（可选）")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(BoundlessTheme.mistSlate)
                        Spacer()
                        Text("滚轮中键 100% 物理直通")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(BoundlessTheme.jadeReady)
                    }

                    if let mouse = viewModel.health.devices.first(where: { $0.isM575 }) ?? viewModel.health.devices.first {
                        HStack {
                            Image(systemName: "computermouse.fill")
                                .foregroundColor(BoundlessTheme.opticCyan)
                            Text(mouse.product)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(BoundlessTheme.porcelainInk)
                            Spacer()
                            if let bat = mouse.batteryPercent {
                                Text("电量 \(bat)%")
                                    .font(BoundlessTheme.monoCaption(10.5))
                                    .foregroundColor(BoundlessTheme.jadeReady)
                            }
                        }

                        HStack {
                            Text("上侧键长按触发 Fn")
                                .font(.system(size: 11.5))
                                .foregroundColor(BoundlessTheme.mistSlate)
                            Spacer()
                            Text("\(viewModel.sidecarConfig.mouse.upHoldFnMs) ms")
                                .font(BoundlessTheme.monoCaption(11))
                                .foregroundColor(BoundlessTheme.porcelainInk)
                        }
                        Slider(
                            value: Binding(
                                get: { Double(viewModel.sidecarConfig.mouse.upHoldFnMs) },
                                set: { v in viewModel.updateMouseConfig { $0.upHoldFnMs = Int(v.rounded()) } }
                            ),
                            in: 120...350,
                            step: 10
                        )
                        .tint(BoundlessTheme.focalAmber)

                        Toggle(isOn: Binding(
                            get: { viewModel.sidecarConfig.mouse.swapButtons },
                            set: { v in viewModel.updateMouseConfig { $0.swapButtons = v } }
                        )) {
                            Text("互换上下侧键映射")
                                .font(.system(size: 11.5))
                                .foregroundColor(BoundlessTheme.porcelainInk)
                        }
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                    } else {
                        Text("零外设开箱即用 · 直接按住键盘 Fn 即可触发语音意图；接入多键鼠标后可在此微调侧键手感。")
                            .font(.system(size: 11.5))
                            .foregroundColor(BoundlessTheme.mistSlate)
                    }
                }
                .padding(11)
                .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Color.white.opacity(0.045)))

                // 3. Extensible L1 AI Decision API
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("AI Decision 灰区仲裁")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(BoundlessTheme.porcelainInk)
                            Text("仅在本地神经网络置信度模糊时调用，关闭即 0 网络请求")
                                .font(.system(size: 10))
                                .foregroundColor(BoundlessTheme.mistSlate)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { viewModel.sidecarConfig.l1Decision.enabled },
                            set: { v in viewModel.updateL1Config { $0.enabled = v } }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                    }

                    if viewModel.sidecarConfig.l1Decision.enabled {
                        compactField(
                            label: "端点",
                            text: Binding(
                                get: { viewModel.sidecarConfig.l1Decision.endpoint },
                                set: { v in viewModel.updateL1Config { $0.endpoint = v } }
                            )
                        )
                        compactField(
                            label: "模型",
                            text: Binding(
                                get: { viewModel.sidecarConfig.l1Decision.model },
                                set: { v in viewModel.updateL1Config { $0.model = v } }
                            )
                        )
                        compactField(
                            label: "密钥",
                            text: Binding(
                                get: { viewModel.sidecarConfig.l1Decision.apiKey },
                                set: { v in viewModel.updateL1Config { $0.apiKey = v } }
                            ),
                            isSecure: true
                        )

                        HStack {
                            Button(action: { viewModel.runL1ConnectivityTest() }) {
                                Text(viewModel.l1Testing ? "测试中..." : "测试连通性")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(BoundlessTheme.glassVoid)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Capsule().fill(BoundlessTheme.opticCyan))
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .disabled(viewModel.l1Testing)

                            if let res = viewModel.l1TestResult {
                                Text(res.message)
                                    .font(.system(size: 10.5))
                                    .foregroundColor(res.ok ? BoundlessTheme.jadeReady : BoundlessTheme.coralAlert)
                                    .lineLimit(1)
                            }
                            Spacer()
                        }
                    }
                }
                .padding(11)
                .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Color.white.opacity(0.045)))

                // Quiet Isolation Footnote
                Text("独立实例运行中 · 端口 \(viewModel.health.port) · 零干扰线上进程")
                    .font(BoundlessTheme.monoCaption(10))
                    .foregroundColor(BoundlessTheme.mistSlate.opacity(0.75))
            }
            .padding(14)
        }
    }

    private func statusRow(
        title: String,
        ok: Bool,
        detail: String,
        actionLabel: String?,
        action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(ok ? BoundlessTheme.jadeReady : BoundlessTheme.focalAmber)
                .frame(width: 7, height: 7)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(BoundlessTheme.porcelainInk)
                Text(detail)
                    .font(.system(size: 10))
                    .foregroundColor(BoundlessTheme.mistSlate)
            }
            Spacer()
            if let label = actionLabel {
                Button(action: action) {
                    Text(label)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(BoundlessTheme.glassVoid)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(BoundlessTheme.focalAmber))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7.5)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.04)))
    }

    private func compactField(label: String, text: Binding<String>, isSecure: Bool = false) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(BoundlessTheme.mistSlate)
                .frame(width: 30, alignment: .leading)
            Group {
                if isSecure {
                    SecureField("留空则读环境变量", text: text)
                } else {
                    TextField("", text: text)
                }
            }
            .textFieldStyle(.plain)
            .font(BoundlessTheme.monoCaption(11))
            .foregroundColor(BoundlessTheme.porcelainInk)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.black.opacity(0.28)))
            .onTapGesture { viewModel.onRequestKeyboardFocus?() }
        }
    }
}

// MARK: - Shared Actionable Permission Callout

private func permissionCallout(title: String, actionTitle: String, action: @escaping () -> Void) -> some View {
    HStack(spacing: 8) {
        Image(systemName: "exclamationmark.triangle.fill")
            .font(.system(size: 12))
            .foregroundColor(BoundlessTheme.focalAmber)
        Text(title)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundColor(BoundlessTheme.porcelainInk)
            .lineLimit(2)
        Spacer()
        Button(action: action) {
            Text(actionTitle)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(BoundlessTheme.glassVoid)
                .padding(.horizontal, 9)
                .padding(.vertical, 4.5)
                .background(Capsule().fill(BoundlessTheme.focalAmber))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
    .padding(9)
    .background(
        RoundedRectangle(cornerRadius: 11, style: .continuous)
            .fill(BoundlessTheme.focalAmber.opacity(0.14))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(BoundlessTheme.focalAmber.opacity(0.45), lineWidth: 0.85)
            )
    )
}
