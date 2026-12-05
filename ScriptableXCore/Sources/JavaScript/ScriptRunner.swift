import Combine
import Foundation
import SwiftUI
import UIKit

/// Public entry point for running scripts from the app UI.
@MainActor
public final class ScriptRunner: ObservableObject {
    @Published public private(set) var state: RunState = .idle
    @Published public private(set) var lastResult: RunResult?
    @Published public private(set) var lastWidgetSpec: WidgetSpec?

    private let console: ConsoleStore
    private let settings: SettingsStore
    private var active: ScriptRuntime?

    public init(console: ConsoleStore, settings: SettingsStore) {
        self.console = console
        self.settings = settings
    }

    public var isRunning: Bool {
        active != nil
    }

    @discardableResult
    public func run(
        script: Script,
        source: String,
        mode: RuntimeMode = .app,
        arguments: ScriptArguments = .empty
    ) -> Task<RunResult, Never> {
        stop()

        let environment = RuntimeEnvironment(
            script: script,
            mode: mode,
            settings: settings.settings,
            arguments: arguments
        )
        environment.userSource = source
        if mode.allowsInteractiveUI {
            environment.presenter = UIApplication.sx_topViewController()
        }
        let runID = environment.runID
        let scriptID = script.id
        let scriptName = script.name
        let console = self.console
        environment.onLog = { [weak console] level, message in
            console?.append(
                level: level,
                message: message,
                runID: runID,
                scriptID: scriptID,
                scriptName: scriptName
            )
        }
        if settings.settings.historyEnabled {
            environment.onLog?(.system, "Running \(scriptName)…")
        }

        state = .running(scriptID: scriptID, scriptName: scriptName)

        let task = Task { @MainActor [weak self] in
            let result: RunResult = await withCheckedContinuation { continuation in
                let runtime = ScriptRuntime(environment: environment) { result in
                    continuation.resume(returning: result)
                }
                self?.active = runtime
                runtime.start()
            }
            self?.active = nil
            self?.lastResult = result
            self?.lastWidgetSpec = result.widgetSpec
            self?.state = .finished(result.outcome)
            self?.console.record(result.record())
            return result
        }
        return task
    }

    public func stop() {
        guard let active else { return }
        active.cancel()
        self.active = nil
        state = .finished(.stopped)
    }

    public func reset() {
        guard !isRunning else { return }
        state = .idle
        lastResult = nil
        lastWidgetSpec = nil
    }
}

public enum WidgetScriptRunner {
    /// Runs a script in widget mode. Widget scripts get a restricted bridge and
    /// cannot present UI or prompt for permissions.
    public static func makeSpec(
        script: Script,
        source: String,
        settings: AppSettings,
        mode: RuntimeMode = .widget
    ) async -> WidgetSpec {
        let environment = RuntimeEnvironment(
            script: script,
            mode: mode,
            settings: settings
        )
        environment.userSource = source

        let result: RunResult = await withCheckedContinuation { continuation in
            let runtime = ScriptRuntime(environment: environment) { result in
                continuation.resume(returning: result)
            }
            runtime.start()
        }

        if let error = result.error, result.widgetSpec == nil {
            return .failure(scriptName: script.name, message: error.message)
        }
        guard let spec = result.widgetSpec else {
            return .failure(
                scriptName: script.name,
                message: "The script finished without calling Script.setWidget()."
            )
        }
        return spec
    }
}

public enum ShortcutRunner {
    /// Runs a script for Shortcuts, the URL scheme, or other headless callers.
    @MainActor
    public static func run(
        script: Script,
        source: String,
        input: String? = nil,
        shortcutName: String? = nil
    ) async -> RunResult {
        let settings = SettingsStore()
        let environment = RuntimeEnvironment(
            script: script,
            mode: .shortcut,
            settings: settings.settings,
            arguments: ScriptArguments(
                text: input,
                shortcutName: shortcutName
            )
        )
        environment.userSource = source
        environment.onLog = { level, message in
            NSLog("[ScriptableX] %@ %@", level.rawValue, message)
        }
        return await withCheckedContinuation { continuation in
            let runtime = ScriptRuntime(environment: environment) { result in
                continuation.resume(returning: result)
            }
            runtime.start()
        }
    }
}
