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
}

