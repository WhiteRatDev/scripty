import Foundation
import WidgetKit

/// Lets scripts ask WidgetKit to rebuild the placed widgets.
///
/// Timed updates take a different path: `widget.refreshAfterDate` is encoded
/// into the widget spec and the timeline provider passes it to
/// `Timeline(entries:policy:)`. iOS decides when that policy is actually
/// honoured, so a manual reload is the only way to request an immediate update.
final class WidgetService: SyncBridgeService {
    private let environment: RuntimeEnvironment

    init(environment: RuntimeEnvironment) {
        self.environment = environment
    }

    func handle(_ op: String, _ payload: [String: Any]) throws -> Any? {
        // A timeline run that asks for another reload would schedule itself in
        // a loop. Scripts that run inside the widget extension can still set
        // `refreshAfterDate`; reload calls are ignored there. The in-app
        // preview is also a widget-shaped run, so it must not trigger reloads.
        guard environment.mode != .widget, environment.mode != .preview else {
            return NSNull()
        }
        switch op {
        case "reloadAllTimelines":
            WidgetCenter.shared.reloadAllTimelines()
            return NSNull()
        case "reloadTimelines":
            if let kind = payload.string("kind"), !kind.isEmpty {
                WidgetCenter.shared.reloadTimelines(ofKind: kind)
            } else {
                WidgetCenter.shared.reloadAllTimelines()
            }
            return NSNull()
        default:
            throw ScriptError(
                name: "BridgeError",
                message: "Unknown Widget operation “\(op)”."
            )
        }
    }
}
