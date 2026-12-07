import SwiftUI
import UniformTypeIdentifiers

// Порт разбора материалов урока/ДЗ из MeshRepository (partitionTestAndFileMaterials,
// isExplicitDigitalTest, isDigitalTestMaterial) и секции TeacherAttachmentsSection.

// MARK: - Классификация материалов

struct TeacherMaterial: Identifiable, Hashable {
    let id: String
    let title: String
    let typeName: String
    let url: String?
    let isFile: Bool
    let isDone: Bool
    let needsReview: Bool
    let resultScore: String?

    init(title: String, typeName: String = "Тест", url: String? = nil, isFile: Bool = false,
         isDone: Bool = false, needsReview: Bool = false, resultScore: String? = nil) {
        self.id = "\(title)|\(url ?? "")"
        self.title = title
        self.typeName = typeName
        self.url = url
        self.isFile = isFile
        self.isDone = isDone
        self.needsReview = needsReview
        self.resultScore = resultScore
    }

    var fileExtension: String {
        (title.components(separatedBy: ".").last ?? "").lowercased()
    }

    var isImage: Bool {
        ["png", "jpg", "jpeg", "webp", "gif", "heic"].contains(fileExtension)
    }
}

enum MaterialClassifier {
    static let digitalTestTypes: Set<String> = [
        "kim_variant", "test_specification", "test_spec", "test", "final_test", "functional_grammar_test"
    ]

    static let scenarioTypes: Set<String> = [
        "lesson_template", "lesson_template_meeting", "lesson_template_thematic",
        "interactive_presentation", "composed_document", "illustration_abstract",
        "video_lesson", "workbook", "self_education", "spec", "game_app",
        "laboratory", "laboratory_exercise"
    ]

