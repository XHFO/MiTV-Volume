import SwiftUI
import VolumeCore

/// Menu-bar drawer content.
/// Shell blur comes from AppKit `NSGlassEffectView`; scene chips / volume use
/// SwiftUI Liquid Glass so neighboring tints can refract into each other.
struct ControlPanelView: View {
    @ObservedObject var model: ControlPanelModel
    let actions: ControlPanelActions
    let dismiss: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    private enum PanelSection: Hashable {
        case devices, scenes, source, windows, appearance, more
    }

    @State private var revealSection: PanelSection?
    @State private var expandDevices = false
    @State private var expandSource = false
    @State private var expandWindow = false
    @State private var expandAppearance = false
    @State private var expandSystem = false
    /// Persisted: not every TV installs XH 光流 / 流光溢彩.
    @AppStorage("SceneSectionExpanded") private var expandScenes = true
    @State private var draftVolume: Float = 0
    @State private var isDraggingVolume = false
    @State private var editingSourceID: String?
    @State private var editingSourceName = ""
    @FocusState private var sourceNameFocused: Bool
    @Namespace private var sceneGlassNamespace

    var body: some View {
        VStack(spacing: 0) {
            statusHeader
            hairline
            ScrollViewReader { reader in
                menuContents
                    .onChange(of: revealSection) { _, target in
                        guard let target else { return }
                        // Only follow an explicit expansion, never a status refresh.
                        DispatchQueue.main.async {
                            guard revealSection == target else { return }
                            revealSection = nil
                            reader.scrollTo(target, anchor: .top)
                        }
                    }
            }
        }
        .frame(width: 328)
        .padding(.vertical, 4)
        .background(Color.clear)
        .onAppear {
            expandDevices = !model.isSessionReady
            expandSource = !model.xhflowPaired || model.xhflowNeedsPairing
            expandScenes = expandScenes || model.xhflowNeedsPairing
            draftVolume = model.volumeScalar
        }
        .onChange(of: model.isSessionReady) { _, ready in
            if ready { expandDevices = false }
        }
        .onChange(of: model.volumeValue) {
            guard !isDraggingVolume else { return }
            draftVolume = model.volumeScalar
        }
    }

