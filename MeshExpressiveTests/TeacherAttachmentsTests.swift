import XCTest
@testable import MeshExpressive

final class TeacherAttachmentsTests: XCTestCase {
    func testExplicitDigitalTestDetection() {
        XCTAssertTrue(MaterialClassifier.isExplicitDigitalTest(type: "test", typeName: nil))
        XCTAssertTrue(MaterialClassifier.isExplicitDigitalTest(type: nil, typeName: "ЦДЗ по алгебре"))
        XCTAssertTrue(MaterialClassifier.isExplicitDigitalTest(type: nil, typeName: "Кратковременная работа"))
        XCTAssertTrue(MaterialClassifier.isExplicitDigitalTest(type: "whatever", typeName: nil, actionId: 1))
        XCTAssertFalse(MaterialClassifier.isExplicitDigitalTest(type: "attachments", typeName: "Документ Word"))
    }

    func testDigitalTestMaterialHonoursModeAndScenarioTypes() {
        XCTAssertTrue(MaterialClassifier.isDigitalTestMaterial(
            isHomeworkMaterial: true, selectedMode: "execute", type: "task", typeName: "Задание",
            actionName: "", title: "Задание"))
        XCTAssertFalse(MaterialClassifier.isDigitalTestMaterial(
            isHomeworkMaterial: true, selectedMode: "learn", type: "task", typeName: "Задание",
            actionName: "", title: "Задание"))
        XCTAssertFalse(MaterialClassifier.isDigitalTestMaterial(
            isHomeworkMaterial: false, selectedMode: "execute", type: "task", typeName: "Задание",
            actionName: "", title: "Задание"))
        XCTAssertFalse(MaterialClassifier.isDigitalTestMaterial(
            isHomeworkMaterial: true, selectedMode: "homework_creation", type: "task", typeName: "Задание",
            actionName: "", title: "Задание"))
        XCTAssertFalse(MaterialClassifier.isDigitalTestMaterial(
            isHomeworkMaterial: true, selectedMode: "execute", type: "workbook", typeName: "Рабочая тетрадь",
            actionName: "", title: "Рабочая тетрадь"))
        XCTAssertTrue(MaterialClassifier.isDigitalTestMaterial(
            isHomeworkMaterial: true, selectedMode: "", type: "task", typeName: "Задание",
            actionName: "Пройти тест", title: "Задание"))
    }

    func testFileTypeNamesAndExtensionDetection() {
        XCTAssertEqual(MaterialClassifier.fileTypeName(for: "Презентация.PPTX", fallback: nil), "Презентация PowerPoint")
        XCTAssertEqual(MaterialClassifier.fileTypeName(for: "файл", fallback: "Прочее"), "Материал к уроку")
        XCTAssertEqual(MaterialClassifier.fileTypeName(for: "файл", fallback: "Аудио"), "Аудио")
        XCTAssertTrue(MaterialClassifier.hasFileExtension("Правила.pdf"))
        XCTAssertFalse(MaterialClassifier.hasFileExtension("Правила"))
    }

    func testPartitionMovesTestsOutOfFilesAndDeduplicates() {
        let files = [
            TeacherMaterial(title: "Правила.pdf", typeName: "PDF документ", url: "https://a/1", isFile: true),
            TeacherMaterial(title: "Тест по теме", typeName: "ЦДЗ", url: "https://a/2"),
            TeacherMaterial(title: "Правила.pdf", typeName: "PDF документ", url: "https://a/1", isFile: true)
        ]
        let tests = [TeacherMaterial(title: "Тест по теме", typeName: "ЦДЗ", url: "https://a/2", isFile: true)]
        let result = MaterialClassifier.partition(files: files, tests: tests)
        XCTAssertEqual(result.files.map(\.title), ["Правила.pdf"])
        XCTAssertEqual(result.tests.map(\.title), ["Тест по теме"])
        XCTAssertFalse(result.tests[0].isFile)
    }

    func testVisualsForExtensions() {
        XCTAssertEqual(MaterialClassifier.visuals(forExtension: "pdf").hex, 0xE53935)
        XCTAssertEqual(MaterialClassifier.visuals(forExtension: "XLSX").hex, 0x43A047)
        XCTAssertEqual(MaterialClassifier.visuals(forExtension: "нечто").icon, "doc.fill")
    }

    func testAttachmentStoreSavesAndReportsDownloadedFiles() throws {
        let name = "unit-test-\(UUID().uuidString).txt"
        XCTAssertFalse(AttachmentStore.isDownloaded(name))
        let url = try AttachmentStore.save(Data("ok".utf8), as: name)
        XCTAssertTrue(AttachmentStore.isDownloaded(name))
        XCTAssertTrue(AttachmentStore.downloadedNames().contains(name))
        try? FileManager.default.removeItem(at: url)
        XCTAssertFalse(AttachmentStore.isDownloaded(name))
    }
}
