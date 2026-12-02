import Foundation

/// Per-script keychain namespaces keep secrets isolated between scripts while
/// still using the system keychain for encryption.
final class KeychainService: SyncBridgeService {
    private let store: KeychainStore

    init(environment: RuntimeEnvironment) {
        store = KeychainStore(
            service: "com.scriptablex.scripts.\(environment.script.id.uuidString)"
        )
    }

    func handle(_ op: String, _ payload: [String: Any]) throws -> Any? {
        switch op {
        case "set":
            let key = try BridgePayload.string(payload, "key")
            let value = payload.string("value") ?? ""
            try store.set(value, for: key)
            return NSNull()
        case "get":
            if let value = store.get(try BridgePayload.string(payload, "key")) {
                return value
            }
            return NSNull()
        case "contains":
            return store.get(try BridgePayload.string(payload, "key")) != nil
        case "remove":
            store.delete(try BridgePayload.string(payload, "key"))
            return NSNull()
        case "allKeys":
            return store.allKeys()
        case "removeAll":
            store.removeAll()
            return NSNull()
        default:
            throw ScriptError(name: "BridgeError", message: "Unknown Keychain operation “\(op)”.")
        }
    }
}