    private var menuContents: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 0) {
                if !model.banner.isEmpty {
                    noteRow(model.banner, symbol: "info.circle")
                    hairline
                }

                if model.xhflowPaired && !model.switchableInputs.isEmpty {
                    inputShortcuts
                    hairline
                }

                if model.xhflowPaired {
                    TVUpdateNotice(software: model.tvSoftware) { actions.showTVSoftware(true) }
                }
                if model.localNetworkDenied && !model.localNetworkPromptSuppressed {
                    menuAction("本地网络未授权 · 查看解决方法", symbol: "network.slash") {
                        actions.showGuide(.network)
                    }
                    hairline
                }
                if model.windowMoveOnAway && !model.windowMoveTrusted && !model.accessibilityPromptSuppressed {
                    menuAction("窗口归位等待授权 · 打开辅助功能", symbol: "hand.raised") {
                        actions.openAccessibility()
                    }
                }
                devicesSection.id(PanelSection.devices)
                hairline

                if !model.isSessionReady {
                    if model.canEnable && model.needsAudioAuthorization && !model.activating {
                        noteRow("启用时需管理员授权，声音会短暂停顿。请先暂停通话或播放。", symbol: "lock.shield")
                    }
                    enableRow
                    hairline
                }

                disclosure(
                    .scenes, "流光溢彩",
                    symbol: "sparkles",
                    isOpen: $expandScenes,
                    tip: model.xhflowPaired
                        ? "灯光场景按信号源绑定。需电视安装 XH 光流 0.6.3+；同网自动配对，无需输入 token。未使用时可折叠本段。"
                        : "灯光场景按信号源绑定。选择电视后会自动连接同 IP 上的 XH 光流；若电视要求配对，粘贴二维码链接即可。未使用时可折叠本段。",
                    chromeOnHover: true
                ) {
                    sceneSectionBody
                }
                hairline

                disclosure(
                    .source, "信号源设置",
                    symbol: PanelSymbols.signalSourcesMenu,
                    isOpen: $expandSource,
                    tip: sourceSectionTip,
                    chromeOnHover: true
                ) {
                    sourceBody
                }
                hairline

                disclosure(
                    .windows, "窗口归位",
                    symbol: "macwindow.on.rectangle",
                    isOpen: $expandWindow,
                    tip: windowSectionTip,
                    chromeOnHover: true
                ) {
                    windowBody
                }
                hairline

                disclosure(.appearance, "音频外观", symbol: "paintpalette", isOpen: $expandAppearance, chromeOnHover: true) {
                    appearanceBody
                }
                hairline

                disclosure(.more, "更多", symbol: "ellipsis.circle", isOpen: $expandSystem, chromeOnHover: true) {
                    systemBody
                }
            }
        }
        .scrollContentBackground(.hidden)
    }

    private var statusHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: volumeSymbol)
                    .font(.system(size: 13, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.primary)
                    .frame(width: Metrics.icon)
                Text(model.statusTitle)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                Spacer(minLength: 0)
                if model.volumeConnected, let value = model.volumeValue,
                   !model.statusTitle.hasSuffix("\(value)/\(model.volumeMaximum)") {
                    Text("\(value)")
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            if model.volumeConnected {
                volumeSlider
            }
        }
        .padding(.horizontal, Metrics.hPad)
        .padding(.vertical, 12)
    }

    private var volumeSymbol: String {
        guard model.volumeConnected else { return "speaker.wave.2.fill" }
        let level = isDraggingVolume ? draftVolume : model.volumeScalar
        if level <= 0.001 { return "speaker.slash.fill" }
        if level < 0.34 { return "speaker.wave.1.fill" }
        if level < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }

    private var volumeSlider: some View {
        // Custom control (native NSSlider track washes grey on glass; custom NSSliderCell
        // broke hit-testing). Accent track + white knob; glass only while dragging.
        SoundMenuStyleVolumeSlider(
            value: Binding(
                get: { isDraggingVolume ? draftVolume : model.volumeScalar },
                set: { newValue in
                    draftVolume = newValue
                    if isDraggingVolume {
                        actions.setVolume(newValue)
                    }
                }
            ),
            isEnabled: !model.activating && model.isSessionReady,
            onEditingChanged: { editing in
                isDraggingVolume = editing
                if editing {
                    draftVolume = model.volumeScalar
                } else {
                    actions.setVolume(draftVolume)
                }
            }
        )
        .frame(height: 28)
        .accessibilityLabel("音量")
        .accessibilityValue(Text("\(Int(((isDraggingVolume ? draftVolume : model.volumeScalar) * 100).rounded()))%"))
        .accessibilityAdjustableAction { direction in
            let step: Float = 0.05
            let current = isDraggingVolume ? draftVolume : model.volumeScalar
            let next: Float
            switch direction {
            case .increment: next = min(1, current + step)
            case .decrement: next = max(0, current - step)
            @unknown default: return
            }
            draftVolume = next
            actions.setVolume(next)
        }
    }

    private var devicesSection: some View {
        let canCollapse = model.isSessionReady
        let isOpen = !canCollapse || expandDevices
        return VStack(spacing: 0) {
            Button {
                guard canCollapse else { return }
                expandDevices.toggle()
                scheduleRelayout(revealing: expandDevices ? .devices : nil)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: canCollapse && !isOpen ? "checkmark.circle.fill" : "cable.connector")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: Metrics.icon)
                    if canCollapse && !isOpen {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(model.selectedTVSummary)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Text(model.selectedOutputSummary)
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    } else {
                        Text("电视与输出")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.primary)
                    }
                    Spacer(minLength: 0)
                    if canCollapse {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .rotationEffect(.degrees(isOpen ? 90 : 0))
                    }
                }
                .padding(.horizontal, Metrics.hPad)
                .padding(.vertical, 11)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canCollapse)

            if isOpen {
                sectionLabel("电视", symbol: "tv")
                if model.televisions.isEmpty {
                    noteRow(model.searching ? "正在搜索局域网…" : "未发现电视", symbol: "antenna.radiowaves.left.and.right")
                } else {
                    ForEach(model.televisions, id: \.host) { tv in
                        menuRow(
                            title: tv.name,
                            subtitle: tv.host,
                            symbol: "tv.fill",
                            selected: tv == model.selectedTV,
                            muted: model.isSessionReady && tv == model.selectedTV
                        ) { actions.selectTV(tv) }
                    }
                }
                menuAction("手动填写电视 IP…", symbol: "network", enabled: !model.searching && !model.activating) {
                    actions.enterTVHost()
                }
                menuAction("重新搜索电视", symbol: "arrow.clockwise", enabled: !model.searching && !model.activating) {
                    actions.searchTVs()
                }
                if model.networkCheck == .noTV {
                    menuAction("打开本地网络设置…", symbol: "gear") {
                        actions.openLocalNetworkSettings()
                    }
                } else if model.networkCheck == .noNetwork {
                    noteRow("请连接 Wi-Fi 或以太网后重新搜索。", symbol: "wifi.slash")
                } else if model.localNetworkDenied {
                    noteRow(
                        "局域网访问未授权，自动发现与电视通信会被系统拦截。",
                        symbol: "network.slash"
                    )
                    menuAction("打开本地网络设置…", symbol: "gear") {
                        actions.openLocalNetworkSettings()
                    }
                    if model.localNetworkPromptSuppressed {
                        noteRow("已按你的选择暂停局域网权限提醒。", symbol: "bell.slash")
                    } else {
                        menuAction("暂不授权，不再提示", symbol: "bell.slash") {
                            actions.suppressLocalNetworkPrompt()
                        }
                    }
                }

                sectionLabel("输出设备", symbol: "hifispeaker")
                if model.outputs.isEmpty {
                    noteRow("没有可用的输出设备", symbol: "hifispeaker")
                } else {
                    ForEach(model.outputs, id: \.uid) { output in
                        menuRow(
                            title: output.name,
                            symbol: "hifispeaker.fill",
                            selected: output.uid == model.selectedOutputUID,
                            muted: model.isSessionReady && output.uid == model.selectedOutputUID
                        ) { actions.selectOutput(output.uid) }
                    }
                }
            }
        }
    }

    private var enableRow: some View {
        Button(action: actions.enableSelection) {
            HStack(spacing: 10) {
                Image(systemName: model.activating ? "hourglass" : "bolt.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: Metrics.icon)
                Text(model.activating ? "正在启用…" : model.pendingActivation ? "重试启用" : "启用音量控制")
                    .font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Metrics.hPad)
            .padding(.vertical, 12)
            .foregroundStyle(model.canEnable && !model.activating ? Color.accentColor : Color.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!model.canEnable || model.activating || model.searching || model.localNetworkDenied)
    }

    @ViewBuilder
    private var sceneSectionBody: some View {
        if let scene = model.activeScene {
            HStack(spacing: 6) {
                accentGlowSymbol(
                    scene.symbolName,
                    tint: sceneLabelColor(scene, selected: true, emphasize: false),
                    size: 12,
                    intensity: 1
                )
                Text("当前 · \(scene.label)")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(sceneLabelColor(scene, selected: true, emphasize: false))
                    .fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 0)
                if model.syncEnabledOnTV {
                    Text("同步中")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, Metrics.hPad)
            .padding(.bottom, 4)
        }

        if !model.xhflowPaired {
            if model.xhflowAutoPairing {
                noteRow("正在与电视自动配对…", symbol: "antenna.radiowaves.left.and.right")
            } else if model.xhflowNeedsPairing {
                noteRow(
                    "请升级电视端 XH 光流（0.6.3+）以自动配对；也可复制二维码作兜底。",
                    symbol: "arrow.up.circle"
                )
                menuAction("二维码兜底配对…", symbol: "doc.on.clipboard") { actions.pairXHFlow() }
            } else {
                noteRow(
                    model.xhflowHost.map { "正在连接 \($0)…" } ?? "请先选择电视",
                    symbol: "cable.connector"
                )
            }
            menuAction("手动指定 XH 光流 IP…", symbol: "network") { actions.enterXHFlowHost() }
            if model.xhflowHost != nil {
                menuAction("重新连接", symbol: "arrow.clockwise") { actions.reconnectXHFlow() }
            }
        } else if model.sourceInputs.isEmpty {
            noteRow("等待信号源列表…", symbol: "cable.connector")
        } else {
            ForEach(model.sourceInputs, id: \.identifier) { input in
                sceneRow(input)
            }
        }
    }

    private func sceneRow(_ input: TVInputState) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            sceneSourceTitleRow(input)
                .padding(.horizontal, Metrics.hPad)

            // Extra vertical padding + disabled clip so chip glow can bloom past the row.
            ScrollView(.horizontal, showsIndicators: false) {
                sceneChipRow(for: input)
                    .padding(.horizontal, Metrics.hPad)
                    .padding(.vertical, 14)
            }
            .scrollClipDisabled()

            if model.lastSceneFeedbackSourceID == input.identifier,
               !model.sceneMessage.isEmpty {
                Text(model.sceneMessage)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(model.banner.isEmpty ? Color.secondary : Color.orange.opacity(0.95))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Metrics.hPad)
                    .padding(.bottom, 2)
                    .transition(.opacity)
            }
        }
        .padding(.vertical, 6)
        .animation(.easeOut(duration: 0.15), value: model.sceneMessage)
    }

    /// Source title bar: video-port icon only appears while the pointer is over this row.
    private func sceneSourceTitleRow(_ input: TVInputState) -> some View {
        SceneSourceTitleBar(
            title: model.displayName(for: input),
            isComputer: input.identifier == model.computerInputID,
            isEditing: editingSourceID == input.identifier,
            editingName: $editingSourceName,
            sourceNameFocused: $sourceNameFocused,
            icon: {
                sourceIconMenu(input)
            },
            onBeginEdit: { beginSourceRename(input) },
            onCommit: { commitSourceRename(input) },
            onCancel: { cancelSourceRename() }
        )
    }

    private func sourceIconMenu(_ input: TVInputState) -> some View {
        SourceIconMenuControl(
            symbol: model.displaySymbol(for: input),
            tint: sourceTint(input.identifier),
            iconWidth: Metrics.icon,
            onPick: { actions.setSourceIcon(input.identifier, $0) },
            onReset: { actions.setSourceIcon(input.identifier, nil) }
        )
    }

    private func beginSourceRename(_ input: TVInputState) {
        editingSourceName = model.displayName(for: input)
        editingSourceID = input.identifier
        // Nonactivating menu panel must become key before TextField can accept typing.
        actions.focusPanelForEditing()
        // Focus is applied in the TextField.onAppear once the field is mounted.
    }

    private func commitSourceRename(_ input: TVInputState) {
        let trimmed = editingSourceName.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallback = input.label.trimmingCharacters(in: .whitespacesAndNewlines)
        let value = trimmed.isEmpty || trimmed == fallback ? nil : trimmed
        actions.renameSource(input.identifier, value)
        editingSourceID = nil
        sourceNameFocused = false
    }

    private func cancelSourceRename() {
        editingSourceID = nil
        sourceNameFocused = false
        editingSourceName = ""
    }

    @ViewBuilder
    private func sceneChipRow(for input: TVInputState) -> some View {
        let chips = HStack(spacing: 8) {
            ForEach(ScenePreset.menuOrder, id: \.rawValue) { preset in
                sceneChip(input: input, preset: preset)
            }
        }
        .fixedSize(horizontal: true, vertical: false)

        if #available(macOS 26.0, *) {
            // Shared sampling region so neighboring tinted chips refract into each other.
            GlassEffectContainer(spacing: 10) {
                chips
            }
            .fixedSize(horizontal: true, vertical: false)
        } else {
            chips
        }
    }

    /// Bloom + tinted glass only on the active TV input or the row just bound.
    private func shouldEmphasizeScene(_ input: TVInputState) -> Bool {
        if let active = model.activeSourceID, active == input.identifier { return true }
        if let recent = model.lastSceneFeedbackSourceID, recent == input.identifier { return true }
        // Before we know the live input, keep quiet (no multi-row bloom).
        return false
    }

    @ViewBuilder
    private func sceneChip(input: TVInputState, preset: ScenePreset) -> some View {
        let selected = model.preset(for: input.identifier) == preset
        let emphasize = selected && shouldEmphasizeScene(input)
        let tint = sceneTint(preset)
        let labelColor = sceneLabelColor(preset, selected: selected, emphasize: emphasize)
        let label = HStack(spacing: 4) {
            Image(systemName: preset.symbolName)
                .font(.system(size: 11, weight: .semibold))
                // Monochrome when emphasized so glass tint doesn't muddy hierarchical layers.
                .symbolRenderingMode(emphasize && preset != .off ? .monochrome : .hierarchical)
            Text(preset.label)
                .font(.system(size: 12, weight: selected ? .semibold : .medium))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
            if preset == .off, selected {
                Image(systemName: "checkmark")
                    .font(.system(size: 10, weight: .bold))
            }
        }
        .padding(.horizontal, 11)
        .frame(minHeight: Metrics.chipHit)
        .fixedSize(horizontal: true, vertical: false)
        .contentShape(Capsule())

        // 「全关」：纯文字按钮，无玻璃卡片 / 无强调色光晕；选中用字重 + checkmark。
        // Use semantic primary/secondary — fixed low opacities wash out on light glass.
        if preset == .off {
            Button {
                actions.bindScene(input.identifier, preset)
            } label: {
                label
                    .foregroundStyle(selected ? Color.primary : Color.secondary)
            }
            .buttonStyle(.plain)
            .disabled(model.sceneBusy || model.activating)
            .help(selected ? "已关闭此信号源的灯光场景" : "关闭此信号源的灯光场景")
        } else {
            // Emphasized chip: luminous bloom + regular tinted glass + bright label.
            // Light: white label on richer glass (not dark ink on pale tint).
            let glowOuter = colorScheme == .dark ? 0.42 : 0.48
            let glowInner = colorScheme == .dark ? 0.60 : 0.62
            let glassTint = colorScheme == .dark ? 0.36 : 0.62
            let selectedStroke = tint.opacity(colorScheme == .dark ? 0.55 : 0.72)
            let specular = LinearGradient(
                colors: colorScheme == .dark
                    ? [Color.white.opacity(0.42), tint.opacity(0.25), Color.white.opacity(0.12)]
                    : [Color.white.opacity(0.88), Color.white.opacity(0.35), tint.opacity(0.45)],
                startPoint: .top,
                endPoint: .bottom
            )

            ZStack {
                if emphasize {
                    // Soft luminous halo — white core + tint bloom for 光感.
                    Capsule(style: .continuous)
                        .fill(Color.white.opacity(colorScheme == .dark ? 0.18 : 0.55))
                        .blur(radius: 7)
                        .scaleEffect(1.08)
                        .allowsHitTesting(false)
                    Capsule(style: .continuous)
                        .fill(tint.opacity(glowOuter))
                        .blur(radius: 18)
                        .scaleEffect(1.55)
                        .allowsHitTesting(false)
                    Capsule(style: .continuous)
                        .fill(tint.opacity(glowInner))
                        .blur(radius: 9)
                        .scaleEffect(1.22)
                        .allowsHitTesting(false)
                }

                if #available(macOS 26.0, *) {
                    Button {
                        actions.bindScene(input.identifier, preset)
                    } label: {
                        label
                            .foregroundStyle(labelColor)
                            .shadow(
                                color: emphasize
                                    ? (colorScheme == .dark
                                        ? tint.opacity(0.35)
                                        : Color.black.opacity(0.22))
                                    : .clear,
                                radius: emphasize ? 0.8 : 0,
                                y: emphasize ? 0.4 : 0
                            )
                    }
                    .buttonStyle(.plain)
                    // Regular glass holds tint + refraction better than clear for selected chips.
                    .glassEffect(
                        emphasize
                            ? .regular.tint(tint.opacity(glassTint)).interactive()
                            : .clear.interactive(),
                        in: .capsule
                    )
                    .overlay {
                        if emphasize {
                            Capsule(style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: [
                                            Color.white.opacity(colorScheme == .dark ? 0.22 : 0.38),
                                            Color.white.opacity(0)
                                        ],
                                        startPoint: .top,
                                        endPoint: .center
                                    )
                                )
                                .padding(1.2)
                                .allowsHitTesting(false)
                        }
                    }
                    .overlay {
                        Capsule(style: .continuous)
                            .strokeBorder(
                                emphasize
                                    ? AnyShapeStyle(specular)
                                    : AnyShapeStyle(selected ? selectedStroke : Color.primary.opacity(0.12)),
                                lineWidth: emphasize ? 1.25 : (selected ? 1.1 : 0.8)
                            )
                    }
                    .shadow(
                        color: emphasize ? tint.opacity(colorScheme == .dark ? 0.35 : 0.28) : .clear,
                        radius: emphasize ? 8 : 0,
                        y: emphasize ? 2 : 0
                    )
                    .glassEffectID("\(input.identifier)-\(preset.rawValue)", in: sceneGlassNamespace)
                    .disabled(model.sceneBusy || model.activating)
                } else {
                    Button {
                        actions.bindScene(input.identifier, preset)
                    } label: {
                        label
                            .foregroundStyle(labelColor)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(
                                        emphasize
                                            ? tint.opacity(colorScheme == .dark ? 0.28 : 0.55)
                                            : (selected
                                                ? tint.opacity(colorScheme == .dark ? 0.08 : 0.22)
                                                : Color.primary.opacity(0.05))
                                    )
                            )
                            .overlay {
                                if emphasize {
                                    Capsule(style: .continuous)
                                        .fill(
                                            LinearGradient(
                                                colors: [
                                                    Color.white.opacity(0.35),
                                                    Color.white.opacity(0)
                                                ],
                                                startPoint: .top,
                                                endPoint: .center
                                            )
                                        )
                                        .padding(1)
                                        .allowsHitTesting(false)
                                }
                            }
                            .overlay {
                                Capsule(style: .continuous)
                                    .strokeBorder(
                                        emphasize
                                            ? AnyShapeStyle(specular)
                                            : AnyShapeStyle(selected ? selectedStroke : Color.primary.opacity(0.12)),
                                        lineWidth: emphasize ? 1.25 : 1
                                    )
                            }
                            .shadow(
                                color: emphasize ? tint.opacity(0.30) : .clear,
                                radius: emphasize ? 8 : 0,
                                y: emphasize ? 2 : 0
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(model.sceneBusy || model.activating)
                }
            }
        }
    }

    private var inputShortcuts: some View {
        let cards = InputCardLayout(model.switchableInputs, computerID: model.computerInputID, id: \.identifier)
        return VStack(spacing: 0) {
            sectionLabel("切换信号源", symbol: "tv")
            VStack(spacing: 6) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 2), spacing: 6) {
                    ForEach(cards.compact, id: \.identifier) { input in
                        inputButton(input)
                    }
                }
                if let wide = cards.wide {
                    inputButton(wide, computer: cards.computerID != nil)
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
            if !model.inputFeedback.isEmpty {
                noteRow(model.inputFeedback, symbol: model.switchingInput ? "hourglass" : "info.circle")
            }
        }
    }

    private func inputButton(_ input: TVInputState, computer: Bool = false) -> some View {
        let current = input.identifier == model.activeSourceID
        let name = model.displayName(for: input)
        return Button {
            if (!current || input == .builtIn) && !model.switchingInput {
                actions.switchTVInput(input.identifier)
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: model.displaySymbol(for: input))
                    .foregroundStyle(sourceTint(input.identifier))
                Text(name).lineLimit(1)
                if computer {
                    Text("本机").font(.caption).foregroundStyle(.secondary)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(.primary.opacity(0.09), in: Capsule())
                        .fixedSize()
                }
                Spacer(minLength: 0)
                if current {
                    Image(systemName: "checkmark").fontWeight(.semibold)
                }
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.primary)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .glassEffect(current ? .regular.tint(sourceTint(input.identifier).opacity(0.32)).interactive()
                             : .clear.interactive(), in: .rect(cornerRadius: 9))
        .disabled(model.switchingInput)
        .accessibilityAddTraits(current ? .isSelected : [])
        .help(name + " · " + input.label)
    }

    private var sourceSectionTip: String {
        var lines = [
            "读取与切换依赖电视端 XH 光流；默认使用所选电视局域网 IP，同网会自动配对。请保持电视上配置后台开启。"
        ]
        if let host = model.xhflowHost {
            let mode = model.xhflowManualHost == nil ? "自动" : "手动"
            let auth: String = {
                if model.xhflowCompanionPaired || model.xhflowHasCompanionToken { return "已自动配对" }
                if model.xhflowHasToken { return "二维码配对" }
                if model.xhflowPaired { return "已连接" }
                return "未连接"
            }()
            lines.append("当前地址（\(mode)·\(auth)）：\(host)")
        }
        let message = model.sourceMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        if !message.isEmpty {
            lines.append(message)
        }
        return lines.joined(separator: "\n")
    }

    private var windowSectionTip: String {
        var lines = ["电视切离电脑输入时，可将窗口归位到指定显示器；需要系统辅助功能权限。"]
        if model.stageManagerEnabled {
            lines.append("台前调度开启时仅在切源瞬间搬窗。")
        }
        let message = model.windowMoveMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        if !message.isEmpty {
            lines.append(message)
        }
        return lines.joined(separator: "\n")
    }

    @ViewBuilder
    private var sourceBody: some View {
        if let host = model.xhflowHost {
            let mode = model.xhflowManualHost == nil ? "（自动）" : "（手动）"
            let credential: String = {
                if model.xhflowCompanionPaired || model.xhflowHasCompanionToken { return " · 已自动配对" }
                if model.xhflowHasToken { return " · 二维码配对" }
                return ""
            }()
            noteRow(
                model.xhflowPaired
                    ? "已连接 \(host)\(mode)\(credential)"
                    : model.xhflowAutoPairing
                        ? "正在与电视自动配对…"
                        : model.xhflowNeedsPairing
                            ? "请升级电视端后连接 \(host)"
                            : "尝试 \(host)\(mode)",
                symbol: model.xhflowPaired
                    ? "checkmark.circle"
                    : (model.xhflowNeedsPairing ? "arrow.up.circle" : "antenna.radiowaves.left.and.right")
            )
        } else {
            noteRow("选择电视后自动连接并配对 XH 光流", symbol: "antenna.radiowaves.left.and.right")
        }
        if model.xhflowNeedsPairing {
            menuAction("二维码兜底配对…", symbol: "doc.on.clipboard") { actions.pairXHFlow() }
        } else if model.xhflowHasToken || model.xhflowHasCompanionToken {
            menuAction("清除配对凭证", symbol: "trash") { actions.clearXHFlowToken() }
        }
        menuAction("手动指定 XH 光流 IP…", symbol: "network") { actions.enterXHFlowHost() }
        if model.xhflowManualHost != nil {
            menuAction("恢复自动发现", symbol: "arrow.uturn.backward") { actions.clearXHFlow() }
        }
        if model.xhflowHost != nil {
            menuAction("重新连接", symbol: "arrow.clockwise") { actions.reconnectXHFlow() }
        }
        if model.xhflowPaired && model.switchableInputs.isEmpty {
            noteRow("切换输入需 XH 光流 0.6.4 及支持切换的电视", symbol: "info.circle")
        }
        toggleRow("切走时自动切换音频", "speaker.badge.ellipsis",
                  model.sourceSwitchEnabled,
                  enabled: model.sourceSwitchEnabled || (model.xhflowPaired && model.computerInputID != nil)) {
            actions.toggleSourceSwitch()
        }

        sectionLabel("Mac 连接的接口", symbol: "desktopcomputer")
        let ports = model.sourceInputs.filter { $0 != .builtIn }
        if ports.isEmpty {
            noteRow(model.xhflowPaired ? "等待输入列表…" : "等待 XH 光流连接…", symbol: "cable.connector")
        } else {
            ForEach(ports, id: \.identifier) { input in
                menuRow(
                    title: model.displayName(for: input),
                    symbol: model.displaySymbol(for: input),
                    symbolColor: sourceTint(input.identifier),
                    selected: input.identifier == model.computerInputID,
                    muted: input.identifier == model.computerInputID,
                    enabled: model.xhflowPaired
                ) { actions.selectComputerInput(input.identifier) }
            }
        }

        sectionLabel("备用音频", symbol: "speaker.wave.1")
        noteRow("音频切换无需辅助功能。切走期间手动改选其他输出，切回时会保留你的选择。", symbol: "info.circle")
        menuRow(title: "Mac 内置扬声器", symbol: "laptopcomputer", selected: model.fallbackOutputUID == nil, muted: model.fallbackOutputUID == nil) {
            actions.selectFallback(nil)
        }
        ForEach(model.outputs.filter { $0.uid != model.selectedOutputUID }, id: \.uid) { output in
            menuRow(title: output.name, symbol: "hifispeaker.fill", selected: output.uid == model.fallbackOutputUID) {
                actions.selectFallback(output.uid)
            }
        }

        quietIntervalRow
    }

    private var quietIntervalRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "timer")
                .font(.system(size: 13, weight: .semibold))
                .frame(width: Metrics.icon)
                .foregroundStyle(.primary)
            Text("同步等待")
                .font(.system(size: 13, weight: .regular))
                .foregroundStyle(.primary)
            Spacer(minLength: 8)
            Picker(selection: Binding(
                get: { model.quietInterval },
                set: { actions.selectDelay($0) }
            )) {
                ForEach(model.quietIntervals, id: \.self) { value in
                    Text(quietIntervalTitle(value)).tag(value)
                }
            } label: {
                EmptyView()
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
        }
        .padding(.horizontal, Metrics.hPad)
        .padding(.vertical, 10)
    }

    private func quietIntervalTitle(_ value: TimeInterval) -> String {
        value == 0 ? "立即" : "\(String(format: "%g", value)) 秒"
    }

    @ViewBuilder
    private var windowBody: some View {
        toggleRow(
            model.windowMoveTrusted ? "切离电脑输入时移动窗口" : "切离时移动窗口（需辅助功能）",
            "arrow.up.left.and.arrow.down.right",
            model.windowMoveOnAway,
            enabled: model.windowMoveOnAway || (model.xhflowPaired && model.computerInputID != nil)
        ) { actions.toggleWindowMove() }

        sectionLabel("目标显示器", symbol: "display")
        if model.windowDisplays.isEmpty {
            noteRow("未检测到显示器", symbol: "display")
        } else {
            ForEach(model.windowDisplays) { display in
                menuRow(
                    title: display.label,
                    symbol: display.isBuiltin ? "laptopcomputer" : "display",
                    selected: display.id == effectiveWindowDisplayID,
                    muted: display.id == effectiveWindowDisplayID,
                    enabled: model.windowMoveOnAway && model.xhflowPaired && model.computerInputID != nil
                ) { actions.selectWindowDisplay(display.id) }
            }
        }

        toggleRow("切回后恢复窗口位置", "arrow.uturn.backward", model.windowRestoreOnReturn,
                  enabled: model.windowMoveOnAway && model.xhflowPaired && model.computerInputID != nil) {
            actions.toggleWindowRestore()
        }
        if model.windowMoveOnAway && !model.windowMoveTrusted {
            menuAction("打开辅助功能设置…", symbol: "hand.raised") { actions.openAccessibility() }
            if model.accessibilityPromptSuppressed {
                noteRow("已按你的选择暂停索取辅助功能权限；可在系统设置中手动开启。", symbol: "bell.slash")
            } else {
                menuAction("暂不授权，不再提示", symbol: "bell.slash") {
                    actions.suppressAccessibilityPrompt()
                }
            }
        }
    }

    @ViewBuilder
    private var appearanceBody: some View {
        menuAction(
            model.customDeviceName.isEmpty ? "自定义设备名称…" : "名称：\(model.customDeviceName)",
            symbol: "character.textbox"
        ) { actions.renameDevice() }
        menuAction("恢复默认名称", symbol: "arrow.counterclockwise") { actions.resetDeviceName() }
        sectionLabel("设备图标", symbol: "square.grid.2x2")
        ForEach(DeviceIconStyle.menuChoices(retaining: model.deviceIconStyle), id: \.rawValue) { style in
            menuRow(
                title: style.menuTitle,
                symbol: style.symbol,
                selected: style == model.deviceIconStyle,
                muted: style == model.deviceIconStyle
            ) { actions.selectIcon(style) }
        }
        if !model.supportsDeviceIcons {
            menuAction("更新音频图标支持…", symbol: "arrow.down.app") { actions.updateAudioComponent() }
        }
    }

    @ViewBuilder
    private var systemBody: some View {
        menuAction("显示新手引导", symbol: "book.closed") { actions.showGuide(.network) }
            .help("从第一步查看设置和权限说明，保留已有配置")
        menuAction("电视端安装与更新", symbol: "tv.and.mediabox") { actions.showTVSoftware(true) }
        toggleRow("登录后自动启动", "power.circle", model.loginStatus != .off, mixed: model.loginStatus == .needsApproval) {
            actions.toggleLogin()
        }
        if model.loginStatus == .needsApproval {
            menuAction("打开登录项设置…", symbol: "gear") { actions.openLoginSettings() }
        }
        menuAction("隐藏菜单栏图标", symbol: "eye.slash") { actions.hideTray() }
        Button(action: actions.quit) {
            HStack(spacing: 8) {
                Image(systemName: "rectangle.portrait.and.arrow.right")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 20)
                Text("退出小米电视音量")
                    .font(.system(size: 13, weight: .medium))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .foregroundStyle(.red)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut("q", modifiers: .command)
    }

    private enum Metrics {
        static let hPad: CGFloat = 18
        static let icon: CGFloat = 22
        /// Desktop hit-target floor for scene chips (~HIG 28pt).
        static let chipHit: CGFloat = 28
    }

    private var hairline: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.12))
            .frame(height: 1)
            .padding(.horizontal, 12)
    }

    private func sectionLabel(
        _ title: String,
        symbol: String,
        tip: String? = nil,
        tipOnHover: Bool = false
    ) -> some View {
        SectionTitleBar(title: title, symbol: symbol, tip: tip, tipOnHover: tipOnHover)
            .padding(.horizontal, Metrics.hPad)
            .padding(.top, 10)
            .padding(.bottom, 4)
    }

    private func scheduleRelayout(revealing section: PanelSection?) {
        revealSection = section
        // Immediate + next turn: glass / ScrollView often need a second pass.
        actions.relayoutPanel()
        DispatchQueue.main.async {
            actions.relayoutPanel()
        }
    }

    private func noteRow(_ text: String, symbol: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: Metrics.icon)
            Text(text)
                .font(.system(size: 12))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, Metrics.hPad)
        .padding(.vertical, 8)
    }

    private func disclosure<Content: View>(
        _ section: PanelSection,
        _ title: String,
        symbol: String,
        isOpen: Binding<Bool>,
        tip: String? = nil,
        chromeOnHover: Bool = false,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(spacing: 0) {
            DisclosureHeader(
                title: title,
                symbol: symbol,
                tip: tip,
                isOpen: isOpen.wrappedValue,
                chromeOnHover: chromeOnHover
            ) {
                isOpen.wrappedValue.toggle()
                scheduleRelayout(revealing: isOpen.wrappedValue ? section : nil)
            }

            if isOpen.wrappedValue {
                content()
                    .padding(.bottom, 8)
                    .transition(.opacity)
            }
        }
        .id(section)
    }

    private func menuRow(
        title: String,
        subtitle: String? = nil,
        symbol: String,
        symbolColor: Color? = nil,
        selected: Bool,
        muted: Bool = false,
        enabled: Bool = true,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: Metrics.icon)
                    .foregroundStyle(symbolColor ?? (selected && !muted ? Color.accentColor : Color.primary))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 13, weight: selected && !muted ? .semibold : .regular))
                        .foregroundStyle(muted ? Color.secondary : (enabled ? Color.primary : Color.secondary))
                        .lineLimit(1)
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(muted ? Color.secondary : Color.accentColor)
                }
            }
            .padding(.horizontal, Metrics.hPad)
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled || model.activating)
    }

    private func menuAction(_ title: String, symbol: String, enabled: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: Metrics.icon)
                Text(title)
                    .font(.system(size: 13))
                    .foregroundStyle(.primary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Metrics.hPad)
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled || model.activating)
    }

    private func toggleRow(
        _ title: String,
        _ symbol: String,
        _ isOn: Bool,
        enabled: Bool = true,
        mixed: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: Metrics.icon)
                Text(title)
                    .font(.system(size: 13))
                    .foregroundStyle(enabled ? .primary : .secondary)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: mixed ? "minus.circle.fill" : (isOn ? "checkmark.circle.fill" : "circle"))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(mixed ? Color.orange : (isOn ? Color.accentColor : Color.secondary))
            }
            .padding(.horizontal, Metrics.hPad)
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled || model.activating)
    }

    private var effectiveWindowDisplayID: UInt32? {
        model.windowTargetDisplayID
            ?? model.windowDisplays.first(where: \.isBuiltin)?.id
            ?? model.windowDisplays.first?.id
    }

    /// Ambilight accents for glass tint / glow.
    /// Light uses richer mid tones so tinted chips don't look washed on pale glass.
    private func sceneTint(_ preset: ScenePreset) -> Color {
        if colorScheme == .light {
            switch preset {
            case .cinema: return Color(red: 0.86, green: 0.16, blue: 0.36) // vivid rose
            case .game: return Color(red: 0.00, green: 0.58, blue: 0.48)   // vivid teal
            case .office: return Color(red: 0.16, green: 0.40, blue: 0.92) // vivid blue
            case .night: return Color(red: 0.90, green: 0.50, blue: 0.06)  // vivid amber
            case .off: return Color(red: 0.42, green: 0.44, blue: 0.48)
            }
        }
        switch preset {
        case .cinema: return Color(red: 0.95, green: 0.40, blue: 0.55) // rose
        case .game: return Color(red: 0.18, green: 0.82, blue: 0.70)   // teal
        case .office: return Color(red: 0.39, green: 0.64, blue: 1.00) // sky
        case .night: return Color(red: 0.98, green: 0.70, blue: 0.22)  // amber
        case .off: return Color(red: 0.66, green: 0.68, blue: 0.74)    // unused on chip
        }
    }

    /// Label/icon color on glass.
    /// Dark: pastel accents stay readable on dark glass.
    /// Light: saturated inks (≥4.5:1) so scene color still reads without washing out.
    private func sceneLabelColor(_ preset: ScenePreset, selected: Bool, emphasize: Bool = true) -> Color {
        guard selected else {
            return colorScheme == .dark ? Color.primary.opacity(0.92) : Color.primary
        }

        if colorScheme == .light {
            // Emphasized chip: bright label on tinted glass (HIG: color the surface).
            if emphasize { return Color.white }
            // Quiet selected / status line: saturated inks on the panel.
            switch preset {
            case .cinema: return Color(red: 0.72, green: 0.10, blue: 0.30)
            case .game: return Color(red: 0.00, green: 0.46, blue: 0.38)
            case .office: return Color(red: 0.12, green: 0.34, blue: 0.78)
            case .night: return Color(red: 0.68, green: 0.36, blue: 0.04)
            case .off: return Color.secondary
            }
        }

        if !emphasize {
            switch preset {
            case .cinema: return Color(red: 0.92, green: 0.62, blue: 0.70)
            case .game: return Color(red: 0.45, green: 0.84, blue: 0.76)
            case .office: return Color(red: 0.62, green: 0.76, blue: 0.94)
            case .night: return Color(red: 0.90, green: 0.78, blue: 0.48)
            case .off: return Color.secondary
            }
        }
        switch preset {
        case .cinema: return Color(red: 1.00, green: 0.72, blue: 0.80)
        case .game: return Color(red: 0.55, green: 0.98, blue: 0.88)
        case .office: return Color(red: 0.72, green: 0.86, blue: 1.00)
        case .night: return Color(red: 1.00, green: 0.88, blue: 0.52)
        case .off: return Color.secondary
        }
    }

    private func sourceTint(_ id: String) -> Color {
        // System semantic colors adapt for light/dark; avoid washed custom pastels.
        switch id {
        case "23": return Color.blue
        case "24": return Color.indigo
        case "29": return Color.teal
        case "30": return Color.orange
        case "34", "__builtin__": return Color.secondary
        default: return Color.primary
        }
    }

    /// Accent glyph with bloom *behind* the sharp symbol.
    /// Light mode: quieter bloom so the glyph stays sharp against pale glass.
    @ViewBuilder
    private func accentGlowSymbol(
        _ systemName: String,
        tint: Color,
        size: CGFloat,
        intensity: CGFloat,
        hierarchical: Bool = false
    ) -> some View {
        let bloom = colorScheme == .dark ? 0.55 : 0.40
        Image(systemName: systemName)
            .font(.system(size: size, weight: .semibold))
            .symbolRenderingMode(hierarchical ? .hierarchical : .monochrome)
            .foregroundStyle(tint)
            .background {
                if intensity > 0 {
                    Circle()
                        .fill(tint)
                        .frame(width: size * 2.4, height: size * 2.4)
                        .blur(radius: size * 1.2)
                        .opacity(bloom * intensity)
                        .allowsHitTesting(false)
                }
            }
    }
}

