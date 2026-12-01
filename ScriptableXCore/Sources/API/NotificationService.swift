import Foundation
import UserNotifications

/// Local notifications exposed as `Notification`.
final class NotificationService: AsyncBridgeService {
    private let environment: RuntimeEnvironment
    private let center = UNUserNotificationCenter.current()

    init(environment: RuntimeEnvironment) {
        self.environment = environment
    }

    func handle(
        _ op: String,
        _ payload: [String: Any],
        completion: @escaping (Result<Any?, Error>) -> Void
    ) {
        switch op {
        case "authorizationStatus":
            center.getNotificationSettings { settings in
                completion(.success(Self.statusString(settings.authorizationStatus)))
            }
        case "requestAuthorization":
            center.requestAuthorization(options: [.alert, .badge, .sound]) { granted, error in
                if let error {
                    completion(.failure(error))
                } else {
                    completion(.success(granted))
                }
            }
        case "schedule":
            schedule(payload: payload, completion: completion)
        case "cancel":
            let id = payload.string("id") ?? ""
            center.removePendingNotificationRequests(withIdentifiers: [id])
            center.removeDeliveredNotifications(withIdentifiers: [id])
            completion(.success(true))
        case "cancelAll":
            center.removeAllPendingNotificationRequests()
            center.removeAllDeliveredNotifications()
            completion(.success(true))
        case "pending":
            center.getPendingNotificationRequests { requests in
                let values = requests.map { request -> [String: Any] in
                    [
                        "id": request.identifier,
                        "title": request.content.title,
                        "body": request.content.body,
                        "userInfo": request.content.userInfo,
                    ]
                }
                completion(.success(values))
            }
        default:
            completion(.failure(
                ScriptError(name: "BridgeError", message: "Unknown Notification operation “\(op)”.")
            ))
        }
    }

    private func schedule(
        payload: [String: Any],
        completion: @escaping (Result<Any?, Error>) -> Void
    ) {
        let content = UNMutableNotificationContent()
        content.title = payload.string("title") ?? ""
        content.body = payload.string("body") ?? ""
        if let subtitle = payload.string("subtitle") {
            content.subtitle = subtitle
        }
        if let badge = payload.int("badge") {
            content.badge = NSNumber(value: badge)
        }
        if let sound = payload.string("sound"), sound != "none" {
            content.sound = UNNotificationSound(named: UNNotificationSoundName(sound))
        } else if payload.bool("silent") != true {
            content.sound = .default
        }
        if let url = payload.string("url") {
            content.userInfo["url"] = url
        }
        if let data = payload.dictionary("userInfo") {
            for (key, value) in data {
                content.userInfo[key] = value
            }
        }

        let requested = payload.double("seconds") ?? 1
        let repeats = payload.bool("repeats") ?? false
        // UNTimeIntervalNotificationTrigger rejects repeating intervals below
        // 60 seconds, so clamp instead of letting UIKit drop the request.
        let seconds = repeats ? max(60, requested) : max(0.1, requested)
        let trigger = UNTimeIntervalNotificationTrigger(
            timeInterval: seconds,
            repeats: repeats
        )
        let id = payload.string("id") ?? UUID().uuidString
        let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)

        center.requestAuthorization(options: [.alert, .badge, .sound]) { granted, error in
            if let error {
                completion(.failure(error))
                return
            }
            guard granted else {
                completion(.failure(
                    ScriptError(
                        name: "AuthorizationError",
                        message: "Notifications are not allowed. Enable them in Settings."
                    )
                ))
                return
            }
            self.center.add(request) { error in
                if let error {
                    completion(.failure(error))
                } else {
                    completion(.success(["id": id]))
                }
            }
        }
    }

    private static func statusString(_ status: UNAuthorizationStatus) -> String {
        switch status {
        case .authorized: return "authorized"
        case .denied: return "denied"
        case .provisional: return "provisional"
        case .ephemeral: return "ephemeral"
        default: return "notDetermined"
        }
    }
}
