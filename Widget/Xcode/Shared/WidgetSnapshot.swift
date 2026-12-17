import Foundation

/// Shared App Group for the menu-bar app and the WidgetKit extension (macOS 26+).
public enum WidgetAppGroup {
    /// Team-prefixed App Group (matches Apple Development Team 2N92534HPD).
    public static let identifier = "2N92534HPD.group.local.xh.MiTVVolume"
    public static let snapshotKey = "SceneWidgetSnapshot"
    public static let pendingBindKey = "PendingSceneBind"
    /// Bumped when the interactive configuration surface changes so stale desktop
    /// instances drop off instead of keeping a dead StaticConfiguration timeline.
    public static let widgetKind = "local.xh.MiTVVolume.SceneWidget.v2"
    /// Darwin notification posted when the widget queues a bind for the running app.
    public static let pendingBindNotification = "local.xh.MiTVVolume.pendingSceneBind" as CFString

    public static var suite: UserDefaults? {
        UserDefaults(suiteName: identifier)
    }
}

/// Glanceable state published to the 流光溢彩 widget.
public struct WidgetSnapshot: Codable, Equatable, Sendable {
    public struct Source: Codable, Equatable, Sendable {
        public var id: String
        public var name: String
        public var presetRaw: String?
        public var symbol: String?
        public var switchable: Bool?

        public init(id: String, name: String, presetRaw: String?) {
            self.id = id
            self.name = name
            self.presetRaw = presetRaw
        }

        public var preset: ScenePreset? {
            ScenePreset.parse(presetRaw)
        }
    }

    public var xhflowPaired: Bool
    public var activeSourceID: String?
    public var activeSourceName: String?
    public var computerInputID: String?
    public var inputHost: String?
    public var inputFeedback: String?
    public var activeSceneRaw: String?
    public var syncEnabledOnTV: Bool
    public var sources: [Source]
    public var statusMessage: String
    public var updatedAt: Date

    public init(
        xhflowPaired: Bool = false,
        activeSourceID: String? = nil,
        activeSourceName: String? = nil,
        activeSceneRaw: String? = nil,
        syncEnabledOnTV: Bool = false,
        sources: [Source] = [],
        statusMessage: String = "",
        updatedAt: Date = Date()
    ) {
        self.xhflowPaired = xhflowPaired
        self.activeSourceID = activeSourceID
        self.activeSourceName = activeSourceName
        self.activeSceneRaw = activeSceneRaw
        self.syncEnabledOnTV = syncEnabledOnTV
        self.sources = sources
        self.statusMessage = statusMessage
        self.updatedAt = updatedAt
    }

    public var activeScene: ScenePreset? {
        ScenePreset.parse(activeSceneRaw)
    }

    public var widgetTargetSourceID: String? {
        if let activeSourceID, sources.contains(where: { $0.id == activeSourceID }) {
            return activeSourceID
        }
        return sources.first?.id
    }

    public var widgetTargetSourceName: String? {
        guard let id = widgetTargetSourceID else { return activeSourceName }
        return sources.first(where: { $0.id == id })?.name ?? activeSourceName
    }

    public func preset(forSource id: String) -> ScenePreset? {
        sources.first(where: { $0.id == id })?.preset
    }

    public static func load() -> WidgetSnapshot {
        guard let data = WidgetAppGroup.suite?.data(forKey: WidgetAppGroup.snapshotKey),
              let decoded = try? JSONDecoder().decode(WidgetSnapshot.self, from: data) else {
            return WidgetSnapshot(statusMessage: "打开小米电视音量以同步场景")
        }
        return decoded
    }

    public func save() {
        guard let suite = WidgetAppGroup.suite,
              let data = try? JSONEncoder().encode(self) else { return }
        suite.set(data, forKey: WidgetAppGroup.snapshotKey)
        suite.synchronize()
    }
}

/// Queued when the widget intent runs before / outside the app’s bind handler.
public struct PendingSceneBind: Codable, Equatable, Sendable {
    public var sourceID: String
    public var presetRaw: String
    public var createdAt: Date

    public init(sourceID: String, presetRaw: String, createdAt: Date = Date()) {
        self.sourceID = sourceID
        self.presetRaw = presetRaw
        self.createdAt = createdAt
    }

    public var preset: ScenePreset? {
        ScenePreset.parse(presetRaw)
    }

    public static func load() -> PendingSceneBind? {
        guard let data = WidgetAppGroup.suite?.data(forKey: WidgetAppGroup.pendingBindKey),
              let decoded = try? JSONDecoder().decode(PendingSceneBind.self, from: data) else {
            return nil
        }
        return decoded
    }

    public func save() {
        guard let suite = WidgetAppGroup.suite,
              let data = try? JSONEncoder().encode(self) else { return }
        suite.set(data, forKey: WidgetAppGroup.pendingBindKey)
        suite.synchronize()
    }

    public static func clear() {
        guard let suite = WidgetAppGroup.suite else { return }
        suite.removeObject(forKey: WidgetAppGroup.pendingBindKey)
        suite.synchronize()
    }
}

/// Only a recent request for the same TV may be consumed by the menu-bar host.
public struct WidgetInputRequest: Codable, Sendable {
    public let id: String
    public let host: String
    public let created: Date
    public static let key = "PendingWidgetInput"
    public static let kind = "local.xh.MiTVVolume.InputWidget"

    public init(id: String, host: String, created: Date = Date()) {
        self.id = id
        self.host = host
        self.created = created
    }

    public func matches(_ target: String, now: Date = Date()) -> Bool {
        !target.isEmpty && host == target && (0..<15).contains(now.timeIntervalSince(created))
    }

    public static func take() -> WidgetInputRequest? {
        guard let suite = WidgetAppGroup.suite, let data = suite.data(forKey: key) else { return nil }
        suite.removeObject(forKey: key)
        suite.synchronize()
        return try? JSONDecoder().decode(Self.self, from: data)
    }
}

/// Shared by the menu and both widget sizes. A remote input change only moves
/// the checkmark. The return target stays in the same place.
public struct InputCardLayout<Source> {
    public let compact: [Source]
    public let wide: Source?
    public let computerID: String?

    public init(_ sources: [Source], computerID: String?, id: KeyPath<Source, String>) {
        var remaining = sources
        let index = remaining.firstIndex {
            $0[keyPath: id] == computerID && $0[keyPath: id] != "34"
        }
        self.computerID = index == nil ? nil : computerID
        if let index {
            wide = remaining.remove(at: index)
        } else if remaining.count % 2 == 1 {
            let fallback = remaining.firstIndex { $0[keyPath: id] == "34" } ?? remaining.count - 1
            wide = remaining.remove(at: fallback)
        } else {
            wide = nil
        }
        compact = remaining
    }
}
