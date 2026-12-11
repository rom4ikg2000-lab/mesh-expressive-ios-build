import XCTest
@testable import MeshExpressive

final class ServiceTests: XCTestCase {
    func testScenarioUsesWeightsAndKeepsExistingMarksIntact() throws {
        let marks = try JSONDecoder().decode([Mark].self, from: Data(#"[{"id":1,"value":"2","weight":2},{"id":2,"value":"5"},{"id":3,"value":"НВ"}]"#.utf8))
        // «НВ» не число — в расчёт не идёт, как и в Android (`effectiveValue`).
        let subject = SubjectJournal(subject: "", subjectID: 0, averageMark: 0, marks: marks.map(JournalMark.init))
        var existing = MarkSimulationEngine.initialMarks(for: subject)
        XCTAssertEqual(subject.effectiveAverage(weighted: true), 3, accuracy: 1e-9)

        existing[0].overrideValue = 4
        existing[1].isExcluded = true
        var virtual = [VirtualMark(id: 1, value: 2, weight: 2)]
        // (4*2 + 2*2) / 4 = 3 — подстановка, исключение и добавка компенсируют друг друга.
        var result = MarkSimulationEngine.calculate(
            subject: subject, existingMarks: existing, virtualMarks: virtual,
            showWeighted: true, limits: .standard
        )
        XCTAssertEqual(result.simAverage, 3, accuracy: 1e-9)

        existing[1].isExcluded = false
        result = MarkSimulationEngine.calculate(
            subject: subject, existingMarks: existing, virtualMarks: virtual,
            showWeighted: false, limits: .standard
        )
        // Без весов: (4 + 5 + 2) / 3 = 11/3.
        XCTAssertEqual(result.simAverage, 11.0 / 3.0, accuracy: 1e-9)
        XCTAssertEqual(marks.first?.value, "2")
    }
    func testMaterialSummaryHandlesBothShapesAndDeduplicatesRequests() throws {
        let json = #"[{"selected_mode":"execute","uuids":["a","a",null]},{"uuids":["b"]},{"amount":2},9]"#
        let summary = try JSONDecoder().decode(HomeworkMaterialSummary.self, from: Data(json.utf8))
        XCTAssertEqual(summary.count, 6)
        XCTAssertTrue(summary.hasDigital)
        XCTAssertEqual(summary.references.map(\.uuid), ["a", "b"])
        XCTAssertEqual(summary.references.map(\.mode), ["execute", "learn"])
        let count = try JSONDecoder().decode(HomeworkMaterialSummary.self, from: Data("3".utf8))
        XCTAssertEqual(count.count, 3)
        XCTAssertFalse(count.hasDigital)
    }

    func testRankKeepsOverallAndMonthlyPlacesSeparate() throws {
        let data = Data(#"[{"personId":"student","rank":{"rankPlace":2,"rankPlace30":4,"averageMarkFive30":4.2}}]"#.utf8)
        let rank = try XCTUnwrap(JSONDecoder().decode([ClassRank].self, from: data).first?.rank)
        XCTAssertEqual(rank.rankPlace, 2)
        XCTAssertEqual(rank.rankPlace30, 4)
        XCTAssertEqual(rank.averageMarkFive30, 4.2)
    }

    func testWorkAliasesAndExecutableMaterial() throws {
        let json = #"{"content":[{"id":"w","title":"Название","coinsCount":8,"materials":[{"externalId":"m"}]}]}"#
        let work = try XCTUnwrap(JSONDecoder().decode(WorkPage.self, from: Data(json.utf8)).content.first)
        XCTAssertEqual(work.label, "Название")
        XCTAssertEqual(work.coinsCount, 8)
        XCTAssertEqual(work.materials?.first?.externalId, "m")
    }

    func testExamAndDiagnosticResponses() throws {
        let exams = Data(#"{"data":[{"id":4,"primaryMarkValue":0,"examResult":{"scoreB":3}}]}"#.utf8)
        let exam = try XCTUnwrap(JSONDecoder().decode(PortfolioData<ExamRecord>.self, from: exams).data.first)
        XCTAssertEqual(exam.primaryMarkValue, 0)
        XCTAssertEqual(exam.examResult?.scoreB, 3)
        let diagnostics = Data(#"{"data":[{"learningYear":"2025/26","independentDiagnosticRating":[{"ratingClass":{"studentPlace":8}}]}]}"#.utf8)
        let years = try JSONDecoder().decode(PortfolioData<DiagnosticYear>.self, from: diagnostics).data
        XCTAssertEqual(years.first?.independentDiagnosticRating?.first?.ratingClass?.studentPlace, 8)
    }

    func testWebLinksAllowRelativeSchoolLinksAndRejectLocalSchemes() {
        let base = URL(string: "https://school.mos.ru")
        XCTAssertEqual(webLink("/material/1", relativeTo: base)?.absoluteString, "https://school.mos.ru/material/1")
        XCTAssertNil(webLink("file:///private/item", relativeTo: base))
        XCTAssertNil(webLink("javascript:alert(1)", relativeTo: base))
    }
}
