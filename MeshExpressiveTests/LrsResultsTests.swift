import XCTest
@testable import MeshExpressive

final class LrsResultsTests: XCTestCase {
    private func json(_ text: String) -> Data { Data(text.utf8) }

    func testParsesArrayOfResultsWithNumericStatuses() {
        let data = json("""
        [
          {"context": {"material_id": "mat-1"}, "status": 2, "recommended_mark": 5, "recommended_mark_scale": 5},
          {"context": {"material_id": "mat-2"}, "status": 1},
          {"context": {"material_id": "mat-3"}, "status": 0}
        ]
        """)
        let parsed = LrsParser.parse(data)
        XCTAssertEqual(parsed.count, 2)
        XCTAssertEqual(parsed["mat-1"]?.isDone, true)
        XCTAssertEqual(parsed["mat-1"]?.scoreText, "5/5")
        XCTAssertEqual(parsed["mat-2"]?.needsReview, true)
        XCTAssertNil(parsed["mat-3"])
    }

    func testParsesContentWrapperAndStringStatuses() {
        let data = json("""
        {"content": [
          {"context": {"material_id": "mat-9"}, "status": "allHomeworksChecked", "recommended_mark": 4.5, "recommended_mark_scale": 10},
          {"context": {"material_id": "mat-10"}, "status": "finalResults"}
        ]}
        """)
        let parsed = LrsParser.parse(data)
        XCTAssertEqual(parsed["mat-9"]?.isDone, true)
        XCTAssertEqual(parsed["mat-9"]?.scoreText, "4.5/10")
        XCTAssertEqual(parsed["mat-10"]?.needsReview, true)
    }

    func testKeepsBestScoreForSameMaterial() {
        let data = json("""
        [
          {"context": {"material_id": "m"}, "status": 2, "recommended_mark": 3, "recommended_mark_scale": 5},
          {"context": {"material_id": "m"}, "status": 2, "recommended_mark": 4, "recommended_mark_scale": 5},
          {"context": {"material_id": "m"}, "status": 2, "recommended_mark": 2, "recommended_mark_scale": 5}
        ]
        """)
        XCTAssertEqual(LrsParser.parse(data)["m"]?.scoreText, "4/5")
    }

    func testIgnoresEntriesWithoutMaterialIDOrStatus() {
        let data = json("""
        [
          {"context": {}, "status": 2},
          {"context": {"material_id": ""}, "status": 2},
          {"status": 2},
          "not an object"
        ]
        """)
        XCTAssertTrue(LrsParser.parse(data).isEmpty)
        XCTAssertTrue(LrsParser.parse(Data("мусор".utf8)).isEmpty)
    }

    func testFormatDropsTrailingZeroAndContextIsJSON() {
        XCTAssertEqual(LrsParser.format(5), "5")
        XCTAssertEqual(LrsParser.format(4.25), "4.2")
        let context = LrsParser.context(personGUID: "guid", workID: "42")
        let decoded = try? JSONSerialization.jsonObject(with: Data(context.utf8)) as? [String: Any]
        XCTAssertEqual(decoded?["person_id"] as? String, "guid")
        XCTAssertEqual(decoded?["work_id"] as? String, "42")
        XCTAssertEqual(decoded?["work_type"] as? Int, 1)
    }

    func testStatusLabels() {
        XCTAssertEqual(LrsStatusLabel.text(for: LrsMaterialStatus(isDone: true, needsReview: false, scoreText: "4/5", bestScore: 4)).label, "Выполнено · 4/5")
        XCTAssertEqual(LrsStatusLabel.text(for: LrsMaterialStatus(isDone: false, needsReview: true, scoreText: nil, bestScore: -1)).label, "На проверке")
        XCTAssertEqual(LrsStatusLabel.text(for: LrsMaterialStatus(isDone: false, needsReview: false, scoreText: "3/10", bestScore: 3)).label, "Результат 3/10")
        XCTAssertEqual(LrsStatusLabel.text(for: LrsMaterialStatus(isDone: false, needsReview: false, scoreText: nil, bestScore: -1)).label, "Не выполнено")
    }
}
