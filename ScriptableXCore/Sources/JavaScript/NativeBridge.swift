import Foundation
import JavaScriptCore
import UIKit
import WidgetKit

protocol SyncBridgeService: AnyObject {
    func handle(_ op: String, _ payload: [String: Any]) throws -> Any?
}

protocol AsyncBridgeService: AnyObject {
    func handle(
        _ op: String,
        _ payload: [String: Any],
        completion: @escaping (Result<Any?, Error>) -> Void
    )
}

/// Exposes native capabilities to JavaScript. Every value crossing the bridge
/// is JSON so the boundary stays explicit and testable.
final class NativeBridge {
    private struct PendingCallbacks {
        var resolve: JSValue?
        var reject: JSValue?
    }

    private let environment: RuntimeEnvironment
    private let queue: DispatchQueue
    private let context: JSContext

    private let fileService: FileService
    private let deviceService: DeviceService
    private let keychainService: KeychainService
    private let pasteboardService: PasteboardService
    private let requestService: RequestService
    private let notificationService: NotificationService
    private let locationService: LocationService
    private let calendarService: CalendarService
    private let remindersService: RemindersService
    private let photosService: PhotosService
    private let widgetService: WidgetService

    private var syncServices: [String: SyncBridgeService] = [:]
    private var asyncServices: [String: AsyncBridgeService] = [:]
    private var pending: [UUID: PendingCallbacks] = [:]

    var onComplete: (() -> Void)?

    init(environment: RuntimeEnvironment, queue: DispatchQueue, context: JSContext) {
        self.environment = environment
        self.queue = queue
        self.context = context

        fileService = FileService(environment: environment)
        deviceService = DeviceService(environment: environment)
        keychainService = KeychainService(environment: environment)
        pasteboardService = PasteboardService(environment: environment)
        requestService = RequestService(environment: environment)
        notificationService = NotificationService(environment: environment)
        locationService = LocationService(environment: environment)
        calendarService = CalendarService(environment: environment)
        remindersService = RemindersService(environment: environment)
        photosService = PhotosService(environment: environment)
        widgetService = WidgetService(environment: environment)

        syncServices = [
            "fm": fileService,
            "device": deviceService,
            "keychain": keychainService,
            "pasteboard": pasteboardService,
            "widget": widgetService,
        ]
        asyncServices = [
            "request": requestService,
            "notification": notificationService,
            "location": locationService,
            "calendar": calendarService,
            "reminders": remindersService,
            "photos": photosService,
        ]
    }

    func install() {
        guard let native = context.objectForKeyedSubscript("__native"),
              native.isObject else {
            return
        }

        let sync: @convention(block) (String, String) -> String = { [weak self] method, payload in
            guard let self else {
                return BridgeErrorPayload.envelope(
                    error: ScriptError(name: "RuntimeError", message: "The script runtime is no longer available.")
                )
            }
            return self.handleSync(method: method, payload: payload)
        }

        let jsContext = context
        let async: @convention(block) (String, String) -> JSValue = { [weak self] method, payload in
            guard let self else {
                return JSValue(undefinedIn: jsContext)
            }
            return self.handleAsync(method: method, payload: payload)
        }

        let log: @convention(block) (String, String) -> Void = { [weak self] level, message in
            self?.handleLog(level: level, message: message)
        }

        let setWidget: @convention(block) (String) -> Void = { [weak self] json in
            self?.handleSetWidget(json: json)
        }

        let complete: @convention(block) () -> Void = { [weak self] in
            self?.onComplete?()
        }

        let setOutput: @convention(block) (String) -> Void = { [weak self] output in
            self?.environment.shortcutOutput = output
        }

        native.setObject(sync, forKeyedSubscript: "sync")
        native.setObject(async, forKeyedSubscript: "async")
        native.setObject(log, forKeyedSubscript: "log")
        native.setObject(setWidget, forKeyedSubscript: "setWidget")
        native.setObject(complete, forKeyedSubscript: "complete")
        native.setObject(setOutput, forKeyedSubscript: "setShortcutOutput")
    }

    func cancelPending(reason: String) {
        queue.async { [weak self] in
            guard let self else { return }
            let envelope = BridgeErrorPayload.envelope(
                error: ScriptError(name: "CancelledError", message: reason)
            )
            let callbacks = self.pending
            self.pending.removeAll()
            for (_, callback) in callbacks {
                callback.resolve?.call(withArguments: [envelope])
            }
        }
    }

