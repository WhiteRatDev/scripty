import Foundation
import UIKit

public enum RuntimeMode: String, Sendable {
    case app
    case widget
    case shortcut
    case preview

    public var allowsUI: Bool {
        switch self {
        case .app, .shortcut: return true
        case .widget, .preview: return false
        }
    }

    public var allowsPromptingServices: Bool {
        allowsUI
    }
}

public final class CancellationToken: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    public init() {}

    public var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    public func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }
}

public final class RuntimeEnvironment {
    public let runID: UUID
    public let script: Script
    public let mode: RuntimeMode
    public let settings: AppSettings
    public let arguments: ScriptArguments
    public let startedAt: Date
    public let cancellation = CancellationToken()
    public weak var presenter: UIViewController?

    public var onLog: ((LogLevel, String) -> Void)?
    public var widgetSpec: WidgetSpec?
    public var shortcutOutput: String?

    /// The JavaScript to execute. Kept on the environment so callers can build
    /// a runtime for a script that is not stored on disk (widget previews,
    /// Shortcuts input, tests).
    public var userSource: String?
    public var preludeOverride: String?

    public init(
        runID: UUID = UUID(),
        script: Script,
        mode: RuntimeMode,
        settings: AppSettings,
        arguments: ScriptArguments = .empty,
        startedAt: Date = Date()
    ) {
        self.runID = runID
        self.script = script
        self.mode = mode
        self.settings = settings
        self.arguments = arguments
        self.startedAt = startedAt
    }

    public var isCancelled: Bool {
        cancellation.isCancelled
    }
}

public enum BridgeErrorPayload {
    public static func payload(for error: Error) -> [String: Any] {
        if let scriptError = error as? ScriptError {
            var result: [String: Any] = [
                "name": scriptError.name,
                "message": scriptError.message,
            ]
            if let stack = scriptError.stack {
                result["stack"] = stack
            }
            if let line = scriptError.line {
                result["line"] = line
            }
            if let column = scriptError.column {
                result["column"] = column
            }
            return result
        }
        let nsError = error as NSError
        return [
            "name": nsError.domain.isEmpty ? "NativeError" : nsError.domain,
            "message": nsError.localizedDescription,
        ]
    }

    public static func envelope(value: Any?) -> String {
        let object: [String: Any] = [
            "ok": true,
            "value": value ?? NSNull(),
        ]
        return encode(object)
    }

    public static func envelope(error: Error) -> String {
        let object: [String: Any] = [
            "ok": false,
            "error": payload(for: error),
        ]
        return encode(object)
    }

    public static func failure(_ name: String, _ message: String) -> ScriptError {
        ScriptError(name: name, message: message)
    }

    private static func encode(_ object: [String: Any]) -> String {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object),
              let string = String(data: data, encoding: .utf8) else {
            return "{\"ok\":false,\"error\":{\"name\":\"BridgeError\",\"message\":\"The native bridge produced a non-JSON value.\"}}"
        }
        return string
    }
}

public enum BridgePayload {
    public static func dictionary(from json: String) -> [String: Any] {
        guard let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              let dictionary = object as? [String: Any] else {
            return [:]
        }
        return dictionary
    }

    public static func string(_ payload: [String: Any], _ key: String) throws -> String {
        guard let value = payload[key] as? String else {
            throw ScriptError(name: "TypeError", message: "Missing string parameter “\(key)”.")
        }
        return value
    }

    public static func double(_ payload: [String: Any], _ key: String) -> Double? {
        if let value = payload[key] as? Double { return value }
        if let value = payload[key] as? Int { return Double(value) }
        if let value = payload[key] as? NSNumber { return value.doubleValue }
        return nil
    }

    public static func int(_ payload: [String: Any], _ key: String) -> Int? {
        if let value = payload[key] as? Int { return value }
        if let value = payload[key] as? Double { return Int(value) }
        if let value = payload[key] as? NSNumber { return value.intValue }
        return nil
    }

    public static func bool(_ payload: [String: Any], _ key: String) -> Bool? {
        payload[key] as? Bool
    }
}

/// Keeps a weak reference usable inside Objective-C blocks without creating
/// a retain cycle between the context and its native functions.
public final class WeakBox<T: AnyObject> {
    public weak var value: T?

    public init(_ value: T?) {
        self.value = value
    }
}

public extension UIApplication {
    static func sx_topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
        let window = scenes
            .flatMap { $0.windows }
            .first { $0.isKeyWindow }
        guard var controller = window?.rootViewController else {
            return nil
        }
        while let presented = controller.presentedViewController,
              !(presented is UIAlertController) {
            controller = presented
        }
        if let navigation = controller as? UINavigationController {
            return navigation.visibleViewController ?? navigation
        }
        if let tab = controller as? UITabBarController {
            return tab.selectedViewController ?? tab
        }
        return controller
    }
}
