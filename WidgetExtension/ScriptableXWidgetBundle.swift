import SwiftUI
import WidgetKit

@main
struct ScriptableXWidgetBundle: WidgetBundle {
    @WidgetBundleBuilder
    var body: some Widget {
        widgets()
    }

    /// WidgetBundleBuilder has no `buildEither`, so a plain `if`/`else` inside
    /// the result builder is rejected. Moving the condition into a regular
    /// function works around the limitation: iOS 17 gets the configurable
    /// widget, iOS 16 gets the static widget. Both use the same kind, so only
    /// one of them is ever registered at runtime.
    private func widgets() -> some Widget {
        if #available(iOSApplicationExtension 17.0, *) {
            return WidgetBundleBuilder.buildBlock(
                ConfigurableScriptableXWidget()
            )
        } else {
            return StaticScriptableXWidget()
        }
    }
}
