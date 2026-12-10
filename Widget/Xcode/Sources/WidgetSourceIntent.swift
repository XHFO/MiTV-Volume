import AppIntents

/// Signal source a desktop widget is bound to. Options come from the app's latest snapshot.
struct TVSourceEntity: AppEntity {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "信号源")
    static var defaultQuery = TVSourceQuery()

    var id: String
    var name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

struct TVSourceQuery: EntityQuery {
    func entities(for identifiers: [TVSourceEntity.ID]) async throws -> [TVSourceEntity] {
        let sources = WidgetSnapshot.load().sources
        return identifiers.map { id in
            TVSourceEntity(id: id, name: sources.first(where: { $0.id == id })?.name ?? id)
        }
    }

    func suggestedEntities() async throws -> [TVSourceEntity] {
        WidgetSnapshot.load().sources.map { TVSourceEntity(id: $0.id, name: $0.name) }
    }
}

/// Right-click → Edit Widget. Each instance keeps its own source, independent of the TV's current input.
struct SceneWidgetConfigIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "流光溢彩"
    static var description = IntentDescription("选择这个小组件控制的电视信号源。")

    @Parameter(title: "信号源")
    var source: TVSourceEntity?

    init() {}
}
