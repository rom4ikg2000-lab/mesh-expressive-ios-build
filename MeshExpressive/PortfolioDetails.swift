import SwiftUI
import QuickLook

enum PortfolioItemKind: String, Hashable {
    case reward
    case event

    var defaultEntityType: String { rawValue }
    var sectionLabel: String {
        switch self {
        case .reward: return "Достижение"
        case .event: return "Мероприятие"
        }
    }
}

struct PortfolioFileRefDTO: Decodable, Identifiable, Hashable {
    let id: Int64?
    let name: String?
    let deleted: Bool?

    var effectiveID: Int64 { id ?? 0 }
    var effectiveName: String {
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? "Файл \(effectiveID)" : trimmed
    }
}

struct OlympiadResultDTO: Decodable, Identifiable {
    let contestScoreId: Int64?
    let nameContest: String?
    let contestScore: Double?
    let maxContestScore: Double?

    var id: String { "\(contestScoreId ?? 0)-\(nameContest ?? "")" }
}

struct PortfolioItemDetailResponse: Decodable {
    let result: String?
    let data: PortfolioItemDetailDTO?
}

struct PortfolioItemDetailDTO: Decodable {
    let id: Int64?
    let name: String?
    let entityType: String?
    let entityName: String?
    let date: String?
    let startDate: String?
    let endDate: String?
    let description: String?
    let rewardNumber: String?
    let organizators: String?
    let location: String?
    let stageEvent: String?
    let participantNumber: String?
    let subcategory: String?
    let level: String?
    let levelOlympiad: String?
    let disciplines: String?
    let format: String?
    let profile: String?
    let result: String?
    let maxScore: Double?
    let source: PortfolioLabel?
    let olympiadResult: [OlympiadResultDTO]?
    let fileReferences: [PortfolioFileRefDTO]?
}

enum PortfolioAttachmentHelper {
    static func mergeFiles(detailFiles: [PortfolioFileRefDTO]?, itemFiles: [PortfolioFileRefDTO]?) -> [PortfolioFileRefDTO] {
        var result: [PortfolioFileRefDTO] = []
        var seen = Set<Int64>()
        for file in (detailFiles ?? []) + (itemFiles ?? []) {
            guard file.deleted != true, file.effectiveID > 0 else { continue }
            if seen.insert(file.effectiveID).inserted {
                result.append(file)
            }
        }
        return result
    }

    static func resolvedFilename(contentDisposition: String?, suggested: String, fallbackID: Int64) -> String {
        var candidate = ""
        if let cd = contentDisposition {
            if let range = cd.range(of: #"filename\*=UTF-8''([^;]+)"#, options: .regularExpression) {
                let raw = String(cd[range]).replacingOccurrences(of: "filename*=UTF-8''", with: "")
                candidate = raw.removingPercentEncoding ?? raw
            } else if let range = cd.range(of: #"filename="?([^";]+)"?"#, options: .regularExpression) {
                candidate = String(cd[range])
                    .replacingOccurrences(of: "filename=", with: "")
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
            }
        }
        if candidate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            candidate = suggested
        }
        let cleaned = candidate
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "\\", with: "_")
            .replacingOccurrences(of: ":", with: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "attachment-\(fallbackID)" : cleaned
    }
}

enum PortfolioAttachmentError: LocalizedError {
    case accessDenied(Int)
    case missingIdentity
    case emptyFile

    var errorDescription: String? {
        switch self {
        case .accessDenied(let code):
            return "Нет доступа к вложению (HTTP \(code))."
        case .missingIdentity:
            return "В профиле отсутствует идентификатор ученика для скачивания файла."
        case .emptyFile:
            return "Сервер вернул пустой файл."
        }
    }
}

extension Diary {
    func fetchPortfolioItemDetail(entityType: String, id: Int64) async throws -> PortfolioItemDetailDTO? {
        let safeType = (entityType.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "study" : entityType)
            .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "study"
        let response: PortfolioItemDetailResponse = try await get("/api/portfolio/app/portfolio/v2/items/\(safeType)/\(id)")
        return response.data
    }

