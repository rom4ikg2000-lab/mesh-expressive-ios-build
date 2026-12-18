import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import UIKit
import AVFoundation

enum LessonWorkWindow {
    static func interval(day: String?, end: String?, cancelled: Bool, start: String? = nil, timeZone: TimeZone = .current) -> DateInterval? {
        guard !cancelled, let day, let end, day.count == 10, end.count == 5 else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        formatter.calendar = calendar
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        formatter.isLenient = false
        let text = "\(day) \(end)"
        guard var date = formatter.date(from: text), formatter.string(from: date) == text else { return nil }
        if let start, start.count == 5, start > end {
            let startText = "\(day) \(start)"
            guard let startDate = formatter.date(from: startText), formatter.string(from: startDate) == startText,
                  let nextDay = calendar.date(byAdding: .day, value: 1, to: date) else { return nil }
            date = nextDay
        }
        return DateInterval(start: date.addingTimeInterval(-300), end: date.addingTimeInterval(300))
    }
}

private enum LessonWorkError: LocalizedError {
    case unavailable, invalidFile, invalidStorage, upload(Int), profileChanged
    var errorDescription: String? {
        switch self {
        case .unavailable: return "Сейчас прикрепить работу нельзя: проверь время урока и выбранный профиль."
        case .invalidFile: return "Выбери изображение размером не более 20 МБ."
        case .invalidStorage: return "Сервер вернул неверный адрес хранилища."
        case .upload(let code): return "Не удалось загрузить фото в хранилище (HTTP \(code))."
        case .profileChanged: return "Профиль изменился во время загрузки. Попробуй снова."
        }
    }
}

private final class NoStorageRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

extension Diary {
    func uploadLessonWork(_ lesson: Lesson, data: Data, type: UTType) async throws {
        guard let window = LessonWorkWindow.interval(day: lesson.dayKey, end: lesson.end_time, cancelled: lesson.cancelled, start: lesson.begin_time),
              window.contains(Date()), !region.isGosuslugiProvider,
              let studentID = student?.id, let lessonID = Int64(lesson.id) else { throw LessonWorkError.unavailable }
        guard !data.isEmpty, data.count <= 20 * 1024 * 1024, type.conforms(to: .image),
              let ext = type.preferredFilenameExtension, let mime = type.preferredMIMEType else { throw LessonWorkError.invalidFile }
        let generation = currentSessionGeneration
        let profile = currentProfileID
        let selectedRegion = region.id
        func checkProfile() throws {
            guard currentSessionGeneration == generation, currentProfileID == profile,
                  region.id == selectedRegion, student?.id == studentID, !Task.isCancelled else { throw LessonWorkError.profileChanged }
        }
        let key = "\(generation):\(selectedRegion):\(profile):\(studentID):\(lessonID)"
        let prefix = "/\(region.ejApiPrefix)/attachments/v1"
        func post(_ path: String, _ value: Any) async throws -> Data {
            let body = try JSONSerialization.data(withJSONObject: value)
            let (response, _) = try await requestData(path, method: "POST", body: body)
            try checkProfile()
            return response
        }
        let workID: Int64
        if let existing = lessonWorkIDs[key] { workID = existing }
        else {
            let response = try await post("\(prefix)/student_work", ["lesson_schedule_item_id": lessonID, "student_profile_id": studentID, "work_type": "INDEPENDENT_WORK", "variant": 1])
            struct Created: Decodable { let id: Int64 }
            workID = try JSONDecoder().decode(Created.self, from: response).id
            lessonWorkIDs[key] = workID
        }
        struct Access: Decodable { let file_uuid: String; let file_link: String; let token: String }
        let access = try JSONDecoder().decode(Access.self, from: await post("\(prefix)/files/by_student_work/\(workID)/storage_access", [:]))
        guard let components = URLComponents(string: access.file_link), components.scheme?.lowercased() == "https",
              components.host != nil, components.user == nil, components.password == nil, let url = components.url else { throw LessonWorkError.invalidStorage }
        let name = "work.\(ext)"
        let boundary = "MeshWork-\(UUID().uuidString)"
        var body = Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"content\"; filename=\"\(name)\"\r\nContent-Type: \(mime)\r\n\r\n".utf8)
        body.append(data)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(access.token)", forHTTPHeaderField: "Authorization")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        let session = URLSession(configuration: .ephemeral, delegate: NoStorageRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (_, response) = try await session.data(for: request)
        try checkProfile()
        guard let http = response as? HTTPURLResponse else { throw LessonWorkError.invalidStorage }
        guard (200...299).contains(http.statusCode) else { throw LessonWorkError.upload(http.statusCode) }
        _ = try await post("\(prefix)/files/by_student_work/\(workID)", ["files": [["file_uuid": access.file_uuid, "file_name": name, "order_number": 1, "size": data.count, "extension": ext]]])
    }
}