/// Reliable Sound-menu-ish volume control inside glass panels.
/// Accent track is drawn in SwiftUI; knob is a normal drag target (white at rest,
/// Liquid Glass only while dragging — permanent glass broke hit-testing / feel).
private struct SoundMenuStyleVolumeSlider: View {
    @Binding var value: Float
    var isEnabled: Bool = true
    var onEditingChanged: (Bool) -> Void = { _ in }

    @State private var dragging = false

    private let trackHeight: CGFloat = 4
    private let thumbWidth: CGFloat = 20
    private let thumbHeight: CGFloat = 16
    private var accent: Color { Color(nsColor: .controlAccentColor) }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "speaker.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 14)

            GeometryReader { geo in
                let width = max(1, geo.size.width)
                let clamped = CGFloat(min(1, max(0, value)))
                let travel = max(1, width - thumbWidth)
                let thumbX = clamped * travel
                let fillWidth = max(trackHeight, thumbX + thumbWidth * 0.5)

                ZStack(alignment: .leading) {
                    Capsule(style: .continuous)
                        .fill(Color.primary.opacity(0.16))
                        .frame(height: trackHeight)

                    Capsule(style: .continuous)
                        .fill(accent)
                        .frame(width: fillWidth, height: trackHeight)

                    thumb
                        .frame(width: thumbWidth, height: thumbHeight)
                        .offset(x: thumbX)
                }
                .frame(width: width, height: geo.size.height, alignment: .leading)
                .contentShape(Rectangle())
                .gesture(drag(in: width))
                .opacity(isEnabled ? 1 : 0.45)
                .allowsHitTesting(isEnabled)
            }

