import Foundation
import XCTest
@testable import ScriptableXCore

final class PathGuardTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = try TestSupport.temporaryDirectory()
    }

    override func tearDownWithError() throws {
        TestSupport.remove(root)
        root = nil
    }

    func testResolvesRelativePaths() throws {
        let url = try PathGuard.resolve("notes/today.txt", within: root)
        XCTAssertEqual(url.lastPathComponent, "today.txt")
        XCTAssertEqual(url.deletingLastPathComponent().lastPathComponent, "notes")
        XCTAssertTrue(url.path.hasPrefix(root.path))
    }

    func testResolvesInsideDirectoryRootWithTrailingSlash() throws {
        // App Group roots are directory URLs. Directory URLs may keep a
        // trailing slash, so containment must compare normalised paths.
        let directoryRoot = URL(fileURLWithPath: root.path, isDirectory: true)
        let url = try PathGuard.resolve("lessons.json", within: directoryRoot)
        XCTAssertEqual(url.lastPathComponent, "lessons.json")
        XCTAssertEqual(url.deletingLastPathComponent().path, root.path)
    }

    func testResolvesInsideSharedDocumentsDirectory() throws {
        let url = try PathGuard.resolve("lessons.json", within: AppGroup.documentsURL)
        XCTAssertEqual(url.lastPathComponent, "lessons.json")
        XCTAssertEqual(url.deletingLastPathComponent().path, AppGroup.documentsURL.path)
    }

    func testResolvesInsideRootWithSpacesAndTrailingSlash() throws {
        // Application Support contains a space and directory URLs may keep a
        // trailing slash. Resolution must not depend on comparing path strings.
        let spaced = root.appendingPathComponent("Application Support", isDirectory: true)
        try FileManager.default.createDirectory(at: spaced, withIntermediateDirectories: true)
        let directoryRoot = URL(fileURLWithPath: spaced.path, isDirectory: true)
        let url = try PathGuard.resolve("refresh-demo-state.json", within: directoryRoot)
        XCTAssertEqual(url.lastPathComponent, "refresh-demo-state.json")
        XCTAssertEqual(
            url.deletingLastPathComponent().standardizedFileURL.path,
            spaced.standardizedFileURL.path
        )
    }

    func testEmptyPathIsRejected() {
        XCTAssertThrowsError(try PathGuard.resolve("   ", within: root)) { error in
            XCTAssertEqual(error as? PathGuardError, .emptyPath)
        }
    }

    func testAbsolutePathIsRejected() {
        XCTAssertThrowsError(try PathGuard.resolve("/etc/passwd", within: root)) { error in
            XCTAssertEqual(error as? PathGuardError, .absolutePath)
        }
    }

    func testHomeRelativePathIsRejected() {
        XCTAssertThrowsError(try PathGuard.resolve("~/Library", within: root)) { error in
            XCTAssertEqual(error as? PathGuardError, .absolutePath)
        }
    }

    func testTraversalIsRejected() {
        XCTAssertThrowsError(try PathGuard.resolve("../escape.txt", within: root)) { error in
            XCTAssertEqual(error as? PathGuardError, .outsideRoot)
        }
        XCTAssertThrowsError(
            try PathGuard.resolve("nested/../../escape.txt", within: root)
        ) { error in
            XCTAssertEqual(error as? PathGuardError, .outsideRoot)
        }
    }

    func testTraversalInsideRootIsAllowedAfterNormalization() throws {
        let url = try PathGuard.resolve("nested/../inside.txt", within: root)
        XCTAssertEqual(url.standardizedFileURL.path, root.appendingPathComponent("inside.txt").path)
    }

    func testWindowsSeparatorsAreNormalized() throws {
        let url = try PathGuard.resolve("nested\\file.txt", within: root)
        XCTAssertEqual(url.lastPathComponent, "file.txt")
        XCTAssertEqual(url.deletingLastPathComponent().lastPathComponent, "nested")
    }

    func testNullByteIsRejected() {
        XCTAssertThrowsError(try PathGuard.resolve("bad\0name.txt", within: root))
    }

    func testScriptNameValidation() throws {
        XCTAssertEqual(try PathGuard.validate(scriptName: "  Hello World  "), "Hello World")
        XCTAssertThrowsError(try PathGuard.validate(scriptName: ""))
        XCTAssertThrowsError(try PathGuard.validate(scriptName: "a/b"))
        XCTAssertThrowsError(try PathGuard.validate(scriptName: "a\\b"))
        XCTAssertThrowsError(try PathGuard.validate(scriptName: ".."))
        XCTAssertThrowsError(try PathGuard.validate(scriptName: ".hidden"))
        XCTAssertThrowsError(try PathGuard.validate(scriptName: String(repeating: "a", count: 81)))
    }

    func testFolderValidation() throws {
        XCTAssertEqual(try PathGuard.validate(folder: ""), "")
        XCTAssertEqual(try PathGuard.validate(folder: "Examples/Widgets"), "Examples/Widgets")
        XCTAssertThrowsError(try PathGuard.validate(folder: "/root"))
        XCTAssertThrowsError(try PathGuard.validate(folder: "Examples//Widgets"))
        XCTAssertThrowsError(try PathGuard.validate(folder: "Examples/../Widgets"))
        XCTAssertThrowsError(try PathGuard.validate(folder: "Examples/./Widgets"))
    }

    func testSanitizedFileName() {
        XCTAssertEqual(PathGuard.sanitizedFileName("My:Script?"), "My-Script-")
        XCTAssertEqual(PathGuard.sanitizedFileName("   "), "Script")
        XCTAssertEqual(PathGuard.sanitizedFileName("a/b\\c"), "a-b-c")
    }
}
