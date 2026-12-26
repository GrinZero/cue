import Cocoa
import SwiftUI

/// Rich, expressive macOS Menu Bar Hub popover ("Spend boldness in one place"):
/// - Top Optical Aperture Hero carries the signature luminous aurora, live waveform ring, and status pill.
/// - Everything below is calm, razor-sharp, flat-layered, and 100% hit-test accurate (`contentShape` on every control).
struct MenuBarHubRootView: View {
    @ObservedObject var viewModel: BoundlessViewModel
    @Namespace private var hubTabNamespace

    private let cornerRadius: CGFloat = 20

    var body: some View {
        ZStack {
            // Backing frosted glass layer (non-interactive)
            ZStack {
                OpticalBlurBackdrop(material: .popover, blendingMode: .behindWindow, cornerRadius: cornerRadius)

                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(BoundlessTheme.glassVoid.opacity(0.76))

                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        viewModel.isListeningFn
                            ? BoundlessTheme.activeListeningRimGradient
                            : BoundlessTheme.multicoatRimGradient,
                        lineWidth: viewModel.isListeningFn ? 1.15 : 0.85
                    )
            }
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                // 1. Signature Expressive Hero Banner (the one bold jewel inside the menu bar)
                OpticalHeroBanner(viewModel: viewModel)
                    .padding(.horizontal, 12)
                    .padding(.top, 12)
                    .padding(.bottom, 10)

                // 2. Full-Width Sliding Segmented Bar (100% clickable rect per tab)
                hubSegmentedBar
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)

                Rectangle()
                    .fill(BoundlessTheme.hairline)
                    .frame(height: 1)
                    .allowsHitTesting(false)

