import XCTest
@testable import MeshExpressive

final class RegionAndNotificationTests: XCTestCase {
    func testRegionRewritingForSchoolAndCollege() {
        let school = RegionRegistry.moscow
        XCTAssertEqual(RegionRegistry.rewritePath("marks", for: school), "/api/family/mobile/v1/marks")
        XCTAssertEqual(RegionRegistry.rewritePath("/api/ej/core/family/v1/periods_schedules", for: school), "/api/ej/core/family/v1/periods_schedules")
        XCTAssertEqual(RegionRegistry.rewritePath("/api/eventcalendar/v1/api/events", for: school), "/api/eventcalendar/v1/api/events")

        let college = RegionRegistry.moscowCollege
        XCTAssertTrue(college.isCollege)
        XCTAssertEqual(college.deeplinkScheme, "diary-po")
        XCTAssertEqual(RegionRegistry.rewritePath("student-card", for: college), "/api/profeducation/family/mobile/v1/student-card")
        XCTAssertEqual(RegionRegistry.rewritePath("/api/ej/core/family/v1/academic_years", for: college), "/api/profeducation/core/family/v1/academic_years")
        XCTAssertEqual(RegionRegistry.rewritePath("/api/ej/acl/v1/mod-acl/users/profile_info", for: college), "/api/ej/acl/v1/mod-acl/users/profile_info")
        XCTAssertEqual(RegionRegistry.rewritePath("/api/eventcalendar/v1/api/events", for: college), "/api/profeducation/eventcalendar/v1/api/events")
    }

    func testCustomRegionNormalization() {
        XCTAssertNil(RegionRegistry.custom(url: "   "))
        let custom = RegionRegistry.custom(url: "edu.example.ru/login")
        // Путь, порт и схема больше не теряются — кастомный сервер может жить
        // не в корне на 443, например http://192.168.1.10:8080/mes.
        XCTAssertEqual(custom?.apiSchoolUrl, "https://edu.example.ru/login")
        XCTAssertEqual(custom?.apiHost, "edu.example.ru")
        XCTAssertEqual(RegionRegistry.custom(url: "http://192.168.1.10:8080/mes")?.apiSchoolUrl, "http://192.168.1.10:8080/mes")
    }

    func testNotificationQuietHoursAndDeduplicationAndDiff() throws {
        var prefs = NotificationPreferences()
        prefs.quietHoursEnabled = true
        prefs.quietStartHour = 22
        prefs.quietEndHour = 7

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 10800)!
        let night = cal.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 23, minute: 30))!
        let day = cal.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 14, minute: 0))!
        XCTAssertTrue(NotificationCenterHelper.isQuietHour(date: night, prefs: prefs, calendar: cal))
        XCTAssertFalse(NotificationCenterHelper.isQuietHour(date: day, prefs: prefs, calendar: cal))

        let items = try JSONDecoder().decode([ServerNotificationItem].self, from: Data(#"[{"id":1,"title":"Оценка","text":"5 по физике"},{"id":2,"title":"ДЗ","text":"Новое задание"}]"#.utf8))
        let filtered = NotificationCenterHelper.filterUnseen(items, seenIDs: ["1"])
        XCTAssertEqual(filtered.map(\.effectiveID), ["2"])

        let oldSubjects = try JSONDecoder().decode([SubjectAverage].self, from: Data(#"[{"subject_id":1,"subject_name":"Алгебра","average":"4.20","count":5}]"#.utf8))
        let newSubjects = try JSONDecoder().decode([SubjectAverage].self, from: Data(#"[{"subject_id":1,"subject_name":"Алгебра","average":"4.33","count":6,"fixed_value":"4"}]"#.utf8))
        let oldSnap = NotificationCenterHelper.buildSnapshot(from: oldSubjects)
        let changes = NotificationCenterHelper.detectMarkChanges(oldSnapshot: oldSnap, newSubjects: newSubjects)
        XCTAssertEqual(changes.count, 1)
        XCTAssertTrue(changes[0].change.contains("4.33"))
    }

    func testBirthdayNotificationFilteringExcludesSelfAndDeduplicates() throws {
        let json = """
        [
          {"id": 1, "gamificationId": "ME", "firstName": "Иван", "lastName": "Петров", "isBirthdayToday": true},
          {"id": 2, "gamificationId": "G2", "firstName": "Анна", "lastName": "Сидорова", "isBirthdayToday": true},
          {"id": 3, "gamificationId": "G3", "firstName": "Олег", "lastName": "Козлов", "isBirthdayToday": false}
        ]
        """
        let persons = try JSONDecoder().decode([PersonSearchItemDTO].self, from: Data(json.utf8))
        let names = NotificationCenterHelper.birthdayNames(from: persons, selfGamificationID: "ME")
        XCTAssertEqual(names, ["Сидорова Анна"])
    }

    func testGosuslugiIntervalAndDatamartMapping() throws {
        let date = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-11-30T10:00:00Z"))
        let interval = GosuslugiIntervalHelper.intervalID(for: date, timeZone: TimeZone(secondsFromGMT: 10800)!)
        XCTAssertEqual(interval.count, 6)

        let datamartJSON = """
        [
          {
            "obj_type": "student_lessons",
            "data_status": "ok",
            "data": [
              {"lesson_id": "101", "subject_name": "Биология", "start_datetime": "2026-11-30T09:00:00", "end_datetime": "2026-11-30T09:45:00", "cabinet": "205", "skipping_id": "s1", "type_value": 1}
            ]
          },
          {
            "obj_type": "student_homeworks_materials",
            "data_status": "ok",
            "data": [
              {"homeworks_id": 202, "subject_name": "Биология", "text": "Параграф 12", "plan_ready_date": "2026-12-01"}
            ]
          },
          {
            "obj_type": "student_marks",
            "data_status": "ok",
            "data": [
              {"marks_id": 303, "subject_name": "Биология", "mark_value_1": "5", "date": "2026-11-30", "weight": 1.0}
            ]
          },
          {
            "obj_type": "student_ymarks",
            "data_status": "ok",
            "data": [
              {"subject_name": "Биология", "final_fact": "5"}
            ]
          }
        ]
        """
        let responses = try JSONDecoder().decode([EpguDatamartResponse].self, from: Data(datamartJSON.utf8))
        let lessons = GosuslugiMapper.mapLessons(from: responses)
        XCTAssertEqual(lessons.count, 1)
        XCTAssertEqual(lessons[0].subject_name, "Биология")
        XCTAssertEqual(lessons[0].begin_time, "09:00")

        let homeworks = GosuslugiMapper.mapHomeworks(from: responses)
        XCTAssertEqual(homeworks.count, 1)
        XCTAssertEqual(homeworks[0].description, "Параграф 12")

        let marks = GosuslugiMapper.mapMarks(from: responses)
        XCTAssertEqual(marks.count, 1)
        XCTAssertEqual(marks[0].value, "5")

        let subjects = GosuslugiMapper.mapSubjects(from: responses, marks: marks)
        XCTAssertEqual(subjects.first?.fixed_value, "5")

        let attendance = GosuslugiMapper.mapAttendance(from: responses)
        XCTAssertEqual(attendance.count, 1)
        XCTAssertTrue(attendance[0].description?.contains("Болезнь") == true)
    }
}
