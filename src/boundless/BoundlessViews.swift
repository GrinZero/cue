import Cocoa
import SwiftUI

// MARK: - Root Container (Standalone Tiny Floating Orb OR Optional Micro-Deck)

struct BoundlessRootView: View {
    @ObservedObject var viewModel: BoundlessViewModel

    var body: some View {
        ZStack {
            if viewModel.isExpanded {
                deckShell
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            } else if viewModel.shouldExpandOrbToPill {
                transientOrbPill
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
            } else {
                compactFloatingOrb
                    .transition(.opacity.combined(with: .scale(scale: 0.88)))
            }
        }
        .padding(BoundlessTheme.shadowPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.clear)
        .animation(
            viewModel.reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.84),
            value: viewModel.isExpanded
        )
        .animation(
            viewModel.reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.86),
            value: viewModel.shouldExpandOrbToPill
        )
        .animation(
            viewModel.reduceMotion ? nil : .easeInOut(duration: 0.16),
            value: viewModel.isListeningFn
        )
    }

    // MARK: Compact 46×46pt Floating Micro-Orb (Unobtrusive, Click to Open Menu Bar Hub)

    private var compactFloatingOrb: some View {
        Button(action: { viewModel.toggleHub() }) {
            ZStack {
                OpticalBlurBackdrop(material: .hudWindow, blendingMode: .behindWindow, cornerRadius: 23)
                    .allowsHitTesting(false)

                Circle()
                    .fill(BoundlessTheme.glassVoid.opacity(0.68))
                    .allowsHitTesting(false)

                Circle()
                    .strokeBorder(
                        viewModel.magnifier.config.pinned
                            ? AnyShapeStyle(BoundlessTheme.focalAmber.opacity(0.65))
                            : (viewModel.magnifier.config.enabled
                                ? AnyShapeStyle(BoundlessTheme.opticCyan.opacity(0.55))
                                : AnyShapeStyle(BoundlessTheme.quietRimGradient)),
                        lineWidth: 0.9
                    )
                    .allowsHitTesting(false)

                OpticalApertureOrb(
                    isListening: viewModel.isListeningFn,
                    isEnabled: viewModel.sidecarConfig.copilotEnabled,
                    isLiveMode: viewModel.sidecarConfig.executionMode == .live,
                    isMagnifierActive: viewModel.magnifier.config.enabled,
                    reduceMotion: viewModel.reduceMotion,
                    size: 36,
                    subtle: true
                )
                .allowsHitTesting(false)
            }
            .frame(width: BoundlessTheme.orbSize.width, height: BoundlessTheme.orbSize.height)
            .shadow(color: Color.black.opacity(0.32), radius: 9, x: 0, y: 3)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help("Cue · 点击打开顶部菜单栏面板")
    }

    // MARK: Slim 244×46pt Transient Pill (Appears Only During Active Listening or Brief Pulse)

    private var transientOrbPill: some View {
        HStack(spacing: 9) {
            Button(action: { viewModel.toggleHub() }) {
                OpticalApertureOrb(
                    isListening: viewModel.isListeningFn,
                    isEnabled: viewModel.sidecarConfig.copilotEnabled,
                    isLiveMode: viewModel.sidecarConfig.executionMode == .live,
                    isMagnifierActive: viewModel.magnifier.config.enabled,
                    reduceMotion: viewModel.reduceMotion,
                    size: 32,
                    subtle: false
                )
                .frame(width: 34, height: 34)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("点击打开菜单栏面板")

            Button(action: { viewModel.toggleHub() }) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(viewModel.primaryStatusHeadline)
                        .font(BoundlessTheme.bodyTitle(12))
                        .foregroundColor(
                            viewModel.isListeningFn
                                ? BoundlessTheme.focalAmber
                                : BoundlessTheme.porcelainInk
                        )
                        .lineLimit(1)
                    if viewModel.isListeningFn {
                        Text("松手即执行 · 普通话原样输入")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(BoundlessTheme.mistSlate)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 36)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if viewModel.magnifier.config.enabled {
                Text(viewModel.magnifier.config.pinned ? "已钉" : viewModel.magnifier.config.formattedZoom)
                    .font(BoundlessTheme.displayMetric(10.5))
                    .foregroundColor(viewModel.magnifier.config.pinned ? BoundlessTheme.focalAmber : BoundlessTheme.opticCyan)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(
                        Capsule().fill((viewModel.magnifier.config.pinned ? BoundlessTheme.focalAmber : BoundlessTheme.opticCyan).opacity(0.14))
                    )
                    .allowsHitTesting(false)
            }
        }
        .padding(.horizontal, 8)
        .frame(width: BoundlessTheme.orbPillSize.width, height: BoundlessTheme.orbPillSize.height)
        .background {
            ZStack {
                OpticalBlurBackdrop(material: .hudWindow, blendingMode: .behindWindow, cornerRadius: 23)
                Capsule(style: .continuous)
                    .fill(BoundlessTheme.glassVoid.opacity(0.72))
                Capsule(style: .continuous)
                    .strokeBorder(
                        viewModel.isListeningFn
                            ? BoundlessTheme.activeListeningRimGradient
                            : BoundlessTheme.multicoatRimGradient,
                        lineWidth: viewModel.isListeningFn ? 1.1 : 0.8
                    )
            }
            .allowsHitTesting(false)
        }
        .shadow(
            color: viewModel.isListeningFn
                ? BoundlessTheme.focalAmber.opacity(0.18)
                : Color.black.opacity(0.32),
            radius: 10,
            x: 0,
            y: 4
        )
    }

    // MARK: Optional Standalone Micro-Deck (Clean, Less-is-More Surface)

    private var deckShell: some View {
        let cornerRadius: CGFloat = 22

        return ZStack {
            ZStack {
                OpticalBlurBackdrop(material: .hudWindow, blendingMode: .behindWindow, cornerRadius: cornerRadius)

                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(BoundlessTheme.glassVoid.opacity(0.74))

                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(BoundlessTheme.topSpecularSheen)

                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        viewModel.isListeningFn
                            ? BoundlessTheme.activeListeningRimGradient
                            : BoundlessTheme.quietRimGradient,
                        lineWidth: 0.85
                    )
            }
            .allowsHitTesting(false)

            MicroDeckView(viewModel: viewModel)
        }
        .frame(width: BoundlessTheme.deckSize.width, height: BoundlessTheme.deckSize.height)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .shadow(color: Color.black.opacity(0.38), radius: 14, x: 0, y: 6)
    }
}

