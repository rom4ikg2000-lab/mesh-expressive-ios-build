import Foundation
import SwiftUI
import UIKit
import CryptoKit

/// Сборка из GitHub Releases: тег, заметки и ссылка на IPA.
struct AppRelease: Identifiable, Decodable {
    struct Asset: Decodable {
        let name: String
        let browser_download_url: String
        let digest: String?
    }

    let id: Int
    let tag_name: String
    let name: String?
    let body: String?
    let published_at: String
    let draft: Bool
    let assets: [Asset]

    var ipaAsset: Asset? {
        let candidates = assets.filter { $0.name.lowercased().hasSuffix(".ipa") }
        return candidates.count == 1 ? candidates[0] : nil
    }
    var ipaURL: URL? { ipaAsset.flatMap { URL(string: $0.browser_download_url) } }

    var pageURL: URL? {
        URL(string: "https://github.com/\(UpdateChecker.repo)/releases/tag/\(tag_name)")
    }

    var publishedText: String {
        let parser = ISO8601DateFormatter()
        guard let date = parser.date(from: published_at) else { return published_at }
        let output = DateFormatter()
        output.locale = Locale(identifier: "ru_RU")
        output.dateStyle = .long
        return output.string(from: date)
    }
}

enum IPAError: LocalizedError {
    case missingHash, invalidURL, download, mismatch, tooLarge

    var errorDescription: String? {
        switch self {
        case .missingHash: return "В метаданных IPA отсутствует корректный SHA-256. Проверенная установка недоступна."
        case .invalidURL: return "В релизе отсутствует корректная HTTPS-ссылка на IPA."
        case .download: return "Не удалось скачать IPA с GitHub. Попробуйте ещё раз."
        case .mismatch: return "SHA-256 скачанного IPA не совпадает с указанным в GitHub. Файл удалён, установка остановлена."
        case .tooLarge: return "Размер IPA превышает допустимый предел. Загрузка остановлена."
        }
    }
}

enum IPAVerifier {
    static let maximumSize: Int64 = 512 * 1024 * 1024

    static func validInitialURL(_ url: URL, tag: String, name: String) -> Bool {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme?.lowercased() == "https", parts.host?.lowercased() == "github.com",
              parts.user == nil, parts.password == nil, parts.port == nil,
              parts.query == nil, parts.fragment == nil else { return false }
        return url.pathComponents == ["/", "rom4ikg2000-lab", "mesh-expressive-ios-build", "releases", "download", tag, name]
    }

    static func validRedirect(_ url: URL) -> Bool {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme?.lowercased() == "https", parts.user == nil, parts.password == nil,
              parts.port == nil, parts.fragment == nil else { return false }
        return ["release-assets.githubusercontent.com", "objects.githubusercontent.com", "github-releases.githubusercontent.com"].contains(parts.host?.lowercased() ?? "")
    }
    static func expectedHash(_ digest: String?) -> String? {
        guard let digest = digest, digest.lowercased().hasPrefix("sha256:") else { return nil }
        let hash = String(digest.dropFirst(7)).lowercased()
        guard hash.utf8.count == 64, hash.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else { return nil }
        return hash
    }

    static func verify(file: URL, expected: String) throws {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let data = try handle.read(upToCount: 1024 * 1024), !data.isEmpty {
            try Task.checkCancellation()
            hasher.update(data: data)
        }
        let actual = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        guard actual == expected else { throw IPAError.mismatch }
    }

