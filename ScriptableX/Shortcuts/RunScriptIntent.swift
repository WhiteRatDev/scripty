import AppIntents
import Foundation
import ScriptableXCore

enum ScriptIntentError: LocalizedError {
    case scriptNotFound
    case runtime(String)

    var errorDescription: String? {
        switch self {
        case .scriptNotFound:
            return "The script could not be found. Refresh the shortcut and choose another script."
        case .runtime(let message):
            return message
        }
    }
}

struct ShortcutScriptEntity: AppEntity, Hashable {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Script")
    static var defaultQuery = ShortcutScriptQuery()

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

    static func == (lhs: ShortcutScriptEntity, rhs: ShortcutScriptEntity) -> Bool {
        lhs.id == rhs.id
    }
}

struct ShortcutScriptQuery: EntityQuery {
    typealias Entity = ShortcutScriptEntity

    func entities(for identifiers: [String]) async throws -> [ShortcutScriptEntity] {
        let wanted = Set(identifiers)
        return ScriptStore.shared.allScripts()
            .filter { wanted.contains($0.id.uuidString) }
            .map { ShortcutScriptEntity(script: $0) }
    }

    func suggestedEntities() async throws -> [ShortcutScriptEntity] {
        ScriptStore.shared.allScripts()
            .sorted { $0.modifiedAt > $1.modifiedAt }
            .map { ShortcutScriptEntity(script: $0) }
    }

    func defaultResult() async -> ShortcutScriptEntity? {
        let settings = SettingsStore.load()
        if let id = settings.defaultWidgetScriptID,
           let script = ScriptStore.shared.script(withID: id) {
            return ShortcutScriptEntity(script: script)
        }
        return ScriptStore.shared.allScripts()
            .sorted { $0.modifiedAt > $1.modifiedAt }
            .first
            .map { ShortcutScriptEntity(script: $0) }
    }
}

struct RunScriptIntent: AppIntent {
    static var title: LocalizedStringResource = "Run Script"
    static var description = IntentDescription(
        "Runs a Scriptable X script with the full JavaScript API."
    )
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Script")
    var script: ShortcutScriptEntity?

    @Parameter(title: "Input Text", inputOptions: String.IntentInputOptions())
    var input: String?

    init() {}

    init(script: ShortcutScriptEntity?, input: String?) {
        self.script = script
        self.input = input
    }

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        guard let identifier = script?.id,
              let uuid = UUID(uuidString: identifier),
              let target = ScriptStore.shared.script(withID: uuid) else {
            throw ScriptIntentError.scriptNotFound
        }
        let source: String
        do {
            source = try ScriptStore.shared.read(target)
        } catch {
            throw ScriptIntentError.runtime(error.localizedDescription)
        }
        let result = await ShortcutRunner.run(
            script: target,
            source: source,
            input: input,
            shortcutName: "Shortcuts"
        )
        if let error = result.error {
            throw ScriptIntentError.runtime(error.message)
        }
        return .result(value: result.output ?? "")
    }
}

struct ScriptableXAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: RunScriptIntent(),
            phrases: [
                "Run a script in \(.applicationName)",
                "Run \(\.$script) in \(.applicationName)",
            ],
            shortTitle: "Run Script",
            systemImageName: "play.fill"
        )
    }
}
