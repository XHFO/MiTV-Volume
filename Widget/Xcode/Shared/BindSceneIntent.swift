import AppIntents
import Foundation

/// Widget / Shortcuts action: bind a lighting scene to a TV input (macOS 26+).
@available(macOS 26.0, *)
public struct BindSceneIntent: AppIntent {
    public static var title: LocalizedStringResource = "切换灯光场景"
    public static var description = IntentDescription("为当前电视信号源写入 XH 光流场景预设。")
    /// Launch / activate the menu-bar app so the pending bind can hit the LAN API.
    public static var openAppWhenRun: Bool = true

    @Parameter(title: "信号源 ID")
    public var sourceID: String

    @Parameter(title: "场景")
    public var presetRaw: String

    public init() {
        sourceID = ""
        presetRaw = ScenePreset.off.rawValue
    }

    public init(sourceID: String, preset: ScenePreset) {
        self.sourceID = sourceID
        self.presetRaw = preset.rawValue
    }

    public static var parameterSummary: some ParameterSummary {
        Summary("将\(\.$sourceID)设为\(\.$presetRaw)")
    }

    @MainActor
    public func perform() async throws -> some IntentResult {
        let trimmedSource = sourceID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedSource.isEmpty else {
            throw BindSceneIntentError.missingSource
        }
        guard ScenePreset.parse(presetRaw) != nil else {
            throw BindSceneIntentError.invalidPreset
        }

        // Always queue first: widget / App Intents host is a different process from the
        // menu-bar app, so SceneWidgetHub.bindHandler is usually nil here.
        PendingSceneBind(sourceID: trimmedSource, presetRaw: presetRaw).save()
        SceneWidgetHub.postPendingBindWakeup()
        SceneWidgetHub.activateHostApp?()
        // Deep-link fallback: LSUIElement hosts reliably receive mitvvolume:// via Apple Events.
        if let preset = ScenePreset.parse(presetRaw) {
            SceneWidgetHub.openURL?(WidgetDeepLink.bindURL(sourceID: trimmedSource, preset: preset))
        }

        if let handler = SceneWidgetHub.bindHandler {
            try await handler(trimmedSource, presetRaw)
            PendingSceneBind.clear()
        }
        return .result()
    }
}

@available(macOS 26.0, *)
public enum BindSceneIntentError: Error, LocalizedError {
    case missingSource
    case invalidPreset

    public var errorDescription: String? {
        switch self {
        case .missingSource: return "没有可用的电视信号源"
        case .invalidPreset: return "未知的场景预设"
        }
    }
}

/// Main-app registration point for widget intents (avoids AppKit in VolumeCore).
@MainActor
public enum SceneWidgetHub {
    /// `(sourceID, presetRaw)`; throws on failure.
    public static var bindHandler: ((String, String) async throws -> Void)?
    /// Optional host activation (widget extension sets this with AppKit NSWorkspace).
    public static var activateHostApp: (() -> Void)?
    /// Optional deep-link open (widget sets this to `NSWorkspace.shared.open`).
    public static var openURL: ((URL) -> Void)?

    /// Distributed + Darwin wakeups so a running menu-bar app can drain PendingSceneBind.
    public static let distributedPendingBindName = Notification.Name("local.xh.MiTVVolume.pendingSceneBind")

    public static func postPendingBindWakeup() {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterPostNotification(
            center,
            CFNotificationName(WidgetAppGroup.pendingBindNotification),
            nil,
            nil,
            true
        )
        DistributedNotificationCenter.default().postNotificationName(
            distributedPendingBindName,
            object: nil,
            userInfo: nil,
            deliverImmediately: true
        )
    }
}