    static func download(_ asset: AppRelease.Asset, tag: String) async throws -> URL {
        guard let expected = expectedHash(asset.digest) else { throw IPAError.missingHash }
        guard let url = URL(string: asset.browser_download_url), validInitialURL(url, tag: tag, name: asset.name) else { throw IPAError.invalidURL }
        var request = URLRequest(url: url)
        request.timeoutInterval = 120
        let (temporary, response) = try await URLSession.shared.download(for: request, delegate: IPADownloadDelegate())
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              let finalURL = http.url, validInitialURL(finalURL, tag: tag, name: asset.name) || validRedirect(finalURL) else { throw IPAError.download }
        let size = (try FileManager.default.attributesOfItem(atPath: temporary.path)[.size] as? NSNumber)?.int64Value ?? 0
        guard size > 0, size <= maximumSize else { throw IPAError.tooLarge }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appendingPathComponent("MeshExpressive.ipa")
        do {
            try FileManager.default.moveItem(at: temporary, to: destination)
            let hashTask = Task.detached(priority: .userInitiated) {
                try verify(file: destination, expected: expected)
            }
            try await withTaskCancellationHandler(operation: {
                try await hashTask.value
            }, onCancel: {
                hashTask.cancel()
            })
            try Task.checkCancellation()
            return destination
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }
}

enum TrollStoreInstall {
    /// TrollStore downloads this release URL itself; this is separate from the
    /// locally verified file used by the share sheet.
    static func url(for release: AppRelease) -> URL? {
        guard let asset = release.ipaAsset,
              let ipa = URL(string: asset.browser_download_url),
              IPAVerifier.validInitialURL(ipa, tag: release.tag_name, name: asset.name) else { return nil }
        var components = URLComponents()
        components.scheme = "apple-magnifier"
        components.host = "install"
        components.queryItems = [URLQueryItem(name: "url", value: ipa.absoluteString)]
        return components.url
    }
}

private final class IPADownloadDelegate: NSObject, URLSessionDownloadDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(request.url.map(IPAVerifier.validRedirect) == true ? request : nil)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if totalBytesWritten > IPAVerifier.maximumSize || totalBytesExpectedToWrite > IPAVerifier.maximumSize {
            downloadTask.cancel()
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}
}

enum UpdateChecker {
    static let repo = "rom4ikg2000-lab/mesh-expressive-ios-build"
    private static let skippedKey = "mesh_skipped_release"

    static var currentVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "—"
    }

    /// Последний опубликованный релиз, включая предрелизы: у нас все сборки такие.
    static func latest() async throws -> AppRelease? {
        guard let url = URL(string: "https://api.github.com/repos/\(repo)/releases?per_page=10") else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("MeshExpressive-iOS", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url == url else {
            throw AuthError.server((response as? HTTPURLResponse)?.statusCode ?? 0)
        }
        let releases = try JSONDecoder().decode([AppRelease].self, from: data)
        // GitHub не гарантирует порядок в ответе: на практике первый элемент
        // оказывается старше свежего релиза, и приложение предлагает старую сборку.
        let published = releases.filter { !$0.draft }.sorted { $0.published_at > $1.published_at }
        guard let candidate = published.first else { return nil }
        // Never offer a release older than the installed tag when it is in this response.
        if let installed = published.first(where: { $0.tag_name == MeshConfig.buildTag }),
           candidate.published_at <= installed.published_at { return nil }
        return candidate
    }

    /// Здесь хранится тег, из которого собрана текущая версия. Если он совпадает
    /// с последним релизом — обновление уже установлено, показывать нечего.
    static func isNewer(_ release: AppRelease, installedTag: String = MeshConfig.buildTag, installedVersion: String = currentVersion) -> Bool {
        guard release.tag_name != installedTag else { return false }
        if let version = versionInTag(release.tag_name), let installed = parseVersion(installedVersion), version.lexicographicallyPrecedes(installed) {
            return false
        }
        return true
    }

    static func parseVersion(_ value: String) -> [Int]? {
        let pieces = value.split(separator: ".", omittingEmptySubsequences: false)
        guard pieces.count == 3, pieces.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }),
              let a = Int(pieces[0]), let b = Int(pieces[1]), let c = Int(pieces[2]) else { return nil }
        return [a, b, c]
    }

    static func versionInTag(_ tag: String) -> [Int]? {
        guard let match = tag.range(of: #"^ios-\d+\.\d+\.\d+(?=-|$)"#, options: .regularExpression) else { return nil }
        return parseVersion(String(tag[match].dropFirst(4)))
    }

    static var skippedTag: String? {
        get { UserDefaults.standard.string(forKey: skippedKey) }
        set { UserDefaults.standard.set(newValue, forKey: skippedKey) }
    }

    /// Возвращает релиз, о котором стоит сообщить, или nil.
    static func check() async -> AppRelease? {
        try? await checkDetailed().get()
    }

    /// Отдельный результат, чтобы сетевой сбой не превращался в «обновлений нет».
    static func checkDetailed() async -> Result<AppRelease?, Error> {
        do {
            guard let release = try await latest() else { return .success(nil) }
            guard isNewer(release), release.tag_name != skippedTag else { return .success(nil) }
            return .success(release)
        } catch {
            return .failure(error)
        }
    }
}

