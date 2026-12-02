import Foundation
import XCTest
@testable import ScriptableXCore

final class ScriptStoreTests: XCTestCase {
    private var root: URL!
    private var store: ScriptStore!

    override func setUpWithError() throws {
        root = try TestSupport.temporaryDirectory()
        store = ScriptStore(rootURL: root)
    }

    override func tearDownWithError() throws {
        TestSupport.remove(root)
        store = nil
        root = nil
    }

    func testCreateReadAndSave() throws {
        let script = try store.create(name: "Hello", content: "let a = 1;")
        XCTAssertEqual(script.name, "Hello")
        XCTAssertEqual(script.fileName, "Hello.js")
        XCTAssertEqual(try store.read(script), "let a = 1;")

        let saved = try store.save("let a = 2;", to: script)
        XCTAssertEqual(try store.read(saved), "let a = 2;")
        XCTAssertEqual(store.allScripts().count, 1)
    }

    func testDuplicateNamesAreRejected() throws {
        _ = try store.create(name: "Hello")
        XCTAssertThrowsError(try store.create(name: "hello")) { error in
            guard let storeError = error as? ScriptStoreError,
                  case .alreadyExists = storeError else {
                return XCTFail("Expected alreadyExists, got \(error)")
            }
        }
    }

    func testInvalidNameIsRejected() {
        XCTAssertThrowsError(try store.create(name: "../Escape"))
    }

    func testRenameKeepsIdentityAndContent() throws {
        let script = try store.create(name: "Old", content: "console.log('hi');")
        let renamed = try store.rename(script, to: "New Name")
        XCTAssertEqual(renamed.id, script.id)
        XCTAssertEqual(renamed.name, "New Name")
        XCTAssertEqual(renamed.fileName, "New Name.js")
        XCTAssertEqual(try store.read(renamed), "console.log('hi');")
        XCTAssertNil(store.script(named: "Old"))
    }

    func testRenameToExistingNameIsRejected() throws {
        _ = try store.create(name: "One")
        let second = try store.create(name: "Two")
        XCTAssertThrowsError(try store.rename(second, to: "One"))
    }

    func testDuplicateCreatesNumberedCopy() throws {
        let script = try store.create(name: "Hello", content: "1;")
        let copy = try store.duplicate(script)
        XCTAssertEqual(copy.name, "Hello Copy")
        XCTAssertEqual(try store.read(copy), "1;")
        let second = try store.duplicate(script)
        XCTAssertEqual(second.name, "Hello Copy 2")
    }

    func testMoveAndFolders() throws {
        let script = try store.create(name: "Widget", folder: "Examples")
        XCTAssertEqual(script.folder, "Examples")
        XCTAssertEqual(store.folders(), ["Examples"])

        let moved = try store.move(script, toFolder: "Examples/Advanced")
        XCTAssertEqual(moved.folder, "Examples/Advanced")
        XCTAssertEqual(store.folders(), ["Examples", "Examples/Advanced"])
        XCTAssertEqual(try store.read(moved), ScriptTemplate.starter)

        let rootScript = try store.move(moved, toFolder: "")
        XCTAssertEqual(rootScript.folder, "")
        XCTAssertTrue(rootScript.relativePath.hasSuffix("Widget.js"))
    }

    func testCreateFolderAndRenameFolder() throws {
        try store.createFolder(named: "Examples")
        try store.createFolder(named: "Widgets", in: "Examples")
        let script = try store.create(name: "Gallery", folder: "Examples/Widgets")

        try store.renameFolder("Examples", to: "Samples")
        let scripts = store.allScripts()
        XCTAssertEqual(scripts.first?.folder, "Samples/Widgets")
        XCTAssertTrue(store.folders().contains("Samples/Widgets"))
        XCTAssertEqual(script.id, scripts.first?.id)
    }

    func testDeleteRemovesScriptAndHistoryEntry() throws {
        let script = try store.create(name: "Gone")
        XCTAssertEqual(store.allScripts().count, 1)
        try store.delete(script)
        XCTAssertTrue(store.allScripts().isEmpty)
        XCTAssertNil(store.script(withID: script.id))
    }

    func testDeleteFolderRemovesContainedScripts() throws {
        _ = try store.create(name: "A", folder: "Trash")
        _ = try store.create(name: "B", folder: "Trash/Deep")
        XCTAssertEqual(store.allScripts().count, 2)
        try store.deleteFolder("Trash")
        XCTAssertTrue(store.allScripts().isEmpty)
    }

    func testFavoriteTagsAndSearch() throws {
        let script = try store.create(name: "Weather", content: "fetch forecast")
        store.setFavorite(true, for: script)
        store.setTags(["api", "widget"], for: script)

        let refreshed = try XCTUnwrap(store.script(withID: script.id))
        XCTAssertTrue(refreshed.isFavorite)
        XCTAssertEqual(refreshed.tags, ["api", "widget"])

        XCTAssertEqual(store.search("forecast", in: store.allScripts()).count, 1)
        XCTAssertEqual(store.search("widget", in: store.allScripts()).count, 1)
        XCTAssertEqual(store.search("missing", in: store.allScripts()).count, 0)
    }

    func testRecentsAreMostRecentFirst() throws {
        let first = try store.create(name: "First")
        let second = try store.create(name: "Second")
        store.markOpened(first)
        store.markOpened(second)
        XCTAssertEqual(store.recentScripts().map(\.id), [second.id, first.id])
    }

    func testHistoryIsRecordedWhenContentChanges() throws {
        let script = try store.create(name: "History", content: "let version = 1;")
        _ = try store.save("let version = 2;", to: script)
        _ = try store.save("let version = 3;", to: script)

        let versions = store.history(for: script)
        XCTAssertFalse(versions.isEmpty)
        XCTAssertTrue(versions.contains { $0.content == "let version = 2;" })
        XCTAssertTrue(versions.contains { $0.content == "let version = 1;" })
    }

    func testExportProducesAStandaloneFile() throws {
        let script = try store.create(name: "Export Me", content: "console.log('export');")
        let url = try store.exportURL(for: script)
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertEqual(url.lastPathComponent, "Export Me.js")
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "console.log('export');")
    }

    func testImportUsesFileNameAndContent() throws {
        let inbox = try TestSupport.temporaryDirectory()
        defer { TestSupport.remove(inbox) }
        let source = inbox.appendingPathComponent("Imported.js")
        try "console.log('imported');".write(to: source, atomically: true, encoding: .utf8)
        let script = try store.importScript(from: source)
        XCTAssertEqual(script.name, "Imported")
        XCTAssertEqual(try store.read(script), "console.log('imported');")
    }

    func testIndexSurvivesReinitialization() throws {
        let script = try store.create(name: "Persistent", content: "let x = 1;")
        store.setFavorite(true, for: script)
        store.markOpened(script)

        let reopened = ScriptStore(rootURL: root)
        let restored = try XCTUnwrap(reopened.script(named: "Persistent"))
        XCTAssertEqual(restored.id, script.id)
        XCTAssertTrue(restored.isFavorite)
        XCTAssertEqual(reopened.recentScripts().first?.id, script.id)
    }
}
