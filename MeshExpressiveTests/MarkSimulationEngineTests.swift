import XCTest
@testable import MeshExpressive

/// Паритет с Android-тестом `util/MarkCalculatorEngineTest.kt` плюс проверки
/// разбора значений и моста DTO → движок.
final class MarkSimulationEngineTests: XCTestCase {
    private let limits = MarkRoundingLimits.standard

    // MARK: - Android: закрытие точки и взвешенная добавка

    func testClosingActivePointAndAddingWeightedVirtualMark() {
        let subject = SubjectJournal(
            subject: "Математика",
            subjectID: 1,
            averageMark: 4.0,
            marks: [
                JournalMark(id: "1", value: 4, rawValue: "4", weight: 1, date: "2026-11-10"),
                JournalMark(id: "2", value: 4, rawValue: "4", weight: 1, date: "2026-11-11"),
                JournalMark(id: "3", value: 0, rawValue: ".", isPoint: true, pointDate: "2099-01-01", weight: 2, date: "2099-01-01")
            ]
        )

        var existing = MarkSimulationEngine.initialMarks(for: subject)
        var result = MarkSimulationEngine.calculate(
            subject: subject, existingMarks: existing, virtualMarks: [], showWeighted: true, limits: limits
        )
        XCTAssertEqual(result.simAverage, 4.0, accuracy: 0.001)
        XCTAssertEqual(result.simFinalMark, 4)
        XCTAssertEqual(result.activePointsCount, 1)
        XCTAssertEqual(result.expiredPointsCount, 0)
        // База — по формуле Android: активная точка в средний не входит.
        XCTAssertEqual(result.baseAverage, 4.0, accuracy: 0.001)

        // Закрываем точку пятёркой с весом 2 → (4 + 4 + 5*2) / 4 = 4.5.
        existing[2].overrideValue = 5
        result = MarkSimulationEngine.calculate(
            subject: subject, existingMarks: existing, virtualMarks: [], showWeighted: true, limits: limits
        )
        XCTAssertEqual(result.simAverage, 4.5, accuracy: 0.001)
        XCTAssertEqual(result.simFinalMark, 4)
        XCTAssertEqual(result.activePointsCount, 0)

        // Ещё одна виртуальная пятёрка с весом 1 → 23 / 5 = 4.6 → итог «5».
        result = MarkSimulationEngine.calculate(
            subject: subject, existingMarks: existing,
            virtualMarks: [VirtualMark(id: 1, value: 5, weight: 1)], showWeighted: true, limits: limits
        )
        XCTAssertEqual(result.simAverage, 4.6, accuracy: 0.001)
        XCTAssertEqual(result.simFinalMark, 5)
    }

    // MARK: - Android: исключение и подсказки

    func testExcludingBadMarkAndGoalHints() {
        let subject = SubjectJournal(
            subject: "Физика",
            averageMark: 3.5,
            marks: [
                JournalMark(id: "1", value: 2, rawValue: "2", weight: 1),
                JournalMark(id: "2", value: 5, rawValue: "5", weight: 1)
            ]
        )
        var existing = MarkSimulationEngine.initialMarks(for: subject)
        var result = MarkSimulationEngine.calculate(
            subject: subject, existingMarks: existing, virtualMarks: [], showWeighted: true, limits: limits
        )
        XCTAssertEqual(result.simAverage, 3.5, accuracy: 0.001)
        XCTAssertEqual(result.simFinalMark, 3)

        // До четвёрки (порог 3.6): (7 + 5n)/(2 + n) ≥ 3.6 → n = 1.
        let fourHints = result.hints(for: 4)
        XCTAssertFalse(fourHints.isEmpty)
        let x1 = fourHints.first { $0.weight == 1 && $0.foursCount == 0 }
        XCTAssertEqual(x1?.fivesCount, 1)
        XCTAssertEqual(x1?.resultingAverage ?? 0, 4.0, accuracy: 0.001)

        // Исключаем двойку → средний 5.0.
        existing[0].isExcluded = true
        result = MarkSimulationEngine.calculate(
            subject: subject, existingMarks: existing, virtualMarks: [], showWeighted: true, limits: limits
        )
        XCTAssertEqual(result.simAverage, 5.0, accuracy: 0.001)
        XCTAssertEqual(result.simFinalMark, 5)
        // (5 − 4.6)/2.6 = 0 и (5 − 4.6)/1.6 = 0.
        XCTAssertEqual(result.safetyMargin?.safeTwosX1, 0)
        XCTAssertEqual(result.safetyMargin?.safeThreesX1, 0)
    }

