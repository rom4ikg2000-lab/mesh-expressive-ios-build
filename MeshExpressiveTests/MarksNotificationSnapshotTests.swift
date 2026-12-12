import XCTest
@testable import MeshExpressive

final class MarksNotificationSnapshotTests: XCTestCase {
    func testCalculatorUsesMarksFromSelectedPeriod() throws {
        let json = #"{"subject_id":1,"subject_name":"Алгебра","marks":[{"id":1,"value":"2"}]}"#
        let subject = try JSONDecoder().decode(SubjectAverage.self, from: Data(json.utf8))
        let selected = try JSONDecoder().decode(Mark.self, from: Data(#"{"id":2,"value":"5"}"#.utf8))
        let journal = SubjectJournal(subject, extra: [selected], preferExtra: true)
        XCTAssertEqual(journal.marks.map(\.id), ["2"])
    }
    func testPointMetadataSurvivesSnapshotAndDrivesExpiry() throws {
        let json = #"{"id":9,"value":"2","is_point":true,"point_date":"2026-12-14T18:00:00","is_exam":true,"comment":"Исправить","created_at":"2026-12-01T10:00:00"}"#
        let mark = try JSONDecoder().decode(Mark.self, from: Data(json.utf8))
        let restored = try JSONDecoder().decode(Mark.self, from: JSONEncoder().encode(mark))
        let journal = JournalMark(restored)
        XCTAssertTrue(journal.hasPointMarker)
        XCTAssertTrue(journal.isExam)
        XCTAssertEqual(journal.comment, "Исправить")
        XCTAssertEqual(journal.createdAt, "2026-12-01T10:00:00")
        XCTAssertEqual(journal.pointDeadline(), "2026-12-14")
        XCTAssertFalse(journal.isPointExpired(today: "2026-12-14"))
        XCTAssertTrue(journal.isPointExpired(today: "2026-12-15"))
        XCTAssertTrue(MarksNotifyRules.isPoint(restored))
    }

    func testPointDeadlineFallbackAndInvalidDate() throws {
        let fallback = try JSONDecoder().decode(Mark.self, from: Data(#"{"id":1,"value":".","date":"2026-12-01"}"#.utf8))
        let invalid = try JSONDecoder().decode(Mark.self, from: Data(#"{"id":2,"is_point":true,"point_date":"2026-02-31"}"#.utf8))
        XCTAssertEqual(JournalMark(fallback).pointDeadline(), "2026-12-15")
        XCTAssertNil(JournalMark(invalid).pointDeadline())
    }

    func testExpiringPointsUsePointDeadlineAndSuppliedToday() throws {
        let json = #"[{"subject_name":"Алгебра","marks":[{"id":1,"is_point":true,"point_date":"2030-01-03","date":"2029-12-01"},{"id":2,"is_point":true,"point_date":"2030-01-04"}]}]"#
        let subjects = try JSONDecoder().decode([SubjectAverage].self, from: Data(json.utf8))
        let points = MarksNotifyRules.expiringPoints(subjects, today: "2030-01-01", days: 2)
        XCTAssertEqual(points.map { $0.mark.id }, [1])
    }
    func testSubjectSnapshotRoundTripsMarksAndPeriods() throws {
        let json = #"[{"subject_id":1,"subject_name":"Математика","average":"4.5","marks":[{"id":9,"value":"5"}],"periods":[{"title":"Четверть","marks":[{"id":10,"value":"4"}]}]}]"#
        let subjects = try JSONDecoder().decode([SubjectAverage].self, from: Data(json.utf8))
        let restored = try JSONDecoder().decode([SubjectAverage].self, from: JSONEncoder().encode(subjects))
        XCTAssertEqual(restored.first?.marks?.first?.value, "5")
        XCTAssertEqual(restored.first?.periods?.first?.marks?.first?.value, "4")
    }
}
