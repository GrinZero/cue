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

            // 3. Optical Magnifier Quick Lens Pill (Click to toggle, scroll wheel anywhere on capsule to zoom!)
            Button(action: { viewModel.toggleMagnifier() }) {
                HStack(spacing: 4) {
                    Image(systemName: viewModel.magnifier.config.enabled ? "viewfinder" : "magnifyingglass")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(
                            viewModel.magnifier.config.enabled
                                ? BoundlessTheme.opticCyan
                                : BoundlessTheme.mistSlate
                        )
                    Text(String(format: "%.1f×", viewModel.magnifier.config.zoomFactor))
                        .font(BoundlessTheme.displayMetric(12.5))
                        .foregroundColor(
                            viewModel.magnifier.config.enabled
                                ? BoundlessTheme.porcelainInk
                                : BoundlessTheme.mistSlate
                        )
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(
                    Capsule(style: .continuous)
                        .fill(
                            viewModel.magnifier.config.enabled
                                ? BoundlessTheme.opticCyan.opacity(hoveringOptics ? 0.24 : 0.16)
                                : Color.white.opacity(hoveringOptics ? 0.10 : 0.05)
                        )
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(
                                    viewModel.magnifier.config.enabled
                                        ? BoundlessTheme.opticCyan.opacity(0.55)
                                        : BoundlessTheme.prismEdge.opacity(0.16),
                                    lineWidth: 0.85
                                )
                        )
                )
            }
            .buttonStyle(.plain)
            .onHover { hoveringOptics = $0 }
            .help("单击开关光标放大镜 · 在微核上滚动滚轮可直接调倍率")

            // 4. Progressive expand chevron
            Button(action: { viewModel.setExpanded(true) }) {
                Image(systemName: "chevron.up")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(BoundlessTheme.mistSlate)
                    .frame(width: 22, height: 28)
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

    var body: some View {
        VStack(spacing: 0) {
            // Spatially continuous header (directly evolved from the Ambient Capsule)
            deckHeader
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 10)

            // Minimal 3-facet optical selector
            facetSelector
                .padding(.horizontal, 14)
                .padding(.bottom, 10)

            Rectangle()
                .fill(BoundlessTheme.prismEdge.opacity(0.10))
                .frame(height: 1)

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
                    size: 38
                )
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("Super Fn")
                        .font(.system(size: 14.5, weight: .bold, design: .rounded))
                        .foregroundColor(BoundlessTheme.porcelainInk)

                    modeBadge
                }
                Text(viewModel.pulseBanner ?? viewModel.secondaryStatusLine)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(viewModel.pulseBanner != nil ? (viewModel.isPulseAmber ? BoundlessTheme.focalAmber : BoundlessTheme.opticCyan) : BoundlessTheme.mistSlate)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            // Quick magnifier toggle
            Button(action: { viewModel.toggleMagnifier() }) {
                HStack(spacing: 4) {
                    Image(systemName: viewModel.magnifier.config.enabled ? "viewfinder" : "magnifyingglass")
                        .font(.system(size: 11.5, weight: .semibold))
                    Text(String(format: "%.1f×", viewModel.magnifier.config.zoomFactor))
                        .font(BoundlessTheme.displayMetric(12))
                }
                .foregroundColor(viewModel.magnifier.config.enabled ? BoundlessTheme.opticCyan : BoundlessTheme.mistSlate)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(
                    Capsule(style: .continuous)
                        .fill(viewModel.magnifier.config.enabled ? BoundlessTheme.opticCyan.opacity(0.16) : Color.white.opacity(0.06))
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(
                                    viewModel.magnifier.config.enabled ? BoundlessTheme.opticCyan.opacity(0.55) : BoundlessTheme.prismEdge.opacity(0.15),
                                    lineWidth: 0.85
                                )
                        )
                )
            }
            .buttonStyle(.plain)

            // Collapse back into Ambient Capsule
            Button(action: { viewModel.setExpanded(false) }) {
                Image(systemName: "chevron.down")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(BoundlessTheme.mistSlate)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(Color.white.opacity(0.06)))
            }
            .buttonStyle(.plain)
            .help("收起为无界微核")
        }
    }

    private var modeBadge: some View {
        let label: String
        let tint: Color
        if !viewModel.sidecarConfig.copilotEnabled {
            label = "暂停"
            tint = BoundlessTheme.mistSlate
        } else if viewModel.sidecarConfig.executionMode == .live {
            label = "实时"
            tint = BoundlessTheme.opticCyan
        } else {
            label = "预览"
            tint = BoundlessTheme.focalAmber
        }

        return Text(label)
            .font(.system(size: 10, weight: .semibold))
            .foregroundColor(tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                Capsule(style: .continuous)
                    .fill(tint.opacity(0.16))
                    .overlay(Capsule(style: .continuous).strokeBorder(tint.opacity(0.4), lineWidth: 0.7))
            )
    }

    private var facetSelector: some View {
        HStack(spacing: 6) {
            ForEach(BoundlessDeckTab.allCases, id: \.self) { tab in
                let selected = (viewModel.activeTab == tab)
                Button(action: { viewModel.activeTab = tab }) {
                    HStack(spacing: 5) {
                        Image(systemName: tab.symbolName)
                            .font(.system(size: 11.5, weight: .semibold))
                        Text(tab.title)
                            .font(.system(size: 12.5, weight: selected ? .semibold : .medium))
                        if tab == .core && viewModel.hasMissingPermission {
                            Circle()
                                .fill(BoundlessTheme.focalAmber)
                                .frame(width: 5.5, height: 5.5)
                        }
                    }
                    .foregroundColor(selected ? BoundlessTheme.porcelainInk : BoundlessTheme.mistSlate)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(selected ? Color.white.opacity(0.11) : Color.clear)
                            .overlay(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .strokeBorder(
                                        selected ? BoundlessTheme.prismEdge.opacity(0.28) : Color.clear,
                                        lineWidth: 0.8
                                    )
                            )
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.black.opacity(0.24))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(BoundlessTheme.prismEdge.opacity(0.10), lineWidth: 0.75)
                )
        )
    }
}

