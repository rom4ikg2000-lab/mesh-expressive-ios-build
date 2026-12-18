import SwiftUI
import UIKit

struct CdzEntryView: View {
    @EnvironmentObject var diary: Diary
    @StateObject private var model = CdzSolveModel()
    @State private var link = ""
    @State private var showSolve = false
    @Environment(\.colorScheme) private var colorScheme
    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        Image(systemName: "checklist")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(palette.primary)
                            .frame(width: 46, height: 46)
                            .background(palette.primaryContainer, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Цифровые задания").font(.headline)
                            Text("Ссылка из домашнего задания или теста")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Text("Вставьте ссылку запуска ЦДЗ — задания откроются внутри приложения, без браузера.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .padding(16)
                .background(palette.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 20, style: .continuous))

                VStack(alignment: .leading, spacing: 10) {
                    Text("Ссылка запуска").font(.subheadline.weight(.semibold))
                    TextField("https://uchebnik.mos.ru/exam/…", text: $link, axis: .vertical)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .lineLimit(2...4)
                        .padding(12)
                        .background(palette.surfaceContainerHigh, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }

                HStack(spacing: 10) {
                    Button {
                        if let value = UIPasteboard.general.string { link = value }
                    } label: {
                        Label("Вставить", systemImage: "doc.on.clipboard")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        Task {
                            await model.start(url: link, diary: diary)
                            if model.phase == .game { showSolve = true }
                        }
                    } label: {
                        Label("Открыть", systemImage: "arrow.right.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.busy)
                }

                if model.busy {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Открываем попытку…").font(.footnote).foregroundStyle(.secondary)
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Label("Где взять ссылку", systemImage: "lightbulb")
                        .font(.subheadline.weight(.semibold))
                    Text("Откройте домашнее задание в дневнике, найдите тест или проверочную работу и скопируйте ссылку «Открыть в ЦДЗ». Ссылка содержит /exam/challenge/…")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .padding(14)
                .background(palette.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                if let error = model.error {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
            .padding(16)
        }
        .background(palette.surface.ignoresSafeArea())
        .navigationTitle("ЦДЗ")
        .navigationBarTitleDisplayMode(.large)
        .navigationDestination(isPresented: $showSolve) {
            CdzSolveView(model: model)
        }
    }
}

struct CdzSolveView: View {
    @ObservedObject var model: CdzSolveModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var confirmFinish = false
    @State private var showAi = false
    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }

    @ViewBuilder private var phaseContent: some View {
        if model.phase == .result {
            CdzResultView(model: model) {
                model.restart()
                dismiss()
            }
        } else if let task = model.currentTask {
            game(task)
        } else if model.phase == .loading {
            loadingContent
        } else {
            notOpenedContent
        }
    }

    private var loadingContent: some View {
        VStack(spacing: 14) {
            ProgressView()
            Text(model.busy ? "Готовим задания…" : "Открываем попытку…")
                .font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.surface.ignoresSafeArea())
    }

    private var notOpenedContent: some View {
        VStack(spacing: 12) {
            Image(systemName: "doc.questionmark")
                .font(.system(size: 44)).foregroundStyle(.secondary)
            Text("Попытка не открыта").font(.headline)
            Button("Назад") { dismiss() }.buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.surface.ignoresSafeArea())
    }

    var body: some View {
        phaseContent
        .navigationTitle("Задание \(model.current + 1) из \(max(model.tasks.count, 1))")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    showAi = true
                } label: {
                    Image(systemName: "sparkles")
                }
                .disabled(model.phase != .game || model.currentTask == nil)
                .accessibilityLabel("Решить с ИИ")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Завершить", role: .destructive) { confirmFinish = true }
                    .disabled(model.phase != .game || model.busy)
            }
        }
        .sheet(isPresented: $showAi) {
            if let task = model.currentTask {
                CdzAiAssistantSheet(task: task) { json in
                    model.update(task.id, answer: json)
                }
            }
        }
        .confirmationDialog("Завершить попытку?", isPresented: $confirmFinish, titleVisibility: .visible) {
            Button("Завершить и проверить", role: .destructive) {
                Task { await model.finish() }
            }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text(model.unsavedCount > 0
                 ? "Несохранённых ответов: \(model.unsavedCount). Они будут отправлены перед завершением."
                 : "После завершения изменить ответы нельзя.")
        }
        .alert("Ошибка", isPresented: Binding(
            get: { model.error != nil },
            set: { if !$0 { model.error = nil } }
        )) {
            Button("Понятно", role: .cancel) {}
        } message: {
            Text(model.error ?? "")
        }
    }

    private func game(_ task: CdzTask) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                taskStrip
                questionCard(task)
                answerCard(task)
                if let message = model.message {
                    Label(message, systemImage: "info.circle")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(palette.surface.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) { bottomBar(task) }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Попытка \(model.attemptID > 0 ? "#\(model.attemptID)" : "")")
                    .font(.footnote).foregroundStyle(.secondary)
                Spacer()
                CdzTimerLabel(startedAt: model.startedAt)
            }
            ProgressView(value: model.progress)
                .tint(palette.primary)
            HStack {
                Text("Отвечено \(model.answeredCount) из \(model.tasks.count)")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text("Сохранено \(model.saved.count)")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(palette.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var taskStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Array(model.tasks.enumerated()), id: \.element.id) { index, item in
                    Button {
                        model.select(index)
                    } label: {
                        Text(String(index + 1))
                            .font(.caption.weight(.semibold))
                            .frame(width: 30, height: 30)
                            .foregroundStyle(index == model.current ? palette.onPrimary : Color.primary)
                            .background(
                                index == model.current
                                    ? palette.primary
                                    : (model.isSaved(item.id) ? Color.green.opacity(0.18) : palette.surfaceContainerHigh),
                                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func questionCard(_ task: CdzTask) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("Задание \(task.number)")
                    .font(.headline)
                if model.isSaved(task.id) {
                    Label("Сохранено", systemImage: "checkmark.circle.fill")
                        .font(.caption).foregroundStyle(.green)
                }
            }
            ForEach(task.blocks) { block in
                CdzBlockView(block: block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(palette.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func answerCard(_ task: CdzTask) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Ответ").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            CdzAnswerView(model: model, task: task)
                .id("\(task.id)-\(task.type)")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(palette.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func bottomBar(_ task: CdzTask) -> some View {
        HStack(spacing: 8) {
            Button {
                model.select(max(0, model.current - 1))
            } label: {
                Image(systemName: "chevron.left")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(model.current == 0)

            Button {
                Task { await model.saveCurrent() }
            } label: {
                Label(model.isSaved(task.id) ? "Сохранено" : "Сохранить", systemImage: "tray.and.arrow.down")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!model.isAnswered(task.id) || model.busy)

            Button {
                model.select(min(model.tasks.count - 1, model.current + 1))
            } label: {
                Image(systemName: "chevron.right")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(model.current >= model.tasks.count - 1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
    }

    private static func duration(_ seconds: Int) -> String {
        let h = seconds / 3600
        let m = (seconds % 3600) / 60
        let s = seconds % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }
}

struct CdzBlockView: View {
    let block: CdzBlock

    var body: some View {
        switch block.kind {
        case .text:
            Text(block.text)
                .font(.body)
                .textSelection(.enabled)
        case .math:
            Text(block.text)
                .font(.system(.body, design: .serif))
                .textSelection(.enabled)
        case .image:
            if let url = URL(string: block.imageURL) {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFit()
                    } else {
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color.secondary.opacity(0.12))
                            .frame(height: 140)
                            .overlay { ProgressView() }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        case .video:
            if let url = URL(string: block.videoURL) {
                Link(destination: url) {
                    Label(block.description.isEmpty ? "Открыть видео" : block.description, systemImage: "play.rectangle.fill")
                        .font(.subheadline)
                }
            }
        }
    }
}

struct CdzAnswerView: View {
    @ObservedObject var model: CdzSolveModel
    let task: CdzTask

    var body: some View {
        if task.isChoice {
            CdzChoiceAnswer(model: model, task: task)
        } else if task.isText {
            CdzTextAnswer(model: model, task: task)
        } else if task.isOrder {
            CdzOrderAnswer(model: model, task: task)
        } else if task.isOrderMultiple {
            CdzOrderMultipleAnswer(model: model, task: task)
        } else if task.isMatch {
            CdzMatchAnswer(model: model, task: task)
        } else if task.isGroups {
            CdzGroupsAnswer(model: model, task: task)
        } else if task.isTable, let table = task.table {
            CdzTableAnswer(model: model, task: task, table: table)
        } else if task.isGrid, let grid = task.grid {
            CdzGridAnswer(model: model, task: task, grid: grid)
        } else if task.isInlineChoice {
            CdzInlineAnswer(model: model, task: task)
        } else if task.isGapTextInput {
            CdzGapInputAnswer(model: model, task: task)
        } else {
            CdzFallbackAnswer(model: model, task: task)
        }
    }
}

private struct CdzChoiceAnswer: View {
    @ObservedObject var model: CdzSolveModel
    let task: CdzTask
    @Environment(\.colorScheme) private var colorScheme
    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }

    private var selected: Set<String> {
        let answer = model.answer(task.id)
        let ids = answer.cdzStrings("ids")
        if !ids.isEmpty { return Set(ids) }
        let id = answer.cdzString("id")
        return id.isEmpty ? [] : [id]
    }

    var body: some View {
        VStack(spacing: 6) {
            ForEach(task.options) { option in
                let isSelected = selected.contains(option.id)
                Button {
                    if task.isMultiple {
                        var ids = Array(selected)
                        if let index = ids.firstIndex(of: option.id) { ids.remove(at: index) } else { ids.append(option.id) }
                        model.update(task.id, answer: CdzAnswerBuilder.multiple(type: task.type, ids: ids))
                    } else {
                        model.update(task.id, answer: CdzAnswerBuilder.single(type: task.type, id: option.id))
                    }
                } label: {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: task.isMultiple
                              ? (isSelected ? "checkmark.square.fill" : "square")
                              : (isSelected ? "largecircle.fill.circle" : "circle"))
                            .font(.title3)
                            .foregroundStyle(isSelected ? palette.primary : Color.secondary)
                        VStack(alignment: .leading, spacing: 6) {
                            if !option.imageURL.isEmpty, let url = URL(string: option.imageURL) {
                                AsyncImage(url: url) { image in
                                    image.resizable().scaledToFit()
                                } placeholder: { ProgressView() }
                                .frame(maxHeight: 160)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            if !option.label.isEmpty {
                                Text(option.label).font(.body).multilineTextAlignment(.leading)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        isSelected ? palette.primaryContainer : palette.surfaceContainerHigh,
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private struct CdzTextAnswer: View {
    @ObservedObject var model: CdzSolveModel
    let task: CdzTask
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if task.type == "answer/free" {
                TextEditor(text: $text)
                    .frame(minHeight: 130)
                    .padding(8)
                    .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                TextField(hint, text: $text, axis: .vertical)
                    .keyboardType(task.type == "answer/number" ? .decimalPad : .default)
                    .lineLimit(1...3)
                    .padding(12)
                    .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            Text(hint).font(.caption).foregroundStyle(.secondary)
        }
        .onAppear { text = initialText() }
        .onChange(of: text) { value in
            model.update(task.id, answer: CdzAnswerBuilder.text(type: task.type, value: value))
        }
    }

    private var hint: String {
        switch task.type {
        case "answer/number": return "Число, например 42 или 3,5"
        case "answer/number/interval": return "Интервал, например [1; 5)"
        case "answer/free": return "Развёрнутый ответ"
        default: return "Слово или фраза"
        }
    }

    private func initialText() -> String {
        let answer = model.answer(task.id)
        if let strings = answer.cdzArray("string") as? [String], !strings.isEmpty { return strings.joined(separator: " ") }
        let string = answer.cdzString("string")
        if !string.isEmpty { return string }
        if let numbers = answer.cdzArray("number"), !numbers.isEmpty {
            return numbers.map(CdzValue.string).joined(separator: " ")
        }
        return answer.cdzString("number")
    }
}

private struct CdzOrderAnswer: View {
    @ObservedObject var model: CdzSolveModel
    let task: CdzTask

    private var order: [String] {
        let saved = model.answer(task.id).cdzStrings("ids_order").filter { id in task.options.contains { $0.id == id } }
        return saved + task.options.map(\.id).filter { !saved.contains($0) }
    }

    var body: some View {
        let items = order.compactMap { id in task.options.first(where: { $0.id == id }) }
        VStack(spacing: 6) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, option in
                HStack(spacing: 8) {
                    Text("\(index + 1)").font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 22)
                    Text(option.label).font(.body).frame(maxWidth: .infinity, alignment: .leading)
                    Button { move(index, -1) } label: { Image(systemName: "chevron.up") }
                        .disabled(index == 0)
                    Button { move(index, 1) } label: { Image(systemName: "chevron.down") }
                        .disabled(index == items.count - 1)
                }
                .padding(10)
                .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }

    private func move(_ index: Int, _ delta: Int) {
        var ids = order
        let target = index + delta
        guard ids.indices.contains(index), ids.indices.contains(target) else { return }
        ids.swapAt(index, target)
        model.update(task.id, answer: CdzAnswerBuilder.order(type: task.type, ids: ids))
    }
}

private struct CdzOrderMultipleAnswer: View {
    @ObservedObject var model: CdzSolveModel
    let task: CdzTask

    var body: some View {
        let selections = CdzParser.orderMultipleSelections(model.answer(task.id), groups: task.orderGroups)
        VStack(alignment: .leading, spacing: 12) {
            ForEach(task.orderGroups) { group in
                let ids = selections[group.groupID] ?? []
                let items = ids.compactMap { id in group.options.first(where: { $0.id == id }) }
                VStack(alignment: .leading, spacing: 6) {
                    Text(group.groupID).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, option in
                        HStack(spacing: 8) {
                            Text("\(index + 1)").font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 22)
                            Text(option.label).font(.body).frame(maxWidth: .infinity, alignment: .leading)
                            Button { move(groupID: group.groupID, ids: ids, index: index, delta: -1) } label: { Image(systemName: "chevron.up") }
                                .disabled(index == 0)
                            Button { move(groupID: group.groupID, ids: ids, index: index, delta: 1) } label: { Image(systemName: "chevron.down") }
                                .disabled(index == items.count - 1)
                        }
                        .padding(10)
                        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }
        }
    }

    private func move(groupID: String, ids: [String], index: Int, delta: Int) {
        var all = CdzParser.orderMultipleSelections(model.answer(task.id), groups: task.orderGroups)
        var list = all[groupID] ?? ids
        let target = index + delta
        guard list.indices.contains(index), list.indices.contains(target) else { return }
        list.swapAt(index, target)
        all[groupID] = list
        model.update(task.id, answer: CdzAnswerBuilder.orderMultiple(all))
    }
}

private struct CdzMatchAnswer: View {
    @ObservedObject var model: CdzSolveModel
    let task: CdzTask

    private var sources: [CdzOption] { task.options.filter(\.isSource) }
    private var targets: [CdzOption] { task.options.filter { !$0.isSource } }

    var body: some View {
        let pairs = CdzParser.matchSelections(model.answer(task.id))
        VStack(spacing: 8) {
            ForEach(sources) { source in
                HStack(spacing: 10) {
                    Text(source.label).font(.body).frame(maxWidth: .infinity, alignment: .leading)
                    Menu {
                        Button("Не выбрано") { set(source.id, nil, pairs) }
                        ForEach(targets) { target in
                            Button(target.label) { set(source.id, target.id, pairs) }
                        }
                    } label: {
                        Text(pairs[source.id].flatMap { id in targets.first(where: { $0.id == id })?.label } ?? "Выбрать")
                            .font(.subheadline)
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(Color.secondary.opacity(0.12), in: Capsule())
                    }
                }
                .padding(10)
                .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }

    private func set(_ source: String, _ target: String?, _ current: [String: String]) {
        var pairs = current
        pairs[source] = target
        model.update(task.id, answer: CdzAnswerBuilder.match(type: task.type, pairs: pairs))
    }
}

private struct CdzGroupsAnswer: View {
    @ObservedObject var model: CdzSolveModel
    let task: CdzTask

    private var groups: [CdzOption] { task.options.filter(\.isGroup) }
    private var items: [CdzOption] { task.options.filter { !$0.isGroup } }

    var body: some View {
        let selections = groupSelections()
        VStack(spacing: 8) {
            ForEach(items) { item in
                let current = groups.first(where: { selections[$0.id]?.contains(item.id) == true })
                HStack(spacing: 10) {
                    Text(item.label).font(.body).frame(maxWidth: .infinity, alignment: .leading)
                    Menu {
                        Button("Не выбрано") { assign(item.id, nil, selections) }
                        ForEach(groups) { group in
                            Button(group.label) { assign(item.id, group.id, selections) }
                        }
                    } label: {
                        Text(current?.label ?? "Группа")
                            .font(.subheadline)
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(Color.secondary.opacity(0.12), in: Capsule())
                    }
                }
                .padding(10)
                .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }

    private func groupSelections() -> [String: [String]] {
        var out: [String: [String]] = [:]
        for item in model.answer(task.id).cdzDicts("groups") {
            let id = item.cdzString("group_id")
            let ids = item.cdzStrings("options_ids")
            if !id.isEmpty { out[id] = ids }
        }
        return out
    }

    private func assign(_ optionID: String, _ groupID: String?, _ current: [String: [String]]) {
        var map = current
        for key in Array(map.keys) { map[key]?.removeAll { $0 == optionID } }
        if let groupID { map[groupID, default: []].append(optionID) }
        model.update(task.id, answer: CdzAnswerBuilder.groups(type: task.type, selections: map))
    }
}

private struct CdzTableAnswer: View {
    @ObservedObject var model: CdzSolveModel
    let task: CdzTask
    let table: CdzTable

    var body: some View {
        let values = CdzParser.tableValues(model.answer(task.id))
        ScrollView(.horizontal, showsIndicators: true) {
            VStack(spacing: 2) {
                ForEach(0..<table.rows, id: \.self) { row in
                    HStack(spacing: 2) {
                        ForEach(0..<table.columns, id: \.self) { column in
                            cell(row: row, column: column, values: values)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func cell(row: Int, column: Int, values: [CdzCellKey: String]) -> some View {
        let key = CdzCellKey(row, column)
        let text = values[key] ?? ""
        let isHeader = (table.columnHeaders && row == 0) || (table.rowHeaders && column == 0)
        if isHeader {
            Text(table.value(row, column).isEmpty ? text : table.value(row, column))
                .font(.caption.weight(.semibold))
                .frame(minWidth: 64, minHeight: 36)
                .padding(4)
                .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        } else if table.isInput(row, column) {
            TextField("", text: Binding(
                get: { values[key] ?? "" },
                set: { newValue in
                    var next = values
                    next[key] = newValue
                    model.update(task.id, answer: CdzAnswerBuilder.table(type: task.type, values: next))
                }
            ))
            .multilineTextAlignment(.center)
            .frame(minWidth: 64, minHeight: 36)
            .textFieldStyle(.roundedBorder)
        } else {
            Text(text)
                .font(.caption)
                .frame(minWidth: 64, minHeight: 36)
                .padding(4)
                .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }
}

private struct CdzGridAnswer: View {
    @ObservedObject var model: CdzSolveModel
    let task: CdzTask
    let grid: CdzGrid

    var body: some View {
        let values = CdzParser.gridValues(model.answer(task.id))
        ScrollView(.horizontal, showsIndicators: true) {
            VStack(spacing: 2) {
                ForEach(grid.rows, id: \.self) { row in
                    HStack(spacing: 2) {
                        ForEach(grid.columns, id: \.self) { column in
                            cell(row: row, column: column, values: values)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func cell(row: Int, column: Int, values: [CdzCellKey: CdzGridValue]) -> some View {
        let key = CdzCellKey(row, column)
        let cell = grid.cell(row, column)
        let current = values[key] ?? CdzGridValue()
        if let cell {
            if cell.header {
                Text(cell.text)
                    .font(.caption.weight(.semibold))
                    .frame(minWidth: 64, minHeight: 34)
                    .padding(4)
                    .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            } else if cell.input {
                if cell.options.isEmpty {
                    TextField("", text: Binding(
                        get: { current.manual },
                        set: { newValue in
                            setValue(key, CdzGridValue(optionIDs: current.optionIDs, manual: newValue), values)
                        }
                    ))
                    .multilineTextAlignment(.center)
                    .frame(minWidth: 64, minHeight: 34)
                    .textFieldStyle(.roundedBorder)
                } else {
                    Menu {
                        if cell.multiple {
                            ForEach(cell.options) { option in
                                Button {
                                    var ids = current.optionIDs
                                    if let index = ids.firstIndex(of: option.id) { ids.remove(at: index) } else { ids.append(option.id) }
                                    setValue(key, CdzGridValue(optionIDs: ids, manual: current.manual), values)
                                } label: {
                                    HStack {
                                        Text(option.label)
                                        if current.optionIDs.contains(option.id) { Image(systemName: "checkmark") }
                                    }
                                }
                            }
                        } else {
                            ForEach(cell.options) { option in
                                Button(option.label) {
                                    setValue(key, CdzGridValue(optionIDs: [option.id], manual: ""), values)
                                }
                            }
                        }
                    } label: {
                        Text(current.optionIDs.compactMap { id in cell.options.first(where: { $0.id == id })?.label }.joined(separator: ", ").ifEmpty("Выбрать"))
                            .font(.caption)
                            .padding(6)
                            .frame(minWidth: 64)
                    }
                }
            } else {
                Text(cell.text)
                    .font(.caption)
                    .frame(minWidth: 64, minHeight: 34)
                    .padding(4)
                    .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
        }
    }

    private func setValue(_ key: CdzCellKey, _ value: CdzGridValue, _ current: [CdzCellKey: CdzGridValue]) {
        var next = current
        next[key] = value
        model.update(task.id, answer: CdzAnswerBuilder.grid(type: task.type, values: next))
    }
}

private struct CdzInlineAnswer: View {
    @ObservedObject var model: CdzSolveModel
    let task: CdzTask

    var body: some View {
        let selections = CdzParser.inlineSelections(model.answer(task.id))
        VStack(spacing: 8) {
            ForEach(task.inlineChoices) { gap in
                HStack(spacing: 10) {
                    Text("Пропуск \(index(of: gap) + 1)")
                        .font(.caption).foregroundStyle(.secondary)
                        .frame(width: 92, alignment: .leading)
                    Menu {
                        ForEach(gap.options) { option in
                            Button(option.label) {
                                select(gap, option.id, selections)
                            }
                        }
                    } label: {
                        Text(selections[gap.positionID].flatMap { id in gap.options.first(where: { $0.id == id })?.label } ?? "Выбрать")
                            .font(.subheadline)
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(Color.secondary.opacity(0.12), in: Capsule())
                    }
                    Spacer()
                }
                .padding(8)
                .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
    }

    private func index(of gap: CdzInlineChoice) -> Int {
        task.inlineChoices.firstIndex(where: { $0.positionID == gap.positionID }) ?? 0
    }

    private func select(_ gap: CdzInlineChoice, _ optionID: String, _ current: [String: String]) {
        var all: [CdzInlineSelection] = []
        for item in task.inlineChoices {
            let id = item.positionID == gap.positionID ? optionID : current[item.positionID]
            if let id, !id.isEmpty {
                all.append(CdzInlineSelection(textID: item.textID, positionID: item.positionID, optionID: id))
            }
        }
        model.update(task.id, answer: CdzAnswerBuilder.inline(type: task.type, selections: all))
    }
}

private struct CdzGapInputAnswer: View {
    @ObservedObject var model: CdzSolveModel
    let task: CdzTask

    var body: some View {
        let answers = CdzParser.gapAnswers(model.answer(task.id))
        VStack(spacing: 8) {
            ForEach(task.gapInputs) { gap in
                let text = (answers[gap.positionID] ?? []).first ?? ""
                HStack(spacing: 10) {
                    Text("Пропуск \(index(of: gap) + 1)")
                        .font(.caption).foregroundStyle(.secondary)
                        .frame(width: 92, alignment: .leading)
                    TextField("Ответ", text: Binding(
                        get: { text },
                        set: { value in
                            var next = answers
                            next[gap.positionID] = value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? [] : [value]
                            model.update(task.id, answer: CdzAnswerBuilder.gap(type: task.type, values: next))
                        }
                    ))
                    .textFieldStyle(.roundedBorder)
                }
            }
        }
    }

    private func index(of gap: CdzGapInput) -> Int {
        task.gapInputs.firstIndex(where: { $0.positionID == gap.positionID }) ?? 0
    }
}

private struct CdzFallbackAnswer: View {
    @ObservedObject var model: CdzSolveModel
    let task: CdzTask
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Этот тип задания (\(task.type)) вводится текстом.")
                .font(.caption).foregroundStyle(.secondary)
            TextEditor(text: $text)
                .frame(minHeight: 100)
                .padding(8)
                .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .onChange(of: text) { value in
            model.update(task.id, answer: CdzAnswerBuilder.text(type: task.type == "answer/free" ? task.type : "answer/string", value: value))
        }
    }
}

private extension String {
    func ifEmpty(_ fallback: String) -> String { isEmpty ? fallback : self }
}


/// Таймер попытки вынесен в отдельную вьюху: так Swift 5.9 уверенно
/// выводит тип замыкания TimelineView.
private struct CdzTimerLabel: View {
    let startedAt: Date

    var body: some View {
        TimelineView<PeriodicTimelineSchedule, AnyView>(.periodic(from: .now, by: 1)) { context in
            let seconds = max(0, Int(context.date.timeIntervalSince(startedAt)))
            return AnyView(
                Label(Self.duration(seconds), systemImage: "clock")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
            )
        }
    }

    static func duration(_ total: Int) -> String {
        String(format: "%02d:%02d", total / 60, total % 60)
    }
}
