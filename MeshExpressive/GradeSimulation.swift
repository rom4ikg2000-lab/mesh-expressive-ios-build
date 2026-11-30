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

    func average(for marks: [Mark]) -> Double? {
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
        return weights > 0 ? sum / weights : nil
    }
}

struct GradeSimulationView: View {
    let marks: [Mark]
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
        }.navigationTitle("Калькулятор")
    }

    private func averageText(_ value: Double?) -> String {
        value?.formatted(.number.precision(.fractionLength(2)).locale(Locale(identifier: "ru_RU"))) ?? "—"
    }
}
