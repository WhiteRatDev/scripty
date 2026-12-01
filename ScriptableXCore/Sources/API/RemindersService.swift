import EventKit
import Foundation

/// Reminders access exposed as `Reminders`.
final class RemindersService: AsyncBridgeService {
    private let environment: RuntimeEnvironment
    private let store = EKEventStore()

    init(environment: RuntimeEnvironment) {
        self.environment = environment
    }

    func handle(
        _ op: String,
        _ payload: [String: Any],
        completion: @escaping (Result<Any?, Error>) -> Void
    ) {
        requestAccess { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success:
                self.perform(op, payload, completion: completion)
            }
        }
    }

    private func requestAccess(completion: @escaping (Result<Void, Error>) -> Void) {
        let status = EKEventStore.authorizationStatus(for: .reminder)
        switch status {
        case .notDetermined:
            guard environment.mode.allowsInteractiveUI else {
                completion(.failure(
                    ScriptError(
                        name: "AuthorizationError",
                        message: "Reminders permission must be granted in the app before a widget can use it."
                    )
                ))
                return
            }
            store.requestAccess(to: .reminder) { granted, error in
                if let error {
                    completion(.failure(error))
                } else if granted {
                    completion(.success(()))
                } else {
                    completion(.failure(
                        ScriptError(
                            name: "AuthorizationError",
                            message: "Reminders access was denied. Enable it in Settings."
                        )
                    ))
                }
            }
        case .denied, .restricted:
            completion(.failure(
                ScriptError(
                    name: "AuthorizationError",
                    message: "Reminders access was denied. Enable it in Settings."
                )
            ))
        default:
            completion(.success(()))
        }
    }

    private func perform(
        _ op: String,
        _ payload: [String: Any],
        completion: @escaping (Result<Any?, Error>) -> Void
    ) {
        switch op {
        case "calendars":
            let values = store.calendars(for: .reminder).map { calendar -> [String: Any] in
                [
                    "id": calendar.calendarIdentifier,
                    "title": calendar.title,
                    "source": calendar.source.title,
                    "allowsModifications": calendar.allowsContentModifications,
                ]
            }
            completion(.success(values))
        case "reminders":
            let includeCompleted = payload.bool("includeCompleted") ?? false
            let calendars: [EKCalendar]? = {
                guard let names = payload["listNames"] as? [String], !names.isEmpty else {
                    return nil
                }
                return store.calendars(for: .reminder).filter { names.contains($0.title) }
            }()
            let predicate = store.predicateForReminders(in: calendars)
            store.fetchReminders(matching: predicate) { reminders in
                let values = (reminders ?? [])
                    .filter { includeCompleted || !$0.isCompleted }
                    .sorted { ($0.dueDateComponents?.date ?? .distantFuture) < ($1.dueDateComponents?.date ?? .distantFuture) }
                    .map(Self.payload)
                completion(.success(values))
            }
        case "createReminder":
            DispatchQueue.main.async {
                do {
                    completion(.success(try self.createReminder(payload)))
                } catch {
                    completion(.failure(error))
                }
            }
        case "complete":
            DispatchQueue.main.async {
                do {
                    completion(.success(try self.setCompleted(payload)))
                } catch {
                    completion(.failure(error))
                }
            }
        case "remove":
            DispatchQueue.main.async {
                do {
                    completion(.success(try self.removeReminder(payload)))
                } catch {
                    completion(.failure(error))
                }
            }
        default:
            completion(.failure(
                ScriptError(name: "BridgeError", message: "Unknown Reminders operation “\(op)”.")
            ))
        }
    }

    private func createReminder(_ payload: [String: Any]) throws -> [String: Any] {
        let title = try BridgePayload.string(payload, "title")
        let reminder = EKReminder(eventStore: store)
        reminder.title = title
        reminder.notes = payload.string("notes")
        reminder.priority = payload.int("priority") ?? 0
        if let due = ServiceSupport.date(payload["dueDate"]) {
            let components = Calendar.current.dateComponents(
                [.year, .month, .day, .hour, .minute],
                from: due
            )
            reminder.dueDateComponents = components
            reminder.addAlarm(EKAlarm(absoluteDate: due))
        }
        if let listName = payload.string("list"),
           let calendar = store.calendars(for: .reminder).first(where: { $0.title == listName }) {
            reminder.calendar = calendar
        } else if let fallback = store.defaultCalendarForNewReminders() {
            reminder.calendar = fallback
        } else {
            throw ScriptError(name: "RemindersError", message: "No writable reminders list is available.")
        }
        try store.save(reminder, commit: true)
        return Self.payload(reminder)
    }

    private func setCompleted(_ payload: [String: Any]) throws -> [String: Any] {
        let identifier = try BridgePayload.string(payload, "id")
        guard let reminder = store.calendarItem(withIdentifier: identifier) as? EKReminder else {
            throw ScriptError(name: "RemindersError", message: "The reminder could not be found.")
        }
        reminder.isCompleted = payload.bool("completed") ?? true
        try store.save(reminder, commit: true)
        return Self.payload(reminder)
    }

    private func removeReminder(_ payload: [String: Any]) throws -> Bool {
        let identifier = try BridgePayload.string(payload, "id")
        guard let reminder = store.calendarItem(withIdentifier: identifier) as? EKReminder else {
            return false
        }
        try store.remove(reminder, commit: true)
        return true
    }

    private static func payload(_ reminder: EKReminder) -> [String: Any] {
        var result: [String: Any] = [
            "id": reminder.calendarItemIdentifier,
            "title": reminder.title ?? "",
            "notes": reminder.notes ?? "",
            "isCompleted": reminder.isCompleted,
            "priority": reminder.priority,
            "list": reminder.calendar?.title ?? "",
            "listID": reminder.calendar?.calendarIdentifier ?? "",
        ]
        if let components = reminder.dueDateComponents,
           let date = Calendar.current.date(from: components) {
            result["dueDate"] = ServiceSupport.iso(date)
        }
        if let completed = reminder.completionDate {
            result["completionDate"] = ServiceSupport.iso(completed)
        }
        return result
    }
}
