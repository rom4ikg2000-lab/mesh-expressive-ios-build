import SwiftUI
import PhotosUI
import UIKit
import UniformTypeIdentifiers

// Аватар профиля: список, загрузка, выбор основного и удаление.
// Android-эталоны: MeshApiService.MeshAvatarApi (GET/POST/PATCH/DELETE
// api/avatarmanagement/v1/{userUuid}) и MeshRepository.uploadAvatar /
// deleteAvatar / setDefaultAvatar.

struct MeshAvatar: Identifiable, Decodable, Equatable {
    let id: Int64
    let url: String?
    /// В JSON поле называется `default`; имя свойства другое, чтобы не спорить
    /// с ключевым словом Swift.
    let isDefault: Bool

    private enum CodingKeys: String, CodingKey {
        case id, url
        case isDefault = "default"
    }

    var resolvedURL: URL? { url.flatMap { URL(string: $0) } }
}

// MARK: - Тело multipart-запроса

enum AvatarMultipart {
    struct Payload: Equatable {
        let body: Data
        let contentType: String
    }

    static let maxBytes = 8 * 1024 * 1024

    /// Загрузка аватара: файл `file` и текстовое поле `is_default`, как в Android.
    static func uploadBody(imageData: Data, fileName: String, mimeType: String, boundary: String, makeDefault: Bool = true) -> Payload {
        let safeName = fileName
            .replacingOccurrences(of: "\"", with: "_")
            .replacingOccurrences(of: "\r", with: "_")
            .replacingOccurrences(of: "\n", with: "_")
        var body = Data()
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"file\"; filename=\"\(safeName)\"\r\n".utf8))
        body.append(Data("Content-Type: \(mimeType)\r\n\r\n".utf8))
        body.append(imageData)
        body.append(Data("\r\n--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"is_default\"\r\n\r\n".utf8))
        body.append(Data((makeDefault ? "true" : "false").utf8))
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        return Payload(body: body, contentType: "multipart/form-data; boundary=\(boundary)")
    }

    static func mimeType(for fileName: String) -> String {
        UTType(filenameExtension: (fileName as NSString).pathExtension)?.preferredMIMEType ?? "image/jpeg"
    }

    /// Имя файла для сервера: без путей и пробелов, всегда с расширением.
    static func fileName(for date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return "avatar-\(formatter.string(from: date)).jpg"
    }

    /// Пересжимаем в JPEG: PNG со скриншота на 12 Мп не пройдёт по лимиту.
    static func jpegData(from image: UIImage, maxSide: CGFloat = 1024, quality: CGFloat = 0.85) -> Data? {
        let longest = max(image.size.width, image.size.height)
        guard longest > 0 else { return nil }
        let scale = min(1, maxSide / longest)
        let target = CGSize(width: floor(image.size.width * scale), height: floor(image.size.height * scale))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: target, format: format)
        let resized = renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: target)) }
        return resized.jpegData(compressionQuality: quality)
    }
}

// MARK: - Ошибки

enum AvatarError: LocalizedError {
    case missingGUID
    case tooLarge
    case unreadableImage
    case server(Int)

    var errorDescription: String? {
        switch self {
        case .missingGUID: return "В профиле нет идентификатора ученика — аватар изменить нельзя."
        case .tooLarge: return "Файл больше 8 МБ. Выберите изображение поменьше."
        case .unreadableImage: return "Не удалось прочитать изображение."
        case .server(let code): return "Сервер отклонил запрос (HTTP \(code))."
        }
    }
}

// MARK: - Работа с API

extension Diary {
    private var avatarGUID: String? {
        let guid = student?.contingent_guid?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return guid.isEmpty ? nil : guid
    }

    /// Список аватаров ученика. Пустой массив — это нормальный ответ,
    /// а не ошибка: у большинства профилей аватар не загружен.
    func loadAvatars() async throws -> [MeshAvatar] {
        guard let guid = avatarGUID else { return [] }
        let selection = currentStudentGeneration
        let (data, response) = try await requestData("/api/avatarmanagement/v1/\(guid)")
        guard currentStudentGeneration == selection else { throw CancellationError() }
        guard (200...299).contains(response.statusCode) else { throw AvatarError.server(response.statusCode) }
        if data.isEmpty { return [] }
        return (try? JSONDecoder().decode([MeshAvatar].self, from: data)) ?? []
    }

    func uploadAvatar(imageData: Data, fileName: String) async throws -> MeshAvatar {
        guard let guid = avatarGUID else { throw AvatarError.missingGUID }
        let selection = currentStudentGeneration
        guard imageData.count <= AvatarMultipart.maxBytes else { throw AvatarError.tooLarge }
        let boundary = "MeshAvatar-" + UUID().uuidString
        let payload = AvatarMultipart.uploadBody(
            imageData: imageData,
            fileName: fileName,
            mimeType: AvatarMultipart.mimeType(for: fileName),
            boundary: boundary
        )
        let (data, response) = try await requestData(
            "/api/avatarmanagement/v1/\(guid)",
            method: "POST",
            headers: ["Content-Type": payload.contentType],
            body: payload.body
        )
        guard (200...299).contains(response.statusCode) else { throw AvatarError.server(response.statusCode) }
        guard currentStudentGeneration == selection else { throw CancellationError() }
        avatarRevision += 1
        if let avatar = try? JSONDecoder().decode(MeshAvatar.self, from: data), avatar.id > 0 {
            return avatar
        }
        // Сервер может ответить 201 без тела — перечитываем список.
        return try await loadAvatars().first { $0.isDefault } ?? MeshAvatar(id: 0, url: nil, isDefault: true)
    }

