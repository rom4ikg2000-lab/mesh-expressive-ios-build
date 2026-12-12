import Foundation

// Калькулятор оценок: перенос util/MarkCalculatorEngine.kt один в один.
//
// Отличие от `MarkCalculatorEngine` в GradeSimulation.swift — не косметика.
// Android считает средний балл по формуле `SubjectSummary.getEffectiveAverage`
// (сгоревшие точки входят в средний, активные — нет) и разбирает вес оценки как
// `coerceAtLeast(0.1)`. iOS-движок брал `Mark.value` как есть, поэтому любая точка
// (`"."`/`"2."`) выпадала из базового среднего и «Было» расходилось с журналом.
//
// Файл намеренно без SwiftUI: чистые модели + расчёт, чтобы всё проверялось юнит-тестами.

// MARK: - Оценка

/// Оценка в журнале. Повторяет `MarkItem` из MeshModels.kt: сервер отдаёт `value`
/// строкой («5», «4,5», «.», «2.»), отдельно флаг точки и дату её закрытия.
/// Собирается из DTO `Mark` (App.swift) через `init(_:)` — декодирования нет.
struct JournalMark: Identifiable, Equatable {
    let id: String
    let subject: String
    let subjectID: Int64
    let value: Int
    let rawValue: String
    let isPoint: Bool
    let pointDate: String?
    let weight: Double
    let date: String
    let topic: String
    let isExam: Bool
    let controlFormName: String?
    let comment: String?
    let createdAt: String?
    let isPointCorrected: Bool
    let hasCorrection: Bool

    init(
        id: String,
        subject: String = "",
        subjectID: Int64 = 0,
        value: Int = 5,
        rawValue: String = "5",
        isPoint: Bool = false,
        pointDate: String? = nil,
        weight: Double = 1,
        date: String = "",
        topic: String = "",
        isExam: Bool = false,
        controlFormName: String? = nil,
        comment: String? = nil,
        createdAt: String? = nil,
        isPointCorrected: Bool = false,
        hasCorrection: Bool = false
    ) {
        self.id = id
        self.subject = subject
        self.subjectID = subjectID
        self.value = value
        self.rawValue = rawValue
        self.isPoint = isPoint
        self.pointDate = pointDate
        self.weight = weight
        self.date = date
        self.topic = topic
        self.isExam = isExam
        self.controlFormName = controlFormName
        self.comment = comment
        self.createdAt = createdAt
        self.isPointCorrected = isPointCorrected
        self.hasCorrection = hasCorrection
    }

    /// Пометка «исправлено»: правка из журнала, история или звёздочка в значении.
    var isCorrected: Bool {
        isPointCorrected || hasCorrection || rawValue.contains("*")
    }

    /// Точка ли это — по любому из трёх признаков Android.
    var hasPointMarker: Bool {
        isPoint || !(pointDate ?? "").trimmingCharacters(in: .whitespaces).isEmpty
            || rawValue.hasSuffix(".") || rawValue == "."
    }