// MARK: - Living Optical-Acoustic Fn Aperture Orb (Restrained & Crisp)

struct OpticalApertureOrb: View {
    let isListening: Bool
    let isEnabled: Bool
    let isLiveMode: Bool
    let isMagnifierActive: Bool
    let reduceMotion: Bool
    var size: CGFloat = 38
    var subtle: Bool = false

    var body: some View {
        TimelineView(.animation(minimumInterval: reduceMotion ? 1.0 : (isListening ? 1.0 / 60.0 : (subtle ? 1.0 / 12.0 : 1.0 / 24.0)))) { timeline in
            let t = reduceMotion ? 0.0 : timeline.date.timeIntervalSinceReferenceDate
            Canvas { ctx, canvasSize in
                let center = CGPoint(x: canvasSize.width * 0.5, y: canvasSize.height * 0.5)
                let radius = min(canvasSize.width, canvasSize.height) * 0.5

                if isListening {
                    let pulse = 0.5 + 0.5 * sin(t * 7.2)
                    let outerR = radius - 1.5
                    ctx.stroke(
                        Path(ellipseIn: CGRect(x: center.x - outerR, y: center.y - outerR, width: outerR * 2, height: outerR * 2)),
                        with: .color(BoundlessTheme.focalAmber.opacity(0.42 + 0.40 * pulse)),
                        lineWidth: 1.5
                    )

                    for i in 0..<3 {
                        let baseAngle = t * 3.4 + Double(i) * (.pi * 2.0 / 3.0)
                        var arc = Path()
                        arc.addArc(
                            center: center,
                            radius: radius - 3.8,
                            startAngle: .radians(baseAngle),
                            endAngle: .radians(baseAngle + 0.95),
                            clockwise: false
                        )
                        let color = (i == 0) ? BoundlessTheme.focalAmber : BoundlessTheme.opticCyan
                        ctx.stroke(arc, with: .color(color.opacity(0.88)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    }
                } else {
                    let breathe = 0.5 + 0.5 * sin(t * 1.4)
                    let ringColor: Color = !isEnabled
                        ? BoundlessTheme.mistSlate.opacity(0.32)
                        : (isMagnifierActive ? BoundlessTheme.opticCyan : (isLiveMode ? BoundlessTheme.prismEdge : BoundlessTheme.focalAmber))

                    let outerR = radius - 2.0
                    ctx.stroke(
                        Path(ellipseIn: CGRect(x: center.x - outerR, y: center.y - outerR, width: outerR * 2, height: outerR * 2)),
                        with: .color(ringColor.opacity(isEnabled ? (subtle ? 0.28 + 0.14 * breathe : 0.34 + 0.18 * breathe) : 0.18)),
                        lineWidth: 1.0
                    )

                    let angle = t * (subtle ? 0.35 : 0.55)
                    var glint = Path()
                    glint.addArc(
                        center: center,
                        radius: outerR,
                        startAngle: .radians(angle),
                        endAngle: .radians(angle + 0.72),
                        clockwise: false
                    )
                    ctx.stroke(
                        glint,
                        with: .color((isMagnifierActive ? BoundlessTheme.opticCyan : BoundlessTheme.prismEdge).opacity(isEnabled ? (subtle ? 0.65 : 0.80) : 0.22)),
                        style: StrokeStyle(lineWidth: 1.35, lineCap: .round)
                    )
                }

                let innerR = radius - 5.5
                let pupilRect = CGRect(x: center.x - innerR, y: center.y - innerR, width: innerR * 2, height: innerR * 2)
                let fillTint: Color = isListening
                    ? BoundlessTheme.focalAmber.opacity(0.20)
                    : (isMagnifierActive ? BoundlessTheme.opticCyan.opacity(0.12) : BoundlessTheme.glassVoid.opacity(0.78))
                ctx.fill(Path(ellipseIn: pupilRect), with: .color(fillTint))
                ctx.stroke(Path(ellipseIn: pupilRect), with: .color(BoundlessTheme.prismEdge.opacity(0.16)), lineWidth: 0.65)
            }
            .overlay {
                Text("Fn")
                    .font(.system(size: size * 0.32, weight: .bold, design: .rounded))
                    .foregroundColor(
                        isListening
                            ? BoundlessTheme.focalAmber
                            : (isEnabled ? BoundlessTheme.porcelainInk : BoundlessTheme.mistSlate)
                    )
            }
        }
        .frame(width: size, height: size)
        .allowsHitTesting(false)
    }
}

// MARK: - Standalone Micro-Deck (Full Hit-Area Fixes + Minimal Calm Header)

struct MicroDeckView: View {
    @ObservedObject var viewModel: BoundlessViewModel
    @Namespace private var tabNamespace

    var body: some View {
        VStack(spacing: 0) {
            deckHeader
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 10)

            facetSelector
                .padding(.horizontal, 14)
                .padding(.bottom, 10)

            Rectangle()
                .fill(BoundlessTheme.hairline)
                .frame(height: 1)
                .allowsHitTesting(false)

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
                    size: 36,
                    subtle: true
                )
                .frame(width: 38, height: 38)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("点击切换：实时执行 / 仅预览 / 暂停")

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("Cue")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundColor(BoundlessTheme.porcelainInk)

                    StatusModeChip(viewModel: viewModel)
                }
                Text(viewModel.pulseBanner ?? viewModel.secondaryStatusLine)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(
                        viewModel.pulseBanner != nil
                            ? (viewModel.isPulseAmber ? BoundlessTheme.focalAmber : BoundlessTheme.opticCyan)
                            : BoundlessTheme.mistSlate
                    )
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            // Quick pin-in-place button when reading pane is enabled
            if viewModel.magnifier.config.enabled {
                Button(action: { viewModel.toggleMagnifierPinned() }) {
                    Image(systemName: viewModel.magnifier.config.pinned ? "pin.fill" : "pin")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(viewModel.magnifier.config.pinned ? BoundlessTheme.focalAmber : BoundlessTheme.mistSlate)
                        .frame(width: 28, height: 28)
                        .background(
                            Circle().fill(viewModel.magnifier.config.pinned ? BoundlessTheme.focalAmber.opacity(0.16) : BoundlessTheme.surfaceQuiet)
                        )
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(viewModel.magnifier.config.pinned ? "取消钉住，恢复跟随鼠标" : "钉在当前位置方便点击操作")
            }

            // Quick reading pane toggle — region-first readout!
            Button(action: { viewModel.toggleMagnifier() }) {
                HStack(spacing: 4) {
                    Image(systemName: viewModel.magnifier.config.enabled ? "viewfinder" : "magnifyingglass")
                        .font(.system(size: 11.5, weight: .semibold))
                    Text(viewModel.magnifier.config.enabled ? viewModel.magnifier.config.formattedSize : "视窗")
                        .font(BoundlessTheme.displayMetric(10.5))
                }
                .foregroundColor(viewModel.magnifier.config.enabled ? BoundlessTheme.opticCyan : BoundlessTheme.mistSlate)
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(
                    Capsule(style: .continuous)
                        .fill(viewModel.magnifier.config.enabled ? BoundlessTheme.opticCyan.opacity(0.14) : BoundlessTheme.surfaceQuiet)
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(
                                    viewModel.magnifier.config.enabled ? BoundlessTheme.opticCyan.opacity(0.45) : BoundlessTheme.hairline,
                                    lineWidth: 0.75
                                )
                        )
                )
                .contentShape(Capsule(style: .continuous))
            }
            .buttonStyle(.plain)
            .help("开启 / 关闭阅读视窗 (⌥⌘Z)")

            // Collapse back into compact orb — generous 28×28 circular hit-area
            Button(action: { viewModel.setExpanded(false) }) {
                Image(systemName: "chevron.down")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(BoundlessTheme.mistSlate)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(BoundlessTheme.surfaceQuiet))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("收起浮窗")
        }
    }

    private var facetSelector: some View {
        HStack(spacing: 3) {
            ForEach(BoundlessDeckTab.allCases, id: \.self) { tab in
                let selected = (viewModel.activeTab == tab)
                Button(action: {
                    withAnimation(viewModel.reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.84)) {
                        viewModel.activeTab = tab
                    }
                }) {
                    HStack(spacing: 5) {
                        Image(systemName: tab.symbolName)
                            .font(.system(size: 11, weight: .semibold))
                        Text(tab.title)
                            .font(.system(size: 12, weight: selected ? .semibold : .medium))
                        if tab == .core && viewModel.hasMissingPermission {
                            Circle()
                                .fill(BoundlessTheme.focalAmber)
                                .frame(width: 5, height: 5)
                        }
                    }
                    .foregroundColor(selected ? BoundlessTheme.porcelainInk : BoundlessTheme.mistSlate)
                    .frame(maxWidth: .infinity)
                    .frame(height: 30)
                    .background {
                        if selected {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(Color.white.opacity(0.11))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .strokeBorder(BoundlessTheme.prismEdge.opacity(0.18), lineWidth: 0.7)
                                )
                                .matchedGeometryEffect(id: "deckActiveTab", in: tabNamespace)
                        }
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(BoundlessTheme.surfaceRecessed)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(BoundlessTheme.hairline, lineWidth: 0.65)
                )
        )
    }
}

