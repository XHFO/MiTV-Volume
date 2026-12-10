import Foundation

/// Deep links from the 流光溢彩 widget into the menu-bar host (macOS 26+).
public enum WidgetDeepLink {
    public static let scheme = "mitvvolume"
    public static let bindHost = "bind"

    public static func bindURL(sourceID: String, preset: ScenePreset) -> URL {
        var components = URLComponents()
        components.scheme = scheme
        components.host = bindHost
        components.queryItems = [
            URLQueryItem(name: "source", value: sourceID),
            URLQueryItem(name: "preset", value: preset.rawValue)
        ]
        return components.url ?? URL(string: "\(scheme)://\(bindHost)")!
    }

    public static func parseBind(_ url: URL) -> (sourceID: String, preset: ScenePreset)? {
        guard url.scheme?.lowercased() == scheme else { return nil }
        let host = (url.host ?? url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))).lowercased()
        guard host == bindHost else { return nil }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let source = items.first(where: { $0.name == "source" })?.value?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let presetRaw = items.first(where: { $0.name == "preset" })?.value ?? ""
        guard !source.isEmpty, let preset = ScenePreset.parse(presetRaw) else { return nil }
        return (source, preset)
    }
}
