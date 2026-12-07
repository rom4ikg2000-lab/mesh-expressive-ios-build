import SwiftUI

// Электронная тетрадь МЭШ (api/ej/workbook).
// DTO повторяют WorkbookModels.kt; экран даёт последние работы, предметы,
// периоды и карточку работы с файлами и оценками.

struct WorkbookSubject: Decodable, Identifiable, Hashable {
    let id: Int64
    let name: String

    enum CodingKeys: String, CodingKey { case id, name }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let value = try? c.decode(Int64.self, forKey: .id) { id = value }
        else { id = Int64((try? c.decode(String.self, forKey: .id)) ?? "0") ?? 0 }
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
    }
    init(id: Int64, name: String) { self.id = id; self.name = name }
}

struct WorkbookPeriod: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let startDate: String
    let endDate: String

    enum CodingKeys: String, CodingKey { case id, name, startDate, endDate }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let value = try? c.decode(String.self, forKey: .id) { id = value }
        else { id = String((try? c.decode(Int64.self, forKey: .id)) ?? 0) }
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
        startDate = (try? c.decode(String.self, forKey: .startDate)) ?? ""
        endDate = (try? c.decode(String.self, forKey: .endDate)) ?? ""
    }
    init(id: String, name: String, startDate: String, endDate: String) {
        self.id = id; self.name = name; self.startDate = startDate; self.endDate = endDate
    }

    var startKey: String { String(startDate.prefix(10)) }
    var endKey: String { String(endDate.prefix(10)) }

    static func current(_ periods: [WorkbookPeriod], today: String = String(SchoolWeek.key(Date()).prefix(10))) -> WorkbookPeriod? {
        periods.first { !$0.startKey.isEmpty && !$0.endKey.isEmpty && $0.startKey <= today && today <= $0.endKey }
            ?? periods.last
    }
}

struct WorkbookMarkValue: Decodable, Hashable {
    let gradeOrigin: String?
    let criterionName: String?
}

struct WorkbookMark: Decodable, Identifiable, Hashable {
    let markID: Int64?
    let gradeSystemType: String?
    let isPoint: Bool?
    let pointDate: String?
    let values: [WorkbookMarkValue]?

    enum CodingKeys: String, CodingKey {
        case markID = "id"
        case gradeSystemType, isPoint, pointDate, values
    }

    var id: String { "\(markID ?? 0)-\(pointDate ?? "")-\(display)" }
    var display: String {
        let parts = (values ?? []).compactMap { $0.gradeOrigin?.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return parts.isEmpty ? "—" : parts.joined(separator: " / ")
    }
    var criterion: String? {
        (values ?? []).compactMap(\.criterionName).first { !$0.isEmpty }
    }
}

struct WorkbookFile: Decodable, Identifiable, Hashable {
    let fileUuid: String?
    let fileName: String?
    let size: Int64?
    let `extension`: String?
    let orderNumber: Int?
    let fileLink: String?
    let createdAt: String?
    let isArchived: Bool?

    var stableID: String { fileUuid ?? fileLink ?? "\(fileName ?? "")-\(orderNumber ?? 0)" }
    var id: String { stableID }
    var name: String { fileName?.isEmpty == false ? fileName! : "Файл" }
    var sizeText: String {
        guard let size, size > 0 else { return "" }
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: size)
    }
}

struct WorkbookWork: Decodable, Identifiable, Hashable {
    let studentWorkId: Int64?
    let lessonScheduleItemId: Int64?
    let lessonDate: String?
    let lessonTopic: String?
    let subject: WorkbookSubject?
    let subjectName: String?
    let workType: String?
    let marks: [WorkbookMark]?
    let workFiles: [WorkbookFile]?
    let taskFiles: [WorkbookFile]?

    var id: String { "\(studentWorkId ?? 0)-\(lessonScheduleItemId ?? 0)-\(lessonDate ?? "")-\(workType ?? "")" }
    var subjectTitle: String { subject?.name ?? subjectName ?? "Работа" }
    var dateKey: String { String((lessonDate ?? "").prefix(10)) }
    var typeTitle: String { WorkbookWorkType(raw: workType).title }
    var topic: String { lessonTopic?.trimmingCharacters(in: .whitespaces) ?? "" }
    var allFiles: [WorkbookFile] {
        ((workFiles ?? []) + (taskFiles ?? [])).sorted { ($0.orderNumber ?? 0) < ($1.orderNumber ?? 0) }
    }
    var markText: String {
        let parts = (marks ?? []).map(\.display).filter { $0 != "—" }
        return parts.isEmpty ? "" : parts.joined(separator: " · ")
    }
}

