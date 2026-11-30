import XCTest
@testable import MeshExpressive

final class GradeForecastTests: XCTestCase {
    func testRequiredFivesAtBoundary() {
        let totals = GradeTotals(sum: 16, weight: 5)
        XCTAssertEqual(totals.required(value: 5, markWeight: 1, threshold: 4.0), 4)
        XCTAssertEqual(totals.required(value: 5, markWeight: 2, threshold: 4.0), 2)
        XCTAssertNil(totals.required(value: 4, markWeight: 1, threshold: 4.0))
        XCTAssertNil(totals.required(value: 5, markWeight: 1, threshold: 5))
    }

    func testMarginAndUnknownBase() {
        XCTAssertEqual(GradeTotals(sum: 20, weight: 4).margin(value: 2, threshold: 4), 2)
        XCTAssertNil(GradeTotals(sum: 0, weight: 0).required(value: 5, markWeight: 1, threshold: 3))
        XCTAssertNil(GradeTotals(sum: 6, weight: 2).margin(value: 2, threshold: 4))
    }

    func testSchoolThresholdsRequireThreeIncreasingValues() throws {
        let json = #"{"rounding_limits_for_estimates_for_3":2.7,"rounding_limits_for_estimates_for_4":3.8,"rounding_limits_for_estimates_for_5":4.8}"#
        let limits = try JSONDecoder().decode(GradeThresholds.self, from: Data(json.utf8))
        XCTAssertTrue(limits.valid)
        XCTAssertEqual(limits.steps.first?.threshold, 4.8)
        XCTAssertFalse(GradeThresholds(three: 3.4, four: 3.2, five: 4.8).valid)
    }
}
