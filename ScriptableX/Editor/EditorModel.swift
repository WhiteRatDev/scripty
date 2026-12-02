import Combine
import Foundation
import ScriptableXCore
import SwiftUI
import UIKit

@MainActor
public final class EditorModel: ObservableObject {
    @Published public private(set) var currentScript: Script?
    @Published public private(set) var text: String = ""
    @Published public private(set) var isDirty = false
    @Published public private(set) var isLoading = false
    @Published public private(set) var documentID = UUID()
    @Published public private(set) var lastResult: RunResult?
    @Published public var errorMessage: String?

    public let bridge = EditorBridge()
    public var onSaved: (() -> Void)?
    public var onError: ((String) -> Void)?

    private let store: ScriptStore
    private let settings: SettingsStore
    private let console: ConsoleStore
    private let runner: ScriptRunner
    private var autosaveTask: Task<Void, Never>?

    public init(
        store: ScriptStore,
        settings: SettingsStore,
        console: ConsoleStore,
        runner: ScriptRunner
    ) {
        self.store = store
        self.settings = settings
        self.console = console
        self.runner = runner
    }

    public var isRunning: Bool {
        runner.isRunning
    }

    public var canEdit: Bool {
        currentScript != nil
    }

    public func open(_ script: Script) {
        if isDirty, currentScript != nil {
            _ = save()
        }
        isLoading = true
        currentScript = script
        text = (try? store.read(script)) ?? ""
        isDirty = false
        documentID = UUID()
        lastResult = nil
        store.markOpened(script)
        isLoading = false
        bridge.reload()
    }

    public func close() {
        if isDirty {
            _ = save()
        }
        currentScript = nil
        text = ""
        isDirty = false
        lastResult = nil
        documentID = UUID()
    }

    public func textChanged(_ value: String) {
        guard currentScript != nil else { return }
        text = value
        isDirty = true
        scheduleAutosave()
    }

    @discardableResult
    public func save() -> Bool {
        guard let script = currentScript else { return false }
        autosaveTask?.cancel()
        autosaveTask = nil
        do {
            let updated = try store.save(text, to: script)
            currentScript = updated
            isDirty = false
            onSaved?()
            return true
        } catch {
            fail(error.localizedDescription)
            return false
        }
    }

    public func rename(to name: String) -> Bool {
        guard let script = currentScript else { return false }
        do {
            let updated = try store.rename(script, to: name)
            currentScript = updated
            onSaved?()
            return true
        } catch {
            fail(error.localizedDescription)
            return false
        }
    }

    public func format() {
        guard currentScript != nil else { return }
        let formatted = JavaScriptFormatter.format(
            text,
            tabWidth: settings.settings.editorTabWidth
        )
        guard formatted != text else {
            return
        }
        text = formatted
        isDirty = true
        bridge.reload()
    }

    public func run(arguments: ScriptArguments = .empty) {
        guard let script = currentScript else {
            fail("Open a script before running it.")
            return
        }
        if isDirty {
            guard save() else { return }
        }
        let source = text
        Task { @MainActor in
            let result = await runner.run(
                script: script,
                source: source,
                arguments: arguments
            ).value
            lastResult = result
            if let error = result.error {
                errorMessage = "\(error.displayTitle): \(error.message)"
            }
        }
    }

    public func stop() {
        runner.stop()
    }

    public func shareURL() -> URL? {
        guard let script = currentScript else { return nil }
        if isDirty {
            _ = save()
        }
        return try? store.exportURL(for: script)
    }

    public func history() -> [ScriptVersion] {
        guard let script = currentScript else { return [] }
        return store.history(for: script)
    }

    public func restore(_ version: ScriptVersion) {
        guard let script = currentScript else { return }
        do {
            let restored = try store.restore(version, to: script)
            text = (try? store.read(restored)) ?? version.content
            isDirty = false
            bridge.reload()
            onSaved?()
        } catch {
            fail(error.localizedDescription)
        }
    }

    private func scheduleAutosave() {
        autosaveTask?.cancel()
        guard settings.settings.autoSave else { return }
        let delay = settings.settings.autoSaveDelay
        autosaveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(max(0.2, delay) * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.save()
        }
    }

    private func fail(_ message: String) {
        errorMessage = message
        onError?(message)
    }
}
