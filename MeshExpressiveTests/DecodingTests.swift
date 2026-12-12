import XCTest
@testable import MeshExpressive

final class DecodingTests: XCTestCase {
    func testLessonIDsCanBeNumbersOrStrings() throws {
        let decoder = JSONDecoder()
        let numeric = try decoder.decode(Lesson.self, from: Data(#"{"id":42,"subject_name":"Математика"}"#.utf8))
        let textual = try decoder.decode(Lesson.self, from: Data(#"{"id":"42","subject_name":"Математика"}"#.utf8))
        XCTAssertEqual(numeric.id, "42")
        XCTAssertEqual(textual.id, "42")
        XCTAssertEqual(numeric.subject_name, "Математика")
    }
    func testProfileDecodesOptionalChildFields() throws {
        let json = #"{"profile":{"id":101},"children":[{"id":202,"first_name":"Анна"}]}"#
        let result = try JSONDecoder().decode(ProfileResponse.self, from: Data(json.utf8))
        XCTAssertEqual(result.profile?.id, 101)
        XCTAssertEqual(result.children?.first?.id, 202)
    }
    func testHomeworkDecodesAttachments() throws {
        let json = #"{"homework_entry_student_id":8,"attachments":[{"id":3,"name":"решение.pdf"}]}"#
        let result = try JSONDecoder().decode(Homework.self, from: Data(json.utf8))
        XCTAssertEqual(result.attachments?.first?.name, "решение.pdf")
    }
    func testEventCalendarMapsSchedule() throws {
        let json = #"{"response":[{"id":7,"source":"PLAN","subject_name":"История","start_at":"2026-11-30T09:15:00","finish_at":"2026-11-30T10:00:00"}]}"#
        let event = try XCTUnwrap(JSONDecoder().decode(CalendarEvents.self, from: Data(json.utf8)).response?.first)
        let lesson = Lesson(event: event)
        XCTAssertEqual(lesson.id, "7")
        XCTAssertEqual(lesson.subject_name, "История")
        XCTAssertEqual(lesson.begin_time, "09:15")
        XCTAssertEqual(lesson.eventSource, "PLAN")
    }
    func testLessonCalendarKeepsAndroidScheduleDetails() throws {
        let json = #"{"id":7,"subject_name":"Алгебра","course_lesson_type":"THEMATIC_TEST","lesson_form":{"name":"Контрольная"},"lesson_theme":"Уравнения","homework":{"descriptions":["Параграф 5"],"total_count":1},"marks":[{"value":"4","weight":2}]}"#
        let event = try JSONDecoder().decode(CalendarEvent.self, from: Data(json.utf8))
        let lesson = Lesson(event: event)
        XCTAssertTrue(lesson.isControlWork)
        XCTAssertEqual(lesson.lessonFormName, "Контрольная")
        XCTAssertEqual(lesson.topic, "Уравнения")
        XCTAssertEqual(lesson.homeworkPreview, "Параграф 5")
        XCTAssertEqual(lesson.marks.first?.value, "4")
        XCTAssertEqual(lesson.marks.first?.weight, 2)
    }
    func testLessonMarkCanBeNumericOrString() throws {
        let numeric = try JSONDecoder().decode(LessonMark.self, from: Data(#"{"value":4.5,"weight":1.5}"#.utf8))
        let integer = try JSONDecoder().decode(LessonMark.self, from: Data(#"{"value":5}"#.utf8))
        let point = try JSONDecoder().decode(LessonMark.self, from: Data(#"{"value":"2."}"#.utf8))
        XCTAssertEqual(numeric.value, "4.5")
        XCTAssertEqual(integer.value, "5")
        XCTAssertEqual(point.value, "2.")
    }
    func testEventDetailMapsHomeworkAndTeacher() throws {
        let json = #"{"id":7,"teacher":{"first_name":"Анна","last_name":"Иванова"},"homework":{"descriptions":["Прочитать параграф"],"total_count":1,"execute_count":1},"marks":[{"value":"5","weight":2}]}"#
        let event = try JSONDecoder().decode(CalendarEvent.self, from: Data(json.utf8))
        let detail = LessonDetail(event: event)
        XCTAssertEqual(detail.teacher?.last_name, "Иванова")
        XCTAssertEqual(detail.lesson_homeworks?.first?.homework, "Прочитать параграф")
        XCTAssertEqual(detail.lesson_homeworks?.first?.is_done, true)
        XCTAssertEqual(detail.marks?.first?.value, "5")
    }
    func testVisitWindowsHaveAtMostSevenDaysAndNoOverlap() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let end = calendar.date(from: DateComponents(year: 2026, month: 11, day: 30))!
        let windows = visitDateWindows(ending: end, calendar: calendar)
        XCTAssertEqual(windows.count, 4)
        for (index, window) in windows.enumerated() {
            XCTAssertEqual(calendar.dateComponents([.day], from: window.0, to: window.1).day, 6)
            if index > 0 { XCTAssertEqual(calendar.dateComponents([.day], from: window.1, to: windows[index - 1].0).day, 1) }
        }
    }
    func testMarksSelectSubjectIDAndNameFallback() throws {
        let decoder = JSONDecoder()
        let subject = try decoder.decode(SubjectAverage.self, from: Data(#"{"subject_id":5,"subject_name":"Алгебра"}"#.utf8))
        let records = try decoder.decode([Mark].self, from: Data(#"[{"id":1,"subject_id":5,"value":"5"},{"id":2,"subject_id":9,"subject_name":"Алгебра","value":"2"},{"id":3,"subject_name":"алгебра","value":"4"}]"#.utf8))
        XCTAssertEqual(marksForSubject(subject, from: records).map(\.id), [1, 3])
    }
}

