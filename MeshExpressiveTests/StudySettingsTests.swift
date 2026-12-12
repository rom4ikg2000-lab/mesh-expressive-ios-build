import XCTest
@testable import MeshExpressive

final class StudySettingsTests: XCTestCase {
    func testUnweightedAverageUsesAllLoadedMarksAndExcludesActivePoints() throws {
        let json = #"{"subject_id":1,"subject_name":"Алгебра","average":"4.75","count":3,"marks":[{"id":1,"value":"4","weight":1},{"id":2,"value":"5","weight":3},{"id":3,"value":"2","is_point":true,"point_date":"2099-01-01"}]}"#
        let subject = try JSONDecoder().decode(SubjectAverage.self, from: Data(json.utf8))
        let scoped = StudyPeriodResolver.scopeSubject(subject, period: nil, allMarks: [])
        XCTAssertEqual(scoped.applyingAverageMode(weighted: false, today: "2026-12-12").averageText, "4.50")
        XCTAssertEqual(scoped.applyingAverageMode(weighted: true).averageText, "4.75")
        let incomplete = ScopedSubjectSummary(subject: subject, averageText: "4.75", finalMark: nil, marks: Array(scoped.marks.prefix(1)), count: 3)
        XCTAssertEqual(incomplete.applyingAverageMode(weighted: false).averageText, "—")
    }
    func testCalculatedWeightedAverageExcludesActivePoint() throws {
        let json = #"{"subject_id":1,"subject_name":"Алгебра","marks":[{"id":1,"value":"5","weight":1},{"id":2,"value":"2","is_point":true,"point_date":"2026-12-20","weight":3}]}"#
        let subject = try JSONDecoder().decode(SubjectAverage.self, from: Data(json.utf8))
        XCTAssertEqual(StudyPeriodResolver.scopeSubject(subject, period: nil, allMarks: [], today: "2026-12-12").averageText, "5.00")
        XCTAssertEqual(StudyPeriodResolver.scopeSubject(subject, period: nil, allMarks: [], today: "2026-12-21").averageText, "2.75")
    }
    @MainActor func testWidgetDoesNotShowFinishedLessonsAndHonorsHiddenActivities() throws {
        let decoder = JSONDecoder()
        let events = try decoder.decode([CalendarEvent].self, from: Data(#"[{"id":1,"subject_name":"Алгебра","start_at":"2026-12-12T08:00:00","finish_at":"2026-12-12T08:45:00"},{"id":2,"subject_name":"Кружок","source":"AE","start_at":"2026-12-12T10:00:00","finish_at":"2026-12-12T10:45:00"}]"#.utf8))
        let diary = Diary()
        diary.lessons = events.map(Lesson.init(event:))
        let now = try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: 9)))
        var preferences = StudyPreferences()
        XCTAssertFalse(WidgetSnapshot.make(diary: diary, now: now, preferences: preferences).homeworkLoaded ?? true)
        diary.student = Student(id: 1, first_name: nil, last_name: nil, class_name: nil, contingent_guid: nil, class_unit_id: nil, class_level_id: nil)
        diary.loadedHomework = WeekRequest(student: 1, monday: SchoolWeek(containing: now).startKey)
        XCTAssertTrue(WidgetSnapshot.make(diary: diary, now: now, preferences: preferences).homeworkLoaded ?? false)
        diary.homeworkListError = "offline"
        XCTAssertFalse(WidgetSnapshot.make(diary: diary, now: now, preferences: preferences).homeworkLoaded ?? true)
        XCTAssertEqual(WidgetSnapshot.make(diary: diary, now: now, preferences: preferences).nextLesson?.subject, "Кружок")
        preferences.hideExtraActivities = true
        XCTAssertNil(WidgetSnapshot.make(diary: diary, now: now, preferences: preferences).nextLesson)
    }
    func testOldWidgetSnapshotWithoutHomeworkStateStillDecodes() throws {
        let json = #"{"studentName":"Ученик","className":"9А","average":"—","mealBalance":"—","followingLessons":[],"homeworkCount":0,"homeworkSubjects":[],"updatedAt":0}"#
        let snapshot = try JSONDecoder().decode(WidgetSnapshot.self, from: Data(json.utf8))
        XCTAssertNil(snapshot.homeworkLoaded)
    }
    func testExtraActivitiesMatchAndroidSources() throws {
        var lesson = try JSONDecoder().decode(Lesson.self, from: Data(#"{"id":1}"#.utf8))
        lesson.eventSource = "ae"
        XCTAssertTrue(lesson.isExtraActivity)
        lesson.eventSource = "EC"
        XCTAssertTrue(lesson.isExtraActivity)
        lesson.eventSource = "PLAN"
        XCTAssertFalse(lesson.isExtraActivity)
        lesson.eventSource = nil
        XCTAssertFalse(lesson.isExtraActivity)
    }
    func testOngoingLessonUsesStartEndAndCancellation() throws {
        let event = try JSONDecoder().decode(CalendarEvent.self, from: Data(#"{"id":7,"start_at":"2026-12-12T23:55:00","finish_at":"2026-12-13T00:05:00"}"#.utf8))
        var lesson = Lesson(event: event)
        let iso = ISO8601DateFormatter()
        let zone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        XCTAssertTrue(lesson.isOngoing(at: try XCTUnwrap(iso.date(from: "2026-12-13T00:00:00Z")), timeZone: zone))
        XCTAssertFalse(lesson.isOngoing(at: try XCTUnwrap(iso.date(from: "2026-12-13T00:05:00Z")), timeZone: zone))
        lesson.cancelled = true
        XCTAssertFalse(lesson.isOngoing(at: try XCTUnwrap(iso.date(from: "2026-12-13T00:00:00Z")), timeZone: zone))
    }

    func testScheduleAndHomeworkPreferencesChangeVisibleItems() throws {
        var extra = try JSONDecoder().decode(Lesson.self, from: Data(#"{"id":1}"#.utf8))
        extra.eventSource = "AE"
        let regular = try JSONDecoder().decode(Lesson.self, from: Data(#"{"id":2}"#.utf8))
        let done = try JSONDecoder().decode(Homework.self, from: Data(#"{"homework_entry_student_id":3,"is_done":true}"#.utf8))
        let active = try JSONDecoder().decode(Homework.self, from: Data(#"{"homework_entry_student_id":4,"is_done":false}"#.utf8))
        var preferences = StudyPreferences()
        XCTAssertEqual(preferences.visibleLessons([extra, regular]).count, 2)
        XCTAssertEqual(preferences.visibleHomeworks([done, active]).count, 2)
        preferences.hideExtraActivities = true
        preferences.hideCompletedHomework = true
        XCTAssertEqual(preferences.visibleLessons([extra, regular]).map(\.id), ["2"])
        XCTAssertEqual(preferences.visibleHomeworks([done, active]).map(\.id), [4])
    }

    func testHiddenEmptyDaysKeepSelectedAndToday() throws {
        let week = SchoolWeek(containing: Date())
        let selected = try XCTUnwrap(week.days.first)
        let today = week.days[1]
        let hasLessons = week.days[3]
        let visible = StudyPreferences.visibleWeekdays(week.days, dayKeysWithLessons: [SchoolWeek.key(hasLessons)], selected: selected, today: today, calendar: week.calendar)
        XCTAssertEqual(visible, [selected, today, hasLessons])
        XCTAssertEqual(StudyPreferences.visibleWeekdays(week.days, dayKeysWithLessons: nil, selected: selected), week.days)
    }

    func testConfiguredPeriodModesPreferRealPeriodsAndFallBackAcrossYear() {
        let quarter = StudyPeriodOption(id: "q", title: "1 четверть", shortTitle: "1", startDate: "2026-09-01", endDate: "2026-10-23", isCurrent: true)
        let semester = StudyPeriodOption(id: "s", title: "1 полугодие", shortTitle: "1", startDate: "2026-09-01", endDate: "2026-12-30", isCurrent: false)
        XCTAssertEqual(StudyPeriodResolver.applyMode(.semesters, periods: [quarter, semester], today: "2026-10-01").map(\.id), ["s"])
        let fallback = StudyPeriodResolver.applyMode(.trimesters, periods: [], today: "2027-02-01")
        XCTAssertEqual(fallback.count, 3)
        XCTAssertEqual(fallback[1].startDate, "2026-11-21")
        XCTAssertEqual(fallback[1].endDate, "2027-02-20")
        XCTAssertTrue(fallback[1].isCurrent)
        XCTAssertEqual(StudyPeriodResolver.applyMode(.modules, periods: [], today: "2026-09-01").count, 6)
        XCTAssertTrue(StudyPeriodResolver.applyMode(.quarters, periods: [], today: "invalid").isEmpty)
    }

    func testStarWorkCompletionMatchesAndroid() throws {
        let decoder = JSONDecoder()
        func work(_ json: String) throws -> GameWork { try decoder.decode(GameWork.self, from: Data(json.utf8)) }
        XCTAssertTrue(try work(#"{"id":"1","state":"WON"}"#).completed)
        XCTAssertFalse(try work(#"{"id":"2","state":"ACCESSIBLE","isPointsAvailable":true}"#).completed)
        XCTAssertEqual(try work(#"{"id":"2","state":"ACCESSIBLE","isPointsAvailable":true,"workSubType":{"id":1}}"#).periodLabel, "Задание дня")
        XCTAssertEqual(try work(#"{"id":"2","workSubType":{"id":2}}"#).periodLabel, "Задание недели")
        XCTAssertFalse(try work(#"{"id":"3","state":"ACCESSIBLE","materials":[{"externalId":"123"}]}"#).completed)
        XCTAssertTrue(try work(#"{"id":"4","isCompleted":true}"#).completed)
    }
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
