import SwiftUI

// Калькулятор оценок: песочница, матрица исходов, запас прочности,
// ручные пороги округления.
// Android-эталон: util/MarkCalculatorEngine.kt, ui/screens/MarkCalculatorScreen.kt.

// MARK: - Пороги округления

struct GradeThresholds: Decodable {
    let three, four, five: Double?
    enum CodingKeys: String, CodingKey {
        case three = "rounding_limits_for_estimates_for_3"
        case four = "rounding_limits_for_estimates_for_4"
        case five = "rounding_limits_for_estimates_for_5"
    }
    var valid: Bool {
        guard let three, let four, let five else { return false }
        return (2...3.4).contains(three) && (3...4.4).contains(four) && (4...5).contains(five) && three < four && four < five
    }
    static let fallback = GradeThresholds(three: 2.6, four: 3.6, five: 4.6)
    var steps: [(grade: Int, threshold: Double)] {
        [(5, five ?? 4.6), (4, four ?? 3.6), (3, three ?? 2.6)]
    }
    func threshold(for grade: Int) -> Double {
        switch grade {
        case 5: return five ?? 4.6
        case 4: return four ?? 3.6
        default: return three ?? 2.6
        }
    }
    /// Итоговая оценка по среднему баллу. Ниже порога тройки — «2».
    func finalMark(for average: Double) -> Int {
        if average >= threshold(for: 5) - 1e-9 { return 5 }
        if average >= threshold(for: 4) - 1e-9 { return 4 }
        if average >= threshold(for: 3) - 1e-9 { return 3 }
        return 2
    }
}

/// Ручные пороги храним в UserDefaults: сервер их не знает, это локальная настройка.
enum ManualThresholds {
    private static let key = "manual_rounding_thresholds_v1"

    static func load() -> GradeThresholds? {
        guard let raw = UserDefaults.standard.dictionary(forKey: key),
              let three = raw["three"] as? Double,
              let four = raw["four"] as? Double,
              let five = raw["five"] as? Double else { return nil }
        let thresholds = GradeThresholds(three: three, four: four, five: five)
        return thresholds.valid ? thresholds : nil
    }

    static func save(_ thresholds: GradeThresholds?) {
        guard let thresholds else {
            UserDefaults.standard.removeObject(forKey: key)
            return
        }
        UserDefaults.standard.set(
            ["three": thresholds.three ?? 2.6, "four": thresholds.four ?? 3.6, "five": thresholds.five ?? 4.6],
            forKey: key
        )
    }
}

// MARK: - Движок

/// Быстрый сценарный расчёт по списку оценок — используется тестами и
/// местами, где не нужен полный `SimulationOutcome`.
struct SimulatedGrade: Identifiable {
    let id = UUID()
    let value: Int
    let weight: Double
}

struct GradeScenario {
    var excluded = Set<Int64>()
    var replacements: [Int64: Int] = [:]
    var additions = [SimulatedGrade]()
    var weighted = true

    func totals(for marks: [Mark]) -> GradeTotals {
        var sum = 0.0
        var weights = 0.0
        for mark in marks where !excluded.contains(mark.id) {
            guard let value = replacements[mark.id] ?? mark.value.flatMap(Int.init), (2...5).contains(value) else { continue }
            let weight = weighted ? max(0.1, mark.weight ?? 1) : 1
            sum += Double(value) * weight
            weights += weight
        }
        for grade in additions {
            let weight = weighted ? max(0.1, grade.weight) : 1
            sum += Double(grade.value) * weight
            weights += weight
        }
        return GradeTotals(sum: sum, weight: weights)
    }

    func average(for marks: [Mark]) -> Double? {
        totals(for: marks).average
    }
}

struct GradeTotals {
    let sum, weight: Double
    var average: Double? { weight > 0 ? sum / weight : nil }

    func required(value: Int, markWeight: Double, threshold: Double) -> Int? {
        guard let average, average < threshold, markWeight > 0, Double(value) > threshold else { return nil }
        let count = ceil((threshold * weight - sum) / (markWeight * (Double(value) - threshold)) - 1e-9)
        return (1...30).contains(count) ? Int(count) : nil
    }

