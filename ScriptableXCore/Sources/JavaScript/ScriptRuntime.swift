import Foundation
import JavaScriptCore

/// Runs a single script in an isolated JavaScriptCore virtual machine.
///
/// All JavaScriptCore access happens on a dedicated serial queue. The runtime
/// is single use: create a new one for every execution.
public final class ScriptRuntime {
    public let environment: RuntimeEnvironment

    private let completion: (RunResult) -> Void
    private let queue: DispatchQueue
    private let timeoutQueue = DispatchQueue(label: "com.scriptablex.runtime.timeout")
    private let finishLock = NSLock()
    private var hasFinished = false

    private var machine: JSVirtualMachine?
    private var context: JSContext?
    private var bridge: NativeBridge?
    private var timeoutTimer: DispatchSourceTimer?

    /// Runtimes are single use, but the promise may stay pending after the
    /// dispatch block returns. Keep a strong reference until completion.
    private static let registryLock = NSLock()
    private static var registry: [UUID: ScriptRuntime] = [:]

    /// The generated wrapper adds one line above the user's source.
    private let lineOffset = 1

    public init(environment: RuntimeEnvironment, completion: @escaping (RunResult) -> Void) {
        self.environment = environment
        self.completion = completion
        queue = DispatchQueue(
            label: "com.scriptablex.runtime.\(environment.runID.uuidString)",
            qos: .userInitiated
        )
    }

    deinit {
        timeoutTimer?.cancel()
        ScriptRuntime.registryLock.lock()
        ScriptRuntime.registry.removeValue(forKey: environment.runID)
        ScriptRuntime.registryLock.unlock()
    }

    public func start() {
        ScriptRuntime.registryLock.lock()
        ScriptRuntime.registry[environment.runID] = self
        ScriptRuntime.registryLock.unlock()
        scheduleTimeout()
        queue.async { [weak self] in
            self?.execute()
        }
    }

    public func cancel(reason: RunOutcome = .stopped) {
        environment.cancellation.cancel()
        bridge?.cancelPending(reason: "The script was stopped.")
        finish(reason, reason == .stopped ? nil : ScriptError(
            name: "StoppedError",
            message: "The script was stopped."
        ))
    }

    // MARK: - Execution

    private func execute() {
        guard let prelude = loadPrelude() else {
            finish(
                .failure,
                ScriptError(
                    name: "RuntimeError",
                    message: "prelude.js is missing from the application bundle."
                )
            )
            return
        }

        let machine = JSVirtualMachine()
        guard let context = JSContext(virtualMachine: machine) else {
            finish(
                .failure,
                ScriptError(name: "RuntimeError", message: "Unable to create a JavaScript context.")
            )
            return
        }
        self.machine = machine
        self.context = context
        context.name = environment.script.name

        let metadata: [String: Any] = [
            "id": environment.script.id.uuidString,
            "name": environment.script.name,
            "mode": environment.mode.rawValue,
            "args": [
                "queryParameters": environment.arguments.queryParameters,
                "text": (environment.arguments.text as Any?) ?? NSNull(),
                "shortcutName": (environment.arguments.shortcutName as Any?) ?? NSNull(),
            ] as [String: Any],
        ]
        if let data = try? JSONSerialization.data(withJSONObject: metadata),
           let json = String(data: data, encoding: .utf8) {
            context.setObject(json, forKeyedSubscript: "__sxScriptJSON" as NSString)
        }

        // The bridge target object must exist before the prelude captures it.
        _ = context.evaluateScript(
            "globalThis.__native = globalThis.__native || {};",
            withSourceURL: URL(string: "scriptablex://bootstrap.js")
        )
        let bridge = NativeBridge(environment: environment, queue: queue, context: context)
        self.bridge = bridge
        bridge.onComplete = { [weak self] in
            self?.finish(.success, nil)
        }
        bridge.install()

        _ = context.evaluateScript(
            prelude,
            withSourceURL: URL(string: "scriptablex://prelude.js")
        )
        if let exception = context.exception {
            finish(.failure, scriptError(from: exception))
            return
        }
        context.exception = nil

        if let override = environment.preludeOverride, !override.isEmpty {
            _ = context.evaluateScript(
                override,
                withSourceURL: URL(string: "scriptablex://prelude-override.js")
            )
            if let exception = context.exception {
                finish(.failure, scriptError(from: exception))
                return
            }
            context.exception = nil
        }
        evaluateUserCode(context)
    }

