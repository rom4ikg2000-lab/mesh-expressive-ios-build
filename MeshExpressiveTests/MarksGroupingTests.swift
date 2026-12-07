import XCTest
@testable import MeshExpressive

// Группировка оценок: точки, сроки, фильтр по формам.
// Android-эталон: MarksScreen.kt (fixableMarks, dateMarksGroups).

final class MarksGroupingTests: XCTestCase {
    private func mark(
        _ id: Int64,
        _ value: String?,
        date: String?,
        form: String? = "Контрольная работа",
        subject: String = "Математика",
        weight: Double? = 1
    ) -> Mark {
        let payload: [String: Any] = [
            "id": id,
            "value": value as Any,
            "subject_name": subject,
            "date": date as Any,
            "control_form_name": form as Any,
            "weight": weight as Any,
            "subject_id": 1,
        ]
        let data = try! JSONSerialization.data(withJSONObject: payload)
        return try! JSONDecoder().decode(Mark.self, from: data)
    }

    func testPointLikeDetectsDotValues() {
        XCTAssertTrue(MarksGrouping.isPointLike(mark(1, ".", date: "2026-12-10")))
        XCTAssertTrue(MarksGrouping.isPointLike(mark(2, "5.", date: "2026-12-10")))
        XCTAssertFalse(MarksGrouping.isPointLike(mark(3, "5", date: "2026-12-10")))
        XCTAssertFalse(MarksGrouping.isPointLike(mark(4, nil, date: nil)))
    }

    func testExpiredPointsLeaveFixableList() {
        let today = "2026-12-07"
        let marks = [
            // Урок 2026-11-01 + 14 дней = 2026-11-15 — точка сгорела.
            mark(1, ".", date: "2026-11-01"),
            mark(2, ".", date: "2026-12-07"),
            mark(3, ".", date: "2026-12-20"),
            mark(4, "4", date: "2026-12-20"),
        ]
        // Сортировка Android: по дате точки (пустые в конце), затем по дате оценки вниз.
        XCTAssertEqual(MarksGrouping.fixable(marks, today: today).map(\.id), [3, 2])
        XCTAssertTrue(MarksGrouping.isExpired(marks[0], today: today))
        XCTAssertFalse(MarksGrouping.isExpired(marks[1], today: today))
        XCTAssertFalse(MarksGrouping.isExpired(marks[3], today: today))
    }

    func testPointExpiryHasTwoWeekGracePeriod() {
        let today = "2026-12-07"
        // Ровно 14 дней — ещё не сгорела: 2026-11-23 + 14 = 2026-12-07.
        XCTAssertFalse(MarksGrouping.isExpired(mark(1, ".", date: "2026-11-23"), today: today))
        // На день раньше — уже сгорела.
        XCTAssertTrue(MarksGrouping.isExpired(mark(2, ".", date: "2026-11-22"), today: today))
        // Дата с временем обрезается до дня.
        XCTAssertFalse(MarksGrouping.isExpired(mark(3, ".", date: "2026-11-23T18:40:00"), today: today))
    }

    func testFixableMarksAreDeduplicatedByID() {
        let today = "2026-12-07"
        let marks = [mark(7, ".", date: "2026-12-20"), mark(7, ".", date: "2026-12-20")]
        XCTAssertEqual(MarksGrouping.fixable(marks, today: today).count, 1)
    }

    func testGroupsSortDaysDescendingAndPointsFirst() {
        let marks = [
            mark(10, "4", date: "2026-12-01T10:00:00"),
            mark(11, "5", date: "2026-12-03T10:00:00"),
            mark(12, ".", date: "2026-12-03T09:00:00"),
            mark(13, "3", date: "2026-12-03T11:00:00"),
        ]
        let groups = MarksGrouping.groups(marks)
        XCTAssertEqual(groups.map(\.date), ["2026-12-03", "2026-12-01"])
        XCTAssertEqual(groups[0].marks.first?.id, 12)
        XCTAssertEqual(groups[0].marks.count, 3)
        XCTAssertEqual(groups[1].marks.first?.id, 10)
    }

    func testFormsAreUniqueAndSorted() {
        let marks = [
            mark(1, "5", date: "2026-12-01", form: "Диктант"),
            mark(2, "4", date: "2026-12-02", form: "Контрольная работа"),
            mark(3, "3", date: "2026-12-03", form: "Диктант"),
            mark(4, "2", date: "2026-12-04", form: nil),
        ]
        XCTAssertEqual(MarksGrouping.forms(marks), ["Диктант", "Контрольная работа"])
        XCTAssertTrue(MarksGrouping.matches(marks[0], value: nil))
        XCTAssertFalse(MarksGrouping.matches(marks[0], value: "4"))
    }

    func testEmptyMarksProduceNoGroups() {
        XCTAssertTrue(MarksGrouping.groups([]).isEmpty)
        XCTAssertTrue(MarksGrouping.fixable([], today: "2026-12-07").isEmpty)
        XCTAssertTrue(MarksGrouping.forms([]).isEmpty)
    }
}
