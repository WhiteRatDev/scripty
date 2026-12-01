import Foundation
import UIKit

/// Small helpers shared by the native bridge services.
enum ServiceSupport {
    static func main<T>(_ work: () -> T) -> T {
        if Thread.isMainThread {
            return work()
        }
        return DispatchQueue.main.sync(execute: work)
    }

    static func requireAuthorized(_ environment: RuntimeEnvironment, action: String) throws {
        guard environment.mode.allowsPromptingServices || environment.mode == .widget else {
            throw ScriptError(
                name: "UnsupportedInWidgetError",
                message: "\(action) is not available inside a widget."
            )
        }
    }

    static func base64(_ data: Data) -> String {
        data.base64EncodedString()
    }

    static func data(fromBase64 value: String) throws -> Data {
        let cleaned = value
            .replacingOccurrences(of: "\n", with: "")
            .replacingOccurrences(of: "\r", with: "")
        guard let data = Data(base64Encoded: cleaned) else {
            throw ScriptError(name: "DataError", message: "The Base64 payload is invalid.")
        }
        return data
    }

    static func image(fromBase64 value: String) -> UIImage? {
        guard let data = try? data(fromBase64: value) else {
            return nil
        }
        return UIImage(data: data)
    }

    static func iso(_ date: Date) -> String {
        ISO8601.string(from: date)
    }

    static func date(_ value: Any?) -> Date? {
        guard let string = value as? String else {
            if let number = value as? Double {
                return Date(timeIntervalSince1970: number)
            }
            return nil
        }
        return ISO8601.date(from: string)
    }

    static func present(
        _ controller: UIViewController,
        from presenter: UIViewController?
    ) {
        let host = presenter ?? UIApplication.sx_topViewController()
        guard let host else { return }
        if host.presentedViewController != nil {
            host.dismiss(animated: false)
        }
        host.present(controller, animated: true)
    }
}

enum ISO8601 {
    static let fractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    static let plain: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    static func string(from date: Date) -> String {
        fractional.string(from: date)
    }

    static func date(from string: String) -> Date? {
        fractional.date(from: string) ?? plain.date(from: string)
    }
}

extension RuntimeMode {
    /// Widget scripts may use read-only, non-interactive services.
    var allowsInteractiveUI: Bool {
        switch self {
        case .app, .shortcut, .preview: return true
        case .widget: return false
        }
    }
}

extension Dictionary where Key == String, Value == Any {
    func string(_ key: String) -> String? {
        self[key] as? String
    }

    func bool(_ key: String) -> Bool? {
        if let value = self[key] as? Bool { return value }
        if let number = self[key] as? NSNumber { return number.boolValue }
        return nil
    }

    func double(_ key: String) -> Double? {
        if let value = self[key] as? Double { return value }
        if let number = self[key] as? NSNumber { return number.doubleValue }
        return nil
    }

    func int(_ key: String) -> Int? {
        if let value = self[key] as? Int { return value }
        if let number = self[key] as? NSNumber { return number.intValue }
        return nil
    }

    func dictionary(_ key: String) -> [String: Any]? {
        self[key] as? [String: Any]
    }

    func stringArray(_ key: String) -> [String] {
        (self[key] as? [Any])?.compactMap { $0 as? String } ?? []
    }
}
