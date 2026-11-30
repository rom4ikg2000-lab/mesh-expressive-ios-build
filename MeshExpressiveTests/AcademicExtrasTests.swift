import XCTest
@testable import MeshExpressive

private final class AcademicExtrasMockURLProtocol: URLProtocol {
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

private func readRequestBody(_ request: URLRequest) -> Data? {
    if let body = request.httpBody { return body }
    guard let stream = request.httpBodyStream else { return nil }
    stream.open()
    defer { stream.close() }
    var data = Data()
    let bufferSize = 4096
    var buffer = [UInt8](repeating: 0, count: bufferSize)
    while stream.hasBytesAvailable {
        let count = stream.read(&buffer, maxLength: bufferSize)
        if count > 0 {
            data.append(buffer, count: count)
        } else {
            break
        }
    }
    return data
}

final class AcademicExtrasTests: XCTestCase {
    override func tearDown() {
        AcademicExtrasMockURLProtocol.handler = nil
        super.tearDown()
    }

    // MARK: - AcademicYearItemDTO Decoding

    func testAcademicYearDecodingAllThreeShapes() throws {
        let arrayJSON = Data(#"[{"id":12,"name":"2025-2026","current_year":true}]"#.utf8)
        let itemsJSON = Data(#"{"items":[{"id":13,"name":"2026-2027","current_year":false}]}"#.utf8)
        let dataJSON = Data(#"{"data":[{"academic_year_id":14,"title":"2027-2028","is_current":true}]}"#.utf8)

        let fromArray = try AcademicYearItemDTO.decodeList(from: arrayJSON)
        XCTAssertEqual(fromArray.count, 1)
        XCTAssertEqual(fromArray.first?.resolvedID, 12)
        XCTAssertEqual(fromArray.first?.displayName, "2025-2026")
        XCTAssertEqual(fromArray.first?.isCurrent, true)

        let fromItems = try AcademicYearItemDTO.decodeList(from: itemsJSON)
        XCTAssertEqual(fromItems.count, 1)
        XCTAssertEqual(fromItems.first?.resolvedID, 13)
        XCTAssertEqual(fromItems.first?.displayName, "2026-2027")
        XCTAssertEqual(fromItems.first?.isCurrent, false)

        let fromData = try AcademicYearItemDTO.decodeList(from: dataJSON)
        XCTAssertEqual(fromData.count, 1)
        XCTAssertEqual(fromData.first?.resolvedID, 14)
        XCTAssertEqual(fromData.first?.displayName, "2027-2028")
        XCTAssertEqual(fromData.first?.isCurrent, true)
    }

    // MARK: - SoftSkills Diffing

    func testSoftSkillsDiffingOnEditSendsOnlyChangedAnswers() {
        let existing = [
            SoftSkillsAnswerInputDTO(questionId: 1, answerId: 10),
            SoftSkillsAnswerInputDTO(questionId: 2, answerId: 20),
            SoftSkillsAnswerInputDTO(questionId: 3, answerId: 30)
        ]
        let updated = [
            SoftSkillsAnswerInputDTO(questionId: 1, answerId: 10), // unchanged
            SoftSkillsAnswerInputDTO(questionId: 2, answerId: 21), // changed
            SoftSkillsAnswerInputDTO(questionId: 3, answerId: 30), // unchanged
            SoftSkillsAnswerInputDTO(questionId: 4, answerId: 40)  // newly answered
        ]

        let diff = SoftSkillsSurveyHelper.changedAnswers(new: updated, existing: existing, isEditing: true)
        XCTAssertEqual(diff, [
            SoftSkillsAnswerInputDTO(questionId: 2, answerId: 21),
            SoftSkillsAnswerInputDTO(questionId: 4, answerId: 40)
        ])

        let createAll = SoftSkillsSurveyHelper.changedAnswers(new: updated, existing: existing, isEditing: false)
        XCTAssertEqual(createAll.count, 4)
    }

    // MARK: - AttestationResponseDTO & Mark Formatting

    func testAttestationDecodingExamTestGiaAndAcademicDebt() throws {
        let json = """
        {
          "years": [
            {
              "id": 12,
              "name": "2025/2026",
              "is_current": true,
              "semesters": [
                {
                  "id": 1,
                  "number": 1,
                  "name": "1 семестр",
                  "subjects": [
                    {
                      "id": 101,
                      "subject_name": "Математика",
                      "attestation_form": "EXAM",
                      "hours": 144,
                      "academic_debt": false,
                      "mark": { "value": "5", "scale": "five" }
                    },
                    {
                      "id": 102,
                      "subject_name": "Физика",
                      "attestation_form": "TEST",
                      "mark": { "value": "1", "scale": "approve", "passed": true }
                    },
                    {
                      "id": 103,
                      "subject_name": "История",
                      "attestation_form": "EXAM",
                      "academic_debt": true,
                      "mark": { "value": "2", "scale": "five", "academic_debt": true }
                    }
                  ]
                }
              ]
            }
          ],
          "gia": {
            "diploma": {
              "series": "117700",
              "number": "123456",
              "specialty": "Информационные системы",
              "with_honors": true
            },
            "forms": [
              {
                "id": 201,
                "name": "Защита ВКР",
                "form": "GIA",
                "mark": { "value": "5", "scale": "five" }
              }
            ]
          }
        }
        """

        let decoded = try JSONDecoder().decode(AttestationResponseDTO.self, from: Data(json.utf8))
        let subjects = try XCTUnwrap(decoded.resolvedYears.first?.semesters?.first?.resolvedSubjects)
        XCTAssertEqual(subjects.count, 3)
        XCTAssertEqual(subjects[0].resolvedForm, "EXAM")
        XCTAssertEqual(subjects[1].resolvedForm, "TEST")
        XCTAssertTrue(subjects[2].hasAcademicDebt)

        let examMark = formatAttestationMark(subjects[0].resolvedMark, academicDebt: subjects[0].hasAcademicDebt)
        XCTAssertEqual(examMark.text, "5")
        XCTAssertEqual(examMark.subtitle, "Отлично")
        XCTAssertFalse(examMark.isDebt)

        let testMark = formatAttestationMark(subjects[1].resolvedMark, academicDebt: subjects[1].hasAcademicDebt)
        XCTAssertEqual(testMark.text, "Зачёт")
        XCTAssertEqual(testMark.isPositive, true)

        let debtMark = formatAttestationMark(subjects[2].resolvedMark, academicDebt: subjects[2].hasAcademicDebt)
        XCTAssertEqual(debtMark.text, "АЗ")
        XCTAssertTrue(debtMark.isDebt)

        XCTAssertEqual(decoded.gia?.diploma?.isHonors, true)
        XCTAssertEqual(decoded.gia?.forms?.first?.displayName, "Защита ВКР")
    }

    // MARK: - Diary Mock URLProtocol Tests

    @MainActor
    private func makeMockDiary(college: Bool = false) -> Diary {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [AcademicExtrasMockURLProtocol.self]
        let diary = Diary(readSession: URLSession(configuration: config))
        diary.region = college ? RegionRegistry.moscowCollege : RegionRegistry.moscow
        diary.token = "test-token"
        diary.student = Student(
            id: 777,
            first_name: "Анна",
            last_name: "Смирнова",
            class_name: "10А",
            contingent_guid: "guid-student-777",
            class_unit_id: 10,
            class_level_id: 10
        )
        return diary
    }

    @MainActor
    func testFetchSoftSkillsWithClassLevelFallback() async throws {
        let diary = makeMockDiary()
        var questionsRequests: [URL] = []

        AcademicExtrasMockURLProtocol.handler = { req in
            let url = try XCTUnwrap(req.url)
            let path = url.path
            XCTAssertEqual(req.value(forHTTPHeaderField: "aid"), "12")
            XCTAssertEqual(req.value(forHTTPHeaderField: "X-Mes-Subsystem"), diary.region.mesSubsystem)

            if path.hasSuffix("/periods") {
                let data = Data(#"{"items":[{"id":5,"name":"1 полугодие","isCurrent":true}]}"#.utf8)
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, data)
            }
            if path.hasSuffix("/teacherSubjects/forStudent") {
                let data = Data(#"{"items":[{"id":42,"fullName":"Петров П.П."}]}"#.utf8)
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, data)
            }
            if path.hasSuffix("/survey/questionsAnswers") {
                questionsRequests.append(url)
                if url.query?.contains("classLevel=10") == true {
                    let data = Data(#"{"groups":[{"id":1,"name":"Коммуникация","questions":[{"id":100,"text":"Слушает других","answers":[{"id":1001,"text":"Всегда","percent":100}]}]}]}"#.utf8)
                    return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, data)
                }
                // First call without classLevel returns empty groups -> triggers fallback
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(#"{"groups":[]}"#.utf8))
            }
            if path.hasSuffix("/survey/studentSurvey") {
                let data = Data(#"{"surveyId":900,"groups":[{"id":1,"items":[{"questionId":100,"answerId":1001,"percent":100}]}]}"#.utf8)
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, data)
            }
            if path.hasSuffix("/survey/teacherSurvey") {
                let data = Data(#"{"teacherId":42,"groups":[{"id":1,"percent":80,"items":[{"questionId":100,"percent":80}]}]}"#.utf8)
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, data)
            }
            XCTFail("Unexpected path: \(path)")
            return (HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)!, Data())
        }

        let snapshot = try await diary.fetchSoftSkills(academicYearId: 12, periodId: nil)
        XCTAssertEqual(snapshot.selectedPeriodId, 5)
        XCTAssertEqual(snapshot.teachers.count, 1)
        XCTAssertEqual(snapshot.questionGroups.count, 1)
        XCTAssertEqual(snapshot.studentSurvey?.resolvedSurveyID, 900)
        XCTAssertEqual(snapshot.teacherSurveys[42]?.resolvedGroups.first?.resolvedPercent, 80)
        XCTAssertEqual(questionsRequests.count, 2)
        XCTAssertTrue(questionsRequests[1].query?.contains("classLevel=10") == true)
    }

    @MainActor
    func testSaveAndDeleteSoftSkillsSurvey() async throws {
        let diary = makeMockDiary()
        var capturedMethods: [String] = []
        var capturedSavedQuestionIds: [Int64] = []

        AcademicExtrasMockURLProtocol.handler = { req in
            let url = try XCTUnwrap(req.url)
            capturedMethods.append(req.httpMethod ?? "")
            XCTAssertEqual(req.value(forHTTPHeaderField: "aid"), "12")

            if req.httpMethod == "POST", url.path == "/api/soft_skills/v1/survey" {
                let body = try XCTUnwrap(readRequestBody(req))
                let obj = try XCTUnwrap(try JSONSerialization.jsonObject(with: body) as? [String: Any])
                let answers = try XCTUnwrap(obj["answers"] as? [[String: Any]])
                capturedSavedQuestionIds = answers.compactMap { ($0["questionId"] as? NSNumber)?.int64Value }
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(#"{"surveyId":900,"success":true}"#.utf8))
            }

            if req.httpMethod == "DELETE", url.path == "/api/soft_skills/v1/survey/900" {
                return (HTTPURLResponse(url: url, statusCode: 204, httpVersion: nil, headerFields: nil)!, Data())
            }

            XCTFail("Unexpected request: \(req.httpMethod ?? "") \(url.path)")
            return (HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)!, Data())
        }

        let resp = try await diary.saveSoftSkillsSurvey(
            studentPersonId: "guid-student-777",
            periodId: 5,
            academicYearId: 12,
            answers: [
                SoftSkillsAnswerInputDTO(questionId: 100, answerId: 1001),
                SoftSkillsAnswerInputDTO(questionId: 101, answerId: 1003)
            ],
            existingAnswers: [
                SoftSkillsAnswerInputDTO(questionId: 100, answerId: 1001),
                SoftSkillsAnswerInputDTO(questionId: 101, answerId: 1002)
            ],
            surveyId: 900
        )
        XCTAssertEqual(resp.resolvedSurveyID, 900)
        XCTAssertEqual(capturedSavedQuestionIds, [101])

        try await diary.deleteSoftSkillsSurvey(surveyId: 900, academicYearId: 12)
        XCTAssertEqual(capturedMethods, ["POST", "DELETE"])
    }

    @MainActor
    func testFetchCollegeAttestationPassesRepeatedForms() async throws {
        let diary = makeMockDiary(college: true)
        var capturedURL: URL?

        AcademicExtrasMockURLProtocol.handler = { req in
            let url = try XCTUnwrap(req.url)
            capturedURL = url
            let data = Data(#"{"years":[{"id":12,"name":"2025/2026","semesters":[{"id":1,"subjects":[{"id":1,"subject_name":"Алгоритмы","attestation_form":"EXAM","mark":{"value":"5","scale":"five"}}]}]}]}"#.utf8)
            return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, data)
        }

        let response = try await diary.fetchCollegeAttestation(
            forms: ["EXAM", "TEST"],
            academicYearId: 12,
            isCurrentYear: true
        )
        XCTAssertEqual(response.resolvedYears.first?.semesters?.first?.resolvedSubjects.first?.displayName, "Алгоритмы")

        let url = try XCTUnwrap(capturedURL)
        XCTAssertEqual(url.path, "/api/profeducation/family/mobile/v1/attestation")
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        let queryItems = components.queryItems ?? []
        XCTAssertEqual(queryItems.first(where: { $0.name == "student_id" })?.value, "777")
        XCTAssertEqual(queryItems.filter { $0.name == "attestation_forms" }.map(\.value), ["EXAM", "TEST"])
        XCTAssertEqual(queryItems.first(where: { $0.name == "academic_year_id" })?.value, "12")
        XCTAssertEqual(queryItems.first(where: { $0.name == "is_current_year" })?.value, "true")
    }
}
