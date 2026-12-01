import Foundation

/// Static application metadata shared by the app, diagnostics and deep links.
public enum AppInfo {
    public static let urlScheme = "scriptablex"

    public static var bundleIdentifier: String {
        Bundle.main.bundleIdentifier ?? "com.scriptablex.app"
    }

    public static var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
    }

    public static var build: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0"
    }

    public static var versionDescription: String {
        "\(version) (\(build))"
    }
}
