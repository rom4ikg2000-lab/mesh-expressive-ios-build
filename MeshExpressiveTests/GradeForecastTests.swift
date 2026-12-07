import XCTest
@testable import MeshExpressive

final class GradeForecastTests: XCTestCase {
    func testRequiredFivesAtBoundary() {
        XCTAssertEqual(MarkSimulationEngine.neededSameMarks(sum: 16, weight: 5, markValue: 5, markWeight: 1, threshold: 4.0), 4)
        XCTAssertEqual(MarkSimulationEngine.neededSameMarks(sum: 16, weight: 5, markValue: 5, markWeight: 2, threshold: 4.0), 2)
        // Четвёрки порог 4.0 не двигают: знаменатель нулевой.
        XCTAssertEqual(MarkSimulationEngine.neededSameMarks(sum: 16, weight: 5, markValue: 4, markWeight: 1, threshold: 4.0), -1)
        XCTAssertEqual(MarkSimulationEngine.neededSameMarks(sum: 16, weight: 5, markValue: 5, markWeight: 1, threshold: 5), -1)
        // Уже выше порога — новых оценок не требуется.
        XCTAssertEqual(MarkSimulationEngine.neededSameMarks(sum: 21, weight: 5, markValue: 5, markWeight: 1, threshold: 4.0), 0)
    }

    func testMarginAndUnknownBase() {
        let standard = MarkRoundingLimits.standard
        // Буфер 20 − 4.6*4 = 1.6 → двоек 0, троек 1.
        let margin = MarkSimulationEngine.safetyMargin(sum: 20, weight: 4, simFinalMark: 5, limits: standard)
        XCTAssertEqual(margin?.safeTwosX1, 0)
        XCTAssertEqual(margin?.safeThreesX1, 1)
        // Нет веса — нет запаса.
        XCTAssertNil(MarkSimulationEngine.safetyMargin(sum: 0, weight: 0, simFinalMark: 5, limits: standard))
        // Средний ниже порога итоговой — запаса нет.
        XCTAssertNil(MarkSimulationEngine.safetyMargin(sum: 6, weight: 2, simFinalMark: 4, limits: standard))
        // Для тройки порог 2.6: запас по двойкам ещё считается, по тройкам — уже нет.
        let three = MarkSimulationEngine.safetyMargin(sum: 8, weight: 3, simFinalMark: 3, limits: standard)
        XCTAssertEqual(three?.safeTwosX1, 0)
        XCTAssertNil(three?.safeThreesX1)
    }

    func testSchoolThresholdsRequireThreeIncreasingValues() throws {
        let json = #"{"rounding_limits_for_estimates_for_3":2.7,"rounding_limits_for_estimates_for_4":3.8,"rounding_limits_for_estimates_for_5":4.8}"#
        let limits = try JSONDecoder().decode(GradeThresholds.self, from: Data(json.utf8))
        XCTAssertTrue(limits.valid)
        XCTAssertEqual(limits.steps.first?.threshold, 4.8)
        XCTAssertFalse(GradeThresholds(three: 3.4, four: 3.2, five: 4.8).valid)

        // Тот же ответ в форме движка: пороги принимаются и помечаются серверными.
        let payload = try JSONDecoder().decode(MarkRoundingLimits.Payload.self, from: Data(json.utf8))
        let parsed = try XCTUnwrap(MarkRoundingLimits.fromServer(payload))
        XCTAssertTrue(parsed.isFromServer)
        XCTAssertEqual(parsed.threshold(for: 5), 4.8, accuracy: 1e-9)
        XCTAssertEqual(parsed.threshold(for: 3), 2.7, accuracy: 1e-9)
    }

    func testServerLimitsRejectIncoherentPayload() throws {
        // Пороги не по возрастанию — школьные настройки игнорируются.
        let broken = try JSONDecoder().decode(
            MarkRoundingLimits.Payload.self,
            from: Data(#"{"rounding_limits_for_estimates_for_3":3.9,"rounding_limits_for_estimates_for_4":3.6,"rounding_limits_for_estimates_for_5":4.6}"#.utf8)
        )
        XCTAssertNil(MarkRoundingLimits.fromServer(broken))
        // Нет порога пятёрки — тоже недостаточно.
        let partial = try JSONDecoder().decode(
            MarkRoundingLimits.Payload.self,
            from: Data(#"{"rounding_limits_for_estimates_for_3":2.6,"rounding_limits_for_estimates_for_4":3.6}"#.utf8)
        )
        XCTAssertNil(MarkRoundingLimits.fromServer(partial))
    }
}
