import AppKit
import AppIntents
import SwiftUI
// import VolumeCore — compiled into this target
import WidgetKit

struct SceneTimelineEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
    /// Source chosen in Edit Widget. Nil until the user picks one.
    let boundSourceID: String?
    let boundSourceName: String?
}

struct SceneTimelineProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> SceneTimelineEntry {
        SceneTimelineEntry(
            date: Date(),
            snapshot: WidgetSnapshot(
                xhflowPaired: true,
                activeSourceID: "30",
                activeSourceName: "MacBook Air",
                activeSceneRaw: ScenePreset.office.rawValue,
                syncEnabledOnTV: true,
                sources: [
                    .init(id: "30", name: "MacBook Air", presetRaw: ScenePreset.office.rawValue)
                ],
                statusMessage: "同步中"
            ),
            boundSourceID: "30",
            boundSourceName: "MacBook Air"
        )
    }

    func snapshot(for configuration: SceneWidgetConfigIntent, in context: Context) async -> SceneTimelineEntry {
        entry(for: configuration, snapshot: WidgetSnapshot.load())
    }

    func timeline(for configuration: SceneWidgetConfigIntent, in context: Context) async -> Timeline<SceneTimelineEntry> {
        let entry = entry(for: configuration, snapshot: WidgetSnapshot.load())
        let next = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date().addingTimeInterval(900)
        return Timeline(entries: [entry], policy: .after(next))
    }

    private func entry(for configuration: SceneWidgetConfigIntent, snapshot: WidgetSnapshot) -> SceneTimelineEntry {
        let boundID = configuration.source?.id
        let boundName: String? = {
            guard let boundID else { return nil }
            return snapshot.sources.first(where: { $0.id == boundID })?.name ?? configuration.source?.name
        }()
        return SceneTimelineEntry(
            date: Date(),
            snapshot: snapshot,
            boundSourceID: boundID,
            boundSourceName: boundName
        )
    }
}

struct SceneWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: WidgetAppGroup.widgetKind,
            intent: SceneWidgetConfigIntent.self,
            provider: SceneTimelineProvider()
        ) { entry in
            SceneWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("流光溢彩")
        .description("点击切换所绑定信号源的灯光场景。")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}

struct SceneWidgetView: View {
    @Environment(\.widgetFamily) private var family
    var entry: SceneTimelineEntry

    private var snapshot: WidgetSnapshot { entry.snapshot }
    private var targetSourceID: String? { entry.boundSourceID }
    private var targetSourceName: String? {
        if let name = entry.boundSourceName, !name.isEmpty { return name }
        guard let id = targetSourceID else { return nil }
        return snapshot.sources.first(where: { $0.id == id })?.name
    }
    /// Scene stored for the bound source. Do not fall back to the TV's current input.
    private var selectedPreset: ScenePreset? {
        guard let id = targetSourceID else { return nil }
        return snapshot.preset(forSource: id)
    }