// MARK: - Facet 1: Intent Deck (Command-First, Real Neural Engine + Magnifier Voice Intents)

struct IntentDeckView: View {
    @ObservedObject var viewModel: BoundlessViewModel

    private let quickSamples = ["帮我贴一下", "钉在屏幕上", "打开放大镜", "放大一点"]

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
                            prompt: Text("输入口语试炼，如「帮我贴一下」「打开放大镜」")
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
                                    .padding(.vertical, 4)
                                    .background(
                                        Capsule(style: .continuous)
                                            .fill(Color.white.opacity(0.06))
                                            .overlay(
                                                Capsule(style: .continuous)
                                                    .strokeBorder(BoundlessTheme.prismEdge.opacity(0.12), lineWidth: 0.7)
                                            )
                                    )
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
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                                .strokeBorder(
                                                    rule.enabled ? BoundlessTheme.prismEdge.opacity(0.18) : Color.white.opacity(0.05),
                                                    lineWidth: 0.75
                                                )
                                        )
                                )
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
                    Button("立即生效") {
                        viewModel.executePlaygroundIntent()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(BoundlessTheme.glassVoid)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3.5)
                    .background(Capsule().fill(BoundlessTheme.opticCyan))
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
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(active ? tint.opacity(0.6) : Color.clear, lineWidth: 0.8)
                        )
                )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Facet 2: Optics Deck (Spatial Preview Pad + Real-Time Magnifier Calibration)

struct OpticsDeckView: View {
    @ObservedObject var viewModel: BoundlessViewModel

