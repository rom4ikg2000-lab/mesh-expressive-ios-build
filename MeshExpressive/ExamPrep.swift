import SwiftUI

struct EgeOgeLevelDTO: Decodable {
    let levelId: Int?
    let levelName: String?
    let exam: [EgeOgeExamDTO]?
}

struct EgeOgeExamDTO: Decodable, Identifiable, Hashable {
    let examId: Int64?
    let examName: String?
    let examRequired: Bool?
    let levelName: String?
    let tasks: [EgeOgeTaskDTO]?

    var effectiveId: Int64 { examId ?? 0 }
    var effectiveName: String {
        let trimmed = examName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? "Предмет \(effectiveId)" : trimmed
    }
    var id: String { "\(effectiveId)-\(effectiveName)-\(levelName ?? "")" }

    func withFallbackLevel(_ level: String?) -> EgeOgeExamDTO {
        let current = levelName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let fallback = level?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if current.isEmpty && !fallback.isEmpty {
            return EgeOgeExamDTO(examId: examId, examName: examName, examRequired: examRequired, levelName: fallback, tasks: tasks)
        }
        return self
    }
}

struct EgeOgeSubjectDetailDTO: Decodable {
    let examId: Int64?
    let examName: String?
    let tasks: [EgeOgeTaskDTO]?
    let materials: [EgeOgeMaterialRefDTO]?
}

struct EgeOgeTaskDTO: Decodable, Identifiable, Hashable {
    let taskId: Int64?
    let rawId: Int64?
    let taskNumber: Int?
    let number: String?
    let title: String?
    let name: String?
    let description: String?

    enum CodingKeys: String, CodingKey {
        case taskId, rawId = "id", taskNumber, number, title, name, description
    }

    var effectiveId: Int64 { taskId ?? rawId ?? 0 }
    var effectiveTitle: String {
        if let t = title?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty { return t }
        if let n = name?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty { return n }
        let suffix = taskNumber.map(String.init) ?? number ?? String(effectiveId)
        return "Задание \(suffix)"
    }
    var id: String { "\(effectiveId)-\(taskNumber ?? 0)-\(number ?? "")-\(effectiveTitle)" }
}

struct EgeOgeTaskMaterialsDTO: Decodable {
    let taskNumber: Int?
    let title: String?
    let videoMaterials: [EgeOgeMaterialRefDTO]?
    let workbookMaterial: EgeOgeMaterialRefDTO?
    let executionMaterial: EgeOgeMaterialRefDTO?
    let testMaterials: [EgeOgeMaterialRefDTO]?
}

struct EgeOgeMaterialRefDTO: Decodable, Identifiable, Hashable {
    let rawId: Int64?
    let materialId: Int64?
    let title: String?
    let name: String?
    let url: String?
    let type: String?
    let materialType: String?

    enum CodingKeys: String, CodingKey {
        case rawId = "id", materialId, title, name, url, type, materialType
    }

    var effectiveId: Int64 { materialId ?? rawId ?? 0 }
    var effectiveTitle: String {
        if let t = title?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty { return t }
        if let n = name?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty { return n }
        return "Материал"
    }
    var effectiveType: String {
        if let mt = materialType?.trimmingCharacters(in: .whitespacesAndNewlines), !mt.isEmpty { return mt }
        if let t = type?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty { return t }
        return "test"
    }
    var id: String { "\(effectiveId)-\(effectiveType)-\(effectiveTitle)" }
}

struct EgeOgePreviewResponse: Decodable {
    let url: String?
    let previewUrl: String?

    var resolvedURLString: String? {
        [url, previewUrl]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
    }
}

enum EgeOgeCatalog {
    static func decode(from data: Data) throws -> [EgeOgeExamDTO] {
        let decoder = JSONDecoder()
        let levels: [EgeOgeLevelDTO]
        if let array = try? decoder.decode([EgeOgeLevelDTO].self, from: data) {
            levels = array
        } else {
            let single = try decoder.decode(EgeOgeLevelDTO.self, from: data)
            levels = [single]
        }
        return levels.flatMap { level in
            (level.exam ?? []).map { $0.withFallbackLevel(level.levelName) }
        }
    }
}

enum ExamPrepFilter: String, CaseIterable {
    case all = "Все"
    case ege = "ЕГЭ"
    case oge = "ОГЭ"
}

enum ExamPrepMaterialKind: String {
    case video = "Видеоразбор"
    case workbook = "Рабочая тетрадь"
    case execution = "Отработка"
    case test = "Тест"
    case general = "Материал"

    var icon: String {
        switch self {
        case .video: return "play.circle"
        case .workbook: return "doc.text"
        case .execution: return "checkmark.circle"
        case .test: return "questionmark.circle"
        case .general: return "book"
        }
    }
}