    func margin(value: Int, threshold: Double) -> Int? {
        guard let average, average >= threshold, threshold > Double(value) else { return nil }
        return Int(floor((sum - threshold * weight + 1e-9) / (threshold - Double(value))))
    }
}

struct SimulatedMark: Identifiable {
    let id: Int64
    let original: Mark
    var override: Int?
    var excluded = false

    var isPointLike: Bool {
        let raw = (original.value ?? "").trimmingCharacters(in: .whitespaces)
        return raw == "." || raw.hasSuffix(".")
    }

    var isModified: Bool { override != nil || excluded }

    var effectiveValue: Int? {
        if let override { return override }
        guard let raw = original.value?.replacingOccurrences(of: ",", with: "."),
              let value = Double(raw), (2...5).contains(value) else { return nil }
        return Int(value.rounded())
    }

    /// Точка (вес будущей оценки) в средний балл не входит.
    var includedValue: Int? {
        guard !excluded, !isPointLike else { return nil }
        return effectiveValue
    }
}

struct VirtualMark: Identifiable {
    let id = UUID()
    let value: Int
    let weight: Double
}

struct GoalHint: Identifiable {
    let targetGrade: Int
    let threshold: Double
    let fives: Int
    let fours: Int
    let weight: Double
    let resultingAverage: Double
    var id: String { "\(targetGrade)-\(fives)-\(fours)-\(weight)" }
}

struct SafetyMargin {
    let currentGrade: Int
    let threshold: Double
    let safeTwos: Int?
    let safeThrees: Int?
}

struct SimulationOutcome {
    let baseAverage: Double?
    let simAverage: Double?
    let baseFinalMark: Int?
    let simFinalMark: Int?
    let activePoints: Int
    let expiredPoints: Int
    let hints: [GoalHint]
    let margin: SafetyMargin?

    var delta: Double? {
        guard let baseAverage, let simAverage else { return nil }
        return simAverage - baseAverage
    }
}

enum MarkCalculatorEngine {
    static func marks(from subject: SubjectAverage, extra: [Mark]) -> [SimulatedMark] {
        let source = (subject.marks?.isEmpty == false ? subject.marks : nil) ?? extra
        return source.map { SimulatedMark(id: $0.id, original: $0) }
    }

    static func calculate(
        subject: SubjectAverage,
        existing: [SimulatedMark],
        virtual: [VirtualMark],
        weighted: Bool,
        limits: GradeThresholds,
        extraMarks: [Mark]
    ) -> SimulationOutcome {
        let baseAverage = baselineAverage(subject: subject, marks: existing, weighted: weighted)
        let baseFinal = baseAverage.map { limits.finalMark(for: $0) }

        var sum = 0.0
        var totalWeight = 0.0
        var hasValid = false
        for mark in existing {
            guard let value = mark.includedValue else { continue }
            hasValid = true
            let w = weighted ? max(0.1, mark.original.weight ?? 1) : 1
            sum += Double(value) * w
            totalWeight += w
        }
        // Если список оценок пуст, но сервер отдал средний балл — считаем от него.
        if !hasValid, existing.isEmpty, let raw = subject.average,
           let apiAverage = Double(raw.replacingOccurrences(of: ",", with: ".")), apiAverage > 0 {
            sum = apiAverage
            totalWeight = 1
        }
        for mark in virtual where (2...5).contains(mark.value) {
            let w = weighted ? max(0.1, mark.weight) : 1
            sum += Double(mark.value) * w
            totalWeight += w
        }

        let simAverage = totalWeight > 0 ? sum / totalWeight : nil
        let simFinal = simAverage.map { limits.finalMark(for: $0) }

        // Точки: активные — дата в будущем (или её нет), сгоревшие — в прошлом.
        let today = DateKeys.day(Date())
        var activePoints = 0
        var expiredPoints = 0
        for mark in existing where mark.isPointLike && !mark.excluded && mark.override == nil {
            let date = String((mark.original.date ?? "").prefix(10))
            if date.isEmpty || date >= today { activePoints += 1 } else { expiredPoints += 1 }
        }

        return SimulationOutcome(
            baseAverage: baseAverage,
            simAverage: simAverage,
            baseFinalMark: baseFinal,
            simFinalMark: simFinal,
            activePoints: activePoints,
            expiredPoints: expiredPoints,
            hints: goalHints(sum: sum, weight: totalWeight, average: simAverage, weighted: weighted, limits: limits),
            margin: safetyMargin(sum: sum, weight: totalWeight, finalMark: simFinal, limits: limits)
        )
    }