    private let zoomQuickStops: [Double] = [1.8, 2.4, 3.2, 4.5]

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 10) {
                // Edge-state: Screen Recording permission callout
                if !viewModel.magnifier.permissionGranted {
                    permissionCallout(
                        title: "等待屏幕录制权限以启用光学放大镜",
                        actionTitle: "一键授权",
                        action: { viewModel.openSystemSettings(pane: "screen") }
                    )
                }

                // 1. Hero Interactive Spatial Viewfinder Pad (Solves "I don't know what area size I need")
                SpatialLensSizerPad(
                    lensWidth: viewModel.magnifier.config.lensWidth,
                    lensHeight: viewModel.magnifier.config.lensHeight,
                    zoomFactor: viewModel.magnifier.config.zoomFactor,
                    shape: viewModel.magnifier.config.shape,
                    enabled: viewModel.magnifier.config.enabled,
                    displayWidth: max(1200, viewModel.magnifier.activeDisplayWidth),
                    displayHeight: max(750, viewModel.magnifier.activeDisplayHeight),
                    onResize: { w, h in
                        viewModel.patchMagnifier(
                            MagnifierConfigPatch(enabled: true, lensWidth: w, lensHeight: h),
                            flash: true
                        )
                    }
                )

                // 2. Four Scenario Presets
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
                                    .foregroundColor(isActive ? BoundlessTheme.opticCyan : BoundlessTheme.mistSlate.opacity(0.7))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(isActive ? BoundlessTheme.opticCyan.opacity(0.18) : Color.white.opacity(0.05))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .strokeBorder(
                                                isActive ? BoundlessTheme.opticCyan.opacity(0.55) : BoundlessTheme.prismEdge.opacity(0.10),
                                                lineWidth: 0.8
                                            )
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }

                // 3. Precision Zoom Scale
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text("光学倍率")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(BoundlessTheme.porcelainInk)
                        Spacer()
                        HStack(spacing: 5) {
                            ForEach(zoomQuickStops, id: \.self) { stop in
                                let close = abs(viewModel.magnifier.config.zoomFactor - stop) < 0.08
                                Button(String(format: "%.1f×", stop)) {
                                    viewModel.patchMagnifier(MagnifierConfigPatch(enabled: true, zoomFactor: stop), flash: true)
                                }
                                .buttonStyle(.plain)
                                .font(BoundlessTheme.displayMetric(11))
                                .foregroundColor(close ? BoundlessTheme.glassVoid : BoundlessTheme.mistSlate)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2.5)
                                .background(
                                    Capsule().fill(close ? BoundlessTheme.focalAmber : Color.white.opacity(0.06))
                                )
                            }
                        }
                    }

                    Slider(
                        value: Binding(
                            get: { viewModel.magnifier.config.zoomFactor },
                            set: { viewModel.patchMagnifier(MagnifierConfigPatch(enabled: true, zoomFactor: $0), flash: true) }
                        ),
                        in: MagnifierConfig.minZoom...MagnifierConfig.maxZoom,
                        step: 0.1
                    )
                    .tint(BoundlessTheme.opticCyan)
                }
                .padding(11)
                .background(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(Color.white.opacity(0.045))
                )

                // 4. Shape, Placement & Crisp Pixels
                HStack(spacing: 8) {
                    opticalToggleCard(
                        icon: viewModel.magnifier.config.shape == .circle ? "circle" : "rectangle.roundedtop",
                        title: viewModel.magnifier.config.shape.displayName,
                        subtitle: "切换形态",
                        active: viewModel.magnifier.config.shape == .circle
                    ) {
                        let next: LensShape = (viewModel.magnifier.config.shape == .circle) ? .roundedRect : .circle
                        viewModel.patchMagnifier(MagnifierConfigPatch(shape: next), flash: true)
                    }

                    opticalToggleCard(
                        icon: viewModel.magnifier.config.placement == .centered ? "scope" : "arrow.up.right.square",
                        title: viewModel.magnifier.config.placement.displayName,
                        subtitle: "跟随方式",
                        active: viewModel.magnifier.config.placement == .smartOffset
                    ) {
                        let next: LensPlacementMode = (viewModel.magnifier.config.placement == .centered) ? .smartOffset : .centered
                        viewModel.patchMagnifier(MagnifierConfigPatch(placement: next), flash: true)
                    }

                    opticalToggleCard(
                        icon: "sparkles",
                        title: "文字锐化",
                        subtitle: viewModel.magnifier.config.crispPixelMode ? "像素锐利" : "丝滑插值",
                        active: viewModel.magnifier.config.crispPixelMode
                    ) {
                        viewModel.patchMagnifier(MagnifierConfigPatch(crispPixelMode: !viewModel.magnifier.config.crispPixelMode), flash: true)
                    }
                }

                // 5. Quiet Optical Footer (Refresh Tier + Voice Hint)
                HStack {
                    Label(
                        viewModel.magnifier.config.enabled
                            ? "点击/滚轮 100% 穿透 · 自排除防套娃 · \(viewModel.magnifier.targetFPS)Hz"
                            : "已暂停采集 · 0% 额外 GPU 占用",
                        systemImage: "checkmark.shield"
                    )
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundColor(BoundlessTheme.mistSlate)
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
        active: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(active ? BoundlessTheme.opticCyan : BoundlessTheme.porcelainInk)
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(BoundlessTheme.porcelainInk)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 10))
                    .foregroundColor(BoundlessTheme.mistSlate)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(9)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(active ? BoundlessTheme.opticCyan.opacity(0.14) : Color.white.opacity(0.05))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(
                                active ? BoundlessTheme.opticCyan.opacity(0.45) : BoundlessTheme.prismEdge.opacity(0.10),
                                lineWidth: 0.8
                            )
                    )
            )
        }
        .buttonStyle(.plain)
    }
}