    /// Дата «yyyy-MM-dd» из ISO-строки: сервер присылает с временем и `T`.
    static func dateOnly(_ raw: String?) -> String {
        guard let raw else { return "" }
        let head = raw.split(separator: "T", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? raw
        return head.trimmingCharacters(in: .whitespaces)
    }

    func pointDeadline(calendar: Calendar = MarkSimulationCalendar.gregorian) -> String? {
        guard hasPointMarker else { return nil }
        let explicit = JournalMark.dateOnly(pointDate)
        if !explicit.isEmpty {
            guard MarkSimulationCalendar.date(fromDay: explicit, calendar: calendar) != nil else { return nil }
            return explicit
        }
        let lesson = JournalMark.dateOnly(date)
        guard let parsed = MarkSimulationCalendar.date(fromDay: lesson, calendar: calendar),
              let expiry = calendar.date(byAdding: .day, value: 14, to: parsed) else { return nil }
        return MarkSimulationCalendar.day(from: expiry, calendar: calendar)
    }

    /// Точка сгорела: дата закрытия в прошлом. Если её нет — 14 дней от даты урока.
    /// `today` — уже нормализованный «yyyy-MM-dd».
    func isPointExpired(today: String, calendar: Calendar = MarkSimulationCalendar.gregorian) -> Bool {
        guard hasPointMarker else { return false }
        guard let deadline = pointDeadline(calendar: calendar) else { return false }
        return deadline < today
    }

    /// Значение для среднего: активная точка не учитывается, сгоревшая — учитывается.
    func effectiveValue(today: String, calendar: Calendar = MarkSimulationCalendar.gregorian) -> Int {
        guard hasPointMarker else { return value }
        let valid = (2...5).contains(value)
        if isPointExpired(today: today, calendar: calendar) { return valid ? value : 2 }
        return valid ? value : 0
    }

    /// Значение для расчёта без привязки к дате: сгоревшая точка → `value`, активная → 0.
    /// Нужно там, где нет «сегодня» (виджеты, превью).
    var effectiveValueIgnoringDate: Int {
        guard hasPointMarker else { return value }
        return (2...5).contains(value) ? value : 0
    }

    /// Число из строки: «4», «4,5», «2.». `nil` — не число.
    static func parseValue(_ raw: String?) -> Double? {
        guard var text = raw?.trimmingCharacters(in: .whitespaces), !text.isEmpty else { return nil }
        if text == "." { return nil }
        if text.hasSuffix(".") { text.removeLast() }
        text = text.replacingOccurrences(of: ",", with: ".")
        guard !text.isEmpty else { return nil }
        return Double(text)
    }
}

enum MarkSimulationCalendar {
    static var gregorian: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US_POSIX")
        calendar.timeZone = .current
        return calendar
    }

    static func day(from date: Date, calendar: Calendar = gregorian) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func date(fromDay text: String, calendar: Calendar = gregorian) -> Date? {
        guard text.count == 10 else { return nil }
        let parts = text.split(separator: "-")
        guard parts.count == 3,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]) else { return nil }
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day)), self.day(from: date, calendar: calendar) == text else { return nil }
        return date
    }

    static var today: String { day(from: Date()) }
}

/// Короткий доступ к «yyyy-MM-dd» для экранов, которым нужна только дата.
enum DateKeys {
    static func day(_ date: Date) -> String { MarkSimulationCalendar.day(from: date) }
}

// MARK: - Пороги округления

/// `RoundingLimits` из MeshModels.kt: ниже порога тройки — «2», `0` — среднего нет.
struct MarkRoundingLimits: Equatable {
    var two: Double
    var three: Double
    var four: Double
    var five: Double
    var isFromServer: Bool
    var isManualOverride: Bool

    init(
        two: Double = 0,
        three: Double = 2.6,
        four: Double = 3.6,
        five: Double = 4.6,
        isFromServer: Bool = false,
        isManualOverride: Bool = false
    ) {
        self.two = two
        self.three = three
        self.four = four
        self.five = five
        self.isFromServer = isFromServer
        self.isManualOverride = isManualOverride
    }

    /// Android берёт пороги только с сервера; локальные допуски — для ручного режима.
    static let standard = MarkRoundingLimits()

    func finalMark(for average: Double) -> Int {
        if average <= 0 { return 0 }
        if average >= five { return 5 }
        if average >= four { return 4 }
        if average >= three { return 3 }
        return 2
    }

    func threshold(for mark: Int) -> Double {
        switch mark {
        case 5: return five
        case 4: return four
        case 3: return three
        default: return two
        }
    }

    /// Ответ `/api/ej/core/family/v1/school_settings/rounding_limits` (`RoundingLimitsDTO`).
    struct Payload: Decodable {
        let two: Double?
        let three: Double?
        let four: Double?
        let five: Double?

