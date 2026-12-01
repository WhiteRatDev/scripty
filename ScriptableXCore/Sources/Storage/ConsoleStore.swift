import Combine
import Foundation

@MainActor
public final class ConsoleStore: ObservableObject {
    @Published public private(set) var entries: [LogEntry] = []
    @Published public private(set) var runs: [RunRecord] = []

    private let persistenceURL: URL
    private var pendingPersist: Task<Void, Never>?

    private struct PersistedState: Codable {
        var entries: [LogEntry]
        var runs: [RunRecord]
    }

    public init(persistenceURL: URL? = nil) {
        self.persistenceURL = persistenceURL
            ?? AppGroup.containerURL.appendingPathComponent("console-history.json")
        load()
    }

    public var entryLimit: Int {
        max(100, SettingsStore.load().consoleRetentionLimit)
    }

    public nonisolated func append(
        level: LogLevel,
        message: String,
        runID: UUID,
        scriptID: UUID?,
        scriptName: String,
        line: Int? = nil
    ) {
        let entry = LogEntry(
            runID: runID,
            level: level,
            message: message,
            scriptID: scriptID,
            scriptName: scriptName,
            line: line
        )
        Task { @MainActor [weak self] in
            self?.add(entry)
        }
    }

    public nonisolated func record(_ run: RunRecord) {
        Task { @MainActor [weak self] in
            self?.addRun(run)
        }
    }

    public func add(_ entry: LogEntry) {
        entries.append(entry)
        if entries.count > entryLimit {
            entries.removeFirst(entries.count - entryLimit)
        }
        schedulePersist()
    }

    public func addRun(_ run: RunRecord) {
        runs.insert(run, at: 0)
        if runs.count > 100 {
            runs.removeLast(runs.count - 100)
        }
        schedulePersist()
    }

    public func clear() {
        entries.removeAll()
        runs.removeAll()
        schedulePersist()
    }

    public func clearLogs(keepingRuns: Bool = true) {
        entries.removeAll()
        if !keepingRuns {
            runs.removeAll()
        }
        schedulePersist()
    }

    public func entries(forRun runID: UUID) -> [LogEntry] {
        entries.filter { $0.runID == runID }
    }

    public func filtered(level: LogLevel?, query: String) -> [LogEntry] {
        var result = entries
        if let level {
            result = result.filter { $0.level == level }
        }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            let needle = trimmed.lowercased()
            result = result.filter {
                $0.message.lowercased().contains(needle)
                    || $0.scriptName.lowercased().contains(needle)
            }
        }
        return result
    }

    public func flush() {
        let state = PersistedState(entries: entries, runs: runs)
        do {
            try FileStore.ensureDirectory(persistenceURL.deletingLastPathComponent())
            let data = try FileStore.encoder.encode(state)
            try data.write(to: persistenceURL, options: .atomic)
        } catch {
            // Console history is diagnostic data. A failed write must not
            // interfere with running scripts.
        }
    }

    private func load() {
        guard let state = try? FileStore.readJSON(PersistedState.self, at: persistenceURL) else {
            return
        }
        entries = Array(state.entries.suffix(entryLimit))
        runs = Array(state.runs.prefix(100))
    }

    private func schedulePersist() {
        pendingPersist?.cancel()
        let url = persistenceURL
        let state = PersistedState(entries: entries, runs: runs)
        pendingPersist = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard !Task.isCancelled else {
                _ = self
                return
            }
            do {
                try FileStore.ensureDirectory(url.deletingLastPathComponent())
                let data = try FileStore.encoder.encode(state)
                try data.write(to: url, options: .atomic)
            } catch {
                // See flush().
            }
        }
    }
}
