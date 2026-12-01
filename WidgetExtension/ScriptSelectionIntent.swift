import AppIntents
import Foundation
import ScriptableXCore
import WidgetKit

@available(iOS 17.0, *)
struct ScriptSelectionIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Script"
    static var description = IntentDescription(
        "Choose the script this Scriptable X widget runs."
    )

    @Parameter(title: "Script")
    var script: WidgetScriptEntity?

    init() {}

    init(script: WidgetScriptEntity?) {
        self.script = script
    }

    func perform() async throws -> some IntentResult {
        .result()
    }
}

@available(iOS 17.0, *)
struct WidgetScriptEntity: AppEntity, Hashable {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Script")
    static var defaultQuery = WidgetScriptEntityQuery()

    var id: String
    var name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: LocalizedStringResource(stringLiteral: name),
            image: .init(systemName: "curlybraces")
        )
    }

    init(script: Script) {
        id = script.id.uuidString
        name = script.name
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    static func == (lhs: WidgetScriptEntity, rhs: WidgetScriptEntity) -> Bool {
        lhs.id == rhs.id
    }
}

@available(iOS 17.0, *)
struct WidgetScriptEntityQuery: EntityQuery {
    typealias Entity = WidgetScriptEntity

    func entities(for identifiers: [String]) async throws -> [WidgetScriptEntity] {
        let wanted = Set(identifiers)
        return ScriptStore.shared.allScripts()
            .filter { wanted.contains($0.id.uuidString) }
            .map { WidgetScriptEntity(script: $0) }
    }

    func suggestedEntities() async throws -> [WidgetScriptEntity] {
        ScriptStore.shared.allScripts()
            .sorted { $0.modifiedAt > $1.modifiedAt }
            .map { WidgetScriptEntity(script: $0) }
    }

    func defaultResult() async -> WidgetScriptEntity? {
        WidgetScriptResolver.defaultScript().map { WidgetScriptEntity(script: $0) }
    }
}