struct StatusModeChip: View {
    @ObservedObject var viewModel: BoundlessViewModel

    var body: some View {
        let label = viewModel.statusLabelText
        let tint: Color = !viewModel.sidecarConfig.copilotEnabled
            ? BoundlessTheme.mistSlate
            : (viewModel.sidecarConfig.executionMode == .live ? BoundlessTheme.opticCyan : BoundlessTheme.focalAmber)

        Text(label)
            .font(.system(size: 10, weight: .semibold))
            .foregroundColor(tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                Capsule(style: .continuous)
                    .fill(tint.opacity(0.13))
            )
            .allowsHitTesting(false)
    }
}

// MARK: - Facet: Intent Deck (Command-First, Flat & Crisp)

struct IntentDeckView: View {
    @ObservedObject var viewModel: BoundlessViewModel

    private let quickSamples = ["帮我贴一下", "钉在屏幕上", "打开放大镜", "大一点"]

    private let featuredCommands: [VoiceCommand] = [
        .paste, .copy, .pinImage, .screenshot,
        .enter, .pasteAndSend, .undo, .save,
        .selectAll, .cut, .newline, .redo,
    ]

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 12) {
                if !viewModel.health.accessibilityGranted {
                    permissionCallout(
                        title: "辅助功能未授权 · 无法监听全局 Fn",
                        actionTitle: "前往授权",
                        action: { viewModel.openSystemSettings(pane: "accessibility") }
                    )
                }

                VStack(alignment: .leading, spacing: 8) {
                    IntentPlaygroundBar(viewModel: viewModel)

                    HStack(spacing: 6) {
                        ForEach(quickSamples, id: \.self) { phrase in
                            Button(action: { viewModel.evaluatePlayground(phrase) }) {
                                Text(phrase)
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundColor(BoundlessTheme.porcelainInk.opacity(0.84))
                                    .padding(.horizontal, 8)
                                    .frame(height: 24)
                                    .background(Capsule(style: .continuous).fill(BoundlessTheme.surfaceQuiet))
                                    .contentShape(Capsule(style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if let eval = viewModel.playgroundResult {
                        IntentEvaluationCard(eval: eval, onExecute: { viewModel.executePlaygroundIntent() })
                    }
                }

                Rectangle().fill(BoundlessTheme.hairline).frame(height: 1)

                HStack(spacing: 6) {
                    Text("触发方式")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(BoundlessTheme.mistSlate)
                    Spacer()
                    modePill("实时", active: viewModel.sidecarConfig.copilotEnabled && viewModel.sidecarConfig.executionMode == .live, tint: BoundlessTheme.opticCyan) {
                        viewModel.setExecutionMode(.live)
                    }
                    modePill("预览", active: viewModel.sidecarConfig.copilotEnabled && viewModel.sidecarConfig.executionMode == .preview, tint: BoundlessTheme.focalAmber) {
                        viewModel.setExecutionMode(.preview)
                    }
                    modePill("暂停", active: !viewModel.sidecarConfig.copilotEnabled, tint: BoundlessTheme.mistSlate) {
                        if viewModel.sidecarConfig.copilotEnabled { viewModel.toggleCopilotEnabled() }
                    }
                }

                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text("语音意图")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(BoundlessTheme.mistSlate)
                        Spacer()
                        Text("单击开关")
                            .font(.system(size: 10.5))
                            .foregroundColor(BoundlessTheme.mistSlate.opacity(0.75))
                    }

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                        ForEach(featuredCommands, id: \.self) { cmd in
                            let rule = viewModel.sidecarConfig.rule(for: cmd)
                            Button(action: { viewModel.toggleCommandRule(cmd) }) {
                                HStack(spacing: 3) {
                                    Text(shortChipTitle(for: cmd))
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundColor(rule.enabled ? BoundlessTheme.porcelainInk : BoundlessTheme.mistSlate.opacity(0.55))
                                        .lineLimit(1)
                                    Spacer(minLength: 2)
                                    Text(cmd.shortcutDisplay)
                                        .font(BoundlessTheme.monoCaption(9.5))
                                        .foregroundColor(rule.enabled ? BoundlessTheme.opticCyan : BoundlessTheme.mistSlate.opacity(0.45))
                                }
                                .padding(.horizontal, 8)
                                .frame(height: 30)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(rule.enabled ? Color.white.opacity(0.065) : Color.black.opacity(0.14))
                                )
                                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .help("例句：\(cmd.sampleTriggers.joined(separator: " / "))")
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("最近脉搏")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(BoundlessTheme.mistSlate)

                    if viewModel.sessions.isEmpty {
                        Text("按住 Fn 说出「贴图」「打开放大镜」「钉在原地」即可实时响应；普通聊天保持原样打字。")
                            .font(.system(size: 11))
                            .foregroundColor(BoundlessTheme.mistSlate)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(BoundlessTheme.surfaceQuiet))
                    } else {
                        VStack(spacing: 4) {
                            ForEach(viewModel.sessions.prefix(3), id: \.id) { latest in
                                HStack(spacing: 8) {
                                    Text(latest.finalShortcut)
                                        .font(BoundlessTheme.monoCaption(10.5))
                                        .foregroundColor(BoundlessTheme.focalAmber)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(BoundlessTheme.focalAmber.opacity(0.13)))

                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(latest.insertedText.isEmpty ? latest.actionResult : "「\(latest.insertedText)」 → \(latest.finalLabel)")
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundColor(BoundlessTheme.porcelainInk)
                                            .lineLimit(1)
                                        Text("\(latest.appName) · \(String(format: "%.1fms", latest.neuralLatencyMs))")
                                            .font(.system(size: 10))
                                            .foregroundColor(BoundlessTheme.mistSlate)
                                    }
                                    Spacer()
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 7)
                                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(BoundlessTheme.surfaceQuiet))
                            }
                        }
                    }
                }
            }
            .padding(14)
        }
    }

    private func shortChipTitle(for cmd: VoiceCommand) -> String {
        switch cmd {
        case .enter: return "发送"
        case .pasteAndSend: return "贴并发送"
        default: return cmd.displayName
        }
    }

    private func modePill(_ title: String, active: Bool, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: active ? .semibold : .medium))
                .foregroundColor(active ? BoundlessTheme.porcelainInk : BoundlessTheme.mistSlate)
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(
                    Capsule(style: .continuous)
                        .fill(active ? tint.opacity(0.20) : BoundlessTheme.surfaceQuiet)
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(active ? tint.opacity(0.45) : Color.clear, lineWidth: 0.7)
                        )
                )
                .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

