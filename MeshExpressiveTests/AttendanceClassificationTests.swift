import XCTest
@testable import MeshExpressive

final class AttendanceClassificationTests: XCTestCase {
    func testAbsenceReasonsAreNotConfusedBySharedWordStem() {
        func day(_ reason: String) -> AttendanceDay {
            AttendanceDay(date: "2026-12-11", summary: reason, description: nil)
        }
        XCTAssertEqual(AttendanceMerge.state(of: day("Неуважительная причина")), .invalid)
        XCTAssertEqual(AttendanceMerge.state(of: day("Без уважительной причины")), .invalid)
        XCTAssertEqual(AttendanceMerge.state(of: day("Уважительная причина")), .valid)
    }
}