    // MARK: - Android: запас прочности на школьных порогах

    func testSafetyMarginCountsTwosAndThrees() {
        let school = MarkRoundingLimits(three: 2.5, four: 3.5, five: 4.5)
        let subject = SubjectJournal(
            subject: "История",
            averageMark: 4.8,
            marks: [
                JournalMark(id: "1", value: 5, rawValue: "5"),
                JournalMark(id: "2", value: 5, rawValue: "5"),
                JournalMark(id: "3", value: 5, rawValue: "5"),
                JournalMark(id: "4", value: 5, rawValue: "5"),
                JournalMark(id: "5", value: 4, rawValue: "4")
            ]
        )
        let result = MarkSimulationEngine.calculate(
            subject: subject,
            existingMarks: MarkSimulationEngine.initialMarks(for: subject),
            virtualMarks: [],
            showWeighted: true,
            limits: school
        )
        XCTAssertEqual(result.simFinalMark, 5)
        XCTAssertEqual(result.weightedSum, 24, accuracy: 1e-9)
        XCTAssertEqual(result.totalWeight, 5, accuracy: 1e-9)
        // Буфер 24 − 4.5*5 = 1.5: двоек floor(1.5/2.5) = 0, троек floor(1.5/1.5) = 1.
        XCTAssertEqual(result.safetyMargin?.safeTwosX1, 0)
        XCTAssertEqual(result.safetyMargin?.safeThreesX1, 1)
    }

    // MARK: - Точки: срок годности

    func testPointsSeparateIntoActiveAndExpired() {
        let today = "2026-12-07"
        let subject = SubjectJournal(
            subject: "Алгебра",
            averageMark: 0,
            marks: [
                JournalMark(id: "1", value: 5, rawValue: "5", date: "2026-11-01"),
                // Дата закрытия в прошлом — точка сгорела и идёт в средний.
                JournalMark(id: "2", value: 4, rawValue: ".", isPoint: true, pointDate: "2026-11-20", weight: 2, date: "2026-11-20"),
                // Дата закрытия в будущем — точка активна и в средний не идёт.
                JournalMark(id: "3", value: 0, rawValue: ".", isPoint: true, pointDate: "2026-12-20", weight: 2, date: "2026-12-20")
            ]
        )
        let result = MarkSimulationEngine.calculate(
            subject: subject,
            existingMarks: MarkSimulationEngine.initialMarks(for: subject),
            virtualMarks: [],
            showWeighted: true,
            limits: limits,
            today: today
        )
        XCTAssertEqual(result.activePointsCount, 1)
        XCTAssertEqual(result.expiredPointsCount, 1)
        // (5*1 + 4*2) / 3 = 13/3.
        XCTAssertEqual(result.simAverage, 13.0 / 3.0, accuracy: 1e-9)
        XCTAssertEqual(result.baseAverage, 13.0 / 3.0, accuracy: 1e-9)
    }

