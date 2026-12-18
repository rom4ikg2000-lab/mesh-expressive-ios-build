import SwiftUI

// Подробности оценки: GET /api/family/mobile/v1/marks/{id}?person_id=…
// DTO повторяют DetailedMarkResponseDTO и вложенные типы из MeshModels.kt.

struct MarkDetailDTO: Decodable {
    let id: Int64?
    let value: String?
    let weight: Double?
    let controlFormName: String?
    let comment: String?
    let createdAt: String?
    let updatedAt: String?
    let date: String?
    let isPoint: Bool?
    let pointDate: String?
    let isExam: Bool?
    let history: [MarkHistoryItem]?
    let classResults: MarkClassResults?
    let resultFiles: [MarkResultFile]?
    let studentWorkResultFiles: [MarkResultFile]?

    enum CodingKeys: String, CodingKey {
        case id, value, weight, comment, date, history
        case controlFormName = "control_form_name"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case isPoint = "is_point"
        case pointDate = "point_date"
        case isExam = "is_exam"
        case classResults = "class_results"
        case resultFiles = "result_files"
        case studentWorkResultFiles = "student_work_result_files"
    }

    var allFiles: [MarkResultFile] {
        let list = ((studentWorkResultFiles ?? []) + (resultFiles ?? []))
            .filter { !($0.fileUrl ?? "").isEmpty }
            .sorted { ($0.ordinal ?? Int.max) < ($1.ordinal ?? Int.max) }
        var seen = Set<String>()
        return list.filter { seen.insert($0.stableID).inserted }
    }

    var isPointExpired: Bool {
        JournalMark(id: id.map(String.init) ?? "", rawValue: value ?? "", isPoint: isPoint == true,
                    pointDate: pointDate, date: date ?? "").isPointExpired(today: SchoolWeek.key(Date()))
    }
}

struct MarkHistoryItem: Decodable, Identifiable {
    let date: String?
    let before: MarkSimple?
    let after: MarkSimple?
    var id: String { "\(date ?? "")-\(before?.value ?? "")-\(after?.value ?? "")" }
}

struct MarkSimple: Decodable {
    let id: Int64?
    let value: String?
    let weight: Double?
    let comment: String?
    let controlFormName: String?
    let createdAt: String?
    let date: String?
    let isPoint: Bool?
    let pointDate: String?

    enum CodingKeys: String, CodingKey {
        case id, value, weight, comment, date
        case controlFormName = "control_form_name"
        case createdAt = "created_at"
        case isPoint = "is_point"
        case pointDate = "point_date"
    }
}

struct MarkClassResults: Decodable {
    let totalStudents: Int?
    let marksDistributions: [MarkDistribution]?

    enum CodingKeys: String, CodingKey {
        case totalStudents = "total_students"
        case marksDistributions = "marks_distributions"
    }
}

struct MarkDistribution: Decodable, Identifiable {
    let percentageOfStudents: Int?
    let numberOfStudents: Int?
    let markValue: MarkDistributionValue?

    enum CodingKeys: String, CodingKey {
        case percentageOfStudents = "percentage_of_students"
        case numberOfStudents = "number_of_students"
        case markValue = "mark_value"
    }

    var id: String { "\(markValue?.origin ?? "")-\(percentageOfStudents ?? 0)" }
    var label: String { markValue?.origin ?? markValue?.five.map(String.init) ?? "—" }
}

struct MarkDistributionValue: Decodable {
    let five: Int?
    let origin: String?
}

struct MarkResultFile: Decodable, Identifiable {
    let id: String?
    let ordinal: Int?
    let type: String?
    let size: String?
    let fileUrl: String?
    let fileName: String?
    let uploadedBy: String?
    let createdAt: String?

    enum CodingKeys: String, CodingKey {
        case id, ordinal, type, size
        case fileUrl = "file_url"
        case fileName = "file_name"
        case uploadedBy = "uploaded_by"
        case createdAt = "created_at"
    }

    var stableID: String { id ?? fileUrl ?? UUID().uuidString }
    var name: String {
        if let fileName, !fileName.isEmpty { return fileName }
        if let fileUrl, let last = URL(string: fileUrl)?.lastPathComponent, !last.isEmpty { return last }
        return "Файл"
    }
}

