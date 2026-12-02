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
        let interval = TimeInterval(max(15, settings.widgetRefreshMinutes) * 60)
        let scheduled = now.addingTimeInterval(interval)
        guard let requested = spec.refreshAfter else {
            return scheduled
        }
        let earliest = now.addingTimeInterval(60)
        guard requested > earliest else {
            return scheduled
        }
        return min(requested, scheduled)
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
            let entry = await WidgetEntryFactory.entry(script: nil, family: context.family)
            completion(Timeline(entries: [entry], policy: .after(entry.refreshDate)))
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
        let entry = await WidgetEntryFactory.entry(
            script: configuration.script.flatMap {
                WidgetScriptResolver.script(withID: $0.id)
            },
            family: context.family
        )
        return Timeline(entries: [entry], policy: .after(entry.refreshDate))
    }
}