                // 3. Active Hub Pane
                Group {
                    switch viewModel.hubTab {
                    case .hub:
                        HubOverviewPane(viewModel: viewModel)
                    case .intent:
                        IntentDeckView(viewModel: viewModel)
                    case .optics:
                        OpticsDeckView(viewModel: viewModel)
                    case .settings:
                        CoreDeckView(viewModel: viewModel)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // 4. Calm Utility Footer
                Rectangle()
                    .fill(BoundlessTheme.hairline)
                    .frame(height: 1)
                    .allowsHitTesting(false)

                hubFooter
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
            }
        }
        .frame(width: BoundlessTheme.hubSize.width, height: BoundlessTheme.hubSize.height)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .shadow(color: Color.black.opacity(0.42), radius: 14, x: 0, y: 6)
        .padding(BoundlessTheme.hubShadowPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.clear)
    }

    private var hubSegmentedBar: some View {
        HStack(spacing: 3) {
            ForEach(MenuBarHubTab.allCases, id: \.self) { tab in
                let selected = (viewModel.hubTab == tab)
                Button(action: {
                    withAnimation(viewModel.reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.85)) {
                        viewModel.hubTab = tab
                    }
                }) {
                    HStack(spacing: 4) {
                        Image(systemName: tab.symbolName)
                            .font(.system(size: 10.5, weight: .semibold))
                        Text(tab.title)
                            .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                        if tab == .settings && viewModel.hasMissingPermission {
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
                                .fill(Color.white.opacity(0.12))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .strokeBorder(BoundlessTheme.prismEdge.opacity(0.20), lineWidth: 0.65)
                                )
                                .matchedGeometryEffect(id: "hubActiveSegment", in: hubTabNamespace)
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

    private var hubFooter: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(viewModel.hasMissingPermission ? BoundlessTheme.focalAmber : BoundlessTheme.jadeReady)
                .frame(width: 6, height: 6)

            Text(
                viewModel.hasMissingPermission
                    ? "部分权限待开启"
                    : "已就绪 · 端口 \(String(viewModel.health.port))"
            )
            .font(BoundlessTheme.monoCaption(10))
            .foregroundColor(BoundlessTheme.mistSlate)
            .lineLimit(1)

            Spacer()

            Button(action: {
                viewModel.closeHub()
                viewModel.setExpanded(true, tab: .intent)
            }) {
                HStack(spacing: 3) {
                    Image(systemName: "macwindow.on.rectangle")
                        .font(.system(size: 10, weight: .semibold))
                    Text("独立浮窗")
                        .font(.system(size: 10.5, weight: .medium))
                }
                .foregroundColor(BoundlessTheme.mistSlate)
                .padding(.horizontal, 8)
                .frame(height: 24)
                .background(Capsule().fill(BoundlessTheme.surfaceQuiet))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("弹出可拖拽的独立浮窗微盘")

            Button(action: { viewModel.requestQuit() }) {
                Image(systemName: "power")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(BoundlessTheme.mistSlate)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(BoundlessTheme.surfaceQuiet))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("退出 Cue")
        }
    }
}

// MARK: - Expressive Optical Hero Banner (Rich Aurora + Acoustic Arcs)

private struct OpticalHeroBanner: View {
    @ObservedObject var viewModel: BoundlessViewModel

    var body: some View {
        ZStack {
            // Subtle breathing aurora gradient canvas (decorative, non-interactive)
            TimelineView(.animation(minimumInterval: viewModel.reduceMotion ? 1.0 : (viewModel.isListeningFn ? 1.0 / 60.0 : 1.0 / 16.0))) { timeline in
                let t = viewModel.reduceMotion ? 0.0 : timeline.date.timeIntervalSinceReferenceDate
                Canvas { ctx, size in
                    let w = size.width
                    let h = size.height

                    // Soft drifting cyan orb (top-left)
                    let cx1 = w * (0.20 + 0.06 * sin(t * 0.45))
                    let cy1 = h * (0.25 + 0.12 * cos(t * 0.35))
                    let g1 = Gradient(colors: [
                        (viewModel.isListeningFn ? BoundlessTheme.focalAmber : BoundlessTheme.opticCyan).opacity(0.28),
                        Color.clear,
                    ])
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: cx1 - 95, y: cy1 - 75, width: 190, height: 150)),
                        with: .radialGradient(g1, center: CGPoint(x: cx1, y: cy1), startRadius: 0, endRadius: 95)
                    )

                    // Soft drifting iris/amber orb (bottom-right)
                    let cx2 = w * (0.82 + 0.05 * cos(t * 0.38))
                    let cy2 = h * (0.78 + 0.10 * sin(t * 0.42))
                    let g2 = Gradient(colors: [
                        (viewModel.magnifier.config.enabled ? BoundlessTheme.irisBloom : BoundlessTheme.focalAmber).opacity(0.20),
                        Color.clear,
                    ])
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: cx2 - 90, y: cy2 - 70, width: 180, height: 140)),
                        with: .radialGradient(g2, center: CGPoint(x: cx2, y: cy2), startRadius: 0, endRadius: 90)
                    )

                    // Delicate optical horizon wave across bottom edge
                    var wave = Path()
                    let baseY = h - 10
                    let amp: CGFloat = viewModel.isListeningFn ? 5.2 : 1.6
                    let freq: Double = viewModel.isListeningFn ? 4.2 : 1.8
                    wave.move(to: CGPoint(x: 0, y: baseY))
                    for step in stride(from: 0.0, through: Double(w), by: 4.0) {
                        let norm = step / Double(max(1, w))
                        let envelope = sin(norm * .pi)
                        let y = baseY + CGFloat(sin(norm * .pi * freq + t * (viewModel.isListeningFn ? 5.5 : 1.2)) * envelope) * amp
                        wave.addLine(to: CGPoint(x: step, y: y))
                    }
                    ctx.stroke(
                        wave,
                        with: .linearGradient(
                            Gradient(colors: [
                                BoundlessTheme.opticCyan.opacity(0.0),
                                (viewModel.isListeningFn ? BoundlessTheme.focalAmber : BoundlessTheme.opticCyan).opacity(viewModel.isListeningFn ? 0.65 : 0.32),
                                BoundlessTheme.prismEdge.opacity(viewModel.isListeningFn ? 0.45 : 0.18),
                                BoundlessTheme.focalAmber.opacity(0.0),
                            ]),
                            startPoint: .zero,
                            endPoint: CGPoint(x: w, y: 0)
                        ),
                        lineWidth: viewModel.isListeningFn ? 1.4 : 0.9
                    )
                }
            }
            .allowsHitTesting(false)

            // Foreground interactive controls
            HStack(spacing: 11) {
                Button(action: { viewModel.cycleCoreMode() }) {
                    OpticalApertureOrb(
                        isListening: viewModel.isListeningFn,
                        isEnabled: viewModel.sidecarConfig.copilotEnabled,
                        isLiveMode: viewModel.sidecarConfig.executionMode == .live,
                        isMagnifierActive: viewModel.magnifier.config.enabled,
                        reduceMotion: viewModel.reduceMotion,
                        size: 46,
                        subtle: false
                    )
                    .frame(width: 48, height: 48)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("单击切换：实时执行 / 仅预览 / 暂停")

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("Cue")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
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

                // Hero quick reading-pane toggle (region-first)
                Button(action: { viewModel.toggleMagnifier() }) {
                    VStack(spacing: 2) {
                        Image(systemName: viewModel.magnifier.config.enabled ? (viewModel.magnifier.config.pinned ? "pin.fill" : "viewfinder") : "magnifyingglass")
                            .font(.system(size: 13, weight: .semibold))
                        Text(viewModel.magnifier.config.enabled ? viewModel.magnifier.config.formattedZoom : "视窗")
                            .font(BoundlessTheme.displayMetric(10))
                    }
                    .foregroundColor(
                        viewModel.magnifier.config.enabled
                            ? (viewModel.magnifier.config.pinned ? BoundlessTheme.focalAmber : BoundlessTheme.opticCyan)
                            : BoundlessTheme.porcelainInk.opacity(0.85)
                    )
                    .frame(width: 52, height: 44)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(
                                viewModel.magnifier.config.enabled
                                    ? (viewModel.magnifier.config.pinned ? BoundlessTheme.focalAmber : BoundlessTheme.opticCyan).opacity(0.16)
                                    : Color.white.opacity(0.08)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(
                                        viewModel.magnifier.config.enabled
                                            ? (viewModel.magnifier.config.pinned ? BoundlessTheme.focalAmber : BoundlessTheme.opticCyan).opacity(0.48)
                                            : BoundlessTheme.prismEdge.opacity(0.16),
                                        lineWidth: 0.75
                                    )
                            )
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("开关阅读视窗 (⌥⌘Z)")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
        }
        .frame(height: 82)
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(BoundlessTheme.glassVoid.opacity(0.58))
                .overlay(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(BoundlessTheme.hubHeroWash.opacity(0.38))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .strokeBorder(BoundlessTheme.prismEdge.opacity(0.16), lineWidth: 0.75)
                )
        )
        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
    }
}