        enum CodingKeys: String, CodingKey {
            case two = "rounding_limits_for_estimates_for_2"
            case three = "rounding_limits_for_estimates_for_3"
            case four = "rounding_limits_for_estimates_for_4"
            case five = "rounding_limits_for_estimates_for_5"
        }
    }

    /// Школьные пороги, если сервер прислал осмысленный набор; иначе — `nil`.
    static func fromServer(_ payload: Payload?) -> MarkRoundingLimits? {
        guard let payload, let three = payload.three, let four = payload.four, let five = payload.five else { return nil }
        let two = payload.two ?? 0
        let sane = (2...3.4).contains(three) && (3...4.4).contains(four)
            && (4...5).contains(five) && three < four && four < five && two < three
        guard sane else { return nil }
        return MarkRoundingLimits(two: two, three: three, four: four, five: five, isFromServer: true)
    }
}

// MARK: - Сводка по предмету

/// `SubjectSummary` из MeshModels.kt — то, что нужно движку.
struct SubjectJournal: Equatable {
    var subject: String
    var subjectID: Int64
    var averageMark: Double
    var marks: [JournalMark]

    init(subject: String = "", subjectID: Int64 = 0, averageMark: Double = 0, marks: [JournalMark] = []) {
        self.subject = subject
        self.subjectID = subjectID
        self.averageMark = averageMark
        self.marks = marks
    }

    /// Средний балл журнала: сгоревшие точки входят, активные — нет.
    /// Без валидных оценок — средний балл с сервера (как в Android).
    func effectiveAverage(weighted: Bool, today: String = MarkSimulationCalendar.today) -> Double {
        let valid = marks.filter { mark in
            let effective = mark.effectiveValue(today: today)
            return (!mark.hasPointMarker || mark.isPointExpired(today: today)) && (2...5).contains(effective)
        }
        if valid.isEmpty { return averageMark }
        if weighted {
            let totalWeight = valid.reduce(0) { $0 + $1.weight }
            guard totalWeight > 0 else { return averageMark }
            return valid.reduce(0) { $0 + Double($1.effectiveValue(today: today)) * $1.weight } / totalWeight
        }
        return valid.reduce(0) { $0 + Double($1.effectiveValue(today: today)) } / Double(valid.count)
    }
}

// MARK: - Модели сценария

struct SimulatedExistingMark: Identifiable {
    let index: Int
    let original: JournalMark
    var overrideValue: Int?
    var isExcluded: Bool

    var id: Int { index }

    init(index: Int, original: JournalMark, overrideValue: Int? = nil, isExcluded: Bool = false) {
        self.index = index
        self.original = original
        self.overrideValue = overrideValue
        self.isExcluded = isExcluded
    }

    var isPointLike: Bool { original.hasPointMarker }

    var isModified: Bool { overrideValue != nil || isExcluded }

    /// Значение без учёта «сегодня»: сгоревшая точка считается, активная — нет.
    var effectiveSimValue: Int {
        if isExcluded { return 0 }
        if let overrideValue { return overrideValue }
        return original.effectiveValueIgnoringDate
    }

    var isIncludedInCalc: Bool {
        !isExcluded && (2...5).contains(effectiveSimValue)
    }
}

struct VirtualMark: Identifiable, Equatable {
    let id: Int64
    let value: Int
    let weight: Double
}

struct MarkCombinationHint: Identifiable, Equatable {
    let targetGrade: Int
    let threshold: Double
    let fivesCount: Int
    let foursCount: Int
    let weight: Double
    let resultingAverage: Double

    var id: String { "\(targetGrade)-\(fivesCount)-\(foursCount)-\(weight)" }
}

struct SafetyMargin: Equatable {
    let currentGrade: Int
    let threshold: Double
    /// `nil` — порог ниже двойки, ограничений нет (в Android это `Int.MAX_VALUE`).
    let safeTwosX1: Int?
    let safeThreesX1: Int?
}

