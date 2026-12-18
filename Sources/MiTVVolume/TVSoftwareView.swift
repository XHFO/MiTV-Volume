import SwiftUI
import VolumeCore

struct TVUpdateNotice: View {
    @ObservedObject var software: TVSoftwareController
    let open: () -> Void

    var body: some View {
        if software.update, let package = software.package {
            Button(action: open) {
                HStack {
                    Label("XH 光流 \(package.version) 可更新", systemImage: "arrow.down.circle")
                    Spacer()
                    Image(systemName: "chevron.right").accessibilityHidden(true)
                }
                .font(.callout.weight(.medium))
                .padding(.horizontal, 18).padding(.vertical, 10)
                .contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
    }
}

struct TVSoftwareView: View {
    @ObservedObject var model: ControlPanelModel
    @ObservedObject var software: TVSoftwareController
    let actions: ControlPanelActions
    @State private var useMac = TVInstaller.available

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Button { actions.showTVSoftware(false) } label: {
                    Label("返回", systemImage: "chevron.left")
                }
                .disabled(software.busy)
                Spacer()
                Text("电视端安装与更新").font(.headline)
            }
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    overview
                    if !software.checkError.isEmpty { note(software.checkError, warning: true) }
                    if let package = software.package {
                        if software.knownConflict {
                            note("电视上这个公开版本与新版签名不同，无法直接覆盖。请先从 XH 光流配置网页导出设置，确认备份后再手动迁移。卸载会清除数据。", warning: true)
                            if software.hasADB, software.selectedTV != nil {
                                Button("重新检测电视版本") { software.inspect() }.disabled(software.busy)
                            }
                            Button("在访达中显示 APK") { software.exportAPK() }.disabled(software.busy || software.checking)
                        } else if software.installed == nil || software.update {
                            Divider()
                            Picker("安装方式", selection: $useMac) {
                                Text("用 U 盘").tag(false)
                                Text("从 Mac 安装").tag(true)
                            }.labelsHidden().pickerStyle(.segmented).disabled(software.busy)
                            if useMac { macSteps } else { usbSteps }
                        } else {
                            note("无需安装。电视上已是相同或更高版本。")
                        }
                        if package.isBundled {
                            detail("随附版 0.6.7 支持回报版本。切换外接输入需要电视系统支持，返回电视主页还需开启电视的「辅助功能守护」。")
                        } else if XHFlowRelease.compare(package.version, "0.6.4") == .orderedAscending {
                            detail("该版本可配对和读取信号源。主动切换外接输入需 0.6.4 及以上，返回电视主页需 0.6.6 及以上并开启辅助功能守护。")
                        }
                    }
                    Divider()
                    Text("安装完成后").font(.headline)
                    detail("在电视打开 XH 光流，保持配置后台开启。若开启过 ADB，请将它关闭。用遥控器切回电脑，点下方按钮核对连接。")
                    if model.xhflowPaired {
                        Label("已连接电视端", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    }
                    if model.xhflowHost != nil {
                        Button("重新连接 XH 光流", action: actions.reconnectXHFlow).disabled(software.busy)
                    }
                    Link("查看官方发布说明", destination: URL(string: "https://github.com/XHFO/XHFlow/releases")!)
                    detail("连接后打开面板会定期向 GitHub 查询正式版。不会发送电视地址和配对信息，也不会自动安装。")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 2)
            }
            if !software.failure.isEmpty { note(software.failure, warning: true) }
            if !software.result.isEmpty { note(software.result) }
            if software.busy {
                HStack {
                    ProgressView().controlSize(.small)
                    Text(software.operation).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(16).frame(width: 328).frame(idealHeight: 610, maxHeight: 630)
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: 9) {
            Label("XH 光流", systemImage: "tv").font(.title2.weight(.semibold))
            if let tv = software.selectedTV {
                Text(tv.label).font(.callout).textSelection(.enabled)
            } else if let host = model.xhflowHost {
                Text("手动连接 · \(host)").font(.callout)
            } else { detail("尚未选择电视。你仍可先用 U 盘安装。") }
            if let installed = software.installed {
                Text("电视已安装 \(installed)").monospacedDigit()
            } else if !software.inspected {
                detail(model.xhflowPaired ? "电视已连接，旧版未报告版本。可从电视应用信息核对，或用 Mac 检测。" :
                    "未读到版本。已安装时请先打开电视上的 XH 光流，再检查连接。")
            }
            if let package = software.package {
                Text("\(package.isBundled ? "随附正式版" : "GitHub 正式版") \(package.version)")
                    .font(.headline).monospacedDigit()
                if package.isBundled, let online = software.published, online.version != package.version {
                    detail("GitHub 正式版 \(online.version) 早于本次随附版。")
                } else if let online = software.published, !online.notes.isEmpty {
                    DisclosureGroup("本次更新内容") {
                        Text(verbatim: String(online.notes.prefix(600))).font(.callout)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            HStack {
                Button(software.checking ? "检查中…" : "检查更新") { software.checkIfDue(force: true) }
                    .disabled(software.checking || software.busy)
                if software.checking { ProgressView().controlSize(.small) }
            }
        }
    }

    @ViewBuilder private var usbSteps: some View {
        Text("用 U 盘安装，无需 ADB").font(.headline)
        detail("1. 取出安装包，把访达中选中的 APK 复制到 U 盘。升级前请先从 XH 光流配置网页导出设置。")
        detail("2. 插入电视，在文件管理器打开 APK。按电视提示允许本次安装，完成后关闭临时安装权限。")
        detail("3. 如果电视不允许从 U 盘安装，试试「从 Mac 安装」。签名不一致时请先备份，避免卸载时丢失配置。")
        Button("在访达中显示 APK") { software.exportAPK() }
            .buttonStyle(.borderedProminent).disabled(software.busy || software.checking)
    }

    @ViewBuilder private var macSteps: some View {
        if software.selectedTV == nil {
            detail("请在新手引导选择电视。若手动指定了不同的 XH 光流地址，请先核对地址并恢复自动发现。")
            Button("去选择电视") {
                actions.showTVSoftware(false)
                actions.showGuide(.network)
            }
        } else if !software.hasADB {
            Text("先准备 Mac 端工具").font(.headline)
            detail("从 Google 下载 Mac 版 SDK Platform-Tools，解压后把整个 platform-tools 文件夹放入下方的 Android SDK 目录。")
            Link("下载官方 Platform-Tools", destination: URL(string: "https://developer.android.com/tools/releases/platform-tools")!)
            HStack {
                Button("打开工具目录") { software.showToolsDirectory() }
                Button("重新检测") { software.refreshTools() }
            }
        } else {
            Text("临时开启电视的 ADB 调试").font(.headline)
            detail("1. 小米电视通常在「设置 → 关于」连续按版本号打开开发者选项。在「开发者选项」或「账号与安全」打开 ADB 调试。各机型入口不同。")
            detail("2. 核对上方 IP，点击检测。电视弹窗时只允许这台 Mac 本次连接。仅支持可信局域网内的 5555 端口，配对码机型请用 U 盘。")
            if software.inspected, let package = software.package, let device = software.selectedTV {
                detail("3. 本次只在 \(device.host) 安装 XH 光流 \(package.version)。更新可能中断灯光联动，建议先导出配置。安装成功后请关闭 ADB。")
                Button(software.installed == nil ? "确认安装 \(package.version)" : "确认更新到 \(package.version)") {
                    software.install()
                }.buttonStyle(.borderedProminent).disabled(software.busy || software.checking)
            } else {
                Button("连接电视并检测版本") { software.inspect() }
                    .buttonStyle(.borderedProminent).disabled(software.busy)
            }
        }
    }

    private func detail(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary).lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func note(_ text: String, warning: Bool = false) -> some View {
        HStack(alignment: .top) {
            Image(systemName: warning ? "exclamationmark.triangle" : "info.circle")
                .foregroundStyle(warning ? Color.orange : Color.accentColor)
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
    }
}