struct ExamPrepMaterialItem: Identifiable {
    let kind: ExamPrepMaterialKind
    let material: EgeOgeMaterialRefDTO
    var id: String { "\(kind.rawValue)-\(material.id)" }
}

extension EgeOgeTaskMaterialsDTO {
    var allItems: [ExamPrepMaterialItem] {
        var items: [ExamPrepMaterialItem] = []
        for mat in videoMaterials ?? [] { items.append(ExamPrepMaterialItem(kind: .video, material: mat)) }
        if let wb = workbookMaterial { items.append(ExamPrepMaterialItem(kind: .workbook, material: wb)) }
        if let ex = executionMaterial { items.append(ExamPrepMaterialItem(kind: .execution, material: ex)) }
        for test in testMaterials ?? [] { items.append(ExamPrepMaterialItem(kind: .test, material: test)) }
        return items
    }
}

extension Diary {
    func fetchExamPrepCatalog() async throws -> [EgeOgeExamDTO] {
        let primary = URL(string: "https://uchebnik.mos.ru/api/nsicache/v1/egeoge")!
        let fallback = URL(string: "https://school.mos.ru/api/nsicache/v1/egeoge")!
        do {
            let data = try await fetchExternal(primary, authorized: true)
            return try EgeOgeCatalog.decode(from: data)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            let data = try await fetchExternal(fallback, authorized: true)
            return try EgeOgeCatalog.decode(from: data)
        }
    }

    func fetchExamTasks(examId: Int64) async throws -> EgeOgeSubjectDetailDTO {
        let url = URL(string: "https://uchebnik.mos.ru/egeoge/\(examId).json")!
        let data = try await fetchExternal(url, noCache: true)
        return try JSONDecoder().decode(EgeOgeSubjectDetailDTO.self, from: data)
    }

    func fetchTaskMaterials(examId: Int64, taskId: Int64) async throws -> EgeOgeTaskMaterialsDTO {
        let url = URL(string: "https://uchebnik.mos.ru/egeoge/\(examId)/\(taskId).json")!
        let data = try await fetchExternal(url, noCache: true)
        return try JSONDecoder().decode(EgeOgeTaskMaterialsDTO.self, from: data)
    }

    func resolveExamMaterialUrl(materialType: String, materialId: Int64) async throws -> URL {
        let safeType = materialType.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "test"
        guard let url = URL(string: "https://school.mos.ru/api/exam/v1/rest/secure/challenge/stateexam/\(safeType)/\(materialId)/preview") else {
            throw AuthError.invalidResponse
        }
        let data = try await fetchExternal(url, authorized: true, globalRoleId: 1)
        let preview = try JSONDecoder().decode(EgeOgePreviewResponse.self, from: data)
        guard let link = webLink(preview.resolvedURLString, relativeTo: URL(string: "https://school.mos.ru")) else {
            throw AuthError.invalidResponse
        }
        return link
    }
}

struct ExamPrepCatalogRows: View {
    @EnvironmentObject var diary: Diary
    @Binding var filter: ExamPrepFilter

    var body: some View {
        Picker("Уровень", selection: $filter) {
            ForEach(ExamPrepFilter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.segmented)

        LoadedRows(fetch: { try await diary.fetchExamPrepCatalog() }) { exams in
            let filtered = exams.filter { exam in
                filter == .all || (exam.levelName ?? "").localizedCaseInsensitiveContains(filter.rawValue)
            }
            if filtered.isEmpty {
                Text("Список предметов подготовки пуст. Потяните вниз для обновления.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(filtered) { exam in
                    NavigationLink {
                        ExamPrepTasksView(exam: exam)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(exam.effectiveName).font(.headline)
                            if let level = exam.levelName, !level.isEmpty {
                                Text(level).font(.caption).foregroundStyle(Color.accentColor)
                            }
                        }.padding(.vertical, 2)
                    }
                }
            }
        }
    }
}

struct ExamPrepScreen: View {
    @State private var filter = ExamPrepFilter.all
    @State private var revision = UUID()

    var body: some View {
        List {
            ExamPrepCatalogRows(filter: $filter)
                .id(revision)
        }
        .expressiveListStyle()
        .navigationTitle("Подготовка к ОГЭ и ЕГЭ")
        .refreshable { revision = UUID() }
    }
}

struct ExamPrepTasksView: View {
    @EnvironmentObject var diary: Diary
    @Environment(\.openURL) private var openURL
    let exam: EgeOgeExamDTO

    @State private var detail: EgeOgeSubjectDetailDTO?
    @State private var loading = true
    @State private var error: String?
    @State private var resolvingID: String?
    @State private var openError: String?

