import XCTest
@testable import MeshExpressive

final class MarkCalculatorEngineTests: XCTestCase {
    private let limits = GradeThresholds(three: 2.6, four: 3.6, five: 4.6)

    private func subject(_ values: [(Int64, String, Double?)], average: String? = nil) throws -> SubjectAverage {
        let marks = values.map { id, value, weight in
            Mark(id: id, value: value, subject_name: "Алгебра", date: "2026-11-01", control_form_name: nil, weight: weight, subject_id: 1)
        }
        return SubjectAverage(
            subject_id: 1, subject_name: "Алгебра", average: average, count: marks.count,
            fixed_value: nil, period: nil, marks: marks, periods: nil, start: nil, end: nil
        )
    }

    func testThresholdsResolveFinalMark() {
        XCTAssertEqual(limits.finalMark(for: 4.6), 5)
        XCTAssertEqual(limits.finalMark(for: 4.59), 4)
        XCTAssertEqual(limits.finalMark(for: 3.6), 4)
        XCTAssertEqual(limits.finalMark(for: 3.59), 3)
        XCTAssertEqual(limits.finalMark(for: 2.6), 3)
        XCTAssertEqual(limits.finalMark(for: 2.5), 2)
    }

    func testNeededFivesMatchesEngineFormula() {
        // Сумма 16, вес 5, порог 4.0 → (4*5−16)/(1*(5−4)) = 4
        XCTAssertEqual(MarkCalculatorEngine.needed(sum: 16, weight: 5, value: 5, markWeight: 1, threshold: 4), 4)
        XCTAssertEqual(MarkCalculatorEngine.needed(sum: 16, weight: 5, value: 5, markWeight: 2, threshold: 4), 2)
        XCTAssertEqual(MarkCalculatorEngine.needed(sum: 16, weight: 5, value: 4, markWeight: 1, threshold: 4), nil)
        // Уже выше порога — ноль новых оценок.
        XCTAssertEqual(MarkCalculatorEngine.needed(sum: 21, weight: 5, value: 5, markWeight: 1, threshold: 4), 0)
    }

    func testSafetyMarginCountsTwosAndThrees() {
        let margin = MarkCalculatorEngine.safetyMargin(sum: 20, weight: 4, finalMark: 5, limits: limits)
        // Буфер 20 − 4.6*4 = 1.6 → двоек 1.6/(4.6−2)=0, троек 1.6/(4.6−3)=1
        XCTAssertEqual(margin?.safeTwos, 0)
        XCTAssertEqual(margin?.safeThrees, 1)
        XCTAssertEqual(margin?.currentGrade, 5)
        XCTAssertNil(MarkCalculatorEngine.safetyMargin(sum: 6, weight: 2, finalMark: 3, limits: limits))
    }

    func testExcludedAndReplacedMarksChangeAverage() throws {
        let info = try subject([(1, "2", 2), (2, "5", 1)])
        var existing = MarkCalculatorEngine.marks(from: info, extra: [])
        // (2*2 + 5) / 3 = 3.0
        XCTAssertEqual(MarkCalculatorEngine.calculate(subject: info, existing: existing, virtual: [], weighted: true, limits: limits, extraMarks: []).simAverage ?? 0, 3, accuracy: 1e-9)

        existing[0].excluded = true
        // Осталась одна пятёрка весом 1.
        XCTAssertEqual(MarkCalculatorEngine.calculate(subject: info, existing: existing, virtual: [], weighted: true, limits: limits, extraMarks: []).simAverage ?? 0, 5, accuracy: 1e-9)

        existing[0].excluded = false
        existing[0].override = 4
        // (4*2 + 5) / 3 = 4.333…
        XCTAssertEqual(MarkCalculatorEngine.calculate(subject: info, existing: existing, virtual: [], weighted: true, limits: limits, extraMarks: []).simAverage ?? 0, 13.0 / 3, accuracy: 1e-9)
    }

