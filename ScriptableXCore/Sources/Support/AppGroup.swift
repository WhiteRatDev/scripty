import Foundation

/// Locations shared between the app, the widget extension and tests.
///
/// The app group is the source of truth. When the entitlement is missing
/// (for example in a unit test bundle or on a simulator without signing),
/// the code falls back to a sandbox directory so nothing crashes.
public enum AppGroup {
    public static let identifier = "group.com.scriptablex.shared"

    public static var containerURL: URL {
        if let url = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: identifier
        ) {
            return url
        }
        return legacyContainerURL
    }

    /// Per-process fallback used before the App Group entitlement is available.
    /// It is never shared between the app and the widget extension.
    static var legacyContainerURL: URL {
        let base = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        )[0]
        return base.appendingPathComponent("ScriptableXShared", isDirectory: true)
    }

    public static var isSharedContainerAvailable: Bool {
        FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: identifier
        ) != nil
    }

    public static var scriptsURL: URL {
        migrateLegacyContainerIfNeeded()
        return ensure(containerURL.appendingPathComponent("Scripts", isDirectory: true))
    }

    private static let migrationLock = NSLock()
    private static var didMigrate = false

    /// When a build finally carries the App Group entitlement, copy the scripts
    /// that were written to the old per-process fallback into the shared
    /// container. The script index moves with them, so script IDs survive.
    static func migrateLegacyContainerIfNeeded() {
        guard isSharedContainerAvailable else { return }
        migrationLock.lock()
        defer { migrationLock.unlock() }
        guard !didMigrate else { return }
        didMigrate = true

        let fileManager = FileManager.default
        let legacyScripts = legacyContainerURL
            .appendingPathComponent("Scripts", isDirectory: true)
        guard fileManager.fileExists(atPath: legacyScripts.path) else { return }

        let target = containerURL.appendingPathComponent("Scripts", isDirectory: true)
        let targetIndex = target
            .appendingPathComponent(".scriptablex", isDirectory: true)
            .appendingPathComponent("index.json")
        // A real index means the shared container is already authoritative.
        guard !fileManager.fileExists(atPath: targetIndex.path) else { return }

        try? fileManager.createDirectory(at: target, withIntermediateDirectories: true)
        copyMissing(from: legacyScripts, to: target, fileManager: fileManager)
    }

    /// Recursively copies only entries that do not exist at the destination, so
    /// a widget that created the empty shared container first cannot block the
    /// app from migrating its scripts into it.
    private static func copyMissing(
        from source: URL,
        to destination: URL,
        fileManager: FileManager
    ) {
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: source.path, isDirectory: &isDirectory) else {
            return
        }
        if isDirectory.boolValue {
            try? fileManager.createDirectory(at: destination, withIntermediateDirectories: true)
            let children = (try? fileManager.contentsOfDirectory(
                at: source,
                includingPropertiesForKeys: nil
            )) ?? []
            for child in children {
                copyMissing(
                    from: child,
                    to: destination.appendingPathComponent(child.lastPathComponent),
                    fileManager: fileManager
                )
            }
        } else if !fileManager.fileExists(atPath: destination.path) {
            try? fileManager.copyItem(at: source, to: destination)
        }
    }

    /// Sandbox visible to scripts through the `FileManager` bridge.
    public static var documentsURL: URL {
        ensure(containerURL.appendingPathComponent("Documents", isDirectory: true))
    }

    public static var widgetsURL: URL {
        ensure(containerURL.appendingPathComponent("Widgets", isDirectory: true))
    }

    public static var cacheURL: URL {
        ensure(containerURL.appendingPathComponent("Cache", isDirectory: true))
    }

    public static var defaults: UserDefaults {
        UserDefaults(suiteName: identifier) ?? .standard
    }

    private static func ensure(_ url: URL) -> URL {
        try? FileManager.default.createDirectory(
            at: url,
            withIntermediateDirectories: true
        )
        return url
    }
}
