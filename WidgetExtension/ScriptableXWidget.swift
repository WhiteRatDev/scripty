import ScriptableXCore
import SwiftUI
import WidgetKit

struct ScriptWidgetEntryView: View {
    let entry: ScriptWidgetEntry

    var body: some View {
        WidgetSpecView(spec: entry.spec)
            .sxWidgetBackground(SXTheme.background)
            .widgetURL(deepLink)
    }

    private var deepLink: URL? {
        let name = entry.spec.scriptName
        guard let encoded = name.addingPercentEncoding(
            withAllowedCharacters: .urlQueryAllowed
        ) else {
            return nil
        }
        return URL(string: "scriptablex://open?name=\(encoded)")
    }
}

extension View {
    @ViewBuilder
    func sxWidgetBackground(_ color: Color) -> some View {
        if #available(iOSApplicationExtension 17.0, *) {
            containerBackground(for: .widget) {
                color
            }
        } else {
            background(color)
        }
    }
}

struct StaticScriptableXWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(
            kind: WidgetConstants.kind,
            provider: StaticWidgetTimelineProvider()
        ) { entry in
            ScriptWidgetEntryView(entry: entry)
        }
        .configurationDisplayName(WidgetConstants.displayName)
        .description(WidgetConstants.description)
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

@available(iOSApplicationExtension 17.0, *)
struct ConfigurableScriptableXWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: WidgetConstants.kind,
            intent: ScriptSelectionIntent.self,
            provider: ConfigurableWidgetTimelineProvider()
        ) { entry in
            ScriptWidgetEntryView(entry: entry)
        }
        .configurationDisplayName(WidgetConstants.displayName)
        .description(WidgetConstants.description)
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