    private var effectiveTasks: [EgeOgeTaskDTO] {
        if let loaded = detail?.tasks, !loaded.isEmpty { return loaded }
        return exam.tasks ?? []
    }

    var body: some View {
        List {
            if let openError {
                Text(openError).foregroundStyle(.red).font(.footnote)
            }
            if loading && effectiveTasks.isEmpty {
                ProgressView("Загрузка заданий")
            } else if effectiveTasks.isEmpty && (detail?.materials ?? []).isEmpty {
                if let error {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(error).foregroundStyle(.red)
                        Button("Повторить") { Task { await load() } }
                    }
                } else {
                    Text("Задания по этому предмету временно недоступны.")
                        .foregroundStyle(.secondary)
                }
            } else {
                if !effectiveTasks.isEmpty {
                    Section(exam.levelName ?? "Задания") {
                        ForEach(effectiveTasks) { task in
                            NavigationLink {
                                ExamPrepMaterialsView(exam: exam, task: task)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(task.effectiveTitle).font(.headline)
                                    if let desc = task.description, !desc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                        Text(desc).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                    }
                                }.padding(.vertical, 2)
                            }
                        }
                    }
                }
                if let extra = detail?.materials, !extra.isEmpty {
                    Section("Материалы предмета") {
                        ForEach(extra) { mat in
                            ExamMaterialButton(
                                item: ExamPrepMaterialItem(kind: .general, material: mat),
                                resolvingID: $resolvingID,
                                openError: $openError
                            )
                        }
                    }
                }
            }
        }
        .expressiveListStyle()
        .navigationTitle(exam.effectiveName)
        .task(id: exam.effectiveId) { await load() }
        .refreshable { await load() }
    }

    @MainActor private func load() async {
        loading = true
        error = nil
        defer { loading = false }
        guard exam.effectiveId > 0 else { return }
        do {
            let loaded = try await diary.fetchExamTasks(examId: exam.effectiveId)
            if !Task.isCancelled { detail = loaded }
        } catch is CancellationError {
            return
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }
}

struct ExamPrepMaterialsView: View {
    @EnvironmentObject var diary: Diary
    let exam: EgeOgeExamDTO
    let task: EgeOgeTaskDTO

    @State private var revision = UUID()
    @State private var resolvingID: String?
    @State private var openError: String?

    var body: some View {
        List {
            if let openError {
                Text(openError).foregroundStyle(.red).font(.footnote)
            }
            if exam.effectiveId > 0 && task.effectiveId > 0 {
                LoadedRows(fetch: {
                    try await diary.fetchTaskMaterials(examId: exam.effectiveId, taskId: task.effectiveId)
                }) { materials in
                    let items = materials.allItems
                    if items.isEmpty {
                        Text("Для этого задания пока нет материалов.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(items) { item in
                            ExamMaterialButton(
                                item: item,
                                resolvingID: $resolvingID,
                                openError: $openError
                            )
                        }
                    }
                }.id(revision)
            } else {
                Text("Материалы задания не найдены.").foregroundStyle(.secondary)
            }
        }
        .expressiveListStyle()
        .navigationTitle(task.effectiveTitle)
        .refreshable { revision = UUID() }
    }
}

private struct ExamMaterialButton: View {
    @EnvironmentObject var diary: Diary
    @Environment(\.openURL) private var openURL
    let item: ExamPrepMaterialItem
    @Binding var resolvingID: String?
    @Binding var openError: String?

    var body: some View {
        Button {
            Task { await openMaterial() }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: item.kind.icon)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.kind.rawValue)
                        .font(.caption.bold())
                        .foregroundStyle(Color.accentColor)
                    Text(item.material.effectiveTitle)
                        .foregroundStyle(.primary)
                }
                Spacer()
                if resolvingID == item.id {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "arrow.up.right.square")
                        .foregroundStyle(.secondary)
                }
            }.padding(.vertical, 2)
        }
        .disabled(resolvingID != nil)
    }

    @MainActor private func openMaterial() async {
        openError = nil
        if let direct = webLink(item.material.url, relativeTo: URL(string: "https://uchebnik.mos.ru")) {
            openURL(direct)
            return
        }
        guard item.material.effectiveId > 0 else {
            openError = "Ссылка на материал недоступна."
            return
        }
        resolvingID = item.id
        defer { resolvingID = nil }
        do {
            let link = try await diary.resolveExamMaterialUrl(
                materialType: item.material.effectiveType,
                materialId: item.material.effectiveId
            )
            openURL(link)
        } catch {
            openError = "Не удалось открыть материал: \(error.localizedDescription)"
        }
    }
}
