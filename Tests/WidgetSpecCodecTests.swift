import Foundation
import XCTest
@testable import ScriptableXCore

final class WidgetSpecCodecTests: XCTestCase {
    func testRoundTripPreservesTree() throws {
        let spec = TestSupport.sampleSpec()
        let json = try WidgetSpecCodec.encode(spec)
        let decoded = try WidgetSpecCodec.decode(json)
        XCTAssertEqual(decoded, spec)
    }

    func testRoundTripPreservesNodeFields() throws {
        var node = WidgetNode(kind: .text)
        node.text = "Hello"
        node.color = "#8B7CFF"
        node.font = WidgetFont(name: "Menlo", size: 13, weight: "semibold", design: "monospaced", italic: true)
        node.textOpacity = 0.75
        node.lineLimit = 2
        node.alignment = "center"
        node.minimumScaleFactor = 0.4
        node.layout = "horizontal"
        node.spacing = 5
        node.padding = EdgeInsetValue(top: 1, leading: 2, bottom: 3, trailing: 4)
        node.backgroundColor = "#171A21"
        node.cornerRadius = 12
        node.borderWidth = 1
        node.borderColor = "#262A33"
        node.opacity = 0.9
        node.url = "scriptablex://open?name=Test"
        node.dateStyle = "date"
        node.length = 8

        let spec = WidgetSpec(scriptName: "Fields", root: node)
        let decoded = try WidgetSpecCodec.decode(WidgetSpecCodec.encode(spec))
        let root = try XCTUnwrap(decoded.root)
        XCTAssertEqual(root, node)
    }

    func testDecodeRejectsMalformedJSON() {
        XCTAssertThrowsError(try WidgetSpecCodec.decode("{"))
        XCTAssertThrowsError(try WidgetSpecCodec.decode("[]"))
    }

    func testFailureSpecHasErrorAndNoRoot() {
        let spec = WidgetSpec.failure(scriptName: "Broken", message: "Script failed")
        XCTAssertEqual(spec.error, "Script failed")
        XCTAssertNil(spec.root)
    }

    func testRoundTripPreservesTimeline() throws {
        var now = WidgetNode(kind: .text)
        now.text = "now"
        var later = WidgetNode(kind: .text)
        later.text = "later"

        let spec = WidgetSpec(
            scriptName: "Timeline",
            root: now,
            timeline: [
                WidgetTimelineEntry(date: Date(timeIntervalSince1970: 1_700_000_300), root: later),
                WidgetTimelineEntry(date: Date(timeIntervalSince1970: 1_700_000_200), root: now),
            ],
            updatedAt: Date(timeIntervalSince1970: 1_700_000_000.123)
        )

        let decoded = try WidgetSpecCodec.decode(WidgetSpecCodec.encode(spec))
        XCTAssertEqual(decoded, spec)
        XCTAssertEqual(decoded.timeline?.count, 2)
    }

    func testTimelineExpansionDropsPastSortsAndCaps() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let node = WidgetNode(kind: .text)
        let past = WidgetTimelineEntry(date: now.addingTimeInterval(-60), root: node)
        let first = WidgetTimelineEntry(date: now.addingTimeInterval(60), root: node)
        let second = WidgetTimelineEntry(date: now.addingTimeInterval(120), root: node)
        let duplicate = WidgetTimelineEntry(date: now.addingTimeInterval(60), root: node)
        let spec = WidgetSpec(
            scriptName: "Timeline",
            timeline: [second, past, first, duplicate]
        )

        let expanded = WidgetTimelineExpansion.futureEntries(from: spec, now: now, limit: 2)
        XCTAssertEqual(expanded.map(\.date), [first.date, second.date])
        XCTAssertTrue(WidgetTimelineExpansion.futureEntries(from: spec, now: now, limit: 0).isEmpty)
    }

    func testSpecWithoutTimelineExpandsToNothing() {
        let spec = WidgetSpec(scriptName: "Plain", root: WidgetNode(kind: .text))
        XCTAssertTrue(
            WidgetTimelineExpansion.futureEntries(from: spec, now: Date()).isEmpty
        )
    }

    func testWidgetSizeTitlesAndPreviewSizes() {
        XCTAssertEqual(WidgetSize.small.title, "Small")
        XCTAssertEqual(WidgetSize.medium.title, "Medium")
        XCTAssertEqual(WidgetSize.large.title, "Large")
        XCTAssertLessThan(WidgetSize.small.previewSize.width, WidgetSize.medium.previewSize.width)
        XCTAssertLessThan(WidgetSize.medium.previewSize.height, WidgetSize.large.previewSize.height)
    }

    func testColorParserAcceptsCommonFormats() {
        XCTAssertNotNil(WidgetColorParser.color("#8B7CFF"))
        XCTAssertNotNil(WidgetColorParser.color("accent"))
        XCTAssertNotNil(WidgetColorParser.color("rgb(10, 20, 30)"))
        XCTAssertNotNil(WidgetColorParser.color("rgba(10, 20, 30, 0.5)"))
        XCTAssertNil(WidgetColorParser.color(""))
        XCTAssertNil(WidgetColorParser.color(nil))
    }
}