    func downloadPortfolioAttachment(file: PortfolioFileRefDTO, studentGUID: String, studentID: Int64) async throws -> URL {
        guard file.effectiveID > 0, !studentGUID.isEmpty else {
            throw PortfolioAttachmentError.missingIdentity
        }
        guard let token else { throw AuthError.missingToken }
        let session = currentSessionGeneration
        guard var components = URLComponents(string: "https://school.mos.ru/api/portfolio/app/attachment") else { throw AuthError.invalidResponse }
        components.queryItems = [
            URLQueryItem(name: "id", value: String(file.effectiveID)),
            URLQueryItem(name: "personId", value: studentGUID)
        ]
        guard let url = components.url else { throw AuthError.invalidResponse }

        var req = URLRequest(url: url)
        req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        req.setValue(token, forHTTPHeaderField: "Auth-Token")
        req.setValue(currentProfileID, forHTTPHeaderField: "Profile-Id")
        req.setValue("familymp", forHTTPHeaderField: "x-mes-subsystem")
        req.setValue("diary-mobile", forHTTPHeaderField: "client-type")
        req.setValue("aupd_current_role=4:2", forHTTPHeaderField: "Cookie")

        var (data, response) = try await readSession.data(for: req)
        if (response as? HTTPURLResponse)?.statusCode == 401 {
            let newToken = try await refreshAccessToken()
            guard session == currentSessionGeneration, self.student?.id == studentID, !Task.isCancelled else {
                throw CancellationError()
            }
            req.setValue("Bearer " + newToken, forHTTPHeaderField: "Authorization")
            req.setValue(newToken, forHTTPHeaderField: "Auth-Token")
            (data, response) = try await readSession.data(for: req)
        }

        guard session == currentSessionGeneration, self.student?.id == studentID, !Task.isCancelled else {
            throw CancellationError()
        }
        guard let http = response as? HTTPURLResponse else { throw AuthError.invalidResponse }
        if http.statusCode == 401 || http.statusCode == 403 {
            throw PortfolioAttachmentError.accessDenied(http.statusCode)
        }
        guard (200...299).contains(http.statusCode) else {
            throw AuthError.server(http.statusCode)
        }
        guard !data.isEmpty else {
            throw PortfolioAttachmentError.emptyFile
        }

        let cd = http.value(forHTTPHeaderField: "Content-Disposition")
        let filename = PortfolioAttachmentHelper.resolvedFilename(
            contentDisposition: cd,
            suggested: file.effectiveName,
            fallbackID: file.effectiveID
        )
        let folder = portfolioCacheDirectory.appendingPathComponent("\(studentID)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let localURL = folder.appendingPathComponent(filename)
        try data.write(to: localURL, options: .atomic)
        return localURL
    }
}

struct PortfolioDetailView: View {
    @EnvironmentObject var diary: Diary
    let item: PortfolioItem
    let kind: PortfolioItemKind

    @State private var detail: PortfolioItemDetailDTO?
    @State private var loading = true
    @State private var detailError: String?
    @State private var downloadingFileID: Int64?
    @State private var downloadTask: Task<Void, Never>?
    @State private var fileError: String?
    @State private var previewAttachment: PreviewFileItem?

    private var entityType: String {
        let raw = item.entityType?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return raw.isEmpty ? kind.defaultEntityType : raw
    }

    private var effectiveFiles: [PortfolioFileRefDTO] {
        PortfolioAttachmentHelper.mergeFiles(detailFiles: detail?.fileReferences, itemFiles: item.fileReferences)
    }

    private var infoRows: [(String, String?)] {
        [
            ("Мероприятие", detail?.entityName),
            ("Дата", (detail?.date ?? item.date).map(readableDate)),
            ("Дата начала", (detail?.startDate ?? item.startDate).map(readableDate)),
            ("Дата окончания", (detail?.endDate ?? item.endDate).map(readableDate)),
            ("Номер награды", detail?.rewardNumber ?? item.rewardNumber),
            ("Уровень", detail?.level ?? item.levelReward?.value ?? item.levelEvent?.value),
            ("Уровень олимпиады", detail?.levelOlympiad),
            ("Категория", item.category?.value),
            ("Подкатегория", detail?.subcategory),
            ("Профиль", detail?.profile),
            ("Предмет", detail?.disciplines),
            ("Формат", detail?.format),
            ("Этап", detail?.stageEvent),
            ("Место проведения", detail?.location),
            ("Организатор", detail?.organizators),
            ("Номер участника", detail?.participantNumber),
            ("Кто добавил", detail?.source?.value),
            ("Результат", detail?.result),
            ("Макс. балл", (detail?.maxScore).flatMap { $0 > 0 ? $0.formatted() : nil })
        ]
    }

