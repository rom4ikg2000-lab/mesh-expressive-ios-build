import SwiftUI
import UIKit

// Общие настройки приложения: список сборок с GitHub, версия и тег сборки,
// занятое место и очистка кешей, диагностика сети и объяснение различий
// платформ для «Обхода VPN».
// Android-эталоны: SettingsScreen.kt (разделы «Обновления», «Диагностика»),
// GitHubUpdateManager.kt, MeshApplication.bindPhysicalNetwork /
// unbindPhysicalNetwork, RegionDiagnosticsLog.kt.

// MARK: - Список сборок

struct ReleaseListState {
    var releases: [AppRelease] = []
    var error: String?
    var loading = false

    /// Только предрелизы с одним IPA — именно такие сборки мы публикуем.
    var installable: [AppRelease] {
        releases.filter { !$0.draft && $0.ipaAsset != nil }
    }
}

enum ReleaseListLoader {
    static func load(using session: URLSession = .shared) async -> ReleaseListState {
        var state = ReleaseListState()
        state.loading = true
        do {
            let releases = try await fetch(session: session)
            state.releases = releases.sorted { $0.published_at > $1.published_at }
        } catch {
            state.error = "Не удалось получить список сборок: \(error.localizedDescription)"
        }
        state.loading = false
        return state
    }

    static func fetch(session: URLSession) async throws -> [AppRelease] {
        guard let url = URL(string: "https://api.github.com/repos/\(UpdateChecker.repo)/releases?per_page=30") else {
            throw AuthError.invalidResponse
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("MeshExpressive-iOS", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw AuthError.server((response as? HTTPURLResponse)?.statusCode ?? 0)
        }
        return try JSONDecoder().decode([AppRelease].self, from: data)
    }

    /// Отметка «установлено» — сравнение тега текущей сборки.
    static func isInstalled(_ release: AppRelease, buildTag: String) -> Bool {
        !buildTag.isEmpty && release.tag_name == buildTag
    }
}

// MARK: - Хранилище

enum AppStorageUsage {
    struct Item: Identifiable, Equatable {
        let id: String
        let title: String
        let url: URL
        let bytes: Int64
        var readable: String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
    }

    /// Кеш ответов, скачанные материалы учителя и вложения портфолио.
    /// Каталоги должны совпадать с теми, что использует Diary: иначе экран
    /// показывал бы нули и «чистил» несуществующие папки.
    static func items(fileManager: FileManager = .default) -> [Item] {
        var result: [Item] = []
        let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        if let support {
            let directory = support.appendingPathComponent("diary-cache", isDirectory: true)
            result.append(Item(id: "cache", title: "Кеш ответов", url: directory, bytes: size(of: directory, fileManager: fileManager)))
        }
        let documents = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first
        if let documents {
            let attachments = documents.appendingPathComponent("mesh_attachments", isDirectory: true)
            result.append(Item(id: "attachments", title: "Материалы учителя", url: attachments, bytes: size(of: attachments, fileManager: fileManager)))
        }
        let temporary = fileManager.temporaryDirectory
        let portfolio = temporary.appendingPathComponent("portfolio-attachments", isDirectory: true)
        result.append(Item(id: "portfolio", title: "Вложения портфолио", url: portfolio, bytes: size(of: portfolio, fileManager: fileManager)))
        return result
    }