    func testPointWithoutDateExpiresTwoWeeksAfterLesson() {
        // Урок 2026-11-01 + 14 дней = 2026-11-15 — до 2026-12-07 уже сгорела.
        let old = JournalMark(id: "1", value: 0, rawValue: "2.", isPoint: true, date: "2026-11-01")
        XCTAssertTrue(old.isPointExpired(today: "2026-12-07"))
        // Урок 2026-11-30 + 14 = 2026-12-14 — ещё активна.
        let fresh = JournalMark(id: "2", value: 0, rawValue: ".", isPoint: true, date: "2026-11-30")
        XCTAssertFalse(fresh.isPointExpired(today: "2026-12-07"))
        // Обычная оценка точкой не считается никогда.
        let plain = JournalMark(id: "3", value: 5, rawValue: "5", date: "2026-01-01")
        XCTAssertFalse(plain.isPointExpired(today: "2026-12-07"))
        XCTAssertEqual(plain.effectiveValue(today: "2026-12-07"), 5)
        // Сгоревшая точка с некорректным значением считается двойкой.
        let broken = JournalMark(id: "4", value: 0, rawValue: ".", isPoint: true, pointDate: "2026-01-01")
        XCTAssertEqual(broken.effectiveValue(today: "2026-12-07"), 2)
    }

    func testDateOnlyStripsTimeComponent() {
        XCTAssertEqual(JournalMark.dateOnly("2026-11-20T10:30:00"), "2026-11-20")
        XCTAssertEqual(JournalMark.dateOnly(" 2026-11-20 "), "2026-11-20")
        XCTAssertEqual(JournalMark.dateOnly(nil), "")
        XCTAssertEqual(MarkSimulationCalendar.day(from: MarkSimulationCalendar.date(fromDay: "2026-02-28")!), "2026-02-28")
        XCTAssertNil(MarkSimulationCalendar.date(fromDay: "не дата"))
    }

    // MARK: - Разбор значений

    func testValueParsingHandlesRussianDecimalsAndPoints() {
        XCTAssertEqual(JournalMark.parseValue("5"), 5)
        XCTAssertEqual(JournalMark.parseValue("4,5"), 4.5)
        XCTAssertEqual(JournalMark.parseValue("2."), 2)
        XCTAssertNil(JournalMark.parseValue("."))
        XCTAssertNil(JournalMark.parseValue("НВ"))
        XCTAssertNil(JournalMark.parseValue("  "))
        XCTAssertNil(JournalMark.parseValue(nil))
    }

    // MARK: - Вес и режим без весов

    func testWeightIsClampedLikeCoerceAtLeast() {
        let subject = SubjectJournal(
            marks: [
                JournalMark(id: "1", value: 5, rawValue: "5", weight: 0),
                JournalMark(id: "2", value: 3, rawValue: "3", weight: 1)
            ]
        )
        let weighted = MarkSimulationEngine.calculate(
            subject: subject, existingMarks: MarkSimulationEngine.initialMarks(for: subject),
            virtualMarks: [], showWeighted: true, limits: limits
        )
        // Вес 0 превращается в 0.1: (5*0.1 + 3*1) / 1.1.
        XCTAssertEqual(weighted.simAverage, 3.5 / 1.1, accuracy: 1e-9)

        let plain = MarkSimulationEngine.calculate(
            subject: subject, existingMarks: MarkSimulationEngine.initialMarks(for: subject),
            virtualMarks: [], showWeighted: false, limits: limits
        )
        XCTAssertEqual(plain.simAverage, 4, accuracy: 1e-9)
    }

    func testVirtualMarksIgnoreOutOfRangeValues() {
        let subject = SubjectJournal(marks: [JournalMark(id: "1", value: 4, rawValue: "4")])
        let result = MarkSimulationEngine.calculate(
            subject: subject,
            existingMarks: MarkSimulationEngine.initialMarks(for: subject),
            virtualMarks: [VirtualMark(id: 1, value: 5, weight: 1), VirtualMark(id: 2, value: 1, weight: 1), VirtualMark(id: 3, value: 6, weight: 1)],
            showWeighted: true,
            limits: limits
        )
        XCTAssertEqual(result.simAverage, 4.5, accuracy: 1e-9)
        XCTAssertEqual(result.simFinalMark, 4)
    }

    // MARK: - Пустой журнал

