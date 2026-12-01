import Foundation
import UIKit

/// Read-only device information. Values that would identify the user are
/// intentionally limited to what iOS exposes without extra entitlements.
final class DeviceService: SyncBridgeService {
    private let environment: RuntimeEnvironment

    init(environment: RuntimeEnvironment) {
        self.environment = environment
        _ = ServiceSupport.main {
            UIDevice.current.isBatteryMonitoringEnabled = true
        }
    }

    func handle(_ op: String, _ payload: [String: Any]) throws -> Any? {
        switch op {
        case "batteryLevel":
            let level = ServiceSupport.main { UIDevice.current.batteryLevel }
            return level < 0 ? NSNull() : Double(level)
        case "batteryState":
            return batteryState()
        case "isCharging":
            return ServiceSupport.main { UIDevice.current.batteryState == .charging }
        case "isFullyCharged":
            return ServiceSupport.main { UIDevice.current.batteryState == .full }
        case "name":
            return ServiceSupport.main { UIDevice.current.name }
        case "systemName":
            return ServiceSupport.main { UIDevice.current.systemName }
        case "systemVersion":
            return ServiceSupport.main { UIDevice.current.systemVersion }
        case "model":
            return ServiceSupport.main { UIDevice.current.model }
        case "localizedModel":
            return ServiceSupport.main { UIDevice.current.localizedModel }
        case "identifier":
            return ServiceSupport.main {
                UIDevice.current.identifierForVendor?.uuidString ?? "unknown"
            }
        case "screen":
            return ServiceSupport.main { screenInfo() }
        case "brightness":
            return ServiceSupport.main { Double(UIScreen.main.brightness) }
        case "isDarkMode":
            return ServiceSupport.main { isDark() }
        case "language":
            return Locale.preferredLanguages.first ?? "en"
        case "locale":
            return Locale.current.identifier
        case "region":
            return Locale.current.region?.identifier ?? ""
        case "timeZone":
            return TimeZone.current.identifier
        case "is24Hour":
            let format = DateFormatter.dateFormat(
                fromTemplate: "j",
                options: 0,
                locale: Locale.current
            )
            return format?.contains("a") == false
        case "deviceInfo":
            return deviceInfo()
        default:
            throw ScriptError(name: "BridgeError", message: "Unknown Device operation “\(op)”.")
        }
    }

    private func batteryState() -> String {
        ServiceSupport.main {
            switch UIDevice.current.batteryState {
            case .charging: return "charging"
            case .full: return "full"
            case .unplugged: return "unplugged"
            default: return "unknown"
            }
        }
    }

    private func screenInfo() -> [String: Any] {
        let bounds = UIScreen.main.bounds
        return [
            "width": Double(bounds.width),
            "height": Double(bounds.height),
            "scale": Double(UIScreen.main.scale),
            "nativeWidth": Double(UIScreen.main.nativeBounds.width),
            "nativeHeight": Double(UIScreen.main.nativeBounds.height),
        ]
    }

    private func isDark() -> Bool {
        if environment.mode == .widget {
            return UITraitCollection.current.userInterfaceStyle == .dark
        }
        let traits = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow }?
            .traitCollection ?? UITraitCollection.current
        return traits.userInterfaceStyle == .dark
    }

    private func deviceInfo() -> [String: Any] {
        ServiceSupport.main {
            [
                "name": UIDevice.current.name,
                "systemName": UIDevice.current.systemName,
                "systemVersion": UIDevice.current.systemVersion,
                "model": UIDevice.current.model,
                "batteryLevel": UIDevice.current.batteryLevel,
                "batteryState": batteryState(),
                "isDarkMode": isDark(),
                "screen": screenInfo(),
                "language": Locale.preferredLanguages.first ?? "en",
                "locale": Locale.current.identifier,
                "timeZone": TimeZone.current.identifier,
            ]
        }
    }
}
