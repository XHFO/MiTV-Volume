import SwiftUI
import VolumeCore

/// Lives in the status panel. The delegate retains the step while macOS
/// permission sheets or System Settings temporarily dismiss that panel.
struct SetupGuideView: View {
    @ObservedObject var model: ControlPanelModel
    let actions: ControlPanelActions
    let step: SetupStep

    @State private var reading = false
    private var busy: Bool { model.activating || model.networkCheck == .checking }
    private var networkOpen: Bool { model.networkCheck == .verified }
    private var guideHeight: CGFloat {
        guard step == .network else { return 608 }
        switch model.networkCheck {
        case .noTV: return 550
        case .denied, .noNetwork: return 510
        case .idle, .checking, .verified: return 458
        }
    }
    private var ports: [TVInputState] { model.sourceInputs.filter { $0 != .builtIn } }
    private var computer: TVInputState? { ports.first { $0.id == model.computerInputID } }
    private var canLink: Bool { model.xhflowPaired && computer != nil && model.isSessionReady }

    var body: some View {
        if reading {
            OfflineGuide { reading = false }
        } else {
            steps
        }
    }

    private var steps: some View {
        VStack(spacing: 0) {
            HStack {
                Label("新手引导", systemImage: "book.closed").font(.headline)
                Spacer()
                Button("使用教程") { reading = true }
                    .buttonStyle(.plain).foregroundStyle(Color.accentColor)
                    .disabled(model.activating)
                Button("返回面板") { actions.showGuide(nil) }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
                    .disabled(model.activating)
            }
            .padding(.bottom, 12)
            HStack(spacing: 6) {
                ForEach(SetupStep.allCases, id: \.rawValue) { item in
                    VStack(spacing: 6) {
                        Capsule().fill(item == step ? Color.accentColor : Color.primary.opacity(0.12)).frame(height: 4)
                        Text(["本地网络", "电视与音频", "可选功能"][item.rawValue])
                            .font(.system(size: 11, weight: item == step ? .semibold : .regular))
                            .foregroundStyle(item == step ? .primary : .secondary)
                    }
                }
            }.padding(.bottom, 12)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch step {
                    case .network: network
                    case .devices: devices
                    case .extras: extras
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 16)
                .padding(.horizontal, 2)
            }
            .id(step.rawValue)
            .scrollBounceBehavior(.basedOnSize)
            Divider()
            if step == .devices {
                if model.activating {
                    info(model.statusTitle, icon: "hourglass").padding(.top, 8)
                } else if model.needsAudioAuthorization {
                    info("启用时需管理员授权，声音会短暂停顿。请先暂停通话或播放。", icon: "lock.shield").padding(.top, 8)
                }
            }
            HStack(spacing: 10) {
                if step != .network {
                    Button("上一步") { actions.showGuide(step == .extras ? .devices : .network) }
                        .disabled(model.activating)
                }
                primaryButton
                    .buttonStyle(GuideButtonStyle())
                    .controlSize(.large)
            }
            .padding(.top, 12)
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 16)
        .frame(width: 328)
        .frame(idealHeight: guideHeight, maxHeight: 620)
    }

    @ViewBuilder private var primaryButton: some View {
        switch step {
        case .network:
            let retry = model.networkCheck != .idle
            Button {
                if networkOpen { actions.showGuide(.devices) }
                else { actions.checkNetwork() }
            } label: {
                Text(busy ? "正在搜索电视…" : networkOpen ? "选择电视和输出设备" : retry ? "重新搜索电视" : "允许并搜索电视")
                    .frame(maxWidth: .infinity)
            }.disabled(busy)
        case .devices:
            Button {
                if model.isSessionReady { actions.showGuide(.extras) }
                else { actions.enableSelection() }
            } label: {
                Text(model.activating ? "正在启用…" : model.isSessionReady ? "继续" :
                        model.pendingActivation ? "重试启用" : "启用音量控制").frame(maxWidth: .infinity)
            }.disabled(!model.canEnable || model.activating || model.localNetworkDenied || model.searching)
        case .extras:
            Button { actions.showGuide(nil) } label: { Text("完成").frame(maxWidth: .infinity) }
        }
    }

    private func title(_ text: String, icon: String) -> some View {
        Label(text, systemImage: icon)
            .font(.system(size: 17, weight: .semibold))
            .fixedSize(horizontal: false, vertical: true)
    }

    private func detail(_ text: String) -> some View {
        Text(text).font(.system(size: 12)).foregroundStyle(.secondary)
            .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
    }

    private func info(_ text: String, icon: String, color: Color = .accentColor) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon).foregroundStyle(color)
            Text(text).font(.system(size: 12, weight: .medium)).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
    }

    private var network: some View {
        Group {
            title("用 Mac 音量键控制电视", icon: "speaker.wave.2")
            detail("先让电视播放 Mac 的画面和声音，再让 Mac 和电视接入同一个局域网。")
            switch model.networkCheck {
            case .idle, .checking:
                info("应用通过本地网络查找电视、读取音量和发送指令。声音仍从你选择的设备播放。", icon: "network")
                detail("如果 macOS 询问是否允许访问本地网络，请点「允许」。系统记住选择后，可能不会再弹窗。")
                if busy { ProgressView().controlSize(.small) }
            case .verified:
                info("已读到电视音量。下一步请核对电视和输出设备。", icon: "checkmark.circle.fill", color: .green)
            case .denied:
                info("macOS 已阻止本地网络访问。", icon: "network.slash", color: .orange)
                detail("在「隐私与安全性 → 本地网络」打开「小米电视音量」。回到菜单栏后可重新搜索。")
                Button("打开本地网络设置…", action: actions.openLocalNetworkSettings)
            case .noNetwork:
                info("未找到可用于搜索的局域网。", icon: "wifi.slash", color: .orange)
                detail("请连接 Wi-Fi 或以太网，确认 Mac 已获得局域网 IPv4 地址，再重新搜索。")
            case .noTV:
                info(model.banner.isEmpty ? "未找到能读取音量的电视。" : model.banner,
                     icon: "exclamationmark.triangle", color: .orange)
                detail("请唤醒电视，确认两台设备在同一网络且能互相访问。访客网络或设备隔离可能阻止连接。")
                Button("手动填写电视 IP…", action: actions.enterTVHost)
                detail("没有弹窗？macOS 可能记住了之前的选择。请检查「小米电视音量」的本地网络开关。")
                Button("打开本地网络设置…", action: actions.openLocalNetworkSettings)
            }
            Divider()
            detail("只调音量无需安装 XH 光流，也无需辅助功能。以后点击菜单栏扬声器图标即可回到这里。")
        }
    }

    private func choice(_ label: String, caption: String? = nil, selected: Bool,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(label).font(.system(size: 13, weight: .medium)).lineLimit(2)
                    if let caption { Text(caption).foregroundStyle(.secondary).font(.caption) }
                }
                Spacer()
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? Color.accentColor : .secondary)
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(selected ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.055),
                        in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .disabled(model.activating)
    }

    private var devices: some View {
        Group {
            if model.localNetworkDenied || model.networkCheck == .noTV {
                if model.banner.isEmpty {
                    info(model.localNetworkDenied ? "macOS 已阻止本地网络访问。" : "这次搜索没有读到电视音量。请核对电视 IP 和网络连接。",
                         icon: "network.slash", color: .orange)
                }
                Button("打开本地网络设置…", action: actions.openLocalNetworkSettings)
            } else if model.networkCheck == .noNetwork {
                info("请连接 Wi-Fi 或以太网后重新搜索。", icon: "wifi.slash", color: .orange)
            }
            if !model.activating && !model.banner.isEmpty {
                info(model.banner, icon: "info.circle")
            }
            title("要控制哪台电视？", icon: "tv")
            VStack(spacing: 5) {
                ForEach(model.televisions, id: \.host) { tv in
                    choice(tv.name, caption: tv.host, selected: model.selectedTV == tv) { actions.selectTV(tv) }
                }
                if model.searching { ProgressView("正在搜索…").controlSize(.small) }
                else if model.televisions.isEmpty && model.networkCheck == .idle {
                    detail("未发现电视。确认电视已开机并与 Mac 同网，或在电视的网络设置里查看 IP。")
                }
            }
            HStack {
                Button("重新搜索电视", action: actions.searchTVs)
                Button("手动填写电视 IP…", action: actions.enterTVHost)
            }.controlSize(.small).disabled(model.searching || model.activating)
            Divider()
            title("选择输出设备", icon: "hifispeaker")
            detail("选择平时能把 Mac 声音送到电视的设备，例如显示器或 HDMI 输出。")
            VStack(spacing: 5) {
                if model.outputs.isEmpty || (model.selectedOutputUID != nil && model.selectedOutputName == nil) {
                    detail("设备未连接。请检查连接线，再刷新列表。")
                }
                ForEach(model.outputs, id: \.uid) { output in
                    choice(output.name, selected: model.selectedOutputUID == output.uid) { actions.selectOutput(output.uid) }
                }
                Button("刷新输出设备") { actions.showGuide(.devices) }.controlSize(.small)
            }
            if !model.needsAudioAuthorization && !model.activating {
                detail("内置音频组件可用。启用后，请用 Mac 音量键和电视遥控器各调一次。")
            }
        }
    }

    private var extras: some View {
        Group {
            title("检查音量控制", icon: "speaker.wave.2")
            if model.isSessionReady && model.volumeConnected && model.proxyIsDefault {
                info("音量已同步。用 Mac 音量键调低一档，再用遥控器调高，检查两边是否跟随。", icon: "checkmark.circle.fill", color: .green)
            } else if model.isSessionReady && model.volumeConnected {
                detail("已连接电视。当前声音走其他设备，要用音量键控制电视，请切回代理输出。")
                Button("使用音量控制设备", action: actions.useProxy)
            } else {
                info(model.statusTitle, icon: "info.circle")
            }
            detail("只调音量可以直接点「完成」。以下功能可随时回来设置。")
            Divider()
            title("连接 XH 光流", icon: "tv")
            Button("电视端安装与更新") { actions.showTVSoftware(true) }
            if model.xhflowPaired {
                detail("已连接。请先把电视切回 Mac，再核对电脑实际连接的接口。Type-C 通常显示为 USB-C。")
                if let id = model.activeSourceID, id != model.computerInputID,
                   let input = ports.first(where: { $0.id == id }) {
                    Button("将当前 \(input.label) 设为本机") { actions.selectComputerInput(id) }
                }
                if !ports.isEmpty {
                    Menu {
                        ForEach(ports, id: \.id) { input in
                            Button(model.displayName(for: input)) { actions.selectComputerInput(input.id) }
                        }
                    } label: { Text("Mac 连接的接口 · " + (computer?.label ?? "请选择")) }
                    detail(computer == nil ? "请选择 Mac 实际接入的端口，电视切到游戏机时不要重新指定。" :
                        "双宽卡片标记本机，勾号跟随当前输入。")
                } else { detail("暂未收到电视的接口列表。") }
                if model.switchableInputs.isEmpty { detail("切换输入需电视端支持。建议升级 XH 光流并开启后台守护。") }
            } else {
                detail("要切换输入或联动灯光，请在电视安装并打开 XH 光流，开启配置后台，再从 Mac 连接。")
                if model.xhflowNeedsPairing { detail("自动配对未完成。请升级电视端，或复制配置二维码中的链接后点「二维码配对」。") }
                HStack {
                    Button("重新连接", action: actions.reconnectXHFlow)
                    Button("二维码配对…", action: actions.pairXHFlow)
                }.disabled(model.sceneBusy)
            }
            DisclosureGroup("自动切换音频") {
                VStack(alignment: .leading, spacing: 10) {
                    detail("需要连接 XH 光流并指定本机接口。电视切走时改用备用设备，切回时恢复代理。无需辅助功能。")
                    Menu {
                        Button("Mac 内置扬声器") { actions.selectFallback(nil) }
                        ForEach(model.outputs.filter { $0.uid != model.selectedOutputUID }, id: \.uid) { output in
                            Button(output.name) { actions.selectFallback(output.uid) }
                        }
                    } label: {
                        Text("备用音频 · " + (model.outputs.first { $0.uid == model.fallbackOutputUID }?.name ??
                            (model.fallbackOutputUID == nil ? "Mac 内置扬声器" : "未连接")))
                    }
                    Toggle("切走时自动切换音频", isOn: Binding(get: { model.sourceSwitchEnabled }, set: { _ in actions.toggleSourceSwitch() }))
                        .disabled(!canLink && !model.sourceSwitchEnabled)
                    detail("请保持代理为系统输出。手动改选其他设备后，切回时会保留你的选择。")
                }.padding(.top, 8)
            }
            DisclosureGroup("窗口归位与辅助功能") {
                VStack(alignment: .leading, spacing: 10) {
                    detail("电视离开 Mac 输入时，把应用窗口移到指定屏幕。仅此功能需要授权操作其他应用的窗口。")
                    if !canLink { detail("请先连接 XH 光流并选择本机接口。") }
                    Menu {
                        ForEach(model.windowDisplays) { display in
                            Button(display.label) { actions.selectWindowDisplay(display.id) }
                        }
                    } label: {
                        Text("目标显示器 · " + (model.windowDisplays.first { $0.id == model.windowTargetDisplayID }?.label ?? "默认屏幕"))
                    }
                    Toggle("切走时移动窗口", isOn: Binding(get: { model.windowMoveOnAway }, set: { _ in actions.toggleWindowMove() }))
                        .disabled(!canLink && !model.windowMoveOnAway)
                    if model.windowMoveOnAway {
                        Toggle("切回后恢复窗口位置", isOn: Binding(get: { model.windowRestoreOnReturn }, set: { _ in actions.toggleWindowRestore() }))
                    }
                    if model.windowMoveOnAway && !model.windowMoveTrusted {
                        detail("尚未授权。到「隐私与安全性 → 辅助功能」打开「小米电视音量」，再返回这里。")
                        Button("打开辅助功能设置…", action: actions.openAccessibility)
                    } else if model.windowMoveTrusted { detail("辅助功能已授权。") }
                    if model.stageManagerEnabled { detail("台前调度已开启。切走后新开的窗口可能仍在原屏幕。") }
                }.padding(.top, 8)
            }
            DisclosureGroup("灯光与桌面小组件") {
                detail("在电视端完成灯具配置后，回到面板的「流光溢彩」为每个输入选择场景。右键点击桌面，选择「编辑小组件」，搜索「小米电视音量」，添加信号源或灯光卡片。").padding(.top, 8)
            }
            Toggle("登录后自动启动", isOn: Binding(get: { model.loginStatus != .off }, set: { _ in actions.toggleLogin() }))
            if !model.banner.isEmpty { detail(model.banner) }
            if model.loginStatus == .needsApproval {
                Button("打开登录项设置…", action: actions.openLoginSettings)
            }
        }.toggleStyle(.switch).controlSize(.small)
    }
}

