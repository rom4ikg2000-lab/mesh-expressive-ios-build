import SwiftUI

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
}

struct GradeSimulationView: View {
    let marks: [Mark]
    @EnvironmentObject private var diary: Diary
    @State private var schoolThresholds: GradeThresholds?
    @State private var scenario = GradeScenario()
    @State private var value = 5
    @State private var weight = 1

    var body: some View {
        Form {
            Section {
                LabeledContent("Средний по загруженным оценкам", value: averageText(GradeScenario(weighted: scenario.weighted).average(for: marks)))
                LabeledContent("Средний по сценарию", value: averageText(scenario.average(for: marks)))
                Toggle("Учитывать вес оценок", isOn: $scenario.weighted)
            } footer: { Text("Изменения действуют только в калькуляторе до закрытия экрана.") }
            forecast
            Section("Добавить оценку") {
                Picker("Оценка", selection: $value) {
                    ForEach(2...5, id: \.self) { Text(String($0)).tag($0) }
                }.pickerStyle(.segmented)
                if scenario.weighted { Stepper("Вес: \(weight)", value: $weight, in: 1...10) }
                Button("Добавить в расчёт") { scenario.additions.append(SimulatedGrade(value: value, weight: Double(weight))) }
            }
            if !scenario.additions.isEmpty {
                Section("Добавленные оценки") {
                    ForEach(scenario.additions) { item in
                        HStack {
                            Text("\(item.value) · вес \(Int(item.weight))")
                            Spacer()
                            Button(role: .destructive) { scenario.additions.removeAll { $0.id == item.id } } label: {
                                Image(systemName: "minus.circle").accessibilityLabel("Убрать оценку")
                            }
                        }
                    }
                }
            }
            Section("Оценки из дневника") {
                ForEach(marks) { mark in
                    Menu {
                        ForEach(2...5, id: \.self) { replacement in
                            Button("Подставить \(replacement)") {
                                scenario.excluded.remove(mark.id)
                                scenario.replacements[mark.id] = replacement
                            }
                        }
                        Button("Исключить из расчёта") { scenario.excluded.insert(mark.id) }
                        Button("Вернуть исходную оценку") {
                            scenario.replacements.removeValue(forKey: mark.id)
                            scenario.excluded.remove(mark.id)
                        }
                    } label: {
                        HStack {
                            Text(scenario.replacements[mark.id].map(String.init) ?? mark.value ?? "—")
                                .strikethrough(scenario.excluded.contains(mark.id))
                            if let weight = mark.weight { Text("× \(weight.formatted())").font(.caption) }
                            Spacer()
                            Text(mark.date.map(readableDate) ?? "").foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Button("Сбросить сценарий") { scenario = GradeScenario() }
        }.expressiveListStyle().navigationTitle("Калькулятор")
        .task(id: diary.student?.id) {
            schoolThresholds = nil
            guard let id = diary.student?.id else { return }
            let limits: GradeThresholds? = try? await diary.get("/api/ej/core/family/v1/school_settings/rounding_limits", query: ["student_id": String(id)])
            guard !Task.isCancelled, diary.student?.id == id else { return }
            schoolThresholds = limits?.valid == true ? limits : nil
        }
    }

    @ViewBuilder private var forecast: some View {
        let totals = scenario.totals(for: marks)
        let limits = schoolThresholds ?? .fallback
        if let average = totals.average {
            let current = limits.steps.first { average >= $0.threshold }
            Section {
                LabeledContent("Прогноз итоговой", value: String(current?.grade ?? 2))
                if let current {
                    if let twos = totals.margin(value: 2, threshold: current.threshold) {
                        LabeledContent("Запас двоек с весом 1", value: String(twos))
                    }
                    if let threes = totals.margin(value: 3, threshold: current.threshold) {
                        LabeledContent("Запас троек с весом 1", value: String(threes))
                    }
                }
            } footer: {
                Text(schoolThresholds == nil ? "Пороги по умолчанию: 2,60 · 3,60 · 4,60." : "Расчёт по порогам округления школы.")
            }
            ForEach(limits.steps.map(\.grade), id: \.self) { grade in
                if let step = limits.steps.first(where: { $0.grade == grade }), average < step.threshold {
                    Section("До оценки \(grade) · порог \(averageText(step.threshold))") {
                        ForEach(scenario.weighted ? [1, 2, 3] : [1], id: \.self) { weight in
                            if let n = totals.required(value: 5, markWeight: Double(weight), threshold: step.threshold) {
                                LabeledContent("Пятёрок с весом \(weight)", value: String(n))
                            }
                        }
                        if let n = totals.required(value: 4, markWeight: 1, threshold: step.threshold) {
                            LabeledContent("Четвёрок с весом 1", value: String(n))
                        }
                        if totals.required(value: 5, markWeight: scenario.weighted ? 3 : 1, threshold: step.threshold) == nil {
                            Text("Цель недостижима за 30 новых оценок.").foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private func averageText(_ value: Double?) -> String {
        value?.formatted(.number.precision(.fractionLength(2)).locale(Locale(identifier: "ru_RU"))) ?? "—"
    }
}
