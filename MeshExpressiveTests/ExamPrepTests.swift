import XCTest
@testable import MeshExpressive

private final class ExamPrepMockURLProtocol: URLProtocol {
    static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

final class ExamPrepTests: XCTestCase {
    func testExamTagsDistinguishPracticeFromOfficial() throws {
        func exam(_ text: String) throws -> ExamRecord { try JSONDecoder().decode(ExamRecord.self, from: Data(text.utf8)) }
        XCTAssertEqual(try exam(#"{"id":1,"formaGia":"ОГЭ","approbation":true}"#).tagLabel, "Пробный ОГЭ")
        XCTAssertEqual(try exam(#"{"id":2,"formaGia":"ЕГЭ"}"#).tagLabel, "ЕГЭ")
        XCTAssertEqual(try exam(#"{"id":3}"#).tagLabel, "Другое")
    }
    func testCatalogDecodesArrayAndSingleObjectAndPropagatesLevelName() throws {
        let arrayJSON = """
        [
          {
            "levelId": 1,
            "levelName": "ЕГЭ",
            "exam": [
              {"examId": 101, "examName": "Математика"},
              {"examId": 102, "examName": "Физика", "levelName": "ЕГЭ профиль"}
            ]
          }
        ]
        """
        let fromArray = try EgeOgeCatalog.decode(from: Data(arrayJSON.utf8))
        XCTAssertEqual(fromArray.count, 2)
        XCTAssertEqual(fromArray[0].levelName, "ЕГЭ")
        XCTAssertEqual(fromArray[1].levelName, "ЕГЭ профиль")

        let objectJSON = """
        {
          "levelId": 2,
          "levelName": "ОГЭ",
          "exam": [
            {"examId": 201, "examName": "Информатика"}
          ]
        }
        """
        let fromObject = try EgeOgeCatalog.decode(from: Data(objectJSON.utf8))
        XCTAssertEqual(fromObject.count, 1)
        XCTAssertEqual(fromObject[0].effectiveId, 201)
        XCTAssertEqual(fromObject[0].levelName, "ОГЭ")
    }

    func testTaskAndMaterialFallbacksHandleMissingFields() throws {
        let taskData = Data(#"[{"id": 55, "taskNumber": 7}, {"taskId": 56, "title": "  ", "name": "Уравнения"}]"#.utf8)
        let tasks = try JSONDecoder().decode([EgeOgeTaskDTO].self, from: taskData)
        XCTAssertEqual(tasks[0].effectiveId, 55)
        XCTAssertEqual(tasks[0].effectiveTitle, "Задание 7")
        XCTAssertEqual(tasks[1].effectiveId, 56)
        XCTAssertEqual(tasks[1].effectiveTitle, "Уравнения")

        let materialsJSON = """
        {
          "taskNumber": 7,
          "videoMaterials": [{"id": 10, "name": "Разбор 1", "url": "https://uchebnik.mos.ru/video/10"}],
          "workbookMaterial": {"materialId": 11, "title": "Тетрадь"},
          "executionMaterial": {"id": 12, "type": "practice"},
          "testMaterials": [{"materialId": 13, "title": "Тест 1", "materialType": "challenge"}]
        }
        """
        let materials = try JSONDecoder().decode(EgeOgeTaskMaterialsDTO.self, from: Data(materialsJSON.utf8))
        let items = materials.allItems
        XCTAssertEqual(items.map(\.kind), [.video, .workbook, .execution, .test])
        XCTAssertEqual(items[1].material.effectiveType, "test")
        XCTAssertEqual(items[2].material.effectiveType, "practice")
        XCTAssertEqual(items[3].material.effectiveType, "challenge")

        let emptyMaterials = try JSONDecoder().decode(EgeOgeTaskMaterialsDTO.self, from: Data("{}".utf8))
        XCTAssertTrue(emptyMaterials.allItems.isEmpty)
    }

    func testPreviewResponsePrefersNonBlankURL() throws {
        let p1 = try JSONDecoder().decode(EgeOgePreviewResponse.self, from: Data(#"{"url":"  ","previewUrl":"https://school.mos.ru/p/1"}"#.utf8))
        XCTAssertEqual(p1.resolvedURLString, "https://school.mos.ru/p/1")
        let p2 = try JSONDecoder().decode(EgeOgePreviewResponse.self, from: Data(#"{"url":"https://school.mos.ru/p/2","previewUrl":"https://school.mos.ru/p/1"}"#.utf8))
        XCTAssertEqual(p2.resolvedURLString, "https://school.mos.ru/p/2")
    }

    @MainActor
    func testCatalogFallbackAndMaterialResolutionRequests() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ExamPrepMockURLProtocol.self]
        let session = URLSession(configuration: config)
        let diary = Diary(readSession: session)
        diary.token = "test-token"

        ExamPrepMockURLProtocol.handler = { request in
            let url = try XCTUnwrap(request.url)
            if url.host == "uchebnik.mos.ru" && url.path == "/api/nsicache/v1/egeoge" {
                let resp = HTTPURLResponse(url: url, statusCode: 502, httpVersion: nil, headerFields: nil)!
                return (resp, Data())
            }
            if url.host == "school.mos.ru" && url.path == "/api/nsicache/v1/egeoge" {
                XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-token")
                XCTAssertEqual(request.value(forHTTPHeaderField: "x-mes-subsystem"), "familymp")
                let resp = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
                let body = Data(#"{"levelName":"ОГЭ","exam":[{"examId":77,"examName":"Русский язык"}]}"#.utf8)
                return (resp, body)
            }
            if url.host == "school.mos.ru" && url.path == "/api/exam/v1/rest/secure/challenge/stateexam/challenge/13/preview" {
                XCTAssertEqual(request.value(forHTTPHeaderField: "x-mes-globalRoleId"), "1")
                let resp = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (resp, Data(#"{"previewUrl":"/exam/run/13"}"#.utf8))
            }
            throw URLError(.badURL)
        }

        let catalog = try await diary.fetchExamPrepCatalog()
        XCTAssertEqual(catalog.count, 1)
        XCTAssertEqual(catalog[0].effectiveId, 77)
        XCTAssertEqual(catalog[0].levelName, "ОГЭ")

        let resolved = try await diary.resolveExamMaterialUrl(materialType: "challenge", materialId: 13)
        XCTAssertEqual(resolved.absoluteString, "https://school.mos.ru/exam/run/13")
    }
}