    private static func baselineAverage(subject: SubjectAverage, marks: [SimulatedMark], weighted: Bool) -> Double? {
        var sum = 0.0
        var weight = 0.0
        for mark in marks {
            guard let value = mark.includedValue else { continue }
            let w = weighted ? max(0.1, mark.original.weight ?? 1) : 1
            sum += Double(value) * w
            weight += w
        }
        if weight > 0 { return sum / weight }
        if let raw = subject.average, let value = Double(raw.replacingOccurrences(of: ",", with: ".")), value > 0 { return value }
        return nil
    }

    /// Комбинации оценок, которые доводят средний балл до порога.
    static func goalHints(sum: Double, weight: Double, average: Double?, weighted: Bool, limits: GradeThresholds) -> [GoalHint] {
        guard let average else { return [] }
        var hints: [GoalHint] = []
        for grade in [5, 4, 3] {
            let threshold = limits.threshold(for: grade)
            if average >= threshold - 1e-6 { continue }
            let weights: [Double] = weighted ? [1, 2, 3] : [1]
            for w in weights {
                if let count = needed(sum: sum, weight: weight, value: 5, markWeight: w, threshold: threshold), (1...30).contains(count) {
                    let result = (sum + 5 * w * Double(count)) / (weight + w * Double(count))
                    hints.append(GoalHint(targetGrade: grade, threshold: threshold, fives: count, fours: 0, weight: w, resultingAverage: result))
                }
            }
            if grade <= 4, threshold < 4,
               let count = needed(sum: sum, weight: weight, value: 4, markWeight: 1, threshold: threshold), (1...30).contains(count),
               !hints.contains(where: { $0.targetGrade == grade && $0.weight == 1 && $0.fours == count }) {
                let result = (sum + 4 * Double(count)) / (weight + Double(count))
                hints.append(GoalHint(targetGrade: grade, threshold: threshold, fives: 0, fours: count, weight: 1, resultingAverage: result))
            }
            // Одну из пятёрок можно заменить четвёркой, если порог всё ещё держится.
            if grade == 5,
               let base = hints.first(where: { $0.targetGrade == 5 && $0.weight == 1 && $0.fives >= 2 && $0.fours == 0 }) {
                let fives = base.fives - 1
                let newWeight = weight + Double(base.fives)
                let newSum = sum + 5 * Double(fives) + 4
                if newWeight > 0, newSum / newWeight >= threshold - 1e-6 {
                    hints.append(GoalHint(targetGrade: grade, threshold: threshold, fives: fives, fours: 1, weight: 1, resultingAverage: newSum / newWeight))
                }
            }
        }
        return hints
    }

    /// Сколько одинаковых оценок нужно, чтобы дотянуть до порога.
    static func needed(sum: Double, weight: Double, value: Int, markWeight: Double, threshold: Double) -> Int? {
        let denominator = markWeight * (Double(value) - threshold)
        guard denominator > 1e-6 else { return nil }
        let raw = (threshold * weight - sum) / denominator
        if raw <= 1e-9 { return 0 }
        return Int(ceil(raw - 1e-9))
    }

    static func safetyMargin(sum: Double, weight: Double, finalMark: Int?, limits: GradeThresholds) -> SafetyMargin? {
        guard let finalMark, finalMark >= 3, weight > 0 else { return nil }
        let threshold = limits.threshold(for: finalMark)
        let buffer = sum - threshold * weight
        guard buffer >= -1e-6 else { return nil }
        let twos = threshold > 2 + 1e-6 ? max(0, Int(floor((buffer + 1e-9) / (threshold - 2)))) : nil
        let threes = threshold > 3 + 1e-6 ? max(0, Int(floor((buffer + 1e-9) / (threshold - 3)))) : nil
        return SafetyMargin(currentGrade: finalMark, threshold: threshold, safeTwos: twos, safeThrees: threes)
    }
}

