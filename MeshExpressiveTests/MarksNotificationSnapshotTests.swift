import XCTest
@testable import MeshExpressive

final class MarksNotificationSnapshotTests: XCTestCase {
    func testSubjectSnapshotRoundTripsMarksAndPeriods() throws {
        let json = #"[{"subject_id":1,"subject_name":"Математика","average":"4.5","marks":[{"id":9,"value":"5"}],"periods":[{"title":"Четверть","marks":[{"id":10,"value":"4"}]}]}]"#
        let subjects = try JSONDecoder().decode([SubjectAverage].self, from: Data(json.utf8))
        let restored = try JSONDecoder().decode([SubjectAverage].self, from: JSONEncoder().encode(subjects))
        XCTAssertEqual(restored.first?.marks?.first?.value, "5")
        XCTAssertEqual(restored.first?.periods?.first?.marks?.first?.value, "4")
    }
}