    private func evaluateUserCode(_ context: JSContext) {
        let code = environment.userSource ?? ""
        let wrapped = "async function __sxMain() {\n\(code)\n}\n__sxMain();"
        let encodedName = environment.script.name
            .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "script"
        let value = context.evaluateScript(
            wrapped,
            withSourceURL: URL(string: "scriptablex://scripts/\(encodedName)")
        )
        if let exception = context.exception {
            finish(.failure, scriptError(from: exception))
            return
        }
        context.exception = nil

        guard let promise = value, promise.isObject else {
            finish(.success, nil)
            return
        }

        let resolveBlock: @convention(block) (JSValue) -> Void = { [weak self] _ in
            self?.finish(.success, nil)
        }
        let rejectBlock: @convention(block) (JSValue) -> Void = { [weak self] value in
            guard let self else { return }
            self.finish(.failure, self.scriptError(from: value))
        }
        guard let resolve = JSValue(object: resolveBlock, in: context),
              let reject = JSValue(object: rejectBlock, in: context) else {
            finish(
                .failure,
                ScriptError(name: "RuntimeError", message: "Unable to attach completions to the script promise.")
            )
            return
        }
        promise.invokeMethod("then", withArguments: [resolve, reject])
    }

    // MARK: - Timeout

    private func scheduleTimeout() {
        let limit = environment.mode == .widget
            ? environment.settings.widgetTimeLimit
            : environment.settings.scriptTimeLimit
        guard limit > 0 else {
            return
        }
        let timer = DispatchSource.makeTimerSource(queue: timeoutQueue)
        timer.schedule(deadline: .now() + limit)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            self.environment.cancellation.cancel()
            self.bridge?.cancelPending(
                reason: "The script exceeded its time limit."
            )
            self.finish(
                .timedOut,
                ScriptError(
                    name: "TimeoutError",
                    message: "The script exceeded the \(Int(limit)) second limit."
                )
            )
        }
        timeoutTimer = timer
        timer.resume()
    }

    // MARK: - Completion

    private func finish(_ outcome: RunOutcome, _ error: ScriptError?) {
        finishLock.lock()
        if hasFinished {
            finishLock.unlock()
            return
        }
        hasFinished = true
        finishLock.unlock()

        ScriptRuntime.registryLock.lock()
        ScriptRuntime.registry.removeValue(forKey: environment.runID)
        ScriptRuntime.registryLock.unlock()

        timeoutTimer?.cancel()
        timeoutTimer = nil

        let result = RunResult(
            runID: environment.runID,
            scriptID: environment.script.id,
            scriptName: environment.script.name,
            startedAt: environment.startedAt,
            finishedAt: Date(),
            outcome: outcome,
            error: error,
            widgetSpec: environment.widgetSpec,
            output: environment.shortcutOutput
        )
        let completion = self.completion
        DispatchQueue.main.async {
            completion(result)
        }
    }

    // MARK: - Helpers

    private func loadPrelude() -> String? {
        let bundles = [Bundle(for: ScriptRuntime.self), Bundle.main]
        for bundle in bundles {
            if let url = bundle.url(forResource: "prelude", withExtension: "js"),
               let contents = try? String(contentsOf: url, encoding: .utf8) {
                return contents
            }
        }
        return nil
    }

    private func scriptError(from value: JSValue) -> ScriptError {
        guard value.isObject else {
            return ScriptError(
                name: "Error",
                message: value.toString() ?? "Unknown JavaScript error."
            )
        }
        let name = value.objectForKeyedSubscript("name")?.toString() ?? "Error"
        let message = value.objectForKeyedSubscript("message")?.toString()
            ?? value.toString()
            ?? "Unknown JavaScript error."
        let stack = value.objectForKeyedSubscript("stack")?.toString()
        let rawLine = value.objectForKeyedSubscript("line")?.toInt32()
        let rawColumn = value.objectForKeyedSubscript("column")?.toInt32()
        let line = rawLine.map { max(1, Int($0) - lineOffset) }
        let column = rawColumn.map { Int($0) }
        return ScriptError(
            name: name,
            message: message,
            stack: stack,
            line: line,
            column: column
        )
    }
}
