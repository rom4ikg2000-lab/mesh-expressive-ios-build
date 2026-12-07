import XCTest
import UIKit
@testable import MeshExpressive

final class AvatarTests: XCTestCase {
    private func bodyText(_ payload: AvatarMultipart.Payload) -> String {
        String(decoding: payload.body, as: UTF8.self)
    }

    func testUploadBodyContainsFileAndDefaultFlag() {
        let imageData = Data([0xFF, 0xD8, 0xFF, 0xE0])
        let payload = AvatarMultipart.uploadBody(
            imageData: imageData,
            fileName: "avatar-20261207-101500.jpg",
            mimeType: "image/jpeg",
            boundary: "BOUND"
        )
        let text = bodyText(payload)
        XCTAssertEqual(payload.contentType, "multipart/form-data; boundary=BOUND")
        XCTAssertTrue(text.contains("name=\"file\"; filename=\"avatar-20261207-101500.jpg\""))
        XCTAssertTrue(text.contains("Content-Type: image/jpeg"))
        XCTAssertTrue(text.contains("name=\"is_default\"\r\n\r\ntrue"))
        XCTAssertTrue(text.hasSuffix("--BOUND--\r\n"))
        XCTAssertTrue(payload.body.range(of: imageData) != nil, "Байты изображения должны попасть в тело запроса")
    }

    func testUploadBodySanitizesFileName() {
        let payload = AvatarMultipart.uploadBody(
            imageData: Data([1, 2, 3]),
            fileName: "my \"best\"\nphoto.jpg",
            mimeType: "image/jpeg",
            boundary: "B"
        )
        let text = bodyText(payload)
        XCTAssertFalse(text.contains("\"best\""), "Кавычки в имени ломают заголовок")
        XCTAssertTrue(text.contains("my _best__photo.jpg"))
    }

    func testMimeTypeAndFileName() {
        XCTAssertEqual(AvatarMultipart.mimeType(for: "photo.jpg"), "image/jpeg")
        XCTAssertEqual(AvatarMultipart.mimeType(for: "photo.heic"), "image/heic")
        XCTAssertEqual(AvatarMultipart.mimeType(for: "photo.unknown-ext"), "image/jpeg", "Неизвестное расширение трактуем как JPEG")

        let name = AvatarMultipart.fileName(for: Date(timeIntervalSince1970: 1_800_000_000))
        XCTAssertTrue(name.hasPrefix("avatar-"))
        XCTAssertTrue(name.hasSuffix(".jpg"))
        XCTAssertFalse(name.contains(" "))
    }

    func testJpegDownscalesLargeImage() throws {
        let size = CGSize(width: 2400, height: 1600)
        let renderer = UIGraphicsImageRenderer(size: size)
        let image = renderer.image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
        let data = try XCTUnwrap(AvatarMultipart.jpegData(from: image))
        XCTAssertLessThan(data.count, AvatarMultipart.maxBytes)
        let decoded = try XCTUnwrap(UIImage(data: data))
        XCTAssertLessThanOrEqual(max(decoded.size.width, decoded.size.height), 1024.5)
        XCTAssertGreaterThan(decoded.size.height, 600, "Пропорции сохраняются")
    }

    func testJpegRejectsEmptyImage() {
        let empty = UIImage()
        XCTAssertNil(AvatarMultipart.jpegData(from: empty))
    }

    func testAvatarDecodesDefaultFlag() throws {
        let json = Data(#"[{"id":5,"url":"https://school.mos.ru/a.png","default":true},{"id":6,"url":"https://school.mos.ru/b.png","default":false}]"#.utf8)
        let avatars = try JSONDecoder().decode([MeshAvatar].self, from: json)
        XCTAssertEqual(avatars.count, 2)
        XCTAssertTrue(avatars[0].isDefault)
        XCTAssertFalse(avatars[1].isDefault)
        XCTAssertEqual(avatars[0].resolvedURL?.absoluteString, "https://school.mos.ru/a.png")
    }

    func testAvatarToleratesMissingURL() throws {
        let json = Data(#"[{"id":7,"default":false}]"#.utf8)
        let avatars = try JSONDecoder().decode([MeshAvatar].self, from: json)
        XCTAssertNil(avatars[0].url)
        XCTAssertNil(avatars[0].resolvedURL)
    }

    func testTooLargeErrorIsReported() {
        XCTAssertNotNil(AvatarError.tooLarge.errorDescription)
        XCTAssertNotNil(AvatarError.missingGUID.errorDescription)
        XCTAssertEqual(AvatarError.server(403).errorDescription?.contains("403"), true)
    }
}