struct MarkDetailView: View {
    let markID: Int64
    let fallback: Mark?
    @EnvironmentObject var diary: Diary
    @Environment(\.colorScheme) private var colorScheme
    @State private var detail: MarkDetailDTO?
    @State private var loading = false
    @State private var error: String?
    @State private var preview: PreviewFileItem?
    @State private var downloading = false
    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }

    private var value: String {
        detail?.value ?? fallback?.value ?? "—"
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 16) {
                    Text(value)
                        .font(.system(size: 52, weight: .bold, design: .rounded))
                        .foregroundStyle(markColor(value))
                    VStack(alignment: .leading, spacing: 4) {
                        if let form = detail?.controlFormName ?? fallback?.control_form_name, !form.isEmpty {
                            Text(form).font(.headline)
                        }
                        if let date = detail?.date ?? fallback?.date, !date.isEmpty {
                            Text(readableDate(date)).font(.caption).foregroundStyle(.secondary)
                        }
                        if let weight = detail?.weight ?? fallback?.weight {
                            Text("Вес: \(String(format: "%.1f", weight))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        if detail?.isExam == true || (detail == nil && fallback?.is_exam == true) {
                            Text("Экзамен").font(.caption.bold()).foregroundStyle(.orange)
                        }
                        if detail?.isPointExpired == true || (detail == nil && fallback.map { JournalMark($0).isPointExpired(today: SchoolWeek.key(Date())) } == true) {
                            Text("Балл за точку выставления истёк")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.vertical, 6)
            }

            if loading && detail == nil {
                Section { ProgressView() }
            } else if let error {
                Section { Text(error).foregroundStyle(.red) }
            }

            if let comment = detail?.comment ?? fallback?.comment, !comment.isEmpty {
                Section("Комментарий учителя") {
                    Text(comment)
                }
            }

            if let history = detail?.history, !history.isEmpty {
                Section("Исправления") {
                    ForEach(history) { item in
                        HStack(spacing: 10) {
                            if let before = item.before?.value {
                                Text(before).strikethrough().foregroundStyle(.secondary)
                            }
                            Image(systemName: "arrow.right").font(.caption).foregroundStyle(.secondary)
                            Text(item.after?.value ?? "—").bold().foregroundStyle(markColor(item.after?.value ?? ""))
                            Spacer()
                            if let date = item.date { Text(readableDate(date)).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                }
            }

            if let results = detail?.classResults, let distributions = results.marksDistributions, !distributions.isEmpty {
                Section("Результаты класса") {
                    if let total = results.totalStudents {
                        Text("Всего учеников: \(total)").font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(distributions.sorted { ($0.markValue?.five ?? 0) > ($1.markValue?.five ?? 0) }) { item in
                        HStack(spacing: 10) {
                            Text(item.label)
                                .font(.headline)
                                .foregroundStyle(markColor(item.label))
                                .frame(width: 28)
                            ProgressView(value: Double(item.percentageOfStudents ?? 0), total: 100)
                                .tint(markColor(item.label))
                            Text("\(item.percentageOfStudents ?? 0)%")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 42, alignment: .trailing)
                            if let count = item.numberOfStudents {
                                Text("\(count) чел.")
                                    .font(.caption2).foregroundStyle(.secondary)
                                    .frame(width: 48, alignment: .trailing)
                            }
                        }
                    }
                }
            }

            if let files = detail?.allFiles, !files.isEmpty {
                Section("Файлы") {
                    ForEach(files, id: \.stableID) { file in
                        Button { Task { await open(file) } } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "doc.fill").foregroundStyle(palette.primary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(file.name).font(.subheadline).lineLimit(1)
                                    if let size = file.size, !size.isEmpty {
                                        Text(size).font(.caption2).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                if downloading { ProgressView() } else { Image(systemName: "arrow.down.circle") }
                            }
                        }
                        .disabled(downloading)
                    }
                }
            }

            if let updated = detail?.updatedAt, !updated.isEmpty {
                Section {
                    Text("Обновлено: \(readableDate(updated))")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .expressiveListStyle()
        .navigationTitle("Оценка")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .sheet(item: $preview) { item in
            QuickLookPreview(url: item.url).ignoresSafeArea()
        }
    }

    private func load() async {
        guard let student = diary.student else { return }
        loading = true
        error = nil
        defer { loading = false }
        do {
            let (data, _) = try await diary.requestData(
                "/api/family/mobile/v1/marks/\(markID)",
                // Сервер ждёт GUID ученика: с числовым id отвечает 400
                // "Error converting incoming request parameters".
                queryItems: [URLQueryItem(name: "person_id", value: student.contingent_guid ?? String(student.id))],
                headers: ["client-type": "diary-mobile"]
            )
            detail = try JSONDecoder().decode(MarkDetailDTO.self, from: data)
        } catch is CancellationError {
            return
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func open(_ file: MarkResultFile) async {
        guard let raw = file.fileUrl, !raw.isEmpty else { return }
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
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("mark-files", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let target = directory.appendingPathComponent(file.name.replacingOccurrences(of: "/", with: "_"))
            try data.write(to: target, options: .atomic)
            preview = PreviewFileItem(url: target)
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func markColor(_ value: String) -> Color {
        guard let first = value.first else { return .secondary }
        switch first {
        case "5": return .green
        case "4": return .blue
        case "3": return .orange
        case "2": return .red
        default: return .secondary
        }
    }
}
