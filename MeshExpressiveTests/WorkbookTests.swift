import XCTest
@testable import MeshExpressive

final class WorkbookTests: XCTestCase {
    func testWorkDecodesMarksAndFiles() throws {
        let json = #"""
        {
          "studentWorkId": 1,
          "lessonScheduleItemId": 2,
          "lessonDate": "2026-12-01T00:00:00",
          "lessonTopic": "Дроби",
          "subject": {"id": 10, "name": "Математика"},
          "workType": "CONTROL_WORK",
          "marks": [{"id": 5, "isPoint": false, "pointDate": "2026-12-02", "values": [{"gradeOrigin": "5"}]}],
          "workFiles": [{"fileUuid": "f1", "fileName": "rabota.pdf", "size": 2048, "extension": "pdf", "orderNumber": 2, "fileLink": "/files/f1"}],
          "taskFiles": [{"fileUuid": "f2", "fileName": "zadanie.pdf", "orderNumber": 1, "fileLink": "/files/f2"}]
        }
        """#
        let work = try JSONDecoder().decode(WorkbookWork.self, from: Data(json.utf8))
        XCTAssertEqual(work.subjectTitle, "Математика")
        XCTAssertEqual(work.typeTitle, "Контрольная работа")
        XCTAssertEqual(work.topic, "Дроби")
        XCTAssertEqual(work.markText, "5")
        XCTAssertEqual(work.allFiles.map(\.name), ["zadanie.pdf", "rabota.pdf"])
        XCTAssertEqual(work.dateKey, "2026-12-01")
    }

    func testSubjectDecodesNumericAndStringIDs() throws {
        let numeric = try JSONDecoder().decode(WorkbookSubject.self, from: Data(#"{"id":42,"name":"Физика"}"#.utf8))
        let textual = try JSONDecoder().decode(WorkbookSubject.self, from: Data(#"{"id":"43","name":"Химия"}"#.utf8))
        XCTAssertEqual(numeric.id, 42)
        XCTAssertEqual(textual.id, 43)
    }

    func testPeriodPicksCurrentByDate() throws {
        let json = #"""
        [
          {"id":"p1","name":"I четверть","startDate":"2026-09-01","endDate":"2026-10-25"},
          {"id":"p2","name":"II четверть","startDate":"2026-11-05","endDate":"2026-12-28"}
        ]
        """#
        let periods = try JSONDecoder().decode([WorkbookPeriod].self, from: Data(json.utf8))
        let current = WorkbookPeriod.current(periods, today: "2026-12-07")
        XCTAssertEqual(current?.id, "p2")
        XCTAssertEqual(WorkbookPeriod.current(periods, today: "2027-01-10")?.id, "p2")
    }

    func testWorkTypeFallback() {
        XCTAssertEqual(WorkbookWorkType(raw: nil).title, "Проверочная работа")
        XCTAssertEqual(WorkbookWorkType(raw: "control_work").title, "Контрольная работа")
        XCTAssertEqual(WorkbookWorkType(raw: "INDEPENDENT_WORK").title, "Проверочная работа")
    }

    func testMagnitudeOfMarkWithCriterion() throws {
        let json = #"{"id":7,"values":[{"gradeOrigin":"4","criterionName":"Оформление"}]}"#
        let mark = try JSONDecoder().decode(WorkbookMark.self, from: Data(json.utf8))
        XCTAssertEqual(mark.display, "4")
        XCTAssertEqual(mark.criterion, "Оформление")
    }
}