enum WorkbookWorkType: Equatable {
    case independent, control
    init(raw: String?) {
        if (raw ?? "").uppercased() == "CONTROL_WORK" {
            self = .control
        } else {
            self = .independent
        }
    }
    var title: String {
        self == .control ? "Контрольная работа" : "Проверочная работа"
    }
}

@MainActor
final class WorkbookStore: ObservableObject {
    @Published var periods: [WorkbookPeriod] = []
    @Published var subjects: [WorkbookSubject] = []
    @Published var latest: [WorkbookWork] = []
    @Published var works: [WorkbookWork] = []
    @Published var detail: WorkbookWork?
    @Published var period: WorkbookPeriod?
    @Published var loading = false
    @Published var worksLoading = false
    @Published var detailLoading = false
    @Published var error: String?
    @Published var worksError: String?

    private var loaded = false

    func load(diary: Diary, force: Bool = false) async {
        guard let student = diary.student else { return }
        if loaded && !force { return }
        loading = true
        error = nil
        defer { loading = false }
        let person = String(student.id)
        do {
            self.periods = try await fetch(
                diary: diary,
                path: "/api/ej/workbook/v1/workBook/periods",
                query: []
            )
            self.latest = try await fetch(
                diary: diary,
                path: "/api/ej/workbook/v1/workBook/latest",
                query: [URLQueryItem(name: "personId", value: person)]
            )
            let subjectPath = diary.region.isCollege
                ? "/api/ej/workbook/v1/workbook/subjects/all"
                : "/api/ej/workbook/v1/workBook/subjects/all"
            self.subjects = try await fetch(diary: diary, path: subjectPath, query: [URLQueryItem(name: "personId", value: person)])
            if period == nil { period = WorkbookPeriod.current(self.periods) }
            loaded = true
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    func loadWorks(_ subject: WorkbookSubject, period: WorkbookPeriod?, diary: Diary) async {
        guard let student = diary.student else { return }
        worksLoading = true
        worksError = nil
        works = []
        defer { worksLoading = false }
        do {
            var query = [URLQueryItem(name: "personId", value: String(student.id))]
            if let period {
                query.append(URLQueryItem(name: "startDate", value: period.startKey))
                query.append(URLQueryItem(name: "endDate", value: period.endKey))
            }
            let result: [WorkbookWork] = try await fetch(
                diary: diary,
                path: "/api/ej/workbook/v1/workBook/subjects/\(subject.id)",
                query: query
            )
            works = result.sorted { $0.dateKey > $1.dateKey }
        } catch {
            worksError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    func loadDetail(_ work: WorkbookWork, diary: Diary) async {
        guard let student = diary.student else { return }
        detailLoading = true
        error = nil
        detail = nil
        defer { detailLoading = false }
        do {
            let query = [
                URLQueryItem(name: "personId", value: String(student.id)),
                URLQueryItem(name: "workType", value: work.workType ?? "INDEPENDENT_WORK"),
                URLQueryItem(name: "lessonScheduleItemId", value: String(work.lessonScheduleItemId ?? 0))
            ]
            let result: WorkbookWork = try await fetch(
                diary: diary,
                path: "/api/ej/workbook/v1/workBook/work",
                query: query
            )
            detail = result
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func fetch<T: Decodable>(diary: Diary, path: String, query: [URLQueryItem]) async throws -> T {
        let (data, _) = try await diary.requestData(path, queryItems: query)
        return try JSONDecoder().decode(T.self, from: data)
    }
}

// MARK: - Views

struct WorkbookView: View {
    @EnvironmentObject var diary: Diary
    @StateObject private var store = WorkbookStore()
    @State private var mode = 0
    @State private var showPeriods = false
    @Environment(\.colorScheme) private var colorScheme
    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Раздел", selection: $mode) {
                Text("Последние").tag(0)
                Text("Предметы").tag(1)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            if store.loading && store.latest.isEmpty && store.subjects.isEmpty {
                ProgressView("Загружаем тетрадь…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = store.error, store.latest.isEmpty, store.subjects.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "book.closed")
                        .font(.system(size: 42)).foregroundStyle(.secondary)
                    Text("Тетрадь недоступна").font(.headline)
                    Text(error).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    Button("Повторить") { Task { await store.load(diary: diary, force: true) } }
                        .buttonStyle(.bordered)
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                if mode == 0 {
                    latestList
                } else {
                    subjectsList
                }
            }
        }
        .background(palette.surface.ignoresSafeArea())
        .navigationTitle("Электронная тетрадь")
        .toolbar {
            if mode == 1, !store.periods.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        ForEach(store.periods) { period in
                            Button(period.name.isEmpty ? period.id : period.name) { store.period = period }
                        }
                    } label: {
                        Label(store.period?.name ?? "Период", systemImage: "calendar")
                    }
                }
            }
        }
        .task { await store.load(diary: diary) }
        .refreshable { await store.load(diary: diary, force: true) }
    }

    private var latestList: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                if store.latest.isEmpty {
                    Text("Последних работ нет")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .padding(.top, 40)
                }
                ForEach(store.latest) { work in
                    NavigationLink {
                        WorkbookWorkView(work: work, store: store)
                    } label: {
                        WorkbookRow(work: work)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
        }
    }

    private var subjectsList: some View {
        ScrollView {
            LazyVStack(spacing: 8) {
                if let period = store.period {
                    Text(period.name.isEmpty ? "\(period.startKey) — \(period.endKey)" : period.name)
                        .font(.caption).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(store.subjects) { subject in
                    NavigationLink {
                        WorkbookSubjectView(subject: subject, store: store)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "book.closed")
                                .foregroundStyle(palette.primary)
                                .frame(width: 34, height: 34)
                                .background(palette.primaryContainer, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            Text(subject.name).font(.body)
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                        }
                        .padding(12)
                        .background(palette.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
        }
    }
}

struct WorkbookRow: View {
    let work: WorkbookWork

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 2) {
                Text(dayNumber).font(.title3.bold()).monospacedDigit()
                Text(monthName).font(.caption2).foregroundStyle(.secondary)
            }
            .frame(width: 44)

            VStack(alignment: .leading, spacing: 4) {
                Text(work.subjectTitle).font(.subheadline.weight(.semibold))
                Text(work.typeTitle).font(.caption).foregroundStyle(.secondary)
                if !work.topic.isEmpty {
                    Text(work.topic).font(.caption).lineLimit(2)
                }
            }
            Spacer(minLength: 0)
            if !work.markText.isEmpty {
                Text(work.markText)
                    .font(.subheadline.bold())
                    .foregroundStyle(WorkbookMarkColor.color(for: work.markText))
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(WorkbookMarkColor.color(for: work.markText).opacity(0.12), in: Capsule())
            }
        }
        .padding(12)
        .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var date: Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: work.dateKey)
    }
    private var dayNumber: String {
        guard let date else { return work.dateKey.isEmpty ? "—" : String(work.dateKey.suffix(2)) }
        return String(Calendar.current.component(.day, from: date))
    }
    private var monthName: String {
        guard let date else { return "" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateFormat = "MMM"
        return formatter.string(from: date).replacingOccurrences(of: ".", with: "")
    }
}

struct WorkbookSubjectView: View {
    let subject: WorkbookSubject
    @ObservedObject var store: WorkbookStore
    @EnvironmentObject var diary: Diary
    @Environment(\.colorScheme) private var colorScheme
    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 8) {
                if store.worksLoading {
                    ProgressView().padding(.top, 40)
                } else if let error = store.worksError {
                    VStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.title2).foregroundStyle(.orange)
                        Text("Не удалось загрузить работы").font(.headline)
                        Text(error).font(.footnote).foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.top, 40)
                } else if store.works.isEmpty {
                    Text("За этот период работ нет")
                        .font(.subheadline).foregroundStyle(.secondary).padding(.top, 40)
                } else {
                    ForEach(store.works) { work in
                        NavigationLink {
                            WorkbookWorkView(work: work, store: store)
                        } label: {
                            WorkbookRow(work: work)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(16)
        }
        .background(palette.surface.ignoresSafeArea())
        .navigationTitle(subject.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await store.loadWorks(subject, period: store.period, diary: diary) }
        .refreshable { await store.loadWorks(subject, period: store.period, diary: diary) }
    }
}

struct WorkbookWorkView: View {
    let work: WorkbookWork
    @ObservedObject var store: WorkbookStore
    @EnvironmentObject var diary: Diary
    @State private var preview: PreviewFileItem?
    @State private var downloading = false
    @Environment(\.colorScheme) private var colorScheme
    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if store.detailLoading {
                    ProgressView().frame(maxWidth: .infinity)
                } else if let detail = store.detail {
                    marksSection(detail)
                    filesSection(detail.allFiles)
                } else if let error = store.error {
                    Text(error).font(.footnote).foregroundStyle(.red)
                }
            }
            .padding(16)
        }
        .background(palette.surface.ignoresSafeArea())
        .navigationTitle(work.subjectTitle)
        .navigationBarTitleDisplayMode(.inline)
        .task { await store.loadDetail(work, diary: diary) }
        .sheet(item: $preview) { item in
            QuickLookPreview(url: item.url).ignoresSafeArea()
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(work.typeTitle).font(.headline)
            Label(work.dateKey, systemImage: "calendar")
                .font(.caption).foregroundStyle(.secondary)
            if !work.topic.isEmpty {
                Text(work.topic).font(.subheadline)
            }
            if !work.markText.isEmpty {
                Text(work.markText)
                    .font(.title3.bold())
                    .foregroundStyle(WorkbookMarkColor.color(for: work.markText))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(palette.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    @ViewBuilder
    private func marksSection(_ detail: WorkbookWork) -> some View {
        if let marks = detail.marks, !marks.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Оценки").font(.subheadline.weight(.semibold))
                ForEach(marks) { mark in
                    HStack(spacing: 10) {
                        Text(mark.display)
                            .font(.headline)
                            .foregroundStyle(WorkbookMarkColor.color(for: mark.display))
                            .frame(width: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            if let criterion = mark.criterion { Text(criterion).font(.caption) }
                            if let date = mark.pointDate, !date.isEmpty {
                                Text(String(date.prefix(10))).font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                    }
                    .padding(10)
                    .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
        }
    }

    @ViewBuilder
    private func filesSection(_ files: [WorkbookFile]) -> some View {
        if !files.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Файлы").font(.subheadline.weight(.semibold))
                ForEach(files, id: \.stableID) { file in
                    Button {
                        Task { await open(file) }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "doc.fill")
                                .foregroundStyle(palette.primary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(file.name).font(.subheadline).lineLimit(1)
                                if !file.sizeText.isEmpty {
                                    Text(file.sizeText).font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if downloading { ProgressView() }
                            else { Image(systemName: "arrow.down.circle") }
                        }
                        .padding(10)
                        .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(downloading)
                }
            }
        }
    }

    private func open(_ file: WorkbookFile) async {
        guard let raw = file.fileLink, !raw.isEmpty else { return }
        let base = diary.region.apiSchoolUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let url: URL?
        if raw.hasPrefix("http") { url = URL(string: raw) }
        else if raw.hasPrefix("/") { url = URL(string: base + raw) }
        else { url = URL(string: raw) }
        guard let url else { return }
        downloading = true
        defer { downloading = false }
        do {
            let data = try await diary.fetchExternal(url, authorized: url.host?.contains("mos.ru") == true)
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("workbook-files", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let name = file.name.replacingOccurrences(of: "/", with: "_")
            let target = directory.appendingPathComponent(name.isEmpty ? UUID().uuidString : name)
            try data.write(to: target, options: .atomic)
            preview = PreviewFileItem(url: target)
        } catch {
            store.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}

enum WorkbookMarkColor {
    static func color(for text: String) -> Color {
        guard let first = text.first else { return .secondary }
        switch first {
        case "5": return .green
        case "4": return .blue
        case "3": return .orange
        case "2": return .red
        default: return .secondary
        }
    }
}