            Image(systemName: "speaker.wave.3.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 18)
        }
        .animation(.easeOut(duration: 0.12), value: dragging)
    }

    @ViewBuilder
    private var thumb: some View {
        if #available(macOS 26.0, *), dragging {
            Capsule(style: .continuous)
                .fill(Color.clear)
                .glassEffect(.regular.interactive(), in: .capsule)
        } else {
            Capsule(style: .continuous)
                .fill(Color.white)
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(Color.black.opacity(0.1), lineWidth: 0.5)
                )
                .shadow(color: .black.opacity(0.22), radius: 1.2, y: 0.5)
        }
    }

    private func drag(in width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { gesture in
                if !dragging {
                    dragging = true
                    onEditingChanged(true)
                }
                let travel = max(1, width - thumbWidth)
                let x = min(width - thumbWidth / 2, max(thumbWidth / 2, gesture.location.x))
                value = Float((x - thumbWidth / 2) / travel)
            }
            .onEnded { _ in
                dragging = false
                onEditingChanged(false)
            }
    }
}

/// Section title; optional tip mark appears only while the pointer is over the title bar.
private struct SectionTitleBar: View {
    let title: String
    let symbol: String
    let tip: String?
    var tipOnHover: Bool = false

    @State private var hovering = false

    var body: some View {
        HStack(spacing: 4) {
            Label(title, systemImage: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .labelStyle(.titleAndIcon)
            if let tip {
                HintMark(text: tip)
                    .opacity(!tipOnHover || hovering ? 1 : 0)
                    .allowsHitTesting(!tipOnHover || hovering)
                    .accessibilityHidden(tipOnHover && !hovering)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

/// Disclosure row: tip + chevron can stay hidden until hover so the list reads quieter.
private struct DisclosureHeader: View {
    let title: String
    let symbol: String
    let tip: String?
    let isOpen: Bool
    var chromeOnHover: Bool = false
    let action: () -> Void

    @State private var hovering = false

    private var showChrome: Bool { !chromeOnHover || hovering || isOpen }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 22)
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary)
                if let tip {
                    HintMark(text: tip)
                        .opacity(showChrome ? 1 : 0)
                        .allowsHitTesting(showChrome)
                        .accessibilityHidden(!showChrome)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isOpen ? 90 : 0))
                    .opacity(showChrome ? 1 : 0)
                    .accessibilityHidden(!showChrome)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: showChrome)
    }
}