    /// Материал — цифровой тест по типу, названию типа или actionId == 1.
    static func isExplicitDigitalTest(type: String?, typeName: String?, actionId: Int? = nil) -> Bool {
        if actionId == 1 { return true }
        let normType = (type ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let normName = (typeName ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return digitalTestTypes.contains(normType)
            || normType.contains("test")
            || normName.contains("тест")
            || normName.contains("кратковремен")
            || normName.contains("цдз")
    }

    /// Расширенная проверка для материалов ДЗ: режим, действие, сценарии урока.
    static func isDigitalTestMaterial(
        isHomeworkMaterial: Bool,
        selectedMode: String?,
        type: String,
        typeName: String,
        actionName: String,
        title: String,
        actionId: Int? = nil
    ) -> Bool {
        if isExplicitDigitalTest(type: type, typeName: typeName, actionId: actionId) { return true }
        let mode = (selectedMode ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if mode == "homework_creation" { return false }
        if scenarioTypes.contains(type.lowercased()) { return false }
        if actionName.lowercased().contains("изучить") { return false }
        if !isHomeworkMaterial { return false }
        if mode == "learn" { return false }
        if mode == "execute" { return true }
        let loweredTitle = title.lowercased()
        let loweredAction = actionName.lowercased()
        return loweredTitle.contains("тест") || loweredAction.contains("пройти") || loweredAction.contains("выполнить")
    }

    /// Человеческое название типа по расширению файла.
    static func fileTypeName(for title: String, fallback: String?) -> String {
        switch (title.components(separatedBy: ".").last ?? "").lowercased() {
        case "pdf": return "PDF документ"
        case "odt": return "Документ ODT"
        case "doc", "docx": return "Документ Word"
        case "ppt", "pptx": return "Презентация PowerPoint"
        case "xls", "xlsx", "csv": return "Таблица Excel"
        case "zip", "rar", "7z", "tar", "gz": return "Архив"
        case "png", "jpg", "jpeg", "webp", "gif": return "Изображение"
        case "txt": return "Текстовый документ"
        default:
            let trimmed = (fallback ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty || trimmed == "Прочее" ? "Материал к уроку" : trimmed
        }
    }

    static func hasFileExtension(_ title: String) -> Bool {
        title.range(of: #"\.(pdf|doc|docx|odt|xls|xlsx|ppt|pptx|png|jpg|jpeg|zip|rar|7z|txt)$"#,
                    options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Делит материалы на файлы и тесты, убирая дубли (title + url).
    static func partition(files: [TeacherMaterial], tests: [TeacherMaterial]) -> (files: [TeacherMaterial], tests: [TeacherMaterial]) {
        var normalFiles: [TeacherMaterial] = []
        var normalTests = tests.map { $0.isFile ? TeacherMaterial(title: $0.title, typeName: $0.typeName, url: $0.url, isFile: false, isDone: $0.isDone, needsReview: $0.needsReview, resultScore: $0.resultScore) : $0 }
        for item in files {
            if isExplicitDigitalTest(type: nil, typeName: item.typeName) {
                normalTests.append(TeacherMaterial(title: item.title, typeName: item.typeName, url: item.url, isFile: false, isDone: item.isDone, needsReview: item.needsReview, resultScore: item.resultScore))
            } else {
                normalFiles.append(item)
            }
        }
        var seenFiles = Set<String>()
        var seenTests = Set<String>()
        return (
            normalFiles.filter { seenFiles.insert($0.id).inserted },
            normalTests.filter { seenTests.insert($0.id).inserted }
        )
    }

    /// Иконка и цвет для расширения — getFileVisuals из TeacherAttachmentsSection.
    static func visuals(forExtension ext: String) -> (icon: String, hex: UInt32) {
        switch ext.lowercased() {
        case "pdf": return ("doc.richtext.fill", 0xE53935)
        case "odt", "doc", "docx": return ("doc.text.fill", 0x1E88E5)
        case "xls", "xlsx", "csv": return ("tablecells.fill", 0x43A047)
        case "ppt", "pptx": return ("rectangle.on.rectangle.fill", 0xFB8C00)
        case "zip", "rar", "7z", "tar", "gz": return ("archivebox.fill", 0x8E24AA)
        case "png", "jpg", "jpeg", "webp", "gif": return ("photo.fill", 0x00ACC1)
        default: return ("doc.fill", 0x5C6BC0)
        }
    }
}

// MARK: - Локальное хранилище вложений

enum AttachmentStore {
    static var directory: URL {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("mesh_attachments", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    static func fileURL(for name: String) -> URL {
        directory.appendingPathComponent(AttachmentFiles.sanitizedFileName(name))
    }

    static func isDownloaded(_ name: String) -> Bool {
        let url = fileURL(for: name)
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attributes[.size] as? NSNumber else { return false }
        return size.intValue > 0
    }

    static func downloadedNames() -> Set<String> {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return Set(names.filter { isDownloaded($0) })
    }

    @discardableResult
    static func save(_ data: Data, as name: String) throws -> URL {
        let url = fileURL(for: name)
        try data.write(to: url, options: .atomic)
        return url
    }
}

// MARK: - Секция вложений учителя

struct TeacherAttachmentsSection: View {
    @EnvironmentObject var diary: Diary
    @Environment(\.colorScheme) private var scheme
    let materials: [TeacherMaterial]

    @State private var downloadingID: String?
    @State private var downloaded: Set<String> = AttachmentStore.downloadedNames()
    @State private var preview: PreviewFileItem?
    @State private var error: String?
    @State private var shareItem: PreviewFileItem?

    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: scheme) }

    var body: some View {
        if !materials.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                header
                VStack(spacing: 2) {
                    ForEach(Array(materials.enumerated()), id: \.element.id) { index, material in
                        row(material, index: index, total: materials.count)
                    }
                }
            }
            .padding(.vertical, 4)
            .sheet(item: $preview) { item in
                QuickLookPreview(url: item.url).ignoresSafeArea()
            }
            .sheet(item: $shareItem) { item in
                ShareSheet(url: item.url)
            }
            .alert("Не удалось скачать файл", isPresented: Binding(
                get: { error != nil },
                set: { if !$0 { error = nil } }
            )) {
                Button("Ок", role: .cancel) { error = nil }
            } message: {
                Text(error ?? "")
            }
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: "paperclip").font(.caption2).foregroundStyle(palette.primary)
            Text("ФАЙЛЫ ОТ УЧИТЕЛЯ")
                .font(.caption2.weight(.bold))
                .tracking(1)
                .foregroundStyle(palette.onSurfaceVariant)
            Text("\(materials.count)")
                .font(.system(size: 10, weight: .bold))
                .padding(.horizontal, 6).padding(.vertical, 1)
                .background(Capsule().fill(palette.primaryContainer))
                .foregroundStyle(palette.onPrimaryContainer)
            Spacer()
        }
        .padding(.horizontal, 4)
    }

    private func row(_ material: TeacherMaterial, index: Int, total: Int) -> some View {
        let visuals = MaterialClassifier.visuals(forExtension: material.fileExtension)
        let tint = Color(hex: visuals.hex)
        let isDownloaded = downloaded.contains(AttachmentFiles.sanitizedFileName(material.title))
        let busy = downloadingID == material.id
        let corners = ExpressiveShapes.segment(index: index, count: total)
        return Button {
            Task { await open(material) }
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(tint.opacity(0.15))
                    Image(systemName: visuals.icon)
                        .font(.system(size: 18))
                        .foregroundStyle(tint)
                }
                .frame(width: 42, height: 42)

                VStack(alignment: .leading, spacing: 2) {
                    Text(material.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(material.typeName)
                        .font(.caption2)
                        .foregroundStyle(palette.onSurfaceVariant)
                }
                Spacer(minLength: 8)

                if busy {
                    ProgressView().controlSize(.small)
                } else if material.url?.isEmpty == false {
                    Image(systemName: isDownloaded ? "eye.fill" : "arrow.down.circle")
                        .font(.system(size: 16))
                        .foregroundStyle(isDownloaded ? palette.primary : palette.onSurfaceVariant)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.surfaceContainerHigh, in: corners)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button { Task { await download(material, openAfter: false) } } label: {
                Label("Скачать", systemImage: "arrow.down.circle")
            }
            if isDownloaded {
                Button { share(material) } label: { Label("Поделиться", systemImage: "square.and.arrow.up") }
            }
            if let raw = material.url, let url = AttachmentFiles.resolveURL(raw, base: diary.region.apiSchoolUrl) {
                Link(destination: url) { Label("Открыть в браузере", systemImage: "safari") }
            }
        }
    }

    private func open(_ material: TeacherMaterial) async {
        guard material.url?.isEmpty == false else { return }
        let name = AttachmentFiles.sanitizedFileName(material.title)
        if AttachmentStore.isDownloaded(name) {
            preview = PreviewFileItem(url: AttachmentStore.fileURL(for: name))
            return
        }
        await download(material, openAfter: true)
    }

    private func download(_ material: TeacherMaterial, openAfter: Bool) async {
        guard let raw = material.url, !raw.isEmpty else { return }
        guard let url = AttachmentFiles.resolveURL(raw, base: diary.region.apiSchoolUrl) else { return }
        downloadingID = material.id
        defer { downloadingID = nil }
        do {
            let data = try await diary.fetchExternal(url, authorized: url.host?.contains("mos.ru") == true)
            guard !data.isEmpty else {
                error = "Сервер вернул пустой файл."
                return
            }
            let name = AttachmentFiles.sanitizedFileName(material.title)
            let saved = try AttachmentStore.save(data, as: name)
            downloaded.insert(name)
            if openAfter {
                preview = PreviewFileItem(url: saved)
            }
        } catch is CancellationError {
            return
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func share(_ material: TeacherMaterial) {
        let name = AttachmentFiles.sanitizedFileName(material.title)
        guard AttachmentStore.isDownloaded(name) else { return }
        shareItem = PreviewFileItem(url: AttachmentStore.fileURL(for: name))
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
