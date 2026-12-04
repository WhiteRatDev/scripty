import Foundation
import XCTest
@testable import ScriptableXCore

final class WidgetRefreshTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testUsesConfiguredIntervalWithoutRequest() {
        let date = WidgetRefreshPolicy.nextDate(
            now: now,
            requested: nil,
            intervalMinutes: 30
        )
        XCTAssertEqual(date.timeIntervalSince(now), 1_800, accuracy: 0.001)
    }

    func testClampsEarlyRequestToSixtySeconds() {
        let date = WidgetRefreshPolicy.nextDate(
            now: now,
            requested: now.addingTimeInterval(10),
            intervalMinutes: 30
        )
        XCTAssertEqual(date.timeIntervalSince(now), 60, accuracy: 0.001)
    }

    func testHonoursRequestJustInsideWindow() {
        // The script set the date before the timeline provider started counting,
        // so 59.8 seconds from `now` must not fall back to the 30-minute default.
        let date = WidgetRefreshPolicy.nextDate(
            now: now,
            requested: now.addingTimeInterval(59.8),
            intervalMinutes: 30
        )
        XCTAssertEqual(date.timeIntervalSince(now), 60, accuracy: 0.001)
    }

    func testHonoursRequestedRefresh() {
        let requested = now.addingTimeInterval(300)
        let date = WidgetRefreshPolicy.nextDate(
            now: now,
            requested: requested,
            intervalMinutes: 30
        )
        XCTAssertEqual(date, requested)
    }

    func testCapsRequestAtConfiguredInterval() {
        let date = WidgetRefreshPolicy.nextDate(
            now: now,
            requested: now.addingTimeInterval(7_200),
            intervalMinutes: 30
        )
        XCTAssertEqual(date.timeIntervalSince(now), 1_800, accuracy: 0.001)
    }

    func testIgnoresPastRequest() {
        let date = WidgetRefreshPolicy.nextDate(
            now: now,
            requested: now.addingTimeInterval(-5),
            intervalMinutes: 30
        )
        XCTAssertEqual(date.timeIntervalSince(now), 1_800, accuracy: 0.001)
    }

    func testIntervalHasAMinimumOfFifteenMinutes() {
        let date = WidgetRefreshPolicy.nextDate(
            now: now,
            requested: nil,
            intervalMinutes: 1
        )
        XCTAssertEqual(date.timeIntervalSince(now), 900, accuracy: 0.001)
    }
}