    private var infoSection: some View {
        Section(kind.sectionLabel) {
            ForEach(infoRows.indices, id: \.self) { index in
                row(infoRows[index].0, infoRows[index].1)
            }
        }
    }

    var body: some View {
        List {
            if loading && detail == nil {
                ProgressView("Загрузка сведений")
            }
            if let detailError, detail == nil {
                Section {
                    Text(detailError).foregroundStyle(.secondary).font(.footnote)
                    Button("Повторить") { Task { await load() } }
                }
            }

            infoSection

            if let desc = (detail?.description ?? item.description)?.trimmingCharacters(in: .whitespacesAndNewlines), !desc.isEmpty {
                Section("Описание") {
                    Text(desc)
                }
            }

            if let stages = detail?.olympiadResult, !stages.isEmpty {
                Section("Результаты по турам") {
                    ForEach(stages) { stage in
                        HStack {
                            Text(stage.nameContest ?? "Тур")
                            Spacer()
                            if let score = stage.contestScore {
                                if let max = stage.maxContestScore, max > 0 {
                                    Text("\(score.formatted()) / \(max.formatted())").foregroundStyle(.secondary)
                                } else {
                                    Text(score.formatted()).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }

            Section("Вложения") {
                if let fileError {
                    Text(fileError).foregroundStyle(.red).font(.footnote)
                }
                if effectiveFiles.isEmpty {
                    Text("Вложений нет.").foregroundStyle(.secondary)
                } else {
                    ForEach(effectiveFiles) { file in
                        HStack(spacing: 12) {
                            Button {
                                startDownload(file)
                            } label: {
                                HStack {
                                    Image(systemName: "doc.fill").foregroundStyle(Color.accentColor)
                                    Text(file.effectiveName).foregroundStyle(.primary)
                                    Spacer()
                                    if downloadingFileID == file.effectiveID {
                                        ProgressView().controlSize(.small)
                                    } else {
                                        Image(systemName: "arrow.down.circle").foregroundStyle(Color.accentColor)
                                    }
                                }
                            }
                            .disabled(downloadingFileID != nil && downloadingFileID != file.effectiveID)

                            if downloadingFileID == file.effectiveID {
                                Button("Отмена", role: .cancel) {
                                    downloadTask?.cancel()
                                    downloadTask = nil
                                    downloadingFileID = nil
                                }
                                .font(.caption)
                            }
                        }
                    }
                }
            }
        }
        .expressiveListStyle()
        .navigationTitle(detail?.name ?? item.name ?? kind.sectionLabel)
        .task(id: "\(diary.student?.id ?? 0)/\(kind.rawValue)/\(item.id)") { await load() }
        .refreshable { await load() }
        .onDisappear {
            downloadTask?.cancel()
            downloadTask = nil
            downloadingFileID = nil
        }
        .sheet(item: $previewAttachment) { attachment in
            QuickLookPreview(url: attachment.url)
        }
    }

    @ViewBuilder
    private func row(_ title: String, _ value: String?) -> some View {
        if let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty {
            LabeledContent(title, value: trimmed)
        }
    }

    @MainActor
    private func load() async {
        loading = true
        detailError = nil
        defer { loading = false }
        do {
            let loaded = try await diary.fetchPortfolioItemDetail(entityType: entityType, id: item.id)
            if !Task.isCancelled { detail = loaded }
        } catch is CancellationError {
            return
        } catch {
            if !Task.isCancelled { detailError = error.localizedDescription }
        }
    }

    @MainActor
    private func startDownload(_ file: PortfolioFileRefDTO) {
        guard let student = diary.student, let guid = student.contingent_guid, !guid.isEmpty else {
            fileError = PortfolioAttachmentError.missingIdentity.localizedDescription
            return
        }
        downloadTask?.cancel()
        fileError = nil
        downloadingFileID = file.effectiveID
        downloadTask = Task {
            defer {
                if downloadingFileID == file.effectiveID {
                    downloadingFileID = nil
                }
            }
            do {
                let localURL = try await diary.downloadPortfolioAttachment(
                    file: file,
                    studentGUID: guid,
                    studentID: student.id
                )
                if !Task.isCancelled {
                    previewAttachment = PreviewFileItem(url: localURL)
                }
            } catch is CancellationError {
                return
            } catch {
                if !Task.isCancelled {
                    fileError = error.localizedDescription
                }
            }
        }
    }
}