    func testVirtualMarksRespectWeightsAndIgnoreInvalidValues() throws {
        let info = try subject([(1, "4", 1)])
        let virtual = [VirtualMark(value: 5, weight: 1), VirtualMark(value: 1, weight: 1)]
        let outcome = MarkCalculatorEngine.calculate(subject: info, existing: MarkCalculatorEngine.marks(from: info, extra: []), virtual: virtual, weighted: true, limits: limits, extraMarks: [])
        XCTAssertEqual(outcome.simAverage ?? 0, 4.5, accuracy: 1e-9)
        XCTAssertEqual(outcome.simFinalMark, 4)

        let unweighted = MarkCalculatorEngine.calculate(subject: info, existing: MarkCalculatorEngine.marks(from: info, extra: []), virtual: [VirtualMark(value: 5, weight: 3)], weighted: false, limits: limits, extraMarks: [])
        XCTAssertEqual(unweighted.simAverage ?? 0, 4.5, accuracy: 1e-9)
    }

    func testPointsAreSeparatedIntoActiveAndExpired() throws {
        let past = DateKeys.day(Calendar.current.date(byAdding: .day, value: -10, to: Date()) ?? Date())
        let future = DateKeys.day(Calendar.current.date(byAdding: .day, value: 10, to: Date()) ?? Date())
        let marks = [
            Mark(id: 1, value: "5", subject_name: "Алгебра", date: "2026-11-01", control_form_name: nil, weight: 1, subject_id: 1),
            Mark(id: 2, value: ".", subject_name: "Алгебра", date: past, control_form_name: nil, weight: 2, subject_id: 1),
            Mark(id: 3, value: ".", subject_name: "Алгебра", date: future, control_form_name: nil, weight: 2, subject_id: 1)
        ]
        let info = SubjectAverage(subject_id: 1, subject_name: "Алгебра", average: nil, count: 3, fixed_value: nil, period: nil, marks: marks, periods: nil, start: nil, end: nil)
        let outcome = MarkCalculatorEngine.calculate(subject: info, existing: MarkCalculatorEngine.marks(from: info, extra: []), virtual: [], weighted: true, limits: limits, extraMarks: [])
        XCTAssertEqual(outcome.activePoints, 1)
        XCTAssertEqual(outcome.expiredPoints, 1)
        // Точки не входят в средний балл: остаётся одна пятёрка.
        XCTAssertEqual(outcome.simAverage ?? 0, 5, accuracy: 1e-9)
    }

    func testFallbackToServerAverageWhenMarksEmpty() throws {
        let info = try subject([], average: "4,25")
        let outcome = MarkCalculatorEngine.calculate(subject: info, existing: [], virtual: [], weighted: true, limits: limits, extraMarks: [])
        XCTAssertEqual(outcome.baseAverage ?? 0, 4.25, accuracy: 1e-9)
        XCTAssertEqual(outcome.simFinalMark, 4)
    }

    func testGoalHintsAreActionable() throws {
        // Средний 4.0 при пороге пятёрки 4.6 — нужны пятёрки, подсказки есть.
        let info = try subject([(1, "4", 1)])
        let outcome = MarkCalculatorEngine.calculate(subject: info, existing: MarkCalculatorEngine.marks(from: info, extra: []), virtual: [], weighted: true, limits: limits, extraMarks: [])
        let fiveHints = outcome.hints.filter { $0.targetGrade == 5 }
        XCTAssertFalse(fiveHints.isEmpty)
        for hint in fiveHints {
            XCTAssertGreaterThan(hint.fives + hint.fours, 0)
            XCTAssertGreaterThanOrEqual(hint.resultingAverage, hint.threshold - 1e-9)
        }
        // До четвёрки уже дотянули — подсказок на 4 быть не должно.
        XCTAssertTrue(outcome.hints.filter { $0.targetGrade == 4 }.isEmpty)
    }

    func testManualThresholdsOverrideSchoolOnes() {
        let manual = GradeThresholds(three: 2.8, four: 3.7, five: 4.7)
        XCTAssertTrue(manual.valid)
        XCTAssertEqual(manual.finalMark(for: 4.65), 4)
        XCTAssertFalse(GradeThresholds(three: 3.4, four: 3.2, five: 4.8).valid)
        XCTAssertFalse(GradeThresholds(three: 2.6, four: 3.6, five: 6).valid)
    }
}
