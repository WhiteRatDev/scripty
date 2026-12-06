import ScriptableXCore
import SwiftUI
import WidgetKit

/// Shared constants for the widget target.
enum WidgetConstants {
    static let kind = "ScriptableXWidget"
    static let displayName = "Scriptable X"
    static let description = "A JavaScript widget rendered from your script."
}

/// Resolves which script a widget should run.
enum WidgetScriptResolver {
    static func defaultScript() -> Script? {
        let settings = SettingsStore.load()
        if let id = settings.defaultWidgetScriptID,
           let script = ScriptStore.shared.script(withID: id) {
            return script
        }
        let scripts = ScriptStore.shared.allScripts()
        // Without a stored default (for example after the App Group becomes
        // available and the old settings are gone), prefer the script the user
        // edited most recently instead of the demo gallery.
        return scripts.sorted { $0.modifiedAt > $1.modifiedAt }.first
    }

    static func script(withID id: String) -> Script? {
        guard let uuid = UUID(uuidString: id) else { return nil }
        return ScriptStore.shared.script(withID: uuid)
    }
}

struct ScriptWidgetEntry: TimelineEntry {
    let date: Date
    let spec: WidgetSpec
    let family: WidgetFamily
    let refreshDate: Date
}

enum WidgetEntryFactory {
    static func placeholder(family: WidgetFamily) -> ScriptWidgetEntry {
        ScriptWidgetEntry(
            date: Date(),
            spec: WidgetPlaceholder.spec(),
            family: family,
            refreshDate: Date().addingTimeInterval(1_800)
        )
    }

    static func failure(family: WidgetFamily, message: String) -> ScriptWidgetEntry {
        ScriptWidgetEntry(
            date: Date(),
            spec: .failure(scriptName: "Scriptable X", message: message),
            family: family,
            refreshDate: Date().addingTimeInterval(900)
        )
    }

    static func entry(script: Script?, family: WidgetFamily) async -> ScriptWidgetEntry {
        let settings = SettingsStore.load()
        guard AppGroup.isSharedContainerAvailable else {
            return failure(
                family: family,
                message: "Shared storage is unavailable. Install a build signed with the App Group entitlement."
            )
        }
        let resolved = script ?? WidgetScriptResolver.defaultScript()
        guard let resolved else {
            return failure(
                family: family,
                message: "Create a script and choose it as the default widget script."
            )
        }
        guard let source = try? ScriptStore.shared.read(resolved) else {
            return failure(
                family: family,
                message: "The script “\(resolved.name)” could not be read."
            )
        }
        let spec = await WidgetScriptRunner.makeSpec(
            script: resolved,
            source: source,
            settings: settings
        )
        let now = Date()
        return ScriptWidgetEntry(
            date: now,
            spec: spec,
            family: family,
            refreshDate: nextRefresh(after: now, spec: spec, settings: settings)
        )
    }

    static func nextRefresh(
        after now: Date,
        spec: WidgetSpec,
        settings: AppSettings
    ) -> Date {
        WidgetRefreshPolicy.nextDate(
            now: now,
            requested: spec.refreshAfter,
            intervalMinutes: settings.widgetRefreshMinutes
        )
    }

    /// The current entry plus every future state the script precomputed.
    /// WidgetKit renders those entries at their dates without waking the
    /// extension, which is how a schedule can change lessons on time.
    static func entries(script: Script?, family: WidgetFamily) async -> [ScriptWidgetEntry] {
        let first = await entry(script: script, family: family)
        let future = WidgetTimelineExpansion.futureEntries(from: first.spec, now: first.date)
        guard !future.isEmpty else { return [first] }

        var result = [first]
        result.append(contentsOf: future.map { item in
            ScriptWidgetEntry(
                date: item.date,
                spec: WidgetSpec(
                    scriptID: first.spec.scriptID,
                    scriptName: first.spec.scriptName,
                    root: item.root,
                    updatedAt: first.spec.updatedAt
                ),
                family: family,
                refreshDate: item.date
            )
        })
        return result
    }

    static func reloadPolicy(for entries: [ScriptWidgetEntry]) -> TimelineReloadPolicy {
        // With precomputed entries there is nothing to ask for until the last
        // one is rendered. A single-entry timeline keeps the requested date.
        guard entries.count > 1 else {
            return .after(entries.first?.refreshDate ?? Date().addingTimeInterval(900))
        }
        return .atEnd
    }
}

struct StaticWidgetTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> ScriptWidgetEntry {
        WidgetEntryFactory.placeholder(family: context.family)
    }

    func getSnapshot(
        in context: Context,
        completion: @escaping (ScriptWidgetEntry) -> Void
    ) {
        if context.isPreview {
            completion(WidgetEntryFactory.placeholder(family: context.family))
            return
        }
        Task {
            completion(await WidgetEntryFactory.entry(script: nil, family: context.family))
        }
    }

    func getTimeline(
        in context: Context,
        completion: @escaping (Timeline<ScriptWidgetEntry>) -> Void
    ) {
        Task {
            let entries = await WidgetEntryFactory.entries(script: nil, family: context.family)
            completion(
                Timeline(
                    entries: entries,
                    policy: WidgetEntryFactory.reloadPolicy(for: entries)
                )
            )
        }
    }
}

@available(iOSApplicationExtension 17.0, *)
struct ConfigurableWidgetTimelineProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> ScriptWidgetEntry {
        WidgetEntryFactory.placeholder(family: context.family)
    }

    func snapshot(
        for configuration: ScriptSelectionIntent,
        in context: Context
    ) async -> ScriptWidgetEntry {
        if context.isPreview {
            return WidgetEntryFactory.placeholder(family: context.family)
        }
        return await WidgetEntryFactory.entry(
            script: configuration.script.flatMap {
                WidgetScriptResolver.script(withID: $0.id)
            },
            family: context.family
        )
    }

    func timeline(
        for configuration: ScriptSelectionIntent,
        in context: Context
    ) async -> Timeline<ScriptWidgetEntry> {
        let entries = await WidgetEntryFactory.entries(
            script: configuration.script.flatMap {
                WidgetScriptResolver.script(withID: $0.id)
            },
            family: context.family
        )
        return Timeline(
            entries: entries,
            policy: WidgetEntryFactory.reloadPolicy(for: entries)
        )
    }
}