struct IntentPlaygroundBar: View {
    @ObservedObject var viewModel: BoundlessViewModel

    var body: some View {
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
                prompt: Text("试炼口语，如「帮我贴一下」「打开放大镜」")
                    .foregroundColor(BoundlessTheme.mistSlate.opacity(0.8))
            )
            .textFieldStyle(.plain)
            .font(.system(size: 12, weight: .medium))
            .foregroundColor(BoundlessTheme.porcelainInk)
            .onTapGesture { viewModel.onRequestKeyboardFocus?() }
            .onSubmit { viewModel.executePlaygroundIntent() }

            if !viewModel.playgroundText.isEmpty {
                Button(action: { viewModel.evaluatePlayground("") }) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundColor(BoundlessTheme.mistSlate)
                        .frame(width: 22, height: 22)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 36)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(BoundlessTheme.surfaceRecessed)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(BoundlessTheme.hairline, lineWidth: 0.75)
                )
        )
    }
}

struct IntentEvaluationCard: View {
    let eval: UnifiedPlaygroundEvaluation
    let onExecute: () -> Void

    var body: some View {
        let accent = eval.wouldExecute
            ? (eval.isMagnifierIntent ? BoundlessTheme.opticCyan : BoundlessTheme.focalAmber)
            : BoundlessTheme.mistSlate

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(eval.wouldExecute ? "\(eval.displayName) \(eval.shortcut)" : "静默放行 · 保持打字")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(eval.wouldExecute ? BoundlessTheme.porcelainInk : BoundlessTheme.mistSlate)

                Spacer()

                Text(String(format: "%.0f%% · %.1fms", eval.confidence * 100, eval.latencyMs))
                    .font(BoundlessTheme.monoCaption(10))
                    .foregroundColor(accent)

                if eval.isMagnifierIntent && eval.wouldExecute {
                    Button(action: onExecute) {
                        Text("生效")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(BoundlessTheme.glassVoid)
                            .padding(.horizontal, 9)
                            .frame(height: 22)
                            .background(Capsule().fill(BoundlessTheme.opticCyan))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.08))
                    Capsule()
                        .fill(accent)
                        .frame(width: max(6, geo.size.width * CGFloat(min(1, max(0, eval.confidence)))))
                }
            }
            .frame(height: 3.5)

            if let reject = eval.guardrailRejection {
                Text("护栏拦截：\(reject)")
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
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(accent.opacity(0.09))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(accent.opacity(0.28), lineWidth: 0.7)
                )
        )
    }
}

