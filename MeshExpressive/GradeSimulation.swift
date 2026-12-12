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

// MARK: - Связка DTO → движок

/// Вес и признаки точки берём из ответа журнала, с запасным разбором значения.
extension JournalMark {
    init(_ mark: Mark) {
        let raw = mark.value ?? ""
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        let numeric = JournalMark.parseValue(trimmed)
        let isPointLike = trimmed == "." || trimmed.hasSuffix(".")
        self.init(
            id: String(mark.id),
            subject: mark.subject_name ?? "",
            subjectID: mark.subject_id ?? 0,
            value: numeric.map { Int($0.rounded()) } ?? 0,
            rawValue: trimmed,
            isPoint: mark.is_point == true || isPointLike,
            pointDate: mark.point_date,
            weight: mark.weight ?? 1,
            date: mark.date ?? "",
            topic: "",
            isExam: mark.is_exam == true,
            controlFormName: mark.control_form_name,
            comment: mark.comment,
            createdAt: mark.created_at,
            isPointCorrected: false,
            hasCorrection: false
        )
    }
}

extension SubjectJournal {
    init(_ subject: SubjectAverage, extra: [Mark], preferExtra: Bool = false) {
        // Вызывающий экран передаёт оценки выбранного периода; subject.marks
        // может содержать оценки другого периода или всего учебного года.
        let source = preferExtra ? extra : ((subject.marks?.isEmpty == false ? subject.marks : nil) ?? extra)
        let average = JournalMark.parseValue(subject.average) ?? 0
        self.init(
            subject: subject.subject_name ?? "",
            subjectID: subject.subject_id ?? 0,
            averageMark: average,
            marks: source.map(JournalMark.init)
        )
    }
}

extension MarkRoundingLimits {
    /// Пороги из локальной настройки (`GradeThresholds`) с приоритетом над школьными.
    init(_ thresholds: GradeThresholds) {
        self.init(
            two: 0,
            three: thresholds.three ?? 2.6,
            four: thresholds.four ?? 3.6,
            five: thresholds.five ?? 4.6,
            isFromServer: false,
            isManualOverride: true
        )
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
    @State private var existing: [SimulatedExistingMark] = []
    @State private var virtual: [VirtualMark] = []
    @State private var weighted = true
    @State private var value = 5
    @State private var weight = 1
    @State private var showLimits = false
    @State private var nextVirtualID: Int64 = 1

    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }
    private var limits: GradeThresholds { manualThresholds ?? schoolThresholds ?? .fallback }

    private var subjectInfo: SubjectAverage {
        subject ?? SubjectAverage(
            subject_id: nil, subject_name: "Предмет", average: nil, count: marks.count,
            fixed_value: nil, period: nil, marks: marks, periods: nil, start: nil, end: nil
        )
    }

    private var journal: SubjectJournal { SubjectJournal(subjectInfo, extra: marks, preferExtra: true) }

