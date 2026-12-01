import Foundation

public enum LogLevel: String, Codable, CaseIterable, Identifiable, Sendable {
    case log
    case info
    case warning
    case error
    case system

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .log: return "Log"
        case .info: return "Info"
        case .warning: return "Warning"
        case .error: return "Error"
        case .system: return "System"
        }
    }

    public var symbolName: String {
        switch self {
        case .log: return "text.alignleft"
        case .info: return "info.circle"
        case .warning: return "exclamationmark.triangle"
        case .error: return "xmark.octagon"
        case .system: return "gearshape"
        }
    }
}

public struct LogEntry: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var runID: UUID
    public var date: Date
    public var level: LogLevel
    public var message: String
    public var scriptID: UUID?
    public var scriptName: String
    public var line: Int?

    public init(
        id: UUID = UUID(),
        runID: UUID,
        date: Date = Date(),
        level: LogLevel,
        message: String,
        scriptID: UUID? = nil,
        scriptName: String,
        line: Int? = nil
    ) {
        self.id = id
        self.runID = runID
        self.date = date
        self.level = level
        self.message = message
        self.scriptID = scriptID
        self.scriptName = scriptName
        self.line = line
    }
}

public enum RunOutcome: String, Codable, Sendable {
    case success
    case failure
    case stopped
    case timedOut

    public var title: String {
        switch self {
        case .success: return "Finished"
        case .failure: return "Failed"
        case .stopped: return "Stopped"
        case .timedOut: return "Timed out"
        }
    }

    public var symbolName: String {
        switch self {
        case .success: return "checkmark.circle.fill"
        case .failure: return "xmark.octagon.fill"
        case .stopped: return "stop.circle.fill"
        case .timedOut: return "clock.badge.exclamationmark.fill"
        }
    }
}

public struct RunRecord: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var scriptID: UUID?
    public var scriptName: String
    public var startedAt: Date
    public var finishedAt: Date
    public var outcome: RunOutcome
    public var errorMessage: String?
    public var output: String?

    public var duration: TimeInterval {
        finishedAt.timeIntervalSince(startedAt)
    }

    public init(
        id: UUID = UUID(),
        scriptID: UUID? = nil,
        scriptName: String,
        startedAt: Date = Date(),
        finishedAt: Date = Date(),
        outcome: RunOutcome,
        errorMessage: String? = nil,
        output: String? = nil
    ) {
        self.id = id
        self.scriptID = scriptID
        self.scriptName = scriptName
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.outcome = outcome
        self.errorMessage = errorMessage
        self.output = output
    }
}

public struct ScriptError: Error, Codable, Hashable, Sendable, LocalizedError {
    public var name: String
    public var message: String
    public var stack: String?
    public var line: Int?
    public var column: Int?

    public init(
        name: String = "Error",
        message: String,
        stack: String? = nil,
        line: Int? = nil,
        column: Int? = nil
    ) {
        self.name = name
        self.message = message
        self.stack = stack
        self.line = line
        self.column = column
    }

    public var errorDescription: String? {
        message
    }

    public var displayTitle: String {
        name.isEmpty ? "Error" : name
    }
}

public enum RunState: Equatable, Sendable {
    case idle
    case running(scriptID: UUID?, scriptName: String)
    case finished(RunOutcome)

    public var isRunning: Bool {
        if case .running = self { return true }
        return false
    }
}

public struct RunResult: Sendable {
    public var runID: UUID
    public var scriptID: UUID?
    public var scriptName: String
    public var startedAt: Date
    public var finishedAt: Date
    public var outcome: RunOutcome
    public var error: ScriptError?
    public var widgetSpec: WidgetSpec?
    public var output: String?

    public var duration: TimeInterval {
        finishedAt.timeIntervalSince(startedAt)
    }

    public func record() -> RunRecord {
        RunRecord(
            id: runID,
            scriptID: scriptID,
            scriptName: scriptName,
            startedAt: startedAt,
            finishedAt: finishedAt,
            outcome: outcome,
            errorMessage: error?.message,
            output: output
        )
    }
}
