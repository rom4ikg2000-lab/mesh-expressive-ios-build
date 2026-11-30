import XCTest
@testable import MeshExpressive

final class WeekTests: XCTestCase {
    func testSundayAndYearBoundary() throws {
        let zone = TimeZone(secondsFromGMT: 10800)!
        let date = try XCTUnwrap(ISO8601DateFormatter().date(from: "2027-01-03T18:00:00Z"))
        let week = SchoolWeek(containing: date, timeZone: zone)
        XCTAssertEqual(week.startKey, "2026-12-28")
        XCTAssertEqual(week.endKey, "2027-01-03")
        XCTAssertEqual(week.days.count, 7)
        XCTAssertEqual(SchoolWeek(containing: week.move(date, weeks: 1), timeZone: zone).startKey, "2027-01-04")
    }

    func testPhoneTimezoneDeterminesMonday() throws {
        let date = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-11-29T22:00:00Z"))
        XCTAssertEqual(SchoolWeek(containing: date, timeZone: TimeZone(secondsFromGMT: 10800)!).startKey, "2026-11-30")
        XCTAssertEqual(SchoolWeek(containing: date, timeZone: TimeZone(secondsFromGMT: 0)!).endKey, "2026-11-29")
    }

    func testHomeworkUsesLessonDayAndFallsBackToDueDate() throws {
        let data = Data(#"[{"date":"2026-11-30","lesson_date_time":"2026-12-01T10:00:00"},{"date":"2026-12-02","lesson_date_time":""}]"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode([Homework].self, from: data).map(\.dueDay), ["2026-12-01","2026-12-02"])
    }

    func testMonthBoundaryAndWeekRequestIdentity() throws {
        let zone = TimeZone(secondsFromGMT: 10800)!
        let date = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-11-30T10:00:00Z"))
        let week = SchoolWeek(containing: date, timeZone: zone)
        XCTAssertEqual(week.startKey, "2026-11-30")
        XCTAssertEqual(week.endKey, "2026-12-06")
        XCTAssertNotEqual(WeekRequest(student: 1, monday: week.startKey), WeekRequest(student: 2, monday: week.startKey))
        XCTAssertNotEqual(WeekRequest(student: 1, monday: "2026-11-23"), WeekRequest(student: 1, monday: "2026-11-30"))
    }
}
