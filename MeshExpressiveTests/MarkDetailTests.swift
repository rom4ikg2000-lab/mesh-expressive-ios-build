import XCTest
@testable import MeshExpressive

final class MarkDetailTests: XCTestCase {
    func testDetailedMarkDecodesHistoryAndDistribution() throws {
        let json = #"""
        {
          "id": 9001,
          "value": "5",
          "weight": 2.0,
          "control_form_name": "Контрольная работа",
          "comment": "Отличная работа",
          "date": "2026-12-01T09:00:00",
          "is_point": false,
          "history": [
            {"date": "2026-12-02T10:00:00",
             "before": {"id": 9001, "value": "4", "weight": 2.0},
             "after": {"id": 9001, "value": "5", "weight": 2.0}}
          ],
          "class_results": {
            "total_students": 25,
            "marks_distributions": [
              {"percentage_of_students": 40, "number_of_students": 10, "mark_value": {"five": 5, "origin": "5"}},
              {"percentage_of_students": 60, "number_of_students": 15, "mark_value": {"five": 4, "origin": "4"}}
            ]
          },
          "result_files": [
            {"id": "f2", "ordinal": 2, "file_url": "/files/2.pdf", "file_name": "work.pdf", "size": "2 КБ"}
          ],
          "student_work_result_files": [
            {"id": "f1", "ordinal": 1, "file_url": "/files/1.pdf", "file_name": "scan.pdf"}
          ]
        }
        """#
        let detail = try JSONDecoder().decode(MarkDetailDTO.self, from: Data(json.utf8))
        XCTAssertEqual(detail.value, "5")
        XCTAssertEqual(detail.weight, 2.0)
        XCTAssertEqual(detail.comment, "Отличная работа")
        XCTAssertEqual(detail.history?.first?.before?.value, "4")
        XCTAssertEqual(detail.classResults?.totalStudents, 25)
        XCTAssertEqual(detail.classResults?.marksDistributions?.first?.label, "5")
        XCTAssertEqual(detail.allFiles.map(\.name), ["scan.pdf", "work.pdf"])
        XCTAssertEqual(detail.allFiles.first?.stableID, "f1")
    }

    func testPointExpiredUsesPointDate() throws {
        let old = #"{"id":1,"value":".","point_date":"2020-01-01","date":"2026-12-01"}"#
        let fresh = #"{"id":2,"value":".","point_date":"2099-01-01","date":"2026-12-01"}"#
        let a = try JSONDecoder().decode(MarkDetailDTO.self, from: Data(old.utf8))
        let b = try JSONDecoder().decode(MarkDetailDTO.self, from: Data(fresh.utf8))
        XCTAssertTrue(a.isPointExpired)
        XCTAssertFalse(b.isPointExpired)
    }

    func testMissingOptionalFieldsDecode() throws {
        let detail = try JSONDecoder().decode(MarkDetailDTO.self, from: Data(#"{"id":1,"value":"4"}"#.utf8))
        XCTAssertEqual(detail.value, "4")
        XCTAssertTrue(detail.allFiles.isEmpty)
        XCTAssertNil(detail.classResults)
    }
}