    private var outcome: SimulationResult {
        MarkSimulationEngine.calculate(
            subject: journal, existingMarks: existing, virtualMarks: virtual,
            showWeighted: weighted, limits: MarkRoundingLimits(limits)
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
                    existing = MarkSimulationEngine.initialMarks(for: journal)
                    virtual = []
                    nextVirtualID = 1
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
            weighted = StudyPreferences.load().weightedGPA
            existing = MarkSimulationEngine.initialMarks(for: journal)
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
                if result.simFinalMark > 0 {
                    Text("итог «\(result.simFinalMark)»")
                        .font(.subheadline.weight(.bold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(palette.primaryContainer, in: Capsule())
                        .foregroundStyle(palette.onPrimaryContainer)
                }
            }
            HStack(spacing: 14) {
                metric("Было", scoreText(result.baseAverage))
                metric("Итог был", result.baseFinalMark > 0 ? String(result.baseFinalMark) : "—")
                if result.delta != 0 {
                    metric("Δ", String(format: "%@%.2f", result.delta > 0 ? "+" : "", result.delta))
                }
                if result.activePointsCount + result.expiredPointsCount > 0 {
                    metric("Точки", "\(result.activePointsCount) / \(result.expiredPointsCount)")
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
                virtual.append(VirtualMark(id: nextVirtualID, value: value, weight: Double(weight)))
                nextVirtualID += 1
            } label: {
                Label("Добавить оценку в расчёт", systemImage: "plus.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(palette.primary, in: Capsule())
                    .foregroundStyle(palette.onPrimary)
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
        if !result.goalHints.isEmpty || result.safetyMargin != nil {
            VStack(alignment: .leading, spacing: 12) {
                Text("Матрица исходов").font(.headline)
                ForEach([5, 4, 3], id: \.self) { grade in
                    let hints = result.hints(for: grade)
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
                if let margin = result.safetyMargin {
                    Divider()
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "shield.lefthalf.filled").foregroundStyle(palette.primary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Запас прочности для «\(margin.currentGrade)» (от \(scoreText(margin.threshold)))")
                                .font(.caption.weight(.bold))
                            Text("Можно получить с весом ×1: двоек — \(marginText(margin.safeTwosX1)), троек — \(marginText(margin.safeThreesX1))")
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
                if result.activePointsCount + result.expiredPointsCount > 0 {
                    Text("Точек: \(result.activePointsCount)" + (result.expiredPointsCount > 0 ? " • сгорело: \(result.expiredPointsCount)" : ""))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            if existing.isEmpty {
                Text("Оценки не загружены.").font(.caption).foregroundStyle(.secondary)
            }
            ForEach($existing) { $mark in
                HStack(spacing: 10) {
                    Text(displayValue(mark))
                        .font(.subheadline.weight(.bold))
                        .frame(width: 26)
                        .strikethrough(mark.isExcluded)
                        .foregroundStyle(mark.isExcluded ? .secondary : .primary)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(mark.original.controlFormName ?? (mark.isPointLike ? "Точка" : "Оценка"))
                            .font(.caption)
                            .lineLimit(1)
                        if !mark.original.date.isEmpty {
                            Text(readableDate(mark.original.date)).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if mark.original.weight > 1 {
                        Text("×\(Int(mark.original.weight))").font(.caption2).foregroundStyle(.secondary)
                    }
                    Menu {
                        ForEach(2...5, id: \.self) { replacement in
                            Button("Подставить \(replacement)") {
                                mark.overrideValue = replacement
                                mark.isExcluded = false
                            }
                        }
                        Button(mark.isExcluded ? "Вернуть в расчёт" : "Исключить из расчёта") { mark.isExcluded.toggle() }
                        if mark.isModified {
                            Button("Сбросить к исходной") {
                                mark.overrideValue = nil
                                mark.isExcluded = false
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

    /// Значение в списке: подстановка, иначе исходное. Активная точка — прочерк.
    private func displayValue(_ mark: SimulatedExistingMark) -> String {
        if let override = mark.overrideValue { return String(override) }
        let raw = mark.original.rawValue
        if raw.isEmpty || raw == "." { return "—" }
        return raw
    }

    private func hintLabel(_ hint: MarkCombinationHint) -> String {
        if hint.fivesCount > 0, hint.foursCount > 0 { return "\(hint.fivesCount)×5 + \(hint.foursCount)×4" }
        if hint.fivesCount > 0 { return "\(hint.fivesCount)×5" }
        return "\(hint.foursCount)×4"
    }

    private func add(_ hint: MarkCombinationHint) {
        for _ in 0..<hint.fivesCount {
            virtual.append(VirtualMark(id: nextVirtualID, value: 5, weight: hint.weight))
            nextVirtualID += 1
        }
        for _ in 0..<hint.foursCount {
            virtual.append(VirtualMark(id: nextVirtualID, value: 4, weight: hint.weight))
            nextVirtualID += 1
        }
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
