import SwiftUI

struct CdzResultView: View {
    @ObservedObject var model: CdzSolveModel
    let onClose: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    summary
                    if !model.resultTasks.isEmpty {
                        Text("Разбор заданий").font(.headline)
                        ForEach(model.resultTasks) { task in
                            resultCard(task)
                        }
                    }
                    if let error = model.error {
                        Text(error).font(.footnote).foregroundStyle(.red)
                    }
                }
                .padding(16)
            }
            .background(palette.surface.ignoresSafeArea())
            .navigationTitle("Результат")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово", action: onClose)
                }
            }
        }
    }

    private var summary: some View {
        let info = model.resultInfo
        let got = info?.gotScore ?? 0
        let maxScore = info?.maxScore ?? 0
        let fraction = maxScore > 0 ? min(1, max(0, got / maxScore)) : 0
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 18) {
                ZStack {
                    Circle().stroke(palette.primary.opacity(0.15), lineWidth: 10)
                    Circle()
                        .trim(from: 0, to: fraction)
                        .stroke(palette.primary, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 2) {
                        Text(scoreText(got)).font(.title2.bold())
                        Text("из \(scoreText(maxScore))").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .frame(width: 104, height: 104)

                VStack(alignment: .leading, spacing: 6) {
                    Text(headline(info)).font(.title3.bold())
                    Text("Попытка \(info?.attemptNumber ?? 0) · \(timeText(info?.duration ?? 0))")
                        .font(.caption).foregroundStyle(.secondary)
                    if let info {
                        Text("Верно \(info.correct) · Частично \(info.partial) · Ошибки \(info.wrong) · Пропущено \(info.missed)")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }

            if let info, info.waiting > 0 {
                Label("На проверке учителем: \(info.waiting)", systemImage: "hourglass")
                    .font(.footnote).foregroundStyle(.orange)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func resultCard(_ task: CdzResultTask) -> some View {
        let accent: Color = task.status.lowercased().contains("correct") && !task.status.lowercased().contains("in")
            ? .green
            : (task.status.lowercased().contains("partial") ? .orange : (task.status.isEmpty ? .secondary : .red))
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Задание \(task.order + 1)").font(.subheadline.weight(.semibold))
                Spacer()
                if task.maxScore > 0 {
                    Text("\(scoreText(task.score)) / \(scoreText(task.maxScore))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(accent)
                }
                Image(systemName: statusIcon(task.status))
                    .foregroundStyle(accent)
            }
            ForEach(task.blocks) { block in
                CdzBlockView(block: block)
            }
            if let user = task.userAnswer {
                Text("Ваш ответ: \(CdzSummary.text(answer: task.answer, user: user))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if let feedback = task.feedback, !CdzSummary.plain(feedback).isEmpty {
                Text(CdzSummary.plain(feedback))
                    .font(.footnote)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func headline(_ info: CdzAttemptInfo?) -> String {
        guard let info, info.maxScore > 0 else { return "Попытка завершена" }
        let percent = Int((info.gotScore / info.maxScore * 100).rounded())
        if percent >= 85 { return "Отлично!" }
        if percent >= 65 { return "Хороший результат" }
        if percent >= 45 { return "Есть что улучшить" }
        return "Нужно повторить"
    }

    private func statusIcon(_ status: String) -> String {
        let value = status.lowercased()
        if value.contains("partial") { return "circle.lefthalf.filled" }
        if value.contains("correct") { return "checkmark.circle.fill" }
        if value.contains("wrong") || value.contains("incorrect") { return "xmark.circle.fill" }
        if value.contains("wait") { return "hourglass" }
        return "circle.dashed"
    }

    private func scoreText(_ value: Double) -> String {
        value.rounded() == value ? String(Int(value)) : String(format: "%.1f", value)
    }

    private func timeText(_ seconds: Int) -> String {
        let h = seconds / 3600
        let m = (seconds % 3600) / 60
        return h > 0 ? "\(h) ч \(m) мин" : "\(m) мин"
    }
}

enum CdzSummary {
    static func text(answer: CdzJSON, user: CdzJSON) -> String {
        let type = CdzParser.answerType(answer)
        let options = CdzParser.options(answer)
        func label(_ id: String) -> String { options.first(where: { $0.id == id })?.label ?? id }

        if let ids = user.cdzArray("ids") as? [String], !ids.isEmpty {
            return ids.map(label).joined(separator: ", ")
        }
        if !user.cdzString("id").isEmpty { return label(user.cdzString("id")) }
        if let strings = user.cdzArray("string") as? [String], !strings.isEmpty {
            return strings.joined(separator: ", ")
        }
        if !user.cdzString("string").isEmpty { return user.cdzString("string") }
        if let numbers = user.cdzArray("number"), !numbers.isEmpty {
            return numbers.map(CdzValue.string).joined(separator: ", ")
        }
        if !user.cdzString("number").isEmpty { return user.cdzString("number") }
        if !user.cdzStrings("ids_order").isEmpty { return user.cdzStrings("ids_order").map(label).joined(separator: " → ") }
        let groupedOptions = user.cdzDicts("grouped_options")
        if !groupedOptions.isEmpty {
            return groupedOptions.map { group in
                let ids = group.cdzStrings("ids_order")
                return "\(group.cdzString("order_group_id")): " + ids.map(label).joined(separator: " → ")
            }.joined(separator: "; ")
        }
        if let groups = user.cdzArray("groups") as? [CdzJSON], !groups.isEmpty {
            return groups.map { "\($0.cdzString("group_id")): " + $0.cdzStrings("options_ids").map(label).joined(separator: ", ") }
                .joined(separator: "; ")
        }
        if let match = user.cdzDict("match"), !match.isEmpty {
            return match.keys.sorted().map { key in
                let target = CdzValue.array(match[key])?.first.map(CdzValue.string) ?? CdzValue.string(match[key])
                return "\(label(key)) → \(label(target))"
            }.joined(separator: "; ")
        }
        if let cells = user.cdzDict("cells") {
            var parts: [String] = []
            for (row, value) in cells.sorted(by: { $0.key < $1.key }) {
                if let columns = CdzValue.dict(value) {
                    for (column, cell) in columns.sorted(by: { $0.key < $1.key }) {
                        let text = CdzParser.cellText(cell)
                        if !text.isEmpty { parts.append("\(row),\(column): \(text)") }
                    }
                } else {
                    let text = CdzParser.cellText(value)
                    if !text.isEmpty { parts.append(text) }
                }
            }
            if !parts.isEmpty { return parts.joined(separator: "; ") }
        }
        if let cells = user.cdzArray("cells") as? [CdzJSON], !cells.isEmpty {
            return cells.map { cell in
                let value = cell.cdzStrings("option_ids").isEmpty ? (cell.cdzString("string").isEmpty ? cell.cdzString("number") : cell.cdzString("string")) : cell.cdzStrings("option_ids").map(label).joined(separator: ", ")
                return "\(cell.cdzString("row")),\(cell.cdzString("column")): \(value)"
            }.joined(separator: "; ")
        }
        if let positions = user.cdzArray("text_position_answer") as? [CdzJSON], !positions.isEmpty {
            return positions.map { label($0.cdzString("id")) }.joined(separator: ", ")
        }
        if let positions = user.cdzArray("text_input_answer") as? [CdzJSON], !positions.isEmpty {
            return positions.map { $0.cdzStrings("input_strings").joined(separator: ", ") }.joined(separator: "; ")
        }
        _ = type
        return plain(user)
    }

    static func plain(_ json: CdzJSON?) -> String {
        guard let json, !json.isEmpty else { return "" }
        if let data = try? JSONSerialization.data(withJSONObject: json, options: [.sortedKeys]),
           let string = String(data: data, encoding: .utf8) {
            return string
        }
        return ""
    }
}