/// Interactive proportional mini-screen pad so far-from-screen users can visually feel and drag
/// the exact magnifier area while the real lens simultaneously resizes next to the deck.
struct SpatialLensSizerPad: View {
    let lensWidth: Double
    let lensHeight: Double
    let zoomFactor: Double
    let shape: LensShape
    let enabled: Bool
    let displayWidth: Double
    let displayHeight: Double
    let onResize: (Double, Double) -> Void

    @State private var dragBaseSize: CGSize?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("拖拽右下角实时感受视野大小")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(BoundlessTheme.porcelainInk)
                Spacer()
                Text(String(format: "%d×%d pt · %.1f×", Int(lensWidth), Int(lensHeight), zoomFactor))
                    .font(BoundlessTheme.monoCaption(11))
                    .foregroundColor(BoundlessTheme.opticCyan)
            }

            GeometryReader { geo in
                let padW = geo.size.width
                let padH = geo.size.height
                let effW = (shape == .circle) ? min(MagnifierConfig.maxHeight, max(MagnifierConfig.minHeight, (lensWidth + lensHeight) * 0.5)) : lensWidth
                let effH = (shape == .circle) ? effW : lensHeight
                let boxW = max(36, min(padW - 20, padW * CGFloat(effW / displayWidth) * 1.45))
                let boxH = max(26, min(padH - 16, padH * CGFloat(effH / displayHeight) * 1.45))

                ZStack {
                    // Subtle optical screen grid
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.black.opacity(0.32))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(BoundlessTheme.prismEdge.opacity(0.12), lineWidth: 0.8)
                        )

                    // Subtle grid lines
                    Path { p in
                        for i in 1..<4 {
                            let x = padW * CGFloat(i) / 4.0
                            p.move(to: CGPoint(x: x, y: 6))
                            p.addLine(to: CGPoint(x: x, y: padH - 6))
                        }
                        for j in 1..<3 {
                            let y = padH * CGFloat(j) / 3.0
                            p.move(to: CGPoint(x: 6, y: y))
                            p.addLine(to: CGPoint(x: padW - 6, y: y))
                        }
                    }
                    .stroke(BoundlessTheme.prismEdge.opacity(0.06), lineWidth: 0.7)

                    // Live Proportional Lens Silhouette
                    let radius: CGFloat = (shape == .circle) ? min(boxW, boxH) * 0.5 : 10
                    ZStack(alignment: .bottomTrailing) {
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .fill(enabled ? BoundlessTheme.opticCyan.opacity(0.18) : Color.white.opacity(0.08))
                            .overlay(
                                RoundedRectangle(cornerRadius: radius, style: .continuous)
                                    .strokeBorder(
                                        enabled ? BoundlessTheme.opticCyan : BoundlessTheme.mistSlate,
                                        lineWidth: 1.4
                                    )
                            )
                            .overlay {
                                Text(enabled ? String(format: "%.1f×", zoomFactor) : "已关")
                                    .font(BoundlessTheme.displayMetric(12.5))
                                    .foregroundColor(BoundlessTheme.porcelainInk)
                            }

                        // Direct-manipulation corner resize handle
                        Circle()
                            .fill(BoundlessTheme.focalAmber)
                            .frame(width: 14, height: 14)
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
                                        let scaleX = displayWidth / Double(max(1, padW)) / 1.45
                                        let scaleY = displayHeight / Double(max(1, padH)) / 1.45
                                        let nextW = min(MagnifierConfig.maxWidth, max(MagnifierConfig.minWidth, base.width + Double(val.translation.width) * scaleX * 1.6))
                                        let nextH = min(MagnifierConfig.maxHeight, max(MagnifierConfig.minHeight, base.height + Double(val.translation.height) * scaleY * 1.6))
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
            .frame(height: 112)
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
                            Button(viewModel.l1Testing ? "测试中..." : "测试连通性") {
                                viewModel.runL1ConnectivityTest()
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(BoundlessTheme.glassVoid)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(BoundlessTheme.opticCyan))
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
                Button(label, action: action)
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(BoundlessTheme.glassVoid)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(BoundlessTheme.focalAmber))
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
        Button(actionTitle, action: action)
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .semibold))
            .foregroundColor(BoundlessTheme.glassVoid)
            .padding(.horizontal, 9)
            .padding(.vertical, 4.5)
            .background(Capsule().fill(BoundlessTheme.focalAmber))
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