    func testFallbackToServerAverageWhenMarksMissing() {
        let subject = SubjectJournal(subject: "Химия", averageMark: 4.25, marks: [])
        let result = MarkSimulationEngine.calculate(
            subject: subject, existingMarks: [], virtualMarks: [], showWeighted: true, limits: limits
        )
        XCTAssertEqual(result.baseAverage, 4.25, accuracy: 1e-9)
        XCTAssertEqual(result.simAverage, 4.25, accuracy: 1e-9)
        XCTAssertEqual(result.simFinalMark, 4)
        XCTAssertEqual(result.delta, 0, accuracy: 1e-9)
        // Запас считается и от среднего с сервера: буфер 4.25 − 3.6 = 0.65.
        XCTAssertEqual(result.safetyMargin?.safeTwosX1, 0)
        XCTAssertEqual(result.safetyMargin?.safeThreesX1, 1)
    }

    func testEmptyJournalWithoutAverageReportsZeroMark() {
        let subject = SubjectJournal()
        let result = MarkSimulationEngine.calculate(
            subject: subject, existingMarks: [], virtualMarks: [], showWeighted: true, limits: limits
        )
        XCTAssertEqual(result.simAverage, 0, accuracy: 1e-9)
        XCTAssertEqual(result.simFinalMark, 0)
        XCTAssertTrue(result.goalHints.isEmpty)
    }

    // MARK: - Подсказки

    func testGoalHintsAreActionableAndDeduplicated() {
        let subject = SubjectJournal(marks: [JournalMark(id: "1", value: 4, rawValue: "4")])
        let result = MarkSimulationEngine.calculate(
            subject: subject, existingMarks: MarkSimulationEngine.initialMarks(for: subject),
            virtualMarks: [], showWeighted: true, limits: limits
        )
        let fives = result.hints(for: 5)
        XCTAssertFalse(fives.isEmpty)
        for hint in fives {
            XCTAssertGreaterThan(hint.fivesCount + hint.foursCount, 0)
            XCTAssertGreaterThanOrEqual(hint.resultingAverage, hint.threshold - 1e-9)
        }
        // Четвёрка уже достигнута — подсказок на 4 и 3 быть не должно.
        XCTAssertTrue(result.hints(for: 4).isEmpty)
        XCTAssertTrue(result.hints(for: 3).isEmpty)

        // План «одну пятёрку заменить четвёркой» сохраняется ради паритета с Android,
        // но при весе ×1 он не проходит: минимальное n уже стоит на пороге, а замена
        // отнимает 1/(вес+n) — это всегда больше запаса сверх порога. Проверяем,
        // что подсказки остаются выполнимыми и не дублируются.
        let fours = SubjectJournal(marks: [JournalMark(id: "1", value: 4, rawValue: "4"), JournalMark(id: "2", value: 4, rawValue: "4")])
        let foursResult = MarkSimulationEngine.calculate(
            subject: fours, existingMarks: MarkSimulationEngine.initialMarks(for: fours),
            virtualMarks: [], showWeighted: true, limits: limits
        )
        XCTAssertTrue(foursResult.hints(for: 5).allSatisfy { $0.resultingAverage >= $0.threshold - 1e-9 })
        XCTAssertTrue(foursResult.hints(for: 5).allSatisfy { $0.fivesCount > 0 || $0.foursCount > 0 })
        // Дубликатов «столько же четвёрок» быть не должно.
        let fourHints = foursResult.hints(for: 5).filter { $0.foursCount > 0 && $0.fivesCount == 0 }
        XCTAssertEqual(Set(fourHints.map(\.foursCount)).count, fourHints.count)
    }

    func testGoalHintsSkipAchievedTargets() {
        let subject = SubjectJournal(marks: [
            JournalMark(id: "1", value: 5, rawValue: "5"),
            JournalMark(id: "2", value: 5, rawValue: "5")
        ])
        let result = MarkSimulationEngine.calculate(
            subject: subject, existingMarks: MarkSimulationEngine.initialMarks(for: subject),
            virtualMarks: [], showWeighted: true, limits: limits
        )
        XCTAssertTrue(result.goalHints.isEmpty)
        XCTAssertEqual(result.simFinalMark, 5)
    }

