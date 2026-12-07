import Foundation

/// XH 光流场景预设：把电视信号源绑到一组灯效策略（灯带 / 氛围灯 / 主灯）。
public enum ScenePreset: String, CaseIterable, Sendable, Equatable {
    case cinema
    case game
    case office
    case night
    case off

    public var label: String {
        switch self {
        case .cinema: return "观影"
        case .game: return "游戏"
        case .office: return "办公"
        case .night: return "夜间"
        case .off: return "全关"
        }
    }

    /// SF Symbol used by the Mac control panel.
    public var symbolName: String {
        switch self {
        case .cinema: return "theatermasks.fill"
        case .game: return "gamecontroller.fill"
        case .office: return "briefcase.fill"
        case .night: return "moon.stars.fill"
        case .off: return "lightbulb.slash.fill"
        }
    }

    /// Semantic tint token for scene chips (mapped to Color in the panel).
    public enum Tint: String, Sendable {
        case purple, green, blue, orange, gray
    }

    public var tint: Tint {
        switch self {
        case .cinema: return .purple
        case .game: return .green
        case .office: return .blue
        case .night: return .orange
        case .off: return .gray
        }
    }

    public static func parse(_ raw: String?) -> ScenePreset? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return nil }
        return ScenePreset(rawValue: trimmed)
    }

    /// Control-panel chip order: 全关 first (replaces the old “不绑定” slot).
    public static var menuOrder: [ScenePreset] { [.off, .cinema, .game, .office, .night] }
}

public struct SceneBinding: Equatable, Sendable {
    public let source: String
    public let preset: ScenePreset

    public init(source: String, preset: ScenePreset) {
        self.source = source
        self.preset = preset
    }
}

public enum SceneBindings {
    /// Read `scenes.bindings` from a saved / editor configuration document.
    public static func parse(from configuration: [String: Any]) -> [SceneBinding] {
        guard let scenes = configuration["scenes"] as? [String: Any],
              let rows = scenes["bindings"] as? [[String: Any]] else { return [] }
        var seen = Set<String>()
        var values: [SceneBinding] = []
        for row in rows {
            let source: String?
            if let value = row["source"] as? String { source = value }
            else if let value = row["source"] as? Int { source = String(value) }
            else if let value = row["source"] as? NSNumber { source = value.stringValue }
            else { source = nil }
            guard let source, source.range(of: #"^\d{1,3}$"#, options: .regularExpression) != nil else { continue }
            guard let preset = ScenePreset.parse(row["preset"] as? String) else { continue }
            guard seen.insert(source).inserted else { continue }
            values.append(SceneBinding(source: source, preset: preset))
        }
        return values
    }

    public static func dictionary(from bindings: [SceneBinding]) -> [String: ScenePreset] {
        Dictionary(uniqueKeysWithValues: bindings.map { ($0.source, $0.preset) })
    }

    /// Upsert or remove one source binding inside a mutable configuration document.
    @discardableResult
    public static func apply(_ preset: ScenePreset?, toSource source: String, in configuration: inout [String: Any]) throws -> [SceneBinding] {
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.range(of: #"^\d{1,3}$"#, options: .regularExpression) != nil else {
            throw VolumeError("信号源编号无效")
        }
        var scenes = configuration["scenes"] as? [String: Any] ?? [:]
        var rows = (scenes["bindings"] as? [[String: Any]] ?? []).filter { row in
            let existing: String?
            if let value = row["source"] as? String { existing = value }
            else if let value = row["source"] as? Int { existing = String(value) }
            else if let value = row["source"] as? NSNumber { existing = value.stringValue }
            else { existing = nil }
            return existing != trimmed
        }
        if let preset {
            rows.append(["source": trimmed, "preset": preset.rawValue])
        }
        scenes["bindings"] = rows
        configuration["scenes"] = scenes
        return parse(from: configuration)
    }
}