enum DateKeys {
    static func day(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}

// MARK: - Экран

struct GradeSimulationView: View {
    let marks: [Mark]
    var subject: SubjectAverage? = nil
    @EnvironmentObject private var diary: Diary
    @Environment(\.colorScheme) private var colorScheme
    @State private var schoolThresholds: GradeThresholds?
    @State private var manualThresholds: GradeThresholds? = ManualThresholds.load()
    @State private var existing: [SimulatedMark] = []
    @State private var virtual: [VirtualMark] = []
    @State private var weighted = true
    @State private var value = 5
    @State private var weight = 1
    @State private var showLimits = false

    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }
    private var limits: GradeThresholds { manualThresholds ?? schoolThresholds ?? .fallback }

    private var subjectInfo: SubjectAverage {
        subject ?? SubjectAverage(
            subject_id: nil, subject_name: "Предмет", average: nil, count: marks.count,
            fixed_value: nil, period: nil, marks: marks, periods: nil, start: nil, end: nil
        )
    }

    private var outcome: SimulationOutcome {
        MarkCalculatorEngine.calculate(
            subject: subjectInfo, existing: existing, virtual: virtual,
            weighted: weighted, limits: limits, extraMarks: marks
        )
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                summaryCard
                sandboxCard
                matrixCard
                existingCard
                limitsCard
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 28)
        }
        .background(palette.surface.ignoresSafeArea())
        .navigationTitle("Калькулятор")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Сбросить") {
                    existing = MarkCalculatorEngine.marks(from: subjectInfo, extra: marks)
                    virtual = []
                }
                .disabled(virtual.isEmpty && !existing.contains { $0.isModified })
            }
        }
        .sheet(isPresented: $showLimits) {
            RoundingLimitsSheet(server: schoolThresholds ?? .fallback, manual: manualThresholds) { manual in
                manualThresholds = manual
                ManualThresholds.save(manual)
            }
        }
        .task(id: diary.student?.id) {
            existing = MarkCalculatorEngine.marks(from: subjectInfo, extra: marks)
            schoolThresholds = nil
            guard let id = diary.student?.id else { return }
            let fetched: GradeThresholds? = try? await diary.get(
                "/api/ej/core/family/v1/school_settings/rounding_limits",
                query: ["student_id": String(id)]
            )
            guard !Task.isCancelled, diary.student?.id == id else { return }
            schoolThresholds = fetched?.valid == true ? fetched : nil
        }
    }

    private var summaryCard: some View {
        let result = outcome
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Средний по сценарию").font(.caption).foregroundStyle(.secondary)
                    Text(scoreText(result.simAverage)).font(.system(size: 32, weight: .bold).monospacedDigit())
                }
                Spacer()
                if let final = result.simFinalMark {
                    Text("итог «\(final)»")
                        .font(.subheadline.weight(.bold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(palette.primaryContainer, in: Capsule())
                        .foregroundStyle(palette.onPrimaryContainer)
                }
            }
            HStack(spacing: 14) {
                metric("Было", scoreText(result.baseAverage))
                metric("Итог был", result.baseFinalMark.map(String.init) ?? "—")
                if let delta = result.delta {
                    metric("Δ", String(format: "%@%.2f", delta >= 0 ? "+" : "", delta))
                }
                if result.activePoints + result.expiredPoints > 0 {
                    metric("Точки", "\(result.activePoints) / \(result.expiredPoints)")
                }
            }
            Toggle("Учитывать вес оценок", isOn: $weighted).font(.subheadline)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surfaceContainerLow, in: ExpressiveShapes.card)
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.subheadline.weight(.semibold).monospacedDigit())
        }
    }

    private var sandboxCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Песочница").font(.headline)
            Picker("Оценка", selection: $value) {
                ForEach(2...5, id: \.self) { Text(String($0)).tag($0) }
            }
            .pickerStyle(.segmented)
            if weighted {
                Stepper("Вес: \(weight)", value: $weight, in: 1...10)
            }
            Button {
                virtual.append(VirtualMark(value: value, weight: Double(weight)))
            } label: {
                Label("Добавить оценку в расчёт", systemImage: "plus.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(palette.primary, in: Capsule())
                    .foregroundStyle(.white)
            }
            .buttonStyle(ExpressiveBounceButtonStyle())
            if !virtual.isEmpty {
                FlowChips(items: virtual.map { "\($0.value) ×\(Int($0.weight))" }) { index in
                    virtual.remove(at: index)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surfaceContainerLow, in: ExpressiveShapes.card)
    }

    @ViewBuilder private var matrixCard: some View {
        let result = outcome
        if !result.hints.isEmpty || result.margin != nil {
            VStack(alignment: .leading, spacing: 12) {
                Text("Матрица исходов").font(.headline)
                ForEach([5, 4, 3], id: \.self) { grade in
                    let hints = result.hints.filter { $0.targetGrade == grade }
                    if !hints.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("До «\(grade)» (от \(scoreText(limits.threshold(for: grade))) — нажми, чтобы добавить")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 108), spacing: 8)], spacing: 8) {
                                ForEach(hints) { hint in
                                    Button {
                                        add(hint)
                                    } label: {
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(hintLabel(hint)).font(.caption.weight(.bold))
                                            Text("×\(Int(hint.weight)) → \(scoreText(hint.resultingAverage))")
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 7)
                                        .background(palette.secondaryContainer, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    }
                                    .buttonStyle(ExpressiveBounceButtonStyle())
                                }
                            }
                        }
                    }
                }
                if let margin = result.margin {
                    Divider()
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "shield.lefthalf.filled").foregroundStyle(palette.primary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Запас прочности для «\(margin.currentGrade)» (от \(scoreText(margin.threshold)))")
                                .font(.caption.weight(.bold))
                            Text("Можно получить с весом ×1: двоек — \(marginText(margin.safeTwos)), троек — \(marginText(margin.safeThrees))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.surfaceContainerHigh, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.surfaceContainerLow, in: ExpressiveShapes.card)
        }
    }

    private var existingCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Текущие оценки (\(existing.count))").font(.headline)
                Spacer()
                let result = outcome
                if result.activePoints + result.expiredPoints > 0 {
                    Text("Точек: \(result.activePoints)" + (result.expiredPoints > 0 ? " • сгорело: \(result.expiredPoints)" : ""))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            if existing.isEmpty {
                Text("Оценки не загружены.").font(.caption).foregroundStyle(.secondary)
            }
            ForEach($existing) { $mark in
                HStack(spacing: 10) {
                    Text(mark.override.map(String.init) ?? mark.original.value ?? "—")
                        .font(.subheadline.weight(.bold))
                        .frame(width: 26)
                        .strikethrough(mark.excluded)
                        .foregroundStyle(mark.excluded ? .secondary : .primary)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(mark.original.control_form_name ?? (mark.isPointLike ? "Точка" : "Оценка"))
                            .font(.caption)
                            .lineLimit(1)
                        if let date = mark.original.date, !date.isEmpty {
                            Text(readableDate(date)).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if let weight = mark.original.weight, weight > 1 {
                        Text("×\(Int(weight))").font(.caption2).foregroundStyle(.secondary)
                    }
                    Menu {
                        ForEach(2...5, id: \.self) { replacement in
                            Button("Подставить \(replacement)") {
                                mark.override = replacement
                                mark.excluded = false
                            }
                        }
                        Button(mark.excluded ? "Вернуть в расчёт" : "Исключить из расчёта") { mark.excluded.toggle() }
                        if mark.isModified {
                            Button("Сбросить к исходной") {
                                mark.override = nil
                                mark.excluded = false
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .foregroundStyle(mark.isModified ? palette.primary : .secondary)
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surfaceContainerLow, in: ExpressiveShapes.card)
    }

    private var limitsCard: some View {
        Button { showLimits = true } label: {
            HStack(spacing: 10) {
                Image(systemName: "slider.horizontal.3")
                VStack(alignment: .leading, spacing: 1) {
                    Text("Пороги округления").font(.subheadline.weight(.semibold))
                    Text("\(scoreText(limits.threshold(for: 3))) · \(scoreText(limits.threshold(for: 4))) · \(scoreText(limits.threshold(for: 5)))\(manualThresholds == nil ? " — школьные" : " — вручную")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.surfaceContainerLow, in: ExpressiveShapes.card)
        }
        .buttonStyle(ExpressiveBounceButtonStyle())
    }

    private func hintLabel(_ hint: GoalHint) -> String {
        if hint.fives > 0, hint.fours > 0 { return "\(hint.fives)×5 + \(hint.fours)×4" }
        if hint.fives > 0 { return "\(hint.fives)×5" }
        return "\(hint.fours)×4"
    }

    private func add(_ hint: GoalHint) {
        for _ in 0..<hint.fives { virtual.append(VirtualMark(value: 5, weight: hint.weight)) }
        for _ in 0..<hint.fours { virtual.append(VirtualMark(value: 4, weight: hint.weight)) }
    }

    private func marginText(_ value: Int?) -> String {
        guard let value else { return "сколько угодно" }
        return "\(value) шт."
    }

    private func scoreText(_ value: Double?) -> String {
        guard let value else { return "—" }
        return value.formatted(.number.precision(.fractionLength(2)).locale(Locale(identifier: "ru_RU")))
    }
}

// MARK: - Чипы добавленных оценок

struct FlowChips: View {
    let items: [String]
    let onRemove: (Int) -> Void
    @Environment(\.colorScheme) private var colorScheme
    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), spacing: 6)], alignment: .leading, spacing: 6) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, title in
                Button { onRemove(index) } label: {
                    HStack(spacing: 4) {
                        Text(title).font(.caption.weight(.semibold))
                        Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(palette.secondaryContainer, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - Ручные пороги

struct RoundingLimitsSheet: View {
    let server: GradeThresholds
    let manual: GradeThresholds?
    let onApply: (GradeThresholds?) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var three: Double
    @State private var four: Double
    @State private var five: Double

    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }

    init(server: GradeThresholds, manual: GradeThresholds?, onApply: @escaping (GradeThresholds?) -> Void) {
        self.server = server
        self.manual = manual
        self.onApply = onApply
        let start = manual ?? server
        _three = State(initialValue: start.threshold(for: 3))
        _four = State(initialValue: start.threshold(for: 4))
        _five = State(initialValue: start.threshold(for: 5))
    }

    private var valid: Bool {
        (2.3...2.9).contains(three) && (3.3...3.9).contains(four) && (4.3...4.9).contains(five) && three < four && four < five
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    slider("Оценка «3» от", value: $three, range: 2.3...2.9)
                    slider("Оценка «4» от", value: $four, range: 3.3...3.9)
                    slider("Оценка «5» от", value: $five, range: 4.3...4.9)
                } footer: {
                    Text(valid ? "Пороги применяются только к расчёту на этом устройстве." : "Пороги должны идти по возрастанию: 3 < 4 < 5.")
                }
                if manual != nil {
                    Section {
                        Button("Сбросить к школьным порогам") {
                            onApply(nil)
                            dismiss()
                        }
                    } footer: {
                        Text("Школьные пороги: \(score(server.threshold(for: 3))) · \(score(server.threshold(for: 4))) · \(score(server.threshold(for: 5))).")
                    }
                }
            }
            .navigationTitle("Пороги округления")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Применить") {
                        onApply(GradeThresholds(three: three, four: four, five: five))
                        dismiss()
                    }
                    .disabled(!valid)
                }
            }
        }
    }

    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(score(value.wrappedValue))
                    .font(.body.weight(.bold).monospacedDigit())
                    .foregroundStyle(palette.primary)
            }
            Slider(
                value: Binding(
                    get: { value.wrappedValue },
                    set: { value.wrappedValue = ($0 * 20).rounded() / 20 }
                ),
                in: range,
                step: 0.05
            )
        }
    }

    private func score(_ value: Double) -> String {
        String(format: "%.2f", value)
    }
}