private struct OfflineGuide: View {
    private static let chapters: [GuideChapter] = {
        guard let url = Bundle.main.url(forResource: "GETTING_STARTED", withExtension: "md"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return GuideChapter.parse(text)
    }()
    @State private var selected: GuideChapter?
    let done: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button { if selected == nil { done() } else { selected = nil } } label: {
                    Label(selected == nil ? "向导" : "目录", systemImage: "chevron.left")
                }
                Spacer()
                Text("使用教程").font(.headline)
            }
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let chapter = selected {
                        Text(chapter.title).font(.title3.bold())
                        ForEach(chapter.items.indices, id: \.self) { index in
                            switch chapter.items[index] {
                            case .paragraph(let text):
                                Text(LocalizedStringKey(text))
                                    .font(.system(size: 13)).lineSpacing(3)
                                    .fixedSize(horizontal: false, vertical: true)
                            case .screenshot(let path, let caption):
                                if let url = Bundle.main.resourceURL?.appendingPathComponent(path),
                                   let image = NSImage(contentsOf: url) {
                                    Image(nsImage: image).resizable().scaledToFit()
                                        .clipShape(RoundedRectangle(cornerRadius: 12))
                                        .accessibilityLabel(caption)
                                }
                            }
                        }
                    } else {
                        ForEach(Self.chapters) { chapter in
                            Button {
                                selected = chapter
                            } label: {
                                HStack {
                                    Text(chapter.title).multilineTextAlignment(.leading)
                                    Spacer()
                                    Image(systemName: "chevron.right").foregroundStyle(.secondary)
                                }
                                .padding(.vertical, 7)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        if Self.chapters.isEmpty { Text("未找到离线教程，请从完整的应用包打开。") }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.id(selected?.id)
        }
        .padding(16).frame(width: 328).frame(idealHeight: 570, maxHeight: 620)
    }
}

private struct GuideButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(enabled ? Color.white : Color.secondary)
            .padding(.vertical, 9)
            .background(enabled ? Color(red: 0.06, green: 0.36, blue: 0.80) : Color.primary.opacity(0.08), in: Capsule())
            .opacity(configuration.isPressed ? 0.72 : 1)
            .contentShape(Capsule())
    }
}