    static func size(of url: URL, fileManager: FileManager = .default) -> Int64 {
        guard let enumerator = fileManager.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]) else {
            return 0
        }
        var total: Int64 = 0
        for case let file as URL in enumerator {
            let values = try? file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            if values?.isRegularFile == true, let size = values?.fileSize {
                total += Int64(size)
            }
        }
        return total
    }

    @discardableResult
    static func clear(_ item: Item, fileManager: FileManager = .default) -> Bool {
        guard fileManager.fileExists(atPath: item.url.path) else { return true }
        do {
            try fileManager.removeItem(at: item.url)
            return true
        } catch {
            return false
        }
    }

    static var total: String {
        let bytes = items().reduce(Int64(0)) { $0 + $1.bytes }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

// MARK: - Сеть и VPN

enum NetworkBehavior {
    /// Android привязывает сокеты к физической сети, чтобы обойти VPN на уровне
    /// процесса. iOS не даёт приложению выбирать интерфейс, поэтому здесь
    /// остаётся только объяснение и проверка доступности сервера.
    static let androidDifference = """
    В Android приложение может привязать свои сокеты к физической сети и обойти \
    VPN на уровне процесса. iOS не позволяет приложению выбирать сетевой интерфейс, \
    поэтому такого переключателя здесь нет: запросы идут через системный маршрут. \
    Если МЭШ или Госуслуги не открываются при включённом VPN, добавьте приложение \
    в исключения VPN или отключите его на время входа.
    """

    /// Проверка доступности API выбранного региона без учётных данных.
    static func probe(region: RegionConfig, session: URLSession = .shared) async -> String {
        guard let url = URL(string: region.apiSchoolUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/") else {
            return "Некорректный адрес сервера региона."
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.httpMethod = "GET"
        let started = Date()
        do {
            let (_, response) = try await session.data(for: request)
            let elapsed = Int(Date().timeIntervalSince(started) * 1000)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            return "Сервер ответил за \(elapsed) мс (HTTP \(code)). Сеть доступна."
        } catch {
            let elapsed = Int(Date().timeIntervalSince(started) * 1000)
            return "Нет ответа за \(elapsed) мс: \(error.localizedDescription). Проверьте соединение и исключения VPN."
        }
    }
}

// MARK: - Экраны

struct ReleasesView: View {
    @State private var state = ReleaseListState()
    @State private var selected: AppRelease?

    var body: some View {
        List {
            Section {
                LabeledContent("Версия", value: UpdateChecker.currentVersion)
                LabeledContent("Тег сборки", value: MeshConfig.buildTag.isEmpty ? "не указан" : MeshConfig.buildTag)
            } header: {
                Text("Установлено")
            } footer: {
                Text("Сборки публикуются в GitHub Releases. Можно открыть TrollStore напрямую или скачать проверенный файл через «Поделиться».")
            }

            Section("Сборки") {
                if state.loading && state.releases.isEmpty { ProgressView("Загружаем список…") }
                if let error = state.error { Text(error).font(.footnote).foregroundStyle(.red) }
                ForEach(state.installable) { release in
                    Button { selected = release } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                Text(release.name ?? release.tag_name).font(.subheadline.weight(.semibold))
                                if ReleaseListLoader.isInstalled(release, buildTag: MeshConfig.buildTag) {
                                    Text("установлено")
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 7).padding(.vertical, 2)
                                        .background(Color.green.opacity(0.16), in: Capsule())
                                }
                            }
                            Text("\(release.tag_name) · \(release.publishedText)")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                }
                if !state.loading && state.error == nil && state.installable.isEmpty {
                    Text("Опубликованных сборок пока нет.").font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Сборки")
        .task {
            guard state.releases.isEmpty else { return }
            state = await ReleaseListLoader.load()
        }
        .refreshable { state = await ReleaseListLoader.load() }
        .sheet(item: $selected) { release in UpdateSheet(release: release) }
    }
}

struct StorageSettingsView: View {
    @EnvironmentObject var diary: Diary
    @State private var items: [AppStorageUsage.Item] = []
    @State private var message: String?

    var body: some View {
        List {
            Section {
                ForEach(items) { item in
                    LabeledContent(item.title, value: item.readable)
                }
                LabeledContent("Всего", value: ByteCountFormatter.string(fromByteCount: items.reduce(0) { $0 + $1.bytes }, countStyle: .file))
            } header: {
                Text("Занятое место")
            } footer: {
                Text("Кеш ответов нужен для работы без сети. Материалы учителя и вложения портфолио удаляются только вручную.")
            }

            Section {
                Button("Очистить кеш ответов") { clear(ids: ["cache"]) }
                Button("Удалить скачанные материалы", role: .destructive) { clear(ids: ["attachments"]) }
                Button("Удалить вложения портфолио", role: .destructive) { clear(ids: ["portfolio"]) }
                if let message { Text(message).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("Память")
        .task { items = AppStorageUsage.items() }
        .refreshable { items = AppStorageUsage.items() }
    }

    private func clear(ids: Set<String>) {
        var removed = 0
        var failed = 0
        for item in items where ids.contains(item.id) {
            if AppStorageUsage.clear(item) {
                removed += 1
            } else {
                failed += 1
            }
        }
        items = AppStorageUsage.items()
        if failed > 0 {
            message = "Удалено: \(removed). Не удалось удалить: \(failed)."
        } else {
            message = removed > 0 ? "Удалено: \(removed)." : "Удалять нечего."
        }
    }
}

struct NetworkDiagnosticsView: View {
    @EnvironmentObject var diary: Diary
    @State private var probeResult: String?
    @State private var probing = false

    var body: some View {
        List {
            Section("Регион") {
                LabeledContent("Название", value: diary.region.name)
                LabeledContent("Сервер", value: diary.region.apiSchoolUrl)
                LabeledContent("Подсистема", value: diary.region.mesSubsystem)
                LabeledContent("Профиль", value: diary.region.isCollege ? "Колледж (СПО)" : "Школа")
            }

            Section {
                Button("Проверить доступность сервера") {
                    probing = true
                    Task {
                        probeResult = await NetworkBehavior.probe(region: diary.region)
                        probing = false
                    }
                }
                .disabled(probing)
                if probing { ProgressView() }
                if let probeResult { Text(probeResult).font(.footnote) }
            } header: {
                Text("Проверка")
            }

            Section {
                Text(NetworkBehavior.androidDifference)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } header: {
                Text("VPN и сеть")
            }

            if diary.offline {
                Section {
                    Label("Сейчас показаны сохранённые данные: последний ответ сервера.", systemImage: "wifi.slash")
                        .font(.footnote)
                }
            }
        }
        .navigationTitle("Диагностика сети")
    }
}
