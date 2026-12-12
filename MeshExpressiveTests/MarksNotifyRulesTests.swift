import XCTest
@testable import MeshExpressive

// Правила уведомлений об оценках.
// Android-эталон: MarksNotificationManager.processDiffAndNotify.

final class MarksNotifyRulesTests: XCTestCase {
    private func subjects(_ json: String) throws -> [SubjectAverage] {
        try JSONDecoder().decode([SubjectAverage].self, from: Data(json.utf8))
    }

    private var enabled: MarksNotifySettings {
        var settings = MarksNotifySettings()
        settings.enabled = true
        settings.showGpaDelta = false
        return settings
    }

    func testNumericValueStripsDecorations() {
        XCTAssertEqual(MarksNotifyRules.numericValue("5."), 5)
        XCTAssertEqual(MarksNotifyRules.numericValue("2*"), 2)
        XCTAssertEqual(MarksNotifyRules.numericValue(" 4 "), 4)
        XCTAssertNil(MarksNotifyRules.numericValue("."))
        XCTAssertNil(MarksNotifyRules.numericValue("6"))
        XCTAssertNil(MarksNotifyRules.numericValue(nil))
    }

    func testNewPointAndNewMarkGoToDifferentChannels() throws {
        let old = try subjects(#"[{"subject_id":1,"subject_name":"Алгебра","average":"4.00","count":1,"marks":[{"id":1,"value":"4","subject_name":"Алгебра","date":"2026-12-01"}]}]"#)
        let new = try subjects("""
        [{"subject_id":1,"subject_name":"Алгебра","average":"4.33","count":3,"marks":[
          {"id":1,"value":"4","subject_name":"Алгебра","date":"2026-12-01"},
          {"id":2,"value":"5","subject_name":"Алгебра","date":"2026-12-02","control_form_name":"Диктант"},
          {"id":3,"value":".","subject_name":"Алгебра","date":"2026-12-20"}
        ]}]
        """)
        let events = MarksNotifyRules.diff(old: old, new: new, settings: enabled, today: "2026-12-07")
        XCTAssertEqual(events.count, 2)
        XCTAssertEqual(events[0].title, "Алгебра: оценка 5")
        XCTAssertEqual(events[0].channel, .updates)
        XCTAssertTrue(events[0].body.contains("Диктант"))
        XCTAssertEqual(events[1].channel, .alerts)
        XCTAssertTrue(events[1].title.contains("точка"))
    }

    func testCorrectionShowsTransition() throws {
        let old = try subjects(#"[{"subject_id":1,"subject_name":"Алгебра","average":"3.00","count":1,"marks":[{"id":9,"value":"2.","subject_name":"Алгебра","date":"2026-12-01"}]}]"#)
        let new = try subjects(#"[{"subject_id":1,"subject_name":"Алгебра","average":"5.00","count":1,"marks":[{"id":9,"value":"5","subject_name":"Алгебра","date":"2026-12-01"}]}]"#)
        let events = MarksNotifyRules.diff(old: old, new: new, settings: enabled, today: "2026-12-07")
        XCTAssertEqual(events.first?.title, "Алгебра: исправлено 2. → 5")
    }

    func testAllowedValuesFilterOutDisabledMarks() throws {
        let old = try subjects(#"[{"subject_id":1,"subject_name":"Физика","average":"4.00","count":1,"marks":[{"id":1,"value":"4","subject_name":"Физика","date":"2026-12-01"}]}]"#)
        let new = try subjects(#"[{"subject_id":1,"subject_name":"Физика","average":"4.00","count":2,"marks":[{"id":1,"value":"4","subject_name":"Физика","date":"2026-12-01"},{"id":2,"value":"3","subject_name":"Физика","date":"2026-12-02"}]}]"#)
        var settings = enabled
        settings.allowedValues = [4, 5]
        XCTAssertTrue(MarksNotifyRules.diff(old: old, new: new, settings: settings, today: "2026-12-07").isEmpty)
    }

    func testFinalMarkAndDisabledToggle() throws {
        let old = try subjects(#"[{"subject_id":1,"subject_name":"История","average":"4.00","count":1}]"#)
        let new = try subjects(#"[{"subject_id":1,"subject_name":"История","average":"4.00","count":1,"fixed_value":"5"}]"#)
        let events = MarksNotifyRules.diff(old: old, new: new, settings: enabled, today: "2026-12-07")
        XCTAssertEqual(events.first?.title, "История: итог 5")
        var settings = enabled
        settings.enabled = false
        XCTAssertTrue(MarksNotifyRules.diff(old: old, new: new, settings: settings, today: "2026-12-07").isEmpty)
    }

    func testEffectiveAverageIgnoresFreshPointsAndHonoursWeights() throws {
        let json = """
        [{"subject_id":1,"subject_name":"Алгебра","average":"3.00","count":3,"marks":[
          {"id":1,"value":"5","subject_name":"Алгебра","date":"2026-12-01","weight":1},
          {"id":2,"value":"3","subject_name":"Алгебра","date":"2026-12-02","weight":3},
          {"id":3,"value":".","subject_name":"Алгебра","date":"2026-12-20"}
        ]}]
        """
        let subject = try XCTUnwrap(subjects(json).first)
        XCTAssertEqual(MarksNotifyRules.effectiveAverage(subject, weighted: false, today: "2026-12-07"), 4, accuracy: 0.001)
        XCTAssertEqual(MarksNotifyRules.effectiveAverage(subject, weighted: true, today: "2026-12-07"), 3.5, accuracy: 0.001)
    }

    func testGpaDeltaFormatting() {
        var settings = enabled
        settings.showGpaDelta = true
        XCTAssertEqual(MarksNotifyRules.gpaDelta(old: 4.33, new: 4.5, settings: settings), " • Ср. балл: 4.33 → 4.50 ↑")
        XCTAssertEqual(MarksNotifyRules.gpaDelta(old: 4.5, new: 4.2, settings: settings), " • Ср. балл: 4.50 → 4.20 ↓")
        XCTAssertEqual(MarksNotifyRules.gpaDelta(old: 0, new: 4.2, settings: settings), " • Ср. балл: 4.20")
        settings.showGpaDelta = false
        XCTAssertEqual(MarksNotifyRules.gpaDelta(old: 4.3, new: 4.5, settings: settings), "")
    }

    func testExpiringPointsWithinTwoDays() throws {
        let json = """
        [{"subject_id":1,"subject_name":"Геометрия","average":"4.00","count":2,"marks":[
          {"id":1,"value":".","subject_name":"Геометрия","date":"2026-12-01","point_date":"2026-12-08"},
          {"id":2,"value":".","subject_name":"Геометрия","date":"2026-11-20","point_date":"2026-12-01"},
          {"id":3,"value":".","subject_name":"Геометрия","date":"2026-12-02","point_date":"2026-12-30"}
        ]}]
        """
        let subject = try subjects(json)
        let points = MarksNotifyRules.expiringPoints(subject, today: "2026-12-07", days: 2)
        XCTAssertEqual(points.count, 1)
        let event = try XCTUnwrap(MarksNotifyRules.expiringEvent(points))
        XCTAssertEqual(event.title, "Скоро истекают точки (1)")
        XCTAssertTrue(event.body.contains("Геометрия"))
        XCTAssertNil(MarksNotifyRules.expiringEvent([]))
    }

    func testTestEventRespectsTextToggles() {
        var settings = MarksNotifySettings()
        settings.showDetails = true
        settings.showGpaDelta = true
        XCTAssertTrue(MarksNotifyRules.testEvent(settings: settings).body.contains("вес ×1.5"))
        settings.showDetails = false
        settings.showGpaDelta = false
        XCTAssertEqual(MarksNotifyRules.testEvent(settings: settings).body, "Оценка изменена")
    }
}
