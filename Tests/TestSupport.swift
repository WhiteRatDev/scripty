import Foundation
import XCTest
@testable import ScriptableXCore

/// Shared helpers for the ScriptableXCore test suite.
enum TestSupport {
    static func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScriptableXTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func remove(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
    }

    static func script(
        name: String = "Test",
        folder: String = ""
    ) -> Script {
        let path = folder.isEmpty ? "\(name).js" : "\(folder)/\(name).js"
        return Script(name: name, relativePath: path)
    }

    static func sampleSpec() -> WidgetSpec {
        var title = WidgetNode(kind: .text)
        title.text = "Hello"
        title.font = WidgetFont(size: 18, weight: "bold", design: "rounded")
        title.color = "#FFFFFF"

        var row = WidgetNode(kind: .stack, children: [title])
        row.layout = "horizontal"
        row.spacing = 8

        var root = WidgetNode(kind: .list, children: [row])
        root.backgroundColor = "#171A21"
        root.padding = EdgeInsetValue(top: 12, leading: 12, bottom: 12, trailing: 12)
        root.spacing = 6

        return WidgetSpec(
            scriptName: "Sample",
            root: root,
            refreshAfter: Date(timeIntervalSince1970: 1_700_000_000.500),
            updatedAt: Date(timeIntervalSince1970: 1_700_000_000.123)
        )
    }

    /// Collects runtime logs from the JavaScript queue and exposes a
    /// thread-safe snapshot for assertions on the main queue.
    final class LogBox: @unchecked Sendable {
        private let lock = NSLock()
        private var storage: [(LogLevel, String)] = []

        func append(_ level: LogLevel, _ message: String) {
            lock.lock()
            storage.append((level, message))
            lock.unlock()
        }

        var messages: [String] {
            lock.lock()
            defer { lock.unlock() }
            return storage.map { $0.1 }
        }

        var entries: [(LogLevel, String)] {
            lock.lock()
            defer { lock.unlock() }
            return storage
        }
    }
}