// MARK: - Tab 0: Hub Overview Pane (All High-Frequency Controls, Zero Clutter)

private struct HubOverviewPane: View {
    @ObservedObject var viewModel: BoundlessViewModel

    private let quickSamples = ["帮我贴一下", "钉在屏幕上", "打开放大镜"]

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 10) {
                if viewModel.hasMissingPermission {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 11.5))
                            .foregroundColor(BoundlessTheme.focalAmber)
                        Text(!viewModel.health.accessibilityGranted ? "需开启辅助功能以监听全局 Fn" : "需开启屏幕录制以启用放大镜")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(BoundlessTheme.porcelainInk)
                            .lineLimit(1)
                        Spacer()
                        Button(action: {
                            viewModel.openSystemSettings(pane: !viewModel.health.accessibilityGranted ? "accessibility" : "screen")
                        }) {
                            Text("授权")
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
                    )
                }

                // 1. Dual Core Instrument Cards (Magnifier + Core Mode)
                HStack(spacing: 8) {
                    magnifierControlCard
                    coreModeCard
                }

                // 2. Desktop Floating Orb Policy
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("桌面小光球")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(BoundlessTheme.mistSlate)
                        Spacer()
                        Text(viewModel.orbDisplayMode.title)
                            .font(BoundlessTheme.monoCaption(9.5))
                            .foregroundColor(BoundlessTheme.opticCyan)
                    }

                    OrbModeSelectorRow(viewModel: viewModel, showPreviewButton: true)
                }

                // 3. Inline Quick Voice Intent Sandbox
                VStack(alignment: .leading, spacing: 7) {
                    Text("即时试炼")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(BoundlessTheme.mistSlate)

                    IntentPlaygroundBar(viewModel: viewModel)

                    HStack(spacing: 5) {
                        ForEach(quickSamples, id: \.self) { phrase in
                            Button(action: { viewModel.triggerQuickSample(phrase) }) {
                                Text(phrase)
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundColor(BoundlessTheme.porcelainInk.opacity(0.82))
                                    .padding(.horizontal, 8)
                                    .frame(height: 23)
                                    .background(Capsule().fill(BoundlessTheme.surfaceQuiet))
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if let eval = viewModel.playgroundResult {
                        IntentEvaluationCard(eval: eval, onExecute: { viewModel.executePlaygroundIntent() })
                    }
                }

                // 4. Quick Action Dock (6 High-Value Shortcuts)
                VStack(alignment: .leading, spacing: 6) {
                    Text("快捷动作")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(BoundlessTheme.mistSlate)

                    LazyVGrid(
                        columns: [
                            GridItem(.flexible(), spacing: 6),
                            GridItem(.flexible(), spacing: 6),
                            GridItem(.flexible(), spacing: 6),
                        ],
                        spacing: 6
                    ) {
                        quickActionTile(icon: viewModel.magnifier.config.pinned ? "pin.fill" : "pin", title: viewModel.magnifier.config.pinned ? "取消钉住" : "钉在原地", active: viewModel.magnifier.config.pinned) {
                            viewModel.toggleMagnifierPinned()
                        }
                        quickActionTile(icon: "rectangle.roundedtop", title: "半屏大窗", active: viewModel.magnifier.config.activePreset == .large) {
                            viewModel.applyMagnifierPreset(.large)
                        }
                        quickActionTile(icon: "sparkles", title: "文字锐化", active: viewModel.magnifier.config.crispPixelMode) {
                            viewModel.patchMagnifier(MagnifierConfigPatch(crispPixelMode: !viewModel.magnifier.config.crispPixelMode), flash: true)
                        }
                        quickActionTile(icon: "arrow.up.left.and.arrow.down.right", title: "调整画幅", active: false) {
                            viewModel.hubTab = .optics
                        }
                        quickActionTile(icon: "waveform.path.ecg", title: "意图矩阵", active: false) {
                            viewModel.hubTab = .intent
                        }
                        quickActionTile(icon: "gearshape", title: "权限外设", active: false) {
                            viewModel.hubTab = .settings
                        }
                    }
                }
            }
            .padding(12)
        }
    }

    private var magnifierControlCard: some View {
        let on = viewModel.magnifier.config.enabled
        let pinned = viewModel.magnifier.config.pinned
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: on ? (pinned ? "pin.fill" : "viewfinder") : "magnifyingglass")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(on ? (pinned ? BoundlessTheme.focalAmber : BoundlessTheme.opticCyan) : BoundlessTheme.mistSlate)
                Spacer()
                Button(action: { viewModel.toggleMagnifier() }) {
                    Text(on ? "开" : "关")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(on ? BoundlessTheme.glassVoid : BoundlessTheme.mistSlate)
                        .padding(.horizontal, 8)
                        .frame(height: 20)
                        .background(Capsule().fill(on ? BoundlessTheme.opticCyan : Color.white.opacity(0.08)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(viewModel.magnifier.config.formattedSize)
                    .font(BoundlessTheme.displayMetric(15.5))
                    .foregroundColor(BoundlessTheme.porcelainInk)
                    .lineLimit(1)
                Spacer()
                HStack(spacing: 3) {
                    miniStepButton("minus") {
                        viewModel.stepMagnifierArea(deltaWidth: -64, deltaHeight: -40)
                    }
                    miniStepButton("plus") {
                        if !on {
                            viewModel.patchMagnifier(MagnifierConfigPatch(enabled: true), flash: false)
                        }
                        viewModel.stepMagnifierArea(deltaWidth: 64, deltaHeight: 40)
                    }
                }
            }

            Text("\(pinned ? "已钉住" : viewModel.magnifier.config.trackingMode.displayName) · 轻放大 \(viewModel.magnifier.config.formattedZoom) · \(viewModel.magnifier.targetFPS)Hz")
                .font(.system(size: 9.5))
                .foregroundColor(BoundlessTheme.mistSlate)
                .lineLimit(1)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(on ? (pinned ? BoundlessTheme.focalAmber : BoundlessTheme.opticCyan).opacity(0.09) : BoundlessTheme.surfaceQuiet)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(on ? (pinned ? BoundlessTheme.focalAmber : BoundlessTheme.opticCyan).opacity(0.32) : BoundlessTheme.hairline, lineWidth: 0.7)
                )
        )
    }

    private var coreModeCard: some View {
        let enabled = viewModel.sidecarConfig.copilotEnabled
        let isLive = viewModel.sidecarConfig.executionMode == .live

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "waveform.circle")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(!enabled ? BoundlessTheme.mistSlate : (isLive ? BoundlessTheme.focalAmber : BoundlessTheme.opticCyan))
                Spacer()
                Text("\(viewModel.health.model.numCommands) 意图")
                    .font(BoundlessTheme.monoCaption(9.5))
                    .foregroundColor(BoundlessTheme.mistSlate)
            }

            HStack(spacing: 3) {
                compactModeBtn("实时", active: enabled && isLive, tint: BoundlessTheme.opticCyan) {
                    viewModel.setExecutionMode(.live)
                }
                compactModeBtn("预览", active: enabled && !isLive, tint: BoundlessTheme.focalAmber) {
                    viewModel.setExecutionMode(.preview)
                }
                compactModeBtn("暂停", active: !enabled, tint: BoundlessTheme.mistSlate) {
                    if enabled { viewModel.toggleCopilotEnabled() }
                }
            }
            .padding(2)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(BoundlessTheme.surfaceRecessed))

            Text("按住 Fn 或侧键触发")
                .font(.system(size: 9.5))
                .foregroundColor(BoundlessTheme.mistSlate)
                .lineLimit(1)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(BoundlessTheme.surfaceQuiet)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(BoundlessTheme.hairline, lineWidth: 0.7)
                )
        )
    }

    private func miniStepButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9.5, weight: .bold))
                .foregroundColor(BoundlessTheme.porcelainInk)
                .frame(width: 22, height: 22)
                .background(Circle().fill(Color.white.opacity(0.08)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }

    private func compactModeBtn(_ title: String, active: Bool, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.5, weight: active ? .semibold : .medium))
                .foregroundColor(active ? BoundlessTheme.porcelainInk : BoundlessTheme.mistSlate)
                .frame(maxWidth: .infinity)
                .frame(height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(active ? tint.opacity(0.24) : Color.clear)
                )
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func quickActionTile(icon: String, title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(active ? BoundlessTheme.opticCyan : BoundlessTheme.porcelainInk.opacity(0.85))
                Text(title)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundColor(active ? BoundlessTheme.porcelainInk : BoundlessTheme.mistSlate)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(active ? BoundlessTheme.opticCyan.opacity(0.12) : BoundlessTheme.surfaceQuiet)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(active ? BoundlessTheme.opticCyan.opacity(0.35) : Color.clear, lineWidth: 0.7)
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