// MARK: - Facet 2: Optics Deck (Region-First Viewfinder Pad + Pin-in-Place + Gentle Zoom)

struct OpticsDeckView: View {
    @ObservedObject var viewModel: BoundlessViewModel

    private let gentleZoomStops: [Double] = [1.15, 1.25, 1.4, 1.6]

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 9) {
                if !viewModel.magnifier.permissionGranted {
                    permissionCallout(
                        title: "等待屏幕录制权限以启用阅读视窗",
                        actionTitle: "去开启",
                        action: { viewModel.openSystemSettings(pane: "screen") }
                    )
                }

                // 1. Hero 1:1 Spatial Viewfinder Pad (Region footprint first!)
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

                // 2. Four Reading Presets
                HStack(spacing: 6) {
                    ForEach(LensSizePreset.allCases, id: \.self) { preset in
                        let isActive = (viewModel.magnifier.config.activePreset == preset)
                        Button(action: { viewModel.applyMagnifierPreset(preset) }) {
                            VStack(spacing: 2) {
                                Text(preset.shortLabel)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundColor(isActive ? BoundlessTheme.porcelainInk : BoundlessTheme.mistSlate)
                                Text("\(Int(preset.lensSize.width))×\(Int(preset.lensSize.height))")
                                    .font(BoundlessTheme.monoCaption(9))
                                    .foregroundColor(isActive ? BoundlessTheme.opticCyan : BoundlessTheme.mistSlate.opacity(0.65))
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(isActive ? BoundlessTheme.opticCyan.opacity(0.15) : BoundlessTheme.surfaceQuiet)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .strokeBorder(
                                                isActive ? BoundlessTheme.opticCyan.opacity(0.45) : Color.clear,
                                                lineWidth: 0.75
                                            )
                                    )
                            )
                            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .help("\(preset.subtitle)（\(Int(preset.lensSize.width))×\(Int(preset.lensSize.height)) pt）")
                    }
                }

                // 3. Primary Region Footprint Slider (Open, Clean)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("区域画幅")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(BoundlessTheme.porcelainInk)
                        Spacer()
                        Text(viewModel.magnifier.config.formattedSize)
                            .font(BoundlessTheme.displayMetric(12))
                            .foregroundColor(BoundlessTheme.opticCyan)
                    }

                    HStack(spacing: 8) {
                        Button(action: { viewModel.stepMagnifierArea(deltaWidth: -64, deltaHeight: -40) }) {
                            Image(systemName: "minus")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(BoundlessTheme.mistSlate)
                                .frame(width: 24, height: 24)
                                .background(Circle().fill(Color.white.opacity(0.06)))
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)

                        Slider(
                            value: Binding(
                                get: { viewModel.magnifier.config.areaScaleProgress },
                                set: { viewModel.setMagnifierAreaScale($0) }
                            ),
                            in: 0...1
                        )
                        .tint(BoundlessTheme.opticCyan)

                        Button(action: { viewModel.stepMagnifierArea(deltaWidth: 64, deltaHeight: 40) }) {
                            Image(systemName: "plus")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(BoundlessTheme.mistSlate)
                                .frame(width: 24, height: 24)
                                .background(Circle().fill(Color.white.opacity(0.06)))
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(BoundlessTheme.surfaceQuiet))

                // 4. Gentle Far-View Magnification (1.10×–2.20×)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("轻倍率")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(BoundlessTheme.porcelainInk)
                        Spacer()
                        HStack(spacing: 4) {
                            ForEach(gentleZoomStops, id: \.self) { stop in
                                let close = abs(viewModel.magnifier.config.zoomFactor - stop) < 0.06
                                Button(action: {
                                    viewModel.patchMagnifier(MagnifierConfigPatch(enabled: true, zoomFactor: stop), flash: true)
                                }) {
                                    Text(MagnifierConfig.formatZoom(stop))
                                        .font(BoundlessTheme.displayMetric(10))
                                        .foregroundColor(close ? BoundlessTheme.glassVoid : BoundlessTheme.mistSlate)
                                        .padding(.horizontal, 6.5)
                                        .frame(height: 22)
                                        .background(Capsule().fill(close ? BoundlessTheme.focalAmber : Color.white.opacity(0.06)))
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
                    .tint(BoundlessTheme.focalAmber)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(BoundlessTheme.surfaceQuiet))

                // 5. Tracking Mode (Deadzone Push vs Follow), Pin-in-Place, Shape & Crisp Pixels
                HStack(spacing: 6) {
                    let isDeadzone = (viewModel.magnifier.config.trackingMode == .deadzonePush)
                    opticalToggleCard(
                        icon: isDeadzone ? "viewfinder.rectangular" : "scope",
                        title: viewModel.magnifier.config.trackingMode.displayName,
                        subtitle: isDeadzone ? "安全区静止·推边平移" : "画面实时随指针动",
                        active: isDeadzone && !viewModel.magnifier.config.pinned
                    ) {
                        viewModel.toggleMagnifierTrackingMode()
                    }

                    opticalToggleCard(
                        icon: viewModel.magnifier.config.pinned ? "pin.fill" : "pin",
                        title: viewModel.magnifier.config.pinned ? "已钉原地" : "钉住视野",
                        subtitle: viewModel.magnifier.config.pinned ? "点击解除钉住" : "完全锁死不推墙",
                        active: viewModel.magnifier.config.pinned,
                        accent: BoundlessTheme.focalAmber
                    ) {
                        viewModel.toggleMagnifierPinned()
                    }
                }

                HStack(spacing: 6) {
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
                        icon: "sparkles",
                        title: "文字锐化",
                        subtitle: viewModel.magnifier.config.crispPixelMode ? "像素锐利" : "丝滑插值",
                        active: viewModel.magnifier.config.crispPixelMode
                    ) {
                        viewModel.patchMagnifier(MagnifierConfigPatch(crispPixelMode: !viewModel.magnifier.config.crispPixelMode), flash: true)
                    }
                }

                Label(
                    viewModel.magnifier.config.enabled
                        ? (viewModel.magnifier.config.pinned
                            ? "已钉原地 · 视野内精准点击 · ESC / Fn+右键秒关 · \(viewModel.magnifier.targetFPS)Hz"
                            : (viewModel.magnifier.config.trackingMode == .deadzonePush
                                ? "安全区静止点击/选字 · 顶边推墙平移 · ESC 秒关 · \(viewModel.magnifier.targetFPS)Hz"
                                : "ESC / Fn+右键秒关 · Fn+滚轮调大小/收起 · \(viewModel.magnifier.targetFPS)Hz"))
                        : "按住 Fn / 上侧键 + 滚轮上推即开（默认定锚推墙），ESC 秒关",
                    systemImage: viewModel.magnifier.config.enabled ? "checkmark.shield" : "computermouse"
                )
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(BoundlessTheme.mistSlate.opacity(0.82))
            }
            .padding(14)
        }
    }

    private func opticalToggleCard(
        icon: String,
        title: String,
        subtitle: String,
        active: Bool,
        accent: Color = BoundlessTheme.opticCyan,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(active ? accent : BoundlessTheme.porcelainInk)
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(BoundlessTheme.porcelainInk)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 9.5))
                    .foregroundColor(BoundlessTheme.mistSlate)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(9)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(active ? accent.opacity(0.13) : BoundlessTheme.surfaceQuiet)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(active ? accent.opacity(0.42) : Color.clear, lineWidth: 0.7)
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

