import Foundation

/// Keep the offline guide and the repository tutorial on the same source.
public struct GuideChapter: Identifiable, Equatable, Sendable {
    public let title: String
    public var id: String { title }
    public enum Item: Equatable, Sendable {
        case paragraph(String)
        case screenshot(path: String, caption: String)
    }
    public private(set) var items: [Item] = []

    public static func parse(_ markdown: String) -> [Self] {
        var result: [Self] = []
        for line in markdown.split(whereSeparator: \.isNewline) {
            if line.hasPrefix("## ") {
                result.append(Self(title: String(line.dropFirst(3))))
                continue
            }
            guard !result.isEmpty else { continue }
            if line.hasPrefix("<") {
                if let image = line.firstMatch(of: #/<img src="(screenshots/[\d.]+/[\w-]+\.png)" alt="([^"]+)"/#) {
                    result[result.count - 1].items.append(
                        .screenshot(path: String(image.1), caption: String(image.2))
                    )
                }
                continue
            }
            let text: String
            if line.hasPrefix("|") {
                let fields = line.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
                guard let first = fields.first, !first.hasPrefix("---") else { continue }
                text = "**" + first + "**  " + fields.dropFirst().joined(separator: " · ")
            } else if line.hasPrefix("### ") {
                text = "**" + line.dropFirst(4) + "**"
            } else {
                text = String(line)
            }
            result[result.count - 1].items.append(.paragraph(text))
        }
        return result
    }
}
