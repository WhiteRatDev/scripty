import Foundation

/// File system access for scripts. Everything is confined to the app group's
/// `Documents` directory; absolute paths and `..` traversal are rejected.
final class FileService: SyncBridgeService {
    private let environment: RuntimeEnvironment
    private let root: URL

    init(environment: RuntimeEnvironment) {
        self.environment = environment
        root = AppGroup.documentsURL
    }

    func handle(_ op: String, _ payload: [String: Any]) throws -> Any? {
        switch op {
        case "readString":
            let url = try resolve(payload)
            return try FileStore.readString(at: url)
        case "writeString":
            let url = try resolve(payload)
            let content = payload.string("content") ?? ""
            try FileStore.write(content, to: url)
            return NSNull()
        case "appendString":
            let url = try resolve(payload)
            let content = payload.string("content") ?? ""
            let existing = (try? FileStore.readString(at: url)) ?? ""
            try FileStore.write(existing + content, to: url)
            return NSNull()
        case "readData":
            let url = try resolve(payload)
            let data = try Data(contentsOf: url)
            return ServiceSupport.base64(data)
        case "writeData":
            let url = try resolve(payload)
            let base64 = try BridgePayload.string(payload, "content")
            let data = try ServiceSupport.data(fromBase64: base64)
            try FileStore.ensureDirectory(url.deletingLastPathComponent())
            try data.write(to: url, options: .atomic)
            return NSNull()
        case "exists":
            return FileManager.default.fileExists(atPath: try resolve(payload).path)
        case "isDirectory":
            return FileStore.isDirectory(try resolve(payload))
        case "list":
            let rawPath = payload.string("path") ?? ""
            let url = rawPath.isEmpty ? root : try resolve(payload)
            let contents = (try? FileManager.default.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: [.isDirectoryKey]
            )) ?? []
            return contents
                .filter { !$0.lastPathComponent.hasPrefix(".") }
                .map { item -> [String: Any] in
                    [
                        "name": item.lastPathComponent,
                        "path": relativePath(for: item),
                        "isDirectory": FileStore.isDirectory(item),
                    ]
                }
                .sorted { ($0["name"] as? String ?? "") < ($1["name"] as? String ?? "") }
        case "remove":
            let url = try resolve(payload)
            guard FileManager.default.fileExists(atPath: url.path) else {
                return NSNull()
            }
            try FileManager.default.removeItem(at: url)
            return NSNull()
        case "move", "copy":
            let source = try resolve(payload, key: "from")
            let destination = try resolve(payload, key: "to")
            try FileStore.ensureDirectory(destination.deletingLastPathComponent())
            if op == "move" {
                try FileManager.default.moveItem(at: source, to: destination)
            } else {
                try FileManager.default.copyItem(at: source, to: destination)
            }
            return NSNull()
        case "createDirectory":
            let url = try resolve(payload)
            try FileManager.default.createDirectory(
                at: url,
                withIntermediateDirectories: payload.bool("intermediate") ?? true
            )
            return NSNull()
        case "fileSize":
            let url = try resolve(payload)
            return FileStore.byteCount(of: url) ?? 0
        case "modificationDate":
            let url = try resolve(payload)
            guard let date = FileStore.modificationDate(of: url) else {
                return NSNull()
            }
            return ServiceSupport.iso(date)
        case "creationDate":
            let url = try resolve(payload)
            guard let date = FileStore.creationDate(of: url) else {
                return NSNull()
            }
            return ServiceSupport.iso(date)
        case "joinPath":
            let components = payload.stringArray("components")
            return components
                .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "/")) }
                .filter { !$0.isEmpty }
                .joined(separator: "/")
        case "documentsPath":
            return root.path
        case "bookmarkedPath":
            return root.path
        default:
            throw ScriptError(name: "BridgeError", message: "Unknown FileManager operation “\(op)”.")
        }
    }

    private func resolve(
        _ payload: [String: Any],
        key: String = "path"
    ) throws -> URL {
        guard let path = payload.string(key) else {
            throw ScriptError(name: "TypeError", message: "Missing path parameter “\(key)”.")
        }
        return try PathGuard.resolve(path, within: root)
    }

    private func relativePath(for url: URL) -> String {
        guard url.path.hasPrefix(root.path) else {
            return url.lastPathComponent
        }
        var value = String(url.path.dropFirst(root.path.count))
        if value.hasPrefix("/") {
            value.removeFirst()
        }
        return value
    }
}
