import ScriptableXCore
import SwiftUI
import WidgetKit

/// Widget extension entry point.
///
/// `WidgetBundleBuilder` cannot branch on arbitrary runtime conditions, and a
/// helper returning `some Widget` cannot return two different bundle types
/// from its `if`/`else` branches. This entry point selects the bundle by
/// calling `main()` on the matching type instead.
///
/// The iOS 17 bundle is availability-gated, so the iOS 16 bundle never has to
/// reference `AppIntentConfiguration`.
@main
struct ScriptableXWidgetLauncher {
    static func main() {
        if #available(iOSApplicationExtension 17.0, *) {
            ScriptableXWidgetBundle17.main()
        } else {
            ScriptableXWidgetBundle16.main()
        }
    }
}

/// iOS 16 and earlier: one widget using the default script.
struct ScriptableXWidgetBundle16: WidgetBundle {
    var body: some Widget {
        StaticScriptableXWidget()
    }
}

/// iOS 17 and later: the widget can pick a script per placed instance.
@available(iOSApplicationExtension 17.0, *)
struct ScriptableXWidgetBundle17: WidgetBundle {
    var body: some Widget {
        ConfigurableScriptableXWidget()
    }
}
