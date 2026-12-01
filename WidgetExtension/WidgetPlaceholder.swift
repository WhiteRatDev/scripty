import Foundation
import ScriptableXCore

/// Static preview shown before the first timeline is computed and in the
/// widget gallery. It intentionally does not run JavaScript.
enum WidgetPlaceholder {
    static func spec() -> WidgetSpec {
        var title = WidgetNode(kind: .text)
        title.text = "Scriptable X"
        title.font = WidgetFont(size: 18, weight: "bold")
        title.color = "#FFFFFF"

        var subtitle = WidgetNode(kind: .text)
        subtitle.text = "Widgets are JavaScript"
        subtitle.font = WidgetFont(size: 11, weight: "regular")
        subtitle.color = "#9298A5"

        var spacer = WidgetNode(kind: .spacer)

        var time = WidgetNode(kind: .date)
        time.date = Date()
        time.dateStyle = "time"
        time.font = WidgetFont(size: 12, weight: "regular", design: "monospaced")
        time.color = "#8B7CFF"

        var dot = WidgetNode(kind: .text)
        dot.text = "●"
        dot.font = WidgetFont(size: 10, weight: "regular")
        dot.color = "#50D890"

        var footer = WidgetNode(kind: .stack, children: [time, spacer, dot])
        footer.layout = "horizontal"
        footer.spacing = 4

        var root = WidgetNode(kind: .list, children: [title, subtitle, WidgetNode(kind: .spacer), footer])
        root.backgroundColor = "#171A21"
        root.padding = EdgeInsetValue(top: 16, leading: 16, bottom: 16, trailing: 16)
        root.spacing = 8

        return WidgetSpec(scriptName: "Scriptable X", root: root)
    }
}
