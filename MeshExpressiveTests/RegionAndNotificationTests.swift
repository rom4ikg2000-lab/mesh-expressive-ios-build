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
        XCTAssertEqual(custom?.apiSchoolUrl, "https://edu.example.ru")
        XCTAssertEqual(custom?.apiHost, "edu.example.ru")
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
}
