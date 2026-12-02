import Foundation
import UIKit

/// UIPasteboard access.
///
/// Widget scripts are not blocked here, but iOS gives extensions their own
/// pasteboard behaviour and may ignore reads/writes from a widget. Do not rely
/// on clipboard I/O inside a widget; see LIMITATIONS.md.
final class PasteboardService: SyncBridgeService {
    private let environment: RuntimeEnvironment

    init(environment: RuntimeEnvironment) {
        self.environment = environment
    }

    func handle(_ op: String, _ payload: [String: Any]) throws -> Any? {
        switch op {
        case "copy", "set":
            let value = payload.string("value")
                ?? payload.string("string")
                ?? ""
            ServiceSupport.main {
                UIPasteboard.general.string = value
            }
            return NSNull()
        case "paste", "get":
            return ServiceSupport.main { () -> Any? in
                if let value = UIPasteboard.general.string {
                    return value
                }
                return NSNull()
            }
        case "copyImage":
            let base64 = try BridgePayload.string(payload, "image")
            guard let image = ServiceSupport.image(fromBase64: base64) else {
                throw ScriptError(name: "DataError", message: "The image data is invalid.")
            }
            ServiceSupport.main {
                UIPasteboard.general.image = image
            }
            return NSNull()
        case "pasteImage":
            return ServiceSupport.main { () -> Any? in
                guard let image = UIPasteboard.general.image,
                      let data = image.pngData() else {
                    return NSNull()
                }
                return ServiceSupport.base64(data)
            }
        case "clear":
            ServiceSupport.main {
                UIPasteboard.general.items = []
            }
            return NSNull()
        default:
            throw ScriptError(name: "BridgeError", message: "Unknown Pasteboard operation “\(op)”.")
        }
    }
}