/// Source icon menu: system dropdown indicator hidden; custom chevron only while hovering (no reserved space).
private struct SourceIconMenuControl: View {
    let symbol: String
    let tint: Color
    let iconWidth: CGFloat
    let onPick: (String) -> Void
    let onReset: () -> Void

    @State private var hovering = false

    var body: some View {
        HStack(spacing: 2) {
            Menu {
                ForEach(SourceIconChoice.allCases) { choice in
                    Button {
                        onPick(choice.symbol)
                    } label: {
                        Label(choice.title, systemImage: choice.symbol)
                    }
                }
                Divider()
                Button("恢复默认图标", action: onReset)
            } label: {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: iconWidth, height: iconWidth)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)

            if hovering {
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.tertiary)
                    .transition(.opacity.combined(with: .move(edge: .leading)))
            }
        }
        .fixedSize()
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .help("更换信号源图标")
    }
}

/// Scene source title bar: user icon always visible; edit pencil only while hovering.
private struct SceneSourceTitleBar<Icon: View>: View {
    let title: String
    let isComputer: Bool
    let isEditing: Bool
    @Binding var editingName: String
    var sourceNameFocused: FocusState<Bool>.Binding
    @ViewBuilder var icon: () -> Icon
    let onBeginEdit: () -> Void
    let onCommit: () -> Void
    let onCancel: () -> Void

    @State private var hovering = false

    private var showEditChrome: Bool { hovering || isEditing }

    var body: some View {
        HStack(spacing: 10) {
            icon()

            if isEditing {
                TextField("信号源名称", text: $editingName)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13, weight: .semibold))
                    .focused(sourceNameFocused)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .frame(minWidth: 88, maxWidth: 220, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.primary.opacity(0.06))
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Color.accentColor.opacity(0.65), lineWidth: 1.2)
                    }
                    .onAppear {
                        // Panel must be key, then field first-responder — order matters for LSUIElement.
                        DispatchQueue.main.async {
                            sourceNameFocused.wrappedValue = true
                        }
                    }
                    .onSubmit(onCommit)
                    .onExitCommand(perform: onCancel)
            } else {
                Button {
                    onBeginEdit()
                } label: {
                    HStack(spacing: 6) {
                        Text(title)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        Image(systemName: "pencil")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.tertiary)
                            .opacity(showEditChrome ? 1 : 0)
                    }
                    .padding(.vertical, 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("点击编辑信号源名称")
            }

            if isComputer {
                Text("电脑")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: showEditChrome)
    }
}
