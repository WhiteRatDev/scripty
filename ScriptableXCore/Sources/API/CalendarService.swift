import EventKit
import Foundation

/// Calendar access exposed as `Calendar`.
final class CalendarService: AsyncBridgeService {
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
        let status = EKEventStore.authorizationStatus(for: .event)
        switch status {
        case .notDetermined:
            guard environment.mode.allowsInteractiveUI else {
                completion(.failure(
                    ScriptError(
                        name: "AuthorizationError",
                        message: "Calendar permission must be granted in the app before a widget can use it."
                    )
                ))
                return
            }
            store.requestAccess(to: .event) { granted, error in
                if let error {
                    completion(.failure(error))
                } else if granted {
                    completion(.success(()))
                } else {
                    completion(.failure(
                        ScriptError(
                            name: "AuthorizationError",
                            message: "Calendar access was denied. Enable it in Settings."
                        )
                    ))
                }
            }
        case .denied, .restricted:
            completion(.failure(
                ScriptError(
                    name: "AuthorizationError",
                    message: "Calendar access was denied. Enable it in Settings."
                )
            ))
        default:
            // .authorized on iOS 16 and .fullAccess on iOS 17+.
            completion(.success(()))
        }
    }

    private func perform(
        _ op: String,
        _ payload: [String: Any],
        completion: @escaping (Result<Any?, Error>) -> Void
    ) {
        DispatchQueue.main.async {
            do {
                switch op {
                case "calendars":
                    completion(.success(self.calendarsPayload()))
                case "events":
                    completion(.success(try self.eventsPayload(payload)))
                case "createEvent":
                    completion(.success(try self.createEvent(payload)))
                case "removeEvent":
                    completion(.success(try self.removeEvent(payload)))
                case "defaultCalendar":
                    completion(.success(self.defaultCalendarPayload()))
                default:
                    completion(.failure(
                        ScriptError(name: "BridgeError", message: "Unknown Calendar operation “\(op)”.")
                    ))
                }
            } catch {
                completion(.failure(error))
            }
        }
    }

    private func calendarsPayload() -> [[String: Any]] {
        store.calendars(for: .event).map { calendar in
            [
                "id": calendar.calendarIdentifier,
                "title": calendar.title,
                "source": calendar.source.title,
                "allowsModifications": calendar.allowsContentModifications,
                "color": calendar.cgColor.components?.map { Double($0) } ?? [],
                "isImmutable": calendar.isImmutable,
            ]
        }
    }

    private func defaultCalendarPayload() -> Any {
        guard let calendar = store.defaultCalendarForNewEvents else {
            return NSNull()
        }
        return [
            "id": calendar.calendarIdentifier,
            "title": calendar.title,
        ]
    }

    private func eventsPayload(_ payload: [String: Any]) throws -> [[String: Any]] {
        let start = ServiceSupport.date(payload["startDate"])
            ?? Date()
        let end = ServiceSupport.date(payload["endDate"])
            ?? start.addingTimeInterval(
                (payload.double("days") ?? 7) * 86_400
            )
        var calendars: [EKCalendar]?
        if let names = payload["calendarNames"] as? [String], !names.isEmpty {
            calendars = store.calendars(for: .event).filter { names.contains($0.title) }
        }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: calendars)
        return store.events(matching: predicate)
            .sorted { $0.startDate < $1.startDate }
            .map(eventPayload)
    }

    private func createEvent(_ payload: [String: Any]) throws -> [String: Any] {
        let title = try BridgePayload.string(payload, "title")
        guard let start = ServiceSupport.date(payload["startDate"]) else {
            throw ScriptError(name: "TypeError", message: "Missing or invalid “startDate”.")
        }
        let allDay = payload.bool("allDay") ?? false
        let end = ServiceSupport.date(payload["endDate"])
            ?? start.addingTimeInterval(allDay ? 86_400 : 3_600)

        let event = EKEvent(eventStore: store)
        event.title = title
        event.startDate = start
        event.endDate = end
        event.isAllDay = allDay
        event.location = payload.string("location")
        event.notes = payload.string("notes")
        event.url = (payload.string("url")).flatMap(URL.init(string:))
        if let calendarName = payload.string("calendar"),
           let calendar = store.calendars(for: .event).first(where: { $0.title == calendarName }) {
            event.calendar = calendar
        } else if let defaultCalendar = store.defaultCalendarForNewEvents {
            event.calendar = defaultCalendar
        } else {
            throw ScriptError(name: "CalendarError", message: "No writable calendar is available.")
        }
        if let alarms = payload["alarms"] as? [Double] {
            for minutes in alarms {
                event.addAlarm(EKAlarm(relativeOffset: -minutes * 60))
            }
        }
        try store.save(event, span: .thisEvent, commit: true)
        return eventPayload(event)
    }

    private func removeEvent(_ payload: [String: Any]) throws -> Bool {
        let identifier = try BridgePayload.string(payload, "id")
        guard let event = store.event(withIdentifier: identifier) else {
            return false
        }
        try store.remove(event, span: .thisEvent, commit: true)
        return true
    }

    private func eventPayload(_ event: EKEvent) -> [String: Any] {
        [
            "id": event.eventIdentifier ?? "",
            "title": event.title ?? "",
            "startDate": ServiceSupport.iso(event.startDate),
            "endDate": ServiceSupport.iso(event.endDate),
            "isAllDay": event.isAllDay,
            "location": event.location ?? "",
            "notes": event.notes ?? "",
            "calendar": event.calendar?.title ?? "",
            "calendarID": event.calendar?.calendarIdentifier ?? "",
            "hasAlarms": event.hasAlarms,
            "url": event.url?.absoluteString ?? "",
            "isDetached": event.isDetached,
        ]
    }
}