    // MARK: - Sync dispatch

    private func handleSync(method: String, payload: String) -> String {
        if environment.isCancelled {
            return BridgeErrorPayload.envelope(
                error: ScriptError(name: "CancelledError", message: "The script was stopped.")
            )
        }
        let dictionary = BridgePayload.dictionary(from: payload)
        do {
            let value: Any?
            switch method {
            case "fm", "device", "keychain", "pasteboard", "widget":
                guard let service = syncServices[method] else {
                    throw ScriptError(name: "BridgeError", message: "Unknown native method “\(method)”.")
                }
                let op = try BridgePayload.string(dictionary, "op")
                value = try service.handle(op, dictionary)
            case "args":
                value = argumentsPayload()
            case "settings":
                value = settingsPayload()
            case "runtime":
                environment.shortcutOutput = environment.shortcutOutput
                value = [
                    "mode": environment.mode.rawValue,
                    "runID": environment.runID.uuidString,
                ]
            default:
                throw ScriptError(name: "BridgeError", message: "Unknown native method “\(method)”.")
            }
            return BridgeErrorPayload.envelope(value: value)
        } catch {
            return BridgeErrorPayload.envelope(error: error)
        }
    }

    // MARK: - Async dispatch

    private func handleAsync(method: String, payload: String) -> JSValue {
        var resolveValue: JSValue?
        var rejectValue: JSValue?
        guard let promise = JSValue(newPromiseIn: context, fromExecutor: { resolve, reject in
            resolveValue = resolve
            rejectValue = reject
        }) else {
            return JSValue(undefinedIn: context)
        }

        if environment.isCancelled {
            resolveValue?.call(withArguments: [
                BridgeErrorPayload.envelope(
                    error: ScriptError(name: "CancelledError", message: "The script was stopped.")
                ),
            ])
            return promise
        }

        guard let service = asyncServices[method] else {
            resolveValue?.call(withArguments: [
                BridgeErrorPayload.envelope(
                    error: ScriptError(name: "BridgeError", message: "Unknown native method “\(method)”.")
                ),
            ])
            return promise
        }

        let dictionary = BridgePayload.dictionary(from: payload)
        let op = (dictionary["op"] as? String) ?? "default"
        let id = UUID()
        pending[id] = PendingCallbacks(resolve: resolveValue, reject: rejectValue)

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            service.handle(op, dictionary) { result in
                self.queue.async {
                    guard self.pending.removeValue(forKey: id) != nil else {
                        return
                    }
                    switch result {
                    case .success(let value):
                        resolveValue?.call(withArguments: [
                            BridgeErrorPayload.envelope(value: value),
                        ])
                    case .failure(let error):
                        resolveValue?.call(withArguments: [
                            BridgeErrorPayload.envelope(error: error),
                        ])
                    }
                }
            }
        }
        return promise
    }

    // MARK: - Script callbacks

    private func handleLog(level: String, message: String) {
        let logLevel = LogLevel(rawValue: level) ?? .log
        let trimmed = message.count > 20_000
            ? String(message.prefix(20_000)) + "…"
            : message
        environment.onLog?(logLevel, trimmed)
    }

    private func handleSetWidget(json: String) {
        do {
            var spec = try WidgetSpecCodec.decode(json)
            spec.updatedAt = Date()
            environment.widgetSpec = spec
            if environment.mode == .app || environment.mode == .shortcut {
                WidgetCenter.shared.reloadAllTimelines()
            }
        } catch {
            environment.widgetSpec = .failure(
                scriptName: environment.script.name,
                message: "Invalid widget: \(error.localizedDescription)"
            )
        }
    }

    private func argumentsPayload() -> [String: Any] {
        [
            "queryParameters": environment.arguments.queryParameters,
            "text": (environment.arguments.text as Any?) ?? NSNull(),
            "shortcutName": (environment.arguments.shortcutName as Any?) ?? NSNull(),
            "mode": environment.mode.rawValue,
        ]
    }

    private func settingsPayload() -> [String: Any] {
        [
            "allowNetwork": environment.settings.allowNetwork,
            "requestTimeout": environment.settings.requestTimeout,
            "scriptTimeLimit": environment.settings.scriptTimeLimit,
            "widgetTimeLimit": environment.settings.widgetTimeLimit,
        ]
    }
}
