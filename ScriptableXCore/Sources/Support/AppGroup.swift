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
        ensure(containerURL.appendingPathComponent("Scripts", isDirectory: true))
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

public enum AppInfo {
    public static let bundleIdentifier = "com.scriptablex.app"
    public static let urlScheme = "scriptablex"
    public static let displayName = "Scriptable X"

    public static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            ?? "0.1.0"
    }

    public static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
    }

    public static var versionDescription: String {
        "\(version) (\(build))"
    }
}
