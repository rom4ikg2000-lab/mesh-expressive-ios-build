import XCTest
@testable import MeshExpressive

final class AttendanceClassificationTests: XCTestCase {
    func testAttendanceFiltersMatchTheRequestedCategories() {
        XCTAssertTrue(AttendanceFilter.all.includes(.present))
        XCTAssertFalse(AttendanceFilter.absences.includes(.present))
        XCTAssertTrue(AttendanceFilter.absences.includes(.unknown))
        XCTAssertTrue(AttendanceFilter.valid.includes(.valid))
        XCTAssertFalse(AttendanceFilter.valid.includes(.invalid))
        XCTAssertTrue(AttendanceFilter.invalid.includes(.invalid))
        XCTAssertTrue(AttendanceFilter.planned.includes(.planned))
        XCTAssertTrue(AttendanceFilter.pending.includes(.pending))
    }
    func testAbsenceReasonsAreNotConfusedBySharedWordStem() {
        func day(_ reason: String) -> AttendanceDay {
            AttendanceDay(date: "2026-12-11", summary: reason, description: nil)
        }
        XCTAssertEqual(AttendanceMerge.state(of: day("Неуважительная причина")), .invalid)
        XCTAssertEqual(AttendanceMerge.state(of: day("Без уважительной причины")), .invalid)
        XCTAssertEqual(AttendanceMerge.state(of: day("Уважительная причина")), .valid)
    }
}