/// Interactive proportional mini-screen pad for dragging exact reading-pane area (region-first, supports up to 1440×900).
struct SpatialLensSizerPad: View {
    let lensWidth: Double
    let lensHeight: Double
    let zoomFactor: Double
    let shape: LensShape
    let enabled: Bool
    var pinned: Bool = false
    let displayWidth: Double
    let displayHeight: Double
    let onResize: (Double, Double) -> Void

    @State private var dragBaseSize: CGSize?

    var body: some View {
        let accent = pinned ? BoundlessTheme.focalAmber : BoundlessTheme.opticCyan

        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("拖拽右下角调节阅读画幅")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(BoundlessTheme.porcelainInk)
                Spacer()
                Text("\(Int(lensWidth.rounded()))×\(Int(lensHeight.rounded())) pt · \(MagnifierConfig.formatZoom(zoomFactor))")
                    .font(BoundlessTheme.monoCaption(10.5))
                    .foregroundColor(accent)
            }

            GeometryReader { geo in
                let padW = geo.size.width
                let padH = geo.size.height
                let effW = (shape == .circle) ? min(MagnifierConfig.maxHeight, max(MagnifierConfig.minHeight, (lensWidth + lensHeight) * 0.5)) : lensWidth
                let effH = (shape == .circle) ? effW : lensHeight
                let boxW = max(36, min(padW - 18, padW * CGFloat(effW / displayWidth)))
                let boxH = max(24, min(padH - 14, padH * CGFloat(effH / displayHeight)))

                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(BoundlessTheme.surfaceRecessed)
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(BoundlessTheme.hairline, lineWidth: 0.7)
                        )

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
                    .stroke(BoundlessTheme.prismEdge.opacity(0.055), lineWidth: 0.65)
                    .allowsHitTesting(false)