    func setDefaultAvatar(_ avatar: MeshAvatar) async throws {
        guard let guid = avatarGUID else { throw AvatarError.missingGUID }
        let selection = currentStudentGeneration
        let (_, response) = try await requestData(
            "/api/avatarmanagement/v1/\(guid)/\(avatar.id)",
            method: "PATCH",
            queryItems: [URLQueryItem(name: "is_default", value: "true")]
        )
        guard (200...299).contains(response.statusCode) else { throw AvatarError.server(response.statusCode) }
        guard currentStudentGeneration == selection else { throw CancellationError() }
        avatarRevision += 1
    }

    func deleteAvatar(_ avatar: MeshAvatar) async throws {
        guard let guid = avatarGUID else { throw AvatarError.missingGUID }
        let selection = currentStudentGeneration
        let (_, response) = try await requestData(
            "/api/avatarmanagement/v1/\(guid)/\(avatar.id)",
            method: "DELETE"
        )
        guard (200...299).contains(response.statusCode) else { throw AvatarError.server(response.statusCode) }
        guard currentStudentGeneration == selection else { throw CancellationError() }
        avatarRevision += 1
    }
}

// MARK: - Экран

struct AvatarSettingsView: View {
    @EnvironmentObject var diary: Diary
    @Environment(\.colorScheme) private var colorScheme
    @State private var avatars: [MeshAvatar] = []
    @State private var loading = false
    @State private var busy = false
    @State private var errorMessage: String?
    @State private var pickerItem: PhotosPickerItem?

    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }
    private let columns = [GridItem(.adaptive(minimum: 96), spacing: 12)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }

                if loading && avatars.isEmpty {
                    HStack(spacing: 10) { ProgressView(); Text("Загружаем аватары…").font(.footnote).foregroundStyle(.secondary) }
                } else if avatars.isEmpty {
                    Text("Аватар не загружен. Добавьте фотографию — она появится в профиле и в карточке ученика.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(avatars) { avatar in
                            avatarCell(avatar)
                        }
                    }
                }

                PhotosPicker(selection: $pickerItem, matching: .images, photoLibrary: .shared()) {
                    Label(busy ? "Загрузка…" : "Загрузить фото", systemImage: "photo.badge.plus")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(palette.primary, in: Capsule())
                        .foregroundStyle(palette.onPrimary)
                }
                .disabled(busy)

                Text("Фото пережимается в JPEG до 1024 точек по длинной стороне. Загруженный аватар сразу становится основным.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(16)
        }
        .background(palette.surface.ignoresSafeArea())
        .navigationTitle("Аватар")
        .task { await reload() }
        .refreshable { await reload() }
        .onChange(of: pickerItem) { item in
            guard let item else { return }
            Task { await upload(item) }
        }
    }

    private func avatarCell(_ avatar: MeshAvatar) -> some View {
        VStack(spacing: 8) {
            AsyncImage(url: avatar.resolvedURL) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().scaledToFill()
                case .failure:
                    Image(systemName: "person.crop.circle.badge.exclamationmark").resizable().scaledToFit().padding(18).foregroundStyle(.secondary)
                default:
                    ProgressView()
                }
            }
            .frame(width: 96, height: 96)
            .clipShape(Circle())
            .overlay {
                Circle().strokeBorder(avatar.isDefault ? palette.primary : Color.secondary.opacity(0.25), lineWidth: avatar.isDefault ? 3 : 1)
            }
            .overlay(alignment: .bottomTrailing) {
                if avatar.isDefault {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(palette.primary)
                        .background(Circle().fill(.white))
                }
            }

            HStack(spacing: 10) {
                if !avatar.isDefault {
                    Button("Основной") { Task { await makeDefault(avatar) } }
                        .font(.caption)
                        .disabled(busy)
                }
                Button(role: .destructive) {
                    Task { await remove(avatar) }
                } label: {
                    Image(systemName: "trash")
                }
                .font(.caption)
                .disabled(busy)
            }
        }
        .padding(10)
        .background(palette.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func reload() async {
        loading = true
        defer { loading = false }
        do {
            let loaded = try await diary.loadAvatars()
            avatars = loaded.sorted { lhs, rhs in
                if lhs.isDefault != rhs.isDefault { return lhs.isDefault }
                return lhs.id < rhs.id
            }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func upload(_ item: PhotosPickerItem) async {
        busy = true
        defer { busy = false; pickerItem = nil }
        do {
            guard let data = try await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data),
                  let jpeg = AvatarMultipart.jpegData(from: image) else {
                throw AvatarError.unreadableImage
            }
            _ = try await diary.uploadAvatar(imageData: jpeg, fileName: AvatarMultipart.fileName())
            await reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func makeDefault(_ avatar: MeshAvatar) async {
        busy = true
        defer { busy = false }
        do {
            try await diary.setDefaultAvatar(avatar)
            await reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func remove(_ avatar: MeshAvatar) async {
        busy = true
        defer { busy = false }
        do {
            try await diary.deleteAvatar(avatar)
            await reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
