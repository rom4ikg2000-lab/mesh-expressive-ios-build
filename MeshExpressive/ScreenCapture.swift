import SwiftUI
import UIKit
import Photos

/// Скриншоты текущего экрана приложения. Файлы сохраняются в Documents —
/// их можно забрать по SSH, посмотреть в «Файлах» или отправить через share sheet.
@MainActor enum ScreenCapture {
    static let directory: URL = {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let folder = base.appendingPathComponent("screenshots", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }()

    @discardableResult static func capture(label: String = "screen") -> URL? {
        guard let window = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .flatMap({ $0.windows })
            .first(where: { $0.isKeyWindow }) else { return nil }

        let format = UIGraphicsImageRendererFormat()
        format.scale = UIScreen.main.scale
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: window.bounds.size, format: format).image { context in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let stamp = Self.stamp()
        let file = directory.appendingPathComponent("\(stamp)-\(label.sanitized).png")
        guard let data = image.pngData(), (try? data.write(to: file, options: .atomic)) != nil else { return nil }
        return file
    }

    static func image(at file: String) -> UIImage? {
        guard !file.isEmpty else { return nil }
        return UIImage(contentsOfFile: directory.appendingPathComponent(file).path)
    }

    static var files: [URL] {
        (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.creationDateKey], options: [.skipsHiddenFiles]))
            ?? []
    }

    static func saveToPhotos(_ file: URL) async -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited,
              let image = UIImage(contentsOfFile: file.path) else { return false }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAsset(from: image)
            }
            return true
        } catch {
            return false
        }
    }

    static func stamp() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f.string(from: Date())
    }
}

private extension String {
    var sanitized: String {
        map { ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") ? $0 : "_" }
            .prefix(40).map(String.init).joined()
    }
}
