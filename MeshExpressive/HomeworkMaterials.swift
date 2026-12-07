import SwiftUI

struct HomeworkMaterialSummary: Decodable {
    struct Group: Decodable {
        let selected_mode: String?
        let uuids: [String?]?
        let amount: Int?
    }
    struct Reference: Hashable {
        let uuid, mode: String
    }
    let references: [Reference]
    let count: Int
    let hasDigital: Bool

    init(from decoder: Decoder) throws {
        guard var groups = try? decoder.unkeyedContainer() else {
            references = []
            count = max(0, (try? decoder.singleValueContainer().decode(Int.self)) ?? 0)
            hasDigital = false
            return
        }
        var refs = [Reference]()
        var seen = Set<Reference>()
        var total = 0
        var digital = false
        while !groups.isAtEnd {
            let item = try groups.superDecoder()
            guard let group = try? Group(from: item) else { total += 1; continue }
            let ids = (group.uuids ?? []).compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            let mode = group.selected_mode?.lowercased()
            let amount = ids.isEmpty ? (group.amount ?? 0) : ids.count
            digital = digital || (mode == "execute" && amount > 0)
            total += max(amount, 1)
            for uuid in ids {
                let ref = Reference(uuid: uuid, mode: mode?.isEmpty == false ? mode! : "learn")
                if seen.insert(ref).inserted { refs.append(ref) }
            }
        }
        references = refs
        count = total
        hasDigital = digital
    }
}

private struct MaterialResponse: Decodable {
    struct Wrapper: Decodable { let material_groups: [Group]? }
    struct Group: Decodable {
        let selected_mode: String?
        let materials: [Material]?
    }
    struct Material: Decodable {
        let uuid, title: String?
        let urls: [LessonMaterialURL]?
    }
    let additional_materials: [Wrapper]
}

struct HomeworkMaterialsView: View {
    @EnvironmentObject var diary: Diary
    @Environment(\.openURL) var openURL
    let homework: Homework
    let summary: HomeworkMaterialSummary
    @State private var error: String?
    @State private var opening = false

    var body: some View {
        if summary.references.isEmpty {
            Text("Количество материалов: \(summary.count). Ссылки в дневнике отсутствуют.").foregroundStyle(.secondary)
        } else {
            LoadedRows(fetch: fetch) { groups in
                let materials = groups.flatMap { $0.materials ?? [] }
                let listed = Set(materials.compactMap(\.uuid))
                let teacherFiles = teacherFileMaterials(materials)
                if !teacherFiles.isEmpty {
                    TeacherAttachmentsSection(materials: teacherFiles)
                }
                ForEach(Array(groups.enumerated()), id: \.offset) { _, group in
                    ForEach(Array((group.materials ?? []).enumerated()), id: \.offset) { _, material in
                        let title = material.title ?? "Материал"
                        let link = (material.urls ?? []).compactMap { webLink($0.url, relativeTo: URL(string: "https://school.mos.ru")) }.first
                        if group.selected_mode?.lowercased() == "execute", let uuid = material.uuid, homework.homework_entry_student_id != nil {
                            openButton(title, uuid: uuid, alternative: link)
                        } else if let link {
                            Link(title, destination: link)
                        } else if !teacherFiles.contains(where: { $0.title == title }) {
                            Text(title).foregroundStyle(.secondary)
                        }
                    }
                }
                let missing = summary.references.filter { $0.mode == "execute" && !listed.contains($0.uuid) && homework.homework_entry_student_id != nil }
                ForEach(Array(missing.enumerated()), id: \.offset) { index, ref in
                    openButton("Открыть ЦДЗ \(index + 1)", uuid: ref.uuid, alternative: nil)
                }
                if materials.isEmpty && missing.isEmpty { Text("Ссылки на материалы пока отсутствуют.").foregroundStyle(.secondary) }
            }
            if opening { ProgressView("Открытие материала") }
            if let error { Text(error).foregroundStyle(.red) }
        }
    }

    /// Материалы-файлы (не ЦДЗ) — показываем их как вложения с иконками и скачиванием.
    private func teacherFileMaterials(_ materials: [MaterialResponse.Material]) -> [TeacherMaterial] {
        var result: [TeacherMaterial] = []
        var seen = Set<String>()
        for material in materials {
            let title = (material.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { continue }
            let urls = material.urls ?? []
            let hasFileLink = urls.contains { item in
                item.type == "file_link" || (item.url?.contains("/attachments/files/") == true)
            }
            let looksLikeFile = MaterialClassifier.hasFileExtension(title) || hasFileLink
            guard looksLikeFile, !MaterialClassifier.isExplicitDigitalTest(type: nil, typeName: nil) else { continue }
            let direct = urls.first(where: { $0.type == "file_link" })?.url
                ?? urls.first(where: { $0.url?.contains("/attachments/files/") == true })?.url
                ?? urls.first(where: { ($0.url ?? "").isEmpty == false })?.url
            guard let direct, !direct.isEmpty else { continue }
            let item = TeacherMaterial(
                title: title,
                typeName: MaterialClassifier.fileTypeName(for: title, fallback: nil),
                url: direct,
                isFile: true
            )
            if seen.insert(item.id).inserted { result.append(item) }
        }
        return result
    }

    private func fetch() async throws -> [MaterialResponse.Group] {
        let items = summary.references.map { ref -> [String: Any] in
            var row: [String: Any] = ["uuid": ref.uuid, "selected_mode": ref.mode, "purpose": "for_home"]
            if let id = homework.homework_entry_student_id { row["homework_entry_student_id"] = id }
            return row
        }
        let base = diary.region.apiSchoolUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let path = RegionRegistry.rewritePath("/api/family/materials/v1/additional_materials", for: diary.region)
        guard let url = URL(string: base + path) else { throw AuthError.invalidResponse }
        let data = try await diary.schoolData(url, method: "POST", body: ["materials": items])
        return try JSONDecoder().decode(MaterialResponse.self, from: data).additional_materials.flatMap { $0.material_groups ?? [] }
    }

    private func openButton(_ title: String, uuid: String, alternative: URL?) -> some View {
        Button(title) {
            guard let id = homework.homework_entry_student_id else { return }
            opening = true
            error = nil
            Task {
                defer { opening = false }
                do {
                    let url = try await diary.partnerLink(work: String(id), material: uuid, homework: true)
                    openURL(url)
                } catch {
                    if let alternative { openURL(alternative) } else { self.error = error.localizedDescription }
                }
            }
        }.disabled(opening)
    }
}