struct LessonWorkSection: View {
    @EnvironmentObject private var diary: Diary
    let lesson: Lesson
    @State private var selection: PhotosPickerItem?
    @State private var uploading = false
    @State private var message: String?
    @State private var showFiles = false
    @State private var showCamera = false

    private var window: DateInterval? { LessonWorkWindow.interval(day: lesson.dayKey, end: lesson.end_time, cancelled: lesson.cancelled, start: lesson.begin_time) }
    var body: some View {
        Section("Работа на уроке") {
            TimelineView<PeriodicTimelineSchedule, AnyView>(.periodic(from: .now, by: 15)) { context in
              AnyView(
              VStack(alignment: .leading, spacing: 10) {
                if diary.region.isGosuslugiProvider {
                    Text("Прикрепление работы для этого региона пока недоступно.").foregroundStyle(.secondary)
                } else if let window {
                    Text("Приём работы: \(window.start.formatted(date: .omitted, time: .shortened)) – \(window.end.formatted(date: .omitted, time: .shortened))")
                        .font(.subheadline).foregroundStyle(.secondary)
                    if window.contains(context.date) {
                        PhotosPicker(selection: $selection, matching: .images) { Label("Выбрать фото", systemImage: "photo") }.disabled(uploading)
                        if UIImagePickerController.isSourceTypeAvailable(.camera) {
                            Button {
                                Task {
                                    let allowed = await AVCaptureDevice.requestAccess(for: .video)
                                    if allowed { showCamera = true }
                                    else { message = "Нет доступа к камере. Разреши его в настройках iPhone или выбери готовое фото." }
                                }
                            } label: { Label("Сфотографировать работу", systemImage: "camera") }.disabled(uploading)
                        }
                        Button { showFiles = true } label: { Label("Выбрать файл", systemImage: "folder") }.disabled(uploading)
                    } else {
                        Text(context.date < window.start ? "Приём ещё не открыт" : "Приём закрыт").font(.footnote).foregroundStyle(.secondary)
                    }
                } else {
                    Text("Время окончания урока неизвестно или урок отменён.").font(.footnote).foregroundStyle(.secondary)
                }
              }
              .buttonStyle(.borderless)
              )
            }
            if uploading { ProgressView("Прикрепляем работу") }
            if let message { Text(message).font(.footnote) }
        }
        .onChange(of: selection) { item in
            guard let item else { return }
            uploading = true; message = nil
            Task {
                do {
                    guard let data = try await item.loadTransferable(type: Data.self), let type = item.supportedContentTypes.first(where: { $0.conforms(to: .image) }) else { throw LessonWorkError.invalidFile }
                    try await diary.uploadLessonWork(lesson, data: data, type: type)
                    message = "Фото прикреплено к работе."
                } catch { message = error.localizedDescription }
                uploading = false; selection = nil
            }
        }
        .fileImporter(isPresented: $showFiles, allowedContentTypes: [.image]) { result in
            switch result {
            case .failure(let error): message = error.localizedDescription
            case .success(let url):
                uploading = true; message = nil
                Task {
                    let accessed = url.startAccessingSecurityScopedResource()
                    defer { if accessed { url.stopAccessingSecurityScopedResource() }; uploading = false }
                    do {
                        let type = UTType(filenameExtension: url.pathExtension) ?? .image
                        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                        guard size > 0, size <= 20 * 1024 * 1024 else { throw LessonWorkError.invalidFile }
                        let data = try Data(contentsOf: url)
                        try await diary.uploadLessonWork(lesson, data: data, type: type)
                        message = "Фото прикреплено к работе."
                    } catch { message = error.localizedDescription }
                }
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            LessonWorkCamera { image in
                showCamera = false
                guard let image else { return }
                guard let data = image.jpegData(compressionQuality: 0.9) else { message = LessonWorkError.invalidFile.localizedDescription; return }
                uploading = true; message = nil
                Task {
                    do {
                        try await diary.uploadLessonWork(lesson, data: data, type: .jpeg)
                        message = "Фото прикреплено к работе."
                    } catch { message = error.localizedDescription }
                    uploading = false
                }
            }
            .ignoresSafeArea()
        }
    }
}

private struct LessonWorkCamera: UIViewControllerRepresentable {
    let completion: (UIImage?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(completion: completion) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let completion: (UIImage?) -> Void
        init(completion: @escaping (UIImage?) -> Void) { self.completion = completion }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { completion(nil) }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            completion(info[.originalImage] as? UIImage)
        }
    }
}