    /// Left / right / bottom stay equal so the chip row sits flush with the card edge.
    private var edgeInset: CGFloat { family == .systemSmall ? 12 : 14 }
    private var chipGap: CGFloat { family == .systemSmall ? 5 : 6 }
    private var chipCorner: CGFloat { family == .systemSmall ? 10 : 10 }
    private var chipMinHeight: CGFloat { family == .systemSmall ? 58 : 44 }
    private var isSmall: Bool { family == .systemSmall }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            brandHeader
            sourceLine
                .padding(.top, family == .systemSmall ? 6 : 8)
            Spacer(minLength: family == .systemSmall ? 8 : 10)
            chipRow
        }
        .padding(.top, edgeInset)
        .padding(.horizontal, edgeInset)
        .padding(.bottom, edgeInset)
    }

    private var brandHeader: some View {
        HStack(spacing: 6) {
            Image(systemName: "sparkles")
                .font(.system(size: family == .systemSmall ? 12 : 14, weight: .semibold))
                .foregroundStyle(.secondary)
            Text("流光溢彩")
                .font(.system(size: family == .systemSmall ? 12 : 13, weight: .semibold))
                .lineLimit(1)
            Spacer(minLength: 0)
            if snapshot.syncEnabledOnTV {
                Text("同步中")
                    .font(.system(size: family == .systemSmall ? 10 : 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    @ViewBuilder
    private var sourceLine: some View {
        if let name = targetSourceName {
            HStack(spacing: 6) {
                if let scene = selectedPreset {
                    Image(systemName: scene.symbolName)
                        .font(.system(size: family == .systemSmall ? 11 : 12, weight: .semibold))
                        .foregroundStyle(sceneColor(scene))
                    Text("\(name) · \(scene.label)")
                        .font(.system(size: family == .systemSmall ? 11 : 12, weight: .medium))
                        .lineLimit(1)
                } else {
                    Text(name)
                        .font(.system(size: family == .systemSmall ? 11 : 12, weight: .medium))
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
        } else {
            Text(family == .systemSmall ? "右键编辑选信号源" : "右键编辑，选择要控制的信号源")
                .font(.system(size: family == .systemSmall ? 11 : 12))
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
    }

    @ViewBuilder
    private var chipRow: some View {
        if let sourceID = targetSourceID, snapshot.xhflowPaired {
            HStack(spacing: chipGap) {
                ForEach(ScenePreset.menuOrder, id: \.rawValue) { preset in
                    sceneChip(sourceID: sourceID, preset: preset)
                }
            }
        } else if targetSourceID != nil, !snapshot.statusMessage.isEmpty {
            Text(snapshot.statusMessage)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
    }

    /// Small: tall chip with vertical caption above the glyph.
    /// Medium: square chip with glyph above a single-line title (previous layout).
    private func sceneChip(sourceID: String, preset: ScenePreset) -> some View {
        let selected = selectedPreset == preset
        return Link(destination: WidgetDeepLink.bindURL(sourceID: sourceID, preset: preset)) {
            Group {
                if isSmall {
                    VStack(spacing: 3) {
                        verticalCaption(preset.label, selected: selected)
                        Image(systemName: preset.symbolName)
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .padding(.vertical, 5)
                } else {
                    VStack(spacing: 3) {
                        Image(systemName: preset.symbolName)
                            .font(.system(size: 12, weight: .semibold))
                        Text(preset.label)
                            .font(.system(size: 10, weight: selected ? .semibold : .medium))
                            .lineLimit(1)
                    }
                    .padding(.vertical, 6)
                }
            }
            .frame(maxWidth: .infinity, minHeight: chipMinHeight)
            .foregroundStyle(selected ? Color.white : Color.primary)
            .background(
                RoundedRectangle(cornerRadius: chipCorner, style: .continuous)
                    .fill(selected ? sceneColor(preset).opacity(0.92) : Color.primary.opacity(0.08))
            )
            .clipShape(RoundedRectangle(cornerRadius: chipCorner, style: .continuous))
            .shadow(color: Color.black.opacity(0.14), radius: 3.5, x: 0, y: 1.5)
            .contentShape(RoundedRectangle(cornerRadius: chipCorner, style: .continuous))
        }
        .help(preset.label)
        .accessibilityLabel(preset.label)
    }

    /// Stack each character so the small chip reads as a vertical caption.
    private func verticalCaption(_ label: String, selected: Bool) -> some View {
        let chars = Array(label)
        return VStack(spacing: 0) {
            ForEach(Array(chars.enumerated()), id: \.offset) { _, char in
                Text(String(char))
                    .font(.system(size: 9, weight: selected ? .semibold : .medium))
                    .lineLimit(1)
            }
        }
        .frame(minHeight: 20)
    }

    private func sceneColor(_ preset: ScenePreset) -> Color {
        switch preset.tint {
        case .purple: return Color(red: 0.78, green: 0.22, blue: 0.42)
        case .green: return Color(red: 0.05, green: 0.55, blue: 0.45)
        case .blue: return Color(red: 0.20, green: 0.42, blue: 0.90)
        case .orange: return Color(red: 0.90, green: 0.52, blue: 0.10)
        case .gray: return Color.secondary
        }
    }
}

@main
struct MiTVVolumeWidgetBundle: WidgetBundle {
    init() {
        SceneWidgetHub.activateHostApp = {
            let id = "local.xh.MiTVVolume"
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return }
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: configuration)
        }
        SceneWidgetHub.openURL = { url in
            NSWorkspace.shared.open(url)
        }
    }

    var body: some Widget {
        SceneWidget()
        InputWidget()
    }
}

struct SwitchTVInputIntent: AppIntent {
    static var title: LocalizedStringResource = "切换电视信号源"
    static var isDiscoverable: Bool = false
    @Parameter(title: "输入") var sourceID: String
    @Parameter(title: "电视") var host: String

    init() {}
    init(_ id: String, host: String) {
        self.sourceID = id
        self.host = host
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let snapshot = WidgetSnapshot.load()
        guard snapshot.xhflowPaired, !host.isEmpty, snapshot.inputHost == host,
              snapshot.sources.contains(where: { $0.id == sourceID && $0.switchable == true }),
              let suite = WidgetAppGroup.suite else { throw BindSceneIntentError.missingSource }
        let request = WidgetInputRequest(id: sourceID, host: host)
        suite.set(try JSONEncoder().encode(request), forKey: WidgetInputRequest.key)
        suite.synchronize()
        SceneWidgetHub.postPendingBindWakeup()
        let id = "local.xh.MiTVVolume"
        if NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty,
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = false
            _ = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
        }
        return .result()
    }
}

struct InputEntry: TimelineEntry {
    let date = Date()
    let snapshot: WidgetSnapshot
}

struct InputProvider: TimelineProvider {
    func placeholder(in context: Context) -> InputEntry {
        var sample = WidgetSnapshot(xhflowPaired: true, activeSourceID: "30")
        sample.computerInputID = "30"
        sample.sources = [("29","DP","display"),("23","HDMI 1","cable.connector"),
                          ("24","HDMI 2","gamecontroller"),("30","USB-C","laptopcomputer"),
                          ("34","电视主页","tv")].map { id, name, icon in
            var row = WidgetSnapshot.Source(id: id, name: name, presetRaw: nil)
            row.symbol = icon
            row.switchable = true
            return row
        }
        return InputEntry(snapshot: sample)
    }
    func getSnapshot(in context: Context, completion: @escaping (InputEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : InputEntry(snapshot: .load()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<InputEntry>) -> Void) {
        completion(Timeline(entries: [InputEntry(snapshot: .load())], policy: .after(Date().addingTimeInterval(900))))
    }
}

struct InputWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetInputRequest.kind, provider: InputProvider()) { entry in
            InputWidgetView(snapshot: entry.snapshot)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("信号源切换")
        .description("直接切换电视输入或返回电视主页，勾选项为当前信号源。")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}

struct InputWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let snapshot: WidgetSnapshot
    private var small: Bool { family == .systemSmall }

    var body: some View {
        let sources = snapshot.sources.filter { $0.switchable == true }
        let cards = InputCardLayout(sources, computerID: snapshot.computerInputID, id: \.id)
        let ports = cards.compact
        VStack(spacing: 5) {
            HStack {
                Label("信号源切换", systemImage: "tv")
                    .font(.system(size: small ? 12 : 14, weight: .semibold))
                Spacer(minLength: 0)
                if !small, snapshot.xhflowPaired, let name = snapshot.activeSourceName {
                    Text(name).foregroundStyle(.secondary).font(.caption).lineLimit(1)
                }
            }
            if !snapshot.xhflowPaired || sources.isEmpty {
                Text(snapshot.xhflowPaired ? "电视暂未提供切换功能" : "请在小米电视音量中连接电视")
                    .font(.caption).foregroundStyle(.secondary).frame(maxHeight: .infinity)
            } else {
                ForEach(0..<((ports.count + 1) / 2), id: \.self) { row in
                    HStack(spacing: 5) {
                        ForEach(ports.dropFirst(row * 2).prefix(2), id: \.id) { source in
                            button(source)
                        }
                    }
                }
                if let wide = cards.wide { button(wide, computer: cards.computerID != nil) }
            }
        }
        .padding(small ? 11 : 14)
    }

    private func button(_ source: WidgetSnapshot.Source, computer: Bool = false) -> some View {
        let active = source.id == snapshot.activeSourceID
        return Button(intent: SwitchTVInputIntent(source.id, host: snapshot.inputHost ?? "")) {
            HStack(spacing: 3) {
                if !small || computer {
                    Image(systemName: source.symbol ?? "tv")
                }
                Text(source.name).lineLimit(1).minimumScaleFactor(0.75)
                if computer {
                    Text("本机").font(.system(size: small ? 9 : 11)).foregroundStyle(.secondary)
                        .padding(.horizontal, 4).padding(.vertical, 1)
                        .background(.primary.opacity(0.09), in: Capsule()).fixedSize()
                }
                if active { Image(systemName: "checkmark").fontWeight(.bold) }
            }
            .font(.system(size: small ? 11 : 13, weight: .medium))
            .padding(.horizontal, 3)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(active ? Color.accentColor.opacity(0.32) : Color.primary.opacity(0.085),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}
