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
    ///
    /// Only the host app migrates: the widget extension has its own empty
    /// fallback and must not mark the migration as done before the app runs.
    static func migrateLegacyContainerIfNeeded() {
        guard isSharedContainerAvailable else { return }
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        migrationLock.lock()
        defer { migrationLock.unlock() }
        guard !didMigrate else { return }
        didMigrate = true

        let fileManager = FileManager.default
        let marker = containerURL.appendingPathComponent(".scriptablex-migrated")
        guard !fileManager.fileExists(atPath: marker.path) else { return }

        let legacyScripts = legacyContainerURL
            .appendingPathComponent("Scripts", isDirectory: true)
        if fileManager.fileExists(atPath: legacyScripts.path) {
            let target = containerURL.appendingPathComponent("Scripts", isDirectory: true)
            try? fileManager.createDirectory(at: target, withIntermediateDirectories: true)

            let legacyIndex = legacyScripts
                .appendingPathComponent(".scriptablex", isDirectory: true)
                .appendingPathComponent("index.json")
            let targetMeta = target.appendingPathComponent(".scriptablex", isDirectory: true)
            let targetIndex = targetMeta.appendingPathComponent("index.json")
            // A widget may have written an empty index before the app launched.
            // Replace it with the legacy index so script IDs and metadata survive.
            if fileManager.fileExists(atPath: legacyIndex.path),
               !indexHasEntries(targetIndex) {
                try? fileManager.createDirectory(at: targetMeta, withIntermediateDirectories: true)
                try? fileManager.removeItem(at: targetIndex)
                try? fileManager.copyItem(at: legacyIndex, to: targetIndex)
            }
            copyMissing(from: legacyScripts, to: target, fileManager: fileManager)
        }

        // The marker stops a later launch from restoring scripts the user
        // deleted on purpose.
        try? Data("migrated".utf8).write(to: marker, options: .atomic)
    }

    private static func indexHasEntries(_ url: URL) -> Bool {
        guard let data = try? Data(contentsOf: url),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let entries = object["entries"] as? [String: Any] else {
            return false
        }
        return !entries.isEmpty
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
