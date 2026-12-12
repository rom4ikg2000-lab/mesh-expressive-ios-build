import XCTest
@testable import MeshExpressive

final class LessonWorkTests: XCTestCase {
    func testWindowIsFiveMinutesEitherSideOfEnd() throws {
        let zone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let window = try XCTUnwrap(LessonWorkWindow.interval(day: "2026-12-11", end: "12:30", cancelled: false, timeZone: zone))
        let formatter = ISO8601DateFormatter()
        XCTAssertEqual(window.start, formatter.date(from: "2026-12-11T12:25:00Z"))
        XCTAssertEqual(window.end, formatter.date(from: "2026-12-11T12:35:00Z"))
        XCTAssertFalse(window.contains(window.start.addingTimeInterval(-1)))
        XCTAssertTrue(window.contains(window.start))
        XCTAssertTrue(window.contains(window.end))
        XCTAssertFalse(window.contains(window.end.addingTimeInterval(1)))
    }

    func testInvalidOrCancelledLessonHasNoWindow() throws {
        let zone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        XCTAssertNil(LessonWorkWindow.interval(day: "2026-02-30", end: "12:30", cancelled: false, timeZone: zone))
        XCTAssertNil(LessonWorkWindow.interval(day: nil, end: "12:30", cancelled: false, timeZone: zone))
        XCTAssertNil(LessonWorkWindow.interval(day: "2026-12-11", end: "25:00", cancelled: false, timeZone: zone))
        XCTAssertNil(LessonWorkWindow.interval(day: "2026-12-11", end: "12:30", cancelled: true, timeZone: zone))
    }

    func testWindowCanCrossMidnight() throws {
        let zone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let window = try XCTUnwrap(LessonWorkWindow.interval(day: "2026-12-11", end: "00:02", cancelled: false, timeZone: zone))
        XCTAssertEqual(window.start, ISO8601DateFormatter().date(from: "2026-12-10T23:57:00Z"))
    }
    func testLessonEndingOnFollowingDayUsesTheNextDate() throws {
        let zone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let window = try XCTUnwrap(LessonWorkWindow.interval(day: "2026-12-11", end: "00:05", cancelled: false, start: "23:55", timeZone: zone))
        XCTAssertEqual(window.start, ISO8601DateFormatter().date(from: "2026-12-12T00:00:00Z"))
    }
}