struct SimulationResult {
    let baseAverage: Double
    let simAverage: Double
    let delta: Double
    let baseFinalMark: Int
    let simFinalMark: Int
    let weightedSum: Double
    let totalWeight: Double
    let activePointsCount: Int
    let expiredPointsCount: Int
    /// По целям 5/4/3; порядок целей и подсказок сохранён как в Android.
    let goalHints: [Int: [MarkCombinationHint]]
    let safetyMargin: SafetyMargin?

    func hints(for grade: Int) -> [MarkCombinationHint] { goalHints[grade] ?? [] }
}

// MARK: - Движок

enum MarkSimulationEngine {
    /// Стартовый набор: одна запись на каждую оценку журнала, порядок сохранён.
    static func initialMarks(for subject: SubjectJournal) -> [SimulatedExistingMark] {
        subject.marks.enumerated().map { SimulatedExistingMark(index: $0.offset, original: $0.element) }
    }

    /// Расчёт сценария. `today` передаётся параметром, чтобы тесты не зависели от даты.
    static func calculate(
        subject: SubjectJournal,
        existingMarks: [SimulatedExistingMark],
        virtualMarks: [VirtualMark],
        showWeighted: Bool,
        limits: MarkRoundingLimits,
        today: String = MarkSimulationCalendar.today
    ) -> SimulationResult {
        let baseAverage = subject.effectiveAverage(weighted: showWeighted, today: today)
        let baseFinalMark = limits.finalMark(for: baseAverage)

        var sum = 0.0
        var weight = 0.0
        var hasValidExisting = false

        for item in existingMarks where item.isIncludedInCalc {
            hasValidExisting = true
            let w = showWeighted ? max(item.original.weight, 0.1) : 1
            sum += Double(item.effectiveSimValue) * w
            weight += w
        }

        // Сервер отдал средний балл, но список оценок пуст или не разобрался.
        if !hasValidExisting && existingMarks.isEmpty && subject.averageMark > 0 {
            sum = subject.averageMark
            weight = 1
        }

        for mark in virtualMarks where (2...5).contains(mark.value) {
            let w = showWeighted ? max(mark.weight, 0.1) : 1
            sum += Double(mark.value) * w
            weight += w
        }

        let simAverage = weight > 0 ? sum / weight : 0
        let simFinalMark = limits.finalMark(for: simAverage)
        let delta = (baseAverage > 0 && simAverage > 0) ? simAverage - baseAverage : 0

        var activePoints = 0
        var expiredPoints = 0
        for item in existingMarks where item.isPointLike && !item.isExcluded && item.overrideValue == nil {
            if item.original.isPointExpired(today: today) { expiredPoints += 1 } else { activePoints += 1 }
        }

        return SimulationResult(
            baseAverage: baseAverage,
            simAverage: simAverage,
            delta: delta,
            baseFinalMark: baseFinalMark,
            simFinalMark: simFinalMark,
            weightedSum: sum,
            totalWeight: weight,
            activePointsCount: activePoints,
            expiredPointsCount: expiredPoints,
            goalHints: goalHints(
                sum: sum,
                weight: weight,
                simAverage: simAverage,
                showWeighted: showWeighted,
                limits: limits
            ),
            safetyMargin: safetyMargin(sum: sum, weight: weight, simFinalMark: simFinalMark, limits: limits)
        )
    }