                    let radius: CGFloat = (shape == .circle) ? min(boxW, boxH) * 0.5 : 9
                    ZStack(alignment: .bottomTrailing) {
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .fill(enabled ? accent.opacity(0.16) : Color.white.opacity(0.06))
                            .overlay(
                                RoundedRectangle(cornerRadius: radius, style: .continuous)
                                    .strokeBorder(
                                        enabled ? accent.opacity(0.88) : BoundlessTheme.mistSlate.opacity(0.6),
                                        lineWidth: pinned ? 1.5 : 1.2
                                    )
                            )
                            .overlay {
                                if enabled {
                                    VStack(spacing: 1) {
                                        Text("\(Int(effW.rounded()))×\(Int(effH.rounded()))")
                                            .font(BoundlessTheme.displayMetric(boxH > 50 ? 12.5 : 10))
                                            .foregroundColor(BoundlessTheme.porcelainInk)
                                        if boxH > 46 {
                                            Text(pinned ? "已钉住 · \(MagnifierConfig.formatZoom(zoomFactor))" : "轻放大 \(MagnifierConfig.formatZoom(zoomFactor))")
                                                .font(.system(size: 9, weight: .medium))
                                                .foregroundColor(accent.opacity(0.92))
                                        }
                                    }
                                } else {
                                    Text("已关")
                                        .font(BoundlessTheme.displayMetric(11))
                                        .foregroundColor(BoundlessTheme.mistSlate)
                                }
                            }

                        Circle()
                            .fill(BoundlessTheme.focalAmber)
                            .frame(width: 16, height: 16)
                            .overlay(
                                Image(systemName: "arrow.up.left.and.arrow.down.right")
                                    .font(.system(size: 7.5, weight: .bold))
                                    .foregroundColor(BoundlessTheme.glassVoid)
                            )
                            .contentShape(Circle().inset(by: -6))
                            .offset(x: 6, y: 6)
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
            .frame(height: 102)
        }
    }
}

// MARK: - Facet 3: Core / Settings Deck