    // MARK: - Пороги

    func testLimitsResolveMarksAndThresholds() {
        XCTAssertEqual(limits.finalMark(for: 4.6), 5)
        XCTAssertEqual(limits.finalMark(for: 4.59), 4)
        XCTAssertEqual(limits.finalMark(for: 3.6), 4)
        XCTAssertEqual(limits.finalMark(for: 3.59), 3)
        XCTAssertEqual(limits.finalMark(for: 2.6), 3)
        XCTAssertEqual(limits.finalMark(for: 2.5), 2)
        XCTAssertEqual(limits.finalMark(for: 0), 0)
        XCTAssertEqual(limits.threshold(for: 2), 0)
        XCTAssertEqual(limits.threshold(for: 9), 0)
    }

    func testManualThresholdsBridgeFromSettings() {
        let bridged = MarkRoundingLimits(GradeThresholds(three: 2.8, four: 3.7, five: 4.7))
        XCTAssertTrue(bridged.isManualOverride)
        XCTAssertFalse(bridged.isFromServer)
        XCTAssertEqual(bridged.threshold(for: 5), 4.7, accuracy: 1e-9)
        XCTAssertEqual(bridged.finalMark(for: 4.65), 4)
        // Порог тройки в GradeThresholds отсутствует в DTO — берётся значение по умолчанию.
        XCTAssertEqual(MarkRoundingLimits(GradeThresholds(three: nil, four: nil, five: nil)).threshold(for: 4), 3.6, accuracy: 1e-9)
    }

    // MARK: - Мост DTO → движок

    func testDTOCarriesValueWeightAndPointMarker() throws {
        let marks = try JSONDecoder().decode([Mark].self, from: Data(#"[{"id":7,"value":"4,5","weight":2,"date":"2026-11-01"},{"id":8,"value":"."},{"id":9,"value":"НВ"}]"#.utf8))
        let journal = SubjectJournal(
            SubjectAverage(subject_id: 3, subject_name: "Алгебра", average: "4,25", count: 3, fixed_value: nil, period: nil, marks: marks, periods: nil, start: nil, end: nil),
            extra: []
        )
        XCTAssertEqual(journal.subject, "Алгебра")
        XCTAssertEqual(journal.subjectID, 3)
        XCTAssertEqual(journal.averageMark, 4.25, accuracy: 1e-9)
        XCTAssertEqual(journal.marks.count, 3)

        XCTAssertEqual(journal.marks[0].value, 5)
        XCTAssertEqual(journal.marks[0].rawValue, "4,5")
        XCTAssertEqual(journal.marks[0].weight, 2)
        XCTAssertFalse(journal.marks[0].hasPointMarker)
        XCTAssertTrue(journal.marks[1].hasPointMarker)
        XCTAssertEqual(journal.marks[2].value, 0)
        XCTAssertFalse(journal.marks[2].hasPointMarker)
    }

    func testDTOSubjectFallsBackToExtraMarks() throws {
        let marks = try JSONDecoder().decode([Mark].self, from: Data(#"[{"id":1,"value":"5"}]"#.utf8))
        let empty = SubjectAverage(subject_id: 1, subject_name: "Физика", average: nil, count: nil, fixed_value: nil, period: nil, marks: [], periods: nil, start: nil, end: nil)
        XCTAssertEqual(SubjectJournal(empty, extra: marks).marks.count, 1)
        XCTAssertEqual(SubjectJournal(empty, extra: marks).marks.first?.id, "1")
    }

    func testCorrectedFlagDetectsAsteriskAndHistory() {
        XCTAssertTrue(JournalMark(id: "1", rawValue: "5*").isCorrected)
        XCTAssertTrue(JournalMark(id: "2", rawValue: "5", hasCorrection: true).isCorrected)
        XCTAssertTrue(JournalMark(id: "3", rawValue: "5", isPointCorrected: true).isCorrected)
        XCTAssertFalse(JournalMark(id: "4", rawValue: "5").isCorrected)
    }
}
