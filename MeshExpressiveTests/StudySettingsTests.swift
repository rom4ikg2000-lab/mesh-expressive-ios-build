import XCTest
@testable import MeshExpressive

final class StudySettingsTests: XCTestCase {
    func testTargetScoreClampAndParsing() {
        XCTAssertEqual(StudyPreferences.clampTarget(4.567), 4.57)
        XCTAssertEqual(StudyPreferences.clampTarget(1.0), 2.0)
        XCTAssertEqual(StudyPreferences.clampTarget(6.0), 5.0)
        XCTAssertEqual(StudyPreferences.parseTarget("4,65"), 4.65)
        XCTAssertEqual(StudyPreferences.parseTarget(" 3 "), 3.0)
        XCTAssertNil(StudyPreferences.parseTarget("5.01"))
        XCTAssertNil(StudyPreferences.parseTarget("abc"))
        XCTAssertNil(StudyPreferences.parseTarget(""))
    }

    func testFallbackModeDependsOnGrade() {
        XCTAssertEqual(StudyPreferences.fallbackMode(className: "10 А"), .semesters)
        XCTAssertEqual(StudyPreferences.fallbackMode(className: "11"), .semesters)
        XCTAssertEqual(StudyPreferences.fallbackMode(className: "9 Б"), .quarters)
        XCTAssertEqual(StudyPreferences.fallbackMode(className: ""), .quarters)
        XCTAssertEqual(StudyPreferences.fallbackMode(className: "Курс 2"), .quarters)
    }

    func testPeriodModeKeywordFiltersTitles() {
        var prefs = StudyPreferences()
        prefs.periodMode = .quarters
        XCTAssertTrue(prefs.matches(StudyPeriodOption(id: "1", title: "1 четверть", shortTitle: "1 четв.", startDate: "2026-09-01", endDate: "2026-10-23", isCurrent: true)))
        XCTAssertFalse(prefs.matches(StudyPeriodOption(id: "2", title: "1 полугодие", shortTitle: "1 полуг.", startDate: "2026-09-01", endDate: "2026-12-30", isCurrent: false)))

        prefs.periodMode = .auto
        XCTAssertTrue(prefs.matches(StudyPeriodOption(id: "2", title: "1 полугодие", shortTitle: "1 полуг.", startDate: "", endDate: "", isCurrent: false)))
    }

    func testStartTabMapsToTabIndex() {
        XCTAssertEqual(StartTab.dashboard.tabIndex, 0)
        XCTAssertEqual(StartTab.schedule.tabIndex, 1)
        XCTAssertEqual(StartTab.homework.tabIndex, 2)
        XCTAssertEqual(StartTab.marks.tabIndex, 3)
        XCTAssertEqual(StartTab.allCases.map(\.title), ["Главная", "Расписание", "Задания", "Оценки"])
    }

    func testPreferencesRoundTripThroughJSON() {
        var prefs = StudyPreferences()
        prefs.compactSchedule = true
        prefs.periodMode = .modules
        prefs.gpaTargetScore = 4.75
        prefs.startTab = .marks
        let data = try? JSONEncoder().encode(prefs)
        let decoded = data.flatMap { try? JSONDecoder().decode(StudyPreferences.self, from: $0) }
        XCTAssertEqual(decoded, prefs)
    }
}
