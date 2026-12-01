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