struct CoreDeckView: View {
    @ObservedObject var viewModel: BoundlessViewModel

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 9) {
                VStack(alignment: .leading, spacing: 7) {
                    Text("桌面小光球")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(BoundlessTheme.mistSlate)

                    OrbModeSelectorRow(viewModel: viewModel)
                }

                Rectangle().fill(BoundlessTheme.hairline).frame(height: 1)

                VStack(alignment: .leading, spacing: 6) {
                    Text("权限与引擎")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(BoundlessTheme.mistSlate)

                    statusRow(
                        title: "辅助功能 (全局 Fn & 文本改写)",
                        ok: viewModel.health.accessibilityGranted,
                        detail: viewModel.health.accessibilityGranted ? "已授权 · EventTap 活跃" : "未授权",
                        actionLabel: viewModel.health.accessibilityGranted ? nil : "去开启",
                        action: { viewModel.openSystemSettings(pane: "accessibility") }
                    )
                    statusRow(
                        title: "屏幕录制 (ScreenCaptureKit)",
                        ok: viewModel.magnifier.permissionGranted,
                        detail: viewModel.magnifier.permissionState.label,
                        actionLabel: viewModel.magnifier.permissionGranted ? nil : "去开启",
                        action: { viewModel.openSystemSettings(pane: "screen") }
                    )
                    statusRow(
                        title: "本地音素引擎 (\(viewModel.health.model.format))",
                        ok: viewModel.health.model.ready,
                        detail: "\(viewModel.health.model.numCommands) 类意图 · 校验通过",
                        actionLabel: nil,
                        action: {}
                    )
                }

                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text("外设触发")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(BoundlessTheme.mistSlate)
                        Spacer()
                        Text("中键 100% 物理直通")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(BoundlessTheme.jadeReady)
                    }

                    if let mouse = viewModel.health.devices.first(where: { $0.isM575 }) ?? viewModel.health.devices.first {
                        HStack {
                            Image(systemName: "computermouse.fill")
                                .foregroundColor(BoundlessTheme.opticCyan)
                            Text(mouse.product)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundColor(BoundlessTheme.porcelainInk)
                            Spacer()
                            if let bat = mouse.batteryPercent {
                                Text("\(bat)%")
                                    .font(BoundlessTheme.monoCaption(10.5))
                                    .foregroundColor(BoundlessTheme.jadeReady)
                            }
                        }

                        HStack {
                            Text("侧键长按触发 Fn")
                                .font(.system(size: 11))
                                .foregroundColor(BoundlessTheme.mistSlate)
                            Spacer()
                            Text("\(viewModel.sidecarConfig.mouse.upHoldFnMs) ms")
                                .font(BoundlessTheme.monoCaption(10.5))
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
                                .font(.system(size: 11))
                                .foregroundColor(BoundlessTheme.porcelainInk)
                        }
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                    } else {
                        Text("零外设开箱即用 · 直接按住键盘 Fn 即可触发语音意图。")
                            .font(.system(size: 11))
                            .foregroundColor(BoundlessTheme.mistSlate)
                    }
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(BoundlessTheme.surfaceQuiet))

                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("AI Decision 灰区仲裁")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundColor(BoundlessTheme.porcelainInk)
                            Text("关闭即 0 网络请求")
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
                                    .frame(height: 24)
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
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(BoundlessTheme.surfaceQuiet))

                HStack {
                    Text("端口 \(String(viewModel.health.port)) · 独立隔离实例")
                        .font(BoundlessTheme.monoCaption(9.5))
                        .foregroundColor(BoundlessTheme.mistSlate.opacity(0.7))
                    Spacer()
                    Button(action: { viewModel.requestQuit() }) {
                        Text("退出 Cue")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundColor(BoundlessTheme.coralAlert.opacity(0.9))
                            .padding(.horizontal, 8)
                            .frame(height: 24)
                            .background(Capsule().fill(BoundlessTheme.coralAlert.opacity(0.10)))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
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
                .frame(width: 6.5, height: 6.5)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(BoundlessTheme.porcelainInk)
                Text(detail)
                    .font(.system(size: 9.5))
                    .foregroundColor(BoundlessTheme.mistSlate)
            }
            Spacer()
            if let label = actionLabel {
                Button(action: action) {
                    Text(label)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(BoundlessTheme.glassVoid)
                        .padding(.horizontal, 9)
                        .frame(height: 22)
                        .background(Capsule().fill(BoundlessTheme.focalAmber))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5.5)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(BoundlessTheme.surfaceQuiet))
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
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(BoundlessTheme.surfaceRecessed))
            .onTapGesture { viewModel.onRequestKeyboardFocus?() }
        }
    }
}

// MARK: - Shared Orb Display Mode Selector (Used in Hub & Settings)

struct OrbModeSelectorRow: View {
    @ObservedObject var viewModel: BoundlessViewModel
    var showPreviewButton: Bool = true

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                ForEach(OrbDisplayMode.allCases, id: \.self) { mode in
                    let active = (viewModel.orbDisplayMode == mode)
                    Button(action: { viewModel.setOrbDisplayMode(mode) }) {
                        HStack(spacing: 4) {
                            Image(systemName: mode.symbolName)
                                .font(.system(size: 10.5, weight: .semibold))
                            Text(mode.shortTitle)
                                .font(.system(size: 11, weight: active ? .semibold : .medium))
                        }
                        .foregroundColor(active ? BoundlessTheme.porcelainInk : BoundlessTheme.mistSlate)
                        .frame(maxWidth: .infinity)
                        .frame(height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(active ? Color.white.opacity(0.11) : Color.clear)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .help(mode.detail)
                }

                if showPreviewButton {
                    Button(action: { viewModel.previewOrbBriefly(duration: 4.0) }) {
                        Image(systemName: "eye")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(BoundlessTheme.opticCyan)
                            .frame(width: 28, height: 28)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(BoundlessTheme.opticCyan.opacity(0.12))
                            )
                            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .help("在桌面短暂预览 46pt 小光球")
                }
            }
            .padding(3)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(BoundlessTheme.surfaceRecessed)
            )

            Text(viewModel.orbDisplayMode.detail)
                .font(.system(size: 10))
                .foregroundColor(BoundlessTheme.mistSlate.opacity(0.85))
                .lineLimit(1)
        }
    }
}

// MARK: - Shared Actionable Permission Callout

private func permissionCallout(title: String, actionTitle: String, action: @escaping () -> Void) -> some View {
    HStack(spacing: 8) {
        Image(systemName: "exclamationmark.triangle.fill")
            .font(.system(size: 11.5))
            .foregroundColor(BoundlessTheme.focalAmber)
        Text(title)
            .font(.system(size: 11, weight: .medium))
            .foregroundColor(BoundlessTheme.porcelainInk)
            .lineLimit(2)
        Spacer()
        Button(action: action) {
            Text(actionTitle)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundColor(BoundlessTheme.glassVoid)
                .padding(.horizontal, 9)
                .frame(height: 22)
                .background(Capsule().fill(BoundlessTheme.focalAmber))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
    .padding(9)
    .background(
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(BoundlessTheme.focalAmber.opacity(0.12))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(BoundlessTheme.focalAmber.opacity(0.35), lineWidth: 0.7)
            )
    )
}