    /// Комбинации оценок, дотягивающие средний до порога цели.
    static func goalHints(
        sum: Double,
        weight: Double,
        simAverage: Double,
        showWeighted: Bool,
        limits: MarkRoundingLimits
    ) -> [Int: [MarkCombinationHint]] {
        var result: [Int: [MarkCombinationHint]] = [:]
        let weightsToTry: [Double] = showWeighted ? [1, 2, 3] : [1]

        for grade in [5, 4, 3] {
            let threshold = limits.threshold(for: grade)
            if simAverage >= threshold - 1e-6 { continue }

            var hints: [MarkCombinationHint] = []

            for w in weightsToTry {
                let neededFives = neededSameMarks(sum: sum, weight: weight, markValue: 5, markWeight: w, threshold: threshold)
                if (1...30).contains(neededFives) {
                    let newAverage = (sum + 5 * w * Double(neededFives)) / (weight + w * Double(neededFives))
                    hints.append(
                        MarkCombinationHint(
                            targetGrade: grade,
                            threshold: threshold,
                            fivesCount: neededFives,
                            foursCount: 0,
                            weight: w,
                            resultingAverage: newAverage
                        )
                    )
                }
            }

            // Для 4 и 3 — ещё и чистые четвёрки с весом ×1, если они помогают.
            if grade <= 4 && threshold < 4 {
                let neededFours = neededSameMarks(sum: sum, weight: weight, markValue: 4, markWeight: 1, threshold: threshold)
                if (1...30).contains(neededFours) {
                    let duplicate = hints.contains { $0.weight == 1 && $0.foursCount == neededFours && $0.fivesCount == 0 }
                    if !duplicate {
                        let newAverage = (sum + 4 * Double(neededFours)) / (weight + Double(neededFours))
                        hints.append(
                            MarkCombinationHint(
                                targetGrade: grade,
                                threshold: threshold,
                                fivesCount: 0,
                                foursCount: neededFours,
                                weight: 1,
                                resultingAverage: newAverage
                            )
                        )
                    }
                }
            }

            // Одну пятёрку из плана можно заменить четвёркой, если порог держится.
            if grade == 5,
               let x1 = hints.first(where: { $0.weight == 1 && $0.fivesCount >= 2 && $0.foursCount == 0 }) {
                let fives = x1.fivesCount - 1
                let newWeight = weight + Double(x1.fivesCount)
                let newSum = sum + 5 * Double(fives) + 4
                if newWeight > 0 {
                    let newAverage = newSum / newWeight
                    if newAverage >= threshold - 1e-6 {
                        hints.append(
                            MarkCombinationHint(
                                targetGrade: grade,
                                threshold: threshold,
                                fivesCount: fives,
                                foursCount: 1,
                                weight: 1,
                                resultingAverage: newAverage
                            )
                        )
                    }
                }
            }

            if !hints.isEmpty { result[grade] = hints }
        }
        return result
    }

    /// Сколько одинаковых оценок нужно до порога. `-1` — цель недостижима.
    static func neededSameMarks(
        sum: Double,
        weight: Double,
        markValue: Int,
        markWeight: Double,
        threshold: Double
    ) -> Int {
        let denominator = markWeight * (Double(markValue) - threshold)
        if denominator <= 1e-6 { return -1 }
        let raw = (threshold * weight - sum) / denominator
        if raw <= 1e-9 { return 0 }
        return Int(ceil(raw - 1e-9))
    }

    /// Сколько двоек и троек с весом ×1 можно получить, сохранив текущую итоговую.
    static func safetyMargin(
        sum: Double,
        weight: Double,
        simFinalMark: Int,
        limits: MarkRoundingLimits
    ) -> SafetyMargin? {
        if simFinalMark < 3 || weight <= 0 { return nil }
        let threshold = limits.threshold(for: simFinalMark)
        let buffer = sum - threshold * weight
        if buffer < -1e-6 { return nil }

        let twos: Int? = threshold > 2 + 1e-6 ? max(0, Int(floor((buffer + 1e-9) / (threshold - 2)))) : nil
        let threes: Int? = threshold > 3 + 1e-6 ? max(0, Int(floor((buffer + 1e-9) / (threshold - 3)))) : nil
        return SafetyMargin(currentGrade: simFinalMark, threshold: threshold, safeTwosX1: twos, safeThreesX1: threes)
    }
}
