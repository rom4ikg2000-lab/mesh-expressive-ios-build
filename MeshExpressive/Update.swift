import Foundation
import SwiftUI
import UIKit

/// Сборка из GitHub Releases: тег, заметки и ссылка на IPA.
struct AppRelease: Identifiable, Decodable {
    struct Asset: Decodable {
        let name: String
        let browser_download_url: String
    }

    let id: Int
    let tag_name: String
    let name: String?
    let body: String?
    let published_at: String
    let draft: Bool
    let assets: [Asset]

    var ipaURL: URL? {
        assets.first { $0.name.lowercased().hasSuffix(".ipa") }
            .flatMap { URL(string: $0.browser_download_url) }
    }

    var pageURL: URL? {
        URL(string: "https://github.com/\(UpdateChecker.repo)/releases/tag/\(tag_name)")
    }

    /// TrollStore умеет ставить IPA прямо с телефона по этому адресу:
    /// система открывает его диалог установки, компьютер не нужен.
    var trollStoreInstallURL: URL? {
        guard let ipa = ipaURL else { return nil }
        var components = URLComponents()
        components.scheme = "apple-magnifier"
        components.host = "install"
        components.queryItems = [URLQueryItem(name: "url", value: ipa.absoluteString)]
        return components.url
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
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw AuthError.server((response as? HTTPURLResponse)?.statusCode ?? 0)
        }
        let releases = try JSONDecoder().decode([AppRelease].self, from: data)
        // GitHub не гарантирует порядок в ответе: на практике первый элемент
        // оказывается старше свежего релиза, и приложение предлагает старую сборку.
        return releases.filter { !$0.draft }
            .sorted { $0.published_at > $1.published_at }
            .first
    }

    /// Сравниваем дату публикации с датой сборки, а не номер версии:
    /// теги у нас вида `ios-auth-20261205`, семантической версии в них нет.
    /// День сравниваем целиком, иначе сборка предлагает обновиться на саму себя.
    static func isNewer(_ release: AppRelease) -> Bool {
        let parser = ISO8601DateFormatter()
        guard let published = parser.date(from: release.published_at) else { return false }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.timeZone = TimeZone(identifier: "UTC")
        guard let built = formatter.date(from: MeshConfig.buildDate) else { return false }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar.startOfDay(for: published) > calendar.startOfDay(for: built)
    }

    static var skippedTag: String? {
        get { UserDefaults.standard.string(forKey: skippedKey) }
        set { UserDefaults.standard.set(newValue, forKey: skippedKey) }
    }

    /// Возвращает релиз, о котором стоит сообщить, или nil.
    static func check() async -> AppRelease? {
        guard let release = try? await latest(), isNewer(release) else { return nil }
        guard release.tag_name != skippedTag else { return nil }
        return release
    }
}

struct UpdateSheet: View {
    let release: AppRelease
    @Environment(\.dismiss) private var dismiss

    /// TrollStore ставит сборку сам; без него остаётся скачать IPA и подписать.
    private var trollStoreURL: URL? {
        guard let url = release.trollStoreInstallURL, UIApplication.shared.canOpenURL(url) else { return nil }
        return url
    }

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
                        Label(trollStoreURL == nil ? "IPA в релизе без подписи" : "Установка на этом iPhone", systemImage: trollStoreURL == nil ? "exclamationmark.triangle" : "checkmark.seal")
                            .font(.subheadline.bold())
                        Text(trollStoreURL == nil
                             ? "Скачайте файл и установите поверх текущей версии через Sideloadly или AltStore — вход и кэш сохранятся. Автоматическая установка по воздуху для неподписанных сборок в iOS недоступна."
                             : "Откроется TrollStore и предложит поставить сборку поверх текущей. Вход, кэш и настройки сохранятся — приложение просто обновится.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .padding(14)
                    .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .padding(20)
            }
            .navigationTitle("Обновление")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Позже") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if let trollStoreURL {
                        Button("Установить") {
                            UIApplication.shared.open(trollStoreURL)
                            dismiss()
                        }
                    } else {
                        Button("Скачать") {
                            if let url = release.ipaURL ?? release.pageURL { UIApplication.shared.open(url) }
                            dismiss()
                        }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 10) {
                    if let trollStoreURL {
                        Button("Скачать IPA вручную") {
                            if let url = release.ipaURL ?? release.pageURL { UIApplication.shared.open(url) }
                            dismiss()
                        }
                        .font(.footnote)
                        .accessibilityHint("Откроется браузер со ссылкой на файл \(trollStoreURL.absoluteString)")
                    }
                    Button("Не показывать для этой сборки") {
                        UpdateChecker.skippedTag = release.tag_name
                        dismiss()
                    }
                    .font(.footnote)
                }
                .padding(.bottom, 8)
            }
        }
    }
}