struct UpdateSheet: View {
    let release: AppRelease
    @Environment(\.dismiss) private var dismiss
    @State private var preparing = false
    @State private var shareFile: SharedIPA?
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(release.name ?? "Новая сборка")
                            .font(.title2.bold())
                        Text("Опубликована \(release.publishedText) · сейчас стоит \(UpdateChecker.currentVersion)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }

                    if let notes = release.body, !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(notes)
                            .font(.callout)
                            .textSelection(.enabled)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Label("Проверка обновления", systemImage: "checkmark.shield")
                            .font(.subheadline.bold())
                        Text("Кнопка «Установить» откроет TrollStore, который сам скачает IPA. При этом SHA-256 не проверяется. Чтобы проверить файл перед установкой, выберите «Скачать с проверкой» и передайте его через меню «Поделиться».")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .padding(14)
                    .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    if preparing { ProgressView("Скачивание и проверка IPA…") }
                }
                .padding(20)
            }
            .navigationTitle("Обновление")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Позже") { dismiss() }.disabled(preparing)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Установить") { installWithTrollStore() }
                        .disabled(preparing || TrollStoreInstall.url(for: release) == nil)
                }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 10) {
                    Button("Скачать с проверкой SHA-256") { prepare() }
                        .font(.footnote)
                        .disabled(preparing)
                    if let url = release.pageURL {
                        Link("Открыть страницу релиза", destination: url).font(.footnote)
                    }
                    Button("Не показывать для этой сборки") {
                        UpdateChecker.skippedTag = release.tag_name
                        dismiss()
                    }
                    .font(.footnote)
                    .disabled(preparing)
                }
                .padding(.bottom, 8)
            }
        }
        .interactiveDismissDisabled(preparing)
        .sheet(item: $shareFile) { file in
            IPAShareSheet(url: file.url) {
                try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent())
                shareFile = nil
            }
        }
        .alert("Не удалось подготовить обновление", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) { Button("Ок", role: .cancel) { errorMessage = nil } } message: { Text(errorMessage ?? "") }
    }

    private func installWithTrollStore() {
        guard let url = TrollStoreInstall.url(for: release) else {
            errorMessage = "В релизе отсутствует корректная ссылка на IPA."
            return
        }
        UIApplication.shared.open(url) { opened in
            if !opened {
                errorMessage = "Не удалось открыть TrollStore. Проверьте настройку URL Scheme в TrollStore или скачайте файл с проверкой."
            }
        }
    }

    private func prepare() {
        guard let asset = release.ipaAsset else { errorMessage = "В релизе должен быть ровно один IPA."; return }
        preparing = true
        Task {
            defer { preparing = false }
            do { shareFile = SharedIPA(url: try await IPAVerifier.download(asset, tag: release.tag_name)) }
            catch { errorMessage = (error as? LocalizedError)?.errorDescription ?? "Не удалось скачать или проверить IPA: \(error.localizedDescription)" }
        }
    }
}

private struct SharedIPA: Identifiable {
    let id = UUID()
    let url: URL
}

private struct IPAShareSheet: UIViewControllerRepresentable {
    let url: URL
    let completion: () -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        controller.completionWithItemsHandler = { _, _, _, _ in completion() }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
