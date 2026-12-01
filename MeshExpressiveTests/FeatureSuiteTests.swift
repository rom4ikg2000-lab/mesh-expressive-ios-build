import XCTest
@testable import MeshExpressive

private final class FeatureMockURLProtocol: URLProtocol {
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

final class FeatureSuiteTests: XCTestCase {
    func testVacationsStartEndAndYearBoundaryAndEmptyResponse() throws {
        XCTAssertTrue(VacationSchedule.calculate(from: []).isEmpty)

        let json = """
        [
          {"date": "2026-12-25", "type": "workday", "title": "Учебный день"},
          {"date": "2026-12-28", "type": "vacation", "title": "Зимние каникулы"},
          {"date": "2026-12-29", "type": "vacation", "title": "Зимние каникулы"},
          {"date": "2026-12-30", "type": "vacation", "title": "Зимние каникулы"},
          {"date": "2026-12-31", "type": "vacation", "title": "Зимние каникулы"},
          {"date": "2027-01-01", "type": "holiday", "title": "Новогодние каникулы"},
          {"date": "2027-01-02", "type": "vacation", "title": "Зимние каникулы"},
          {"date": "2027-01-03", "type": "vacation", "title": "Зимние каникулы"},
          {"date": "2027-01-04", "type": "vacation", "title": "Зимние каникулы"},
          {"date": "2027-01-05", "type": "vacation", "title": "Зимние каникулы"},
          {"date": "2027-01-06", "type": "vacation", "title": "Зимние каникулы"},
          {"date": "2027-01-07", "type": "vacation", "title": "Зимние каникулы"},
          {"date": "2027-01-08", "type": "vacation", "title": "Зимние каникулы"},
          {"date": "2027-01-09", "type": "vacation", "title": "Зимние каникулы"},
          {"date": "2027-01-10", "type": "vacation", "title": "Зимние каникулы"},
          {"date": "2027-01-11", "type": "workday", "title": "Учебный день"}
        ]
        """
        let items = try JSONDecoder().decode([PeriodScheduleItemDTO].self, from: Data(json.utf8))
        let vacations = VacationSchedule.calculate(from: items)
        XCTAssertEqual(vacations.count, 1)
        let winter = try XCTUnwrap(vacations.first)
        XCTAssertEqual(winter.startDate, "2026-12-28")
        XCTAssertEqual(winter.endDate, "2027-01-10")
        XCTAssertEqual(winter.daysTotal, 14)

        let iso = ISO8601DateFormatter()
        let zone = TimeZone(secondsFromGMT: 10800)!
        let before = try XCTUnwrap(iso.date(from: "2026-12-26T10:00:00Z"))
        let firstDay = try XCTUnwrap(iso.date(from: "2026-12-28T10:00:00Z"))
        let lastDay = try XCTUnwrap(iso.date(from: "2027-01-10T10:00:00Z"))
        let after = try XCTUnwrap(iso.date(from: "2027-01-11T10:00:00Z"))

        XCTAssertTrue(winter.isUpcoming(on: before, timeZone: zone))
        XCTAssertEqual(winter.daysUntilStart(on: before, timeZone: zone), 2)
        XCTAssertTrue(winter.isCurrent(on: firstDay, timeZone: zone))
        XCTAssertTrue(winter.isCurrent(on: lastDay, timeZone: zone))
        XCTAssertFalse(winter.isCurrent(on: after, timeZone: zone))
        XCTAssertFalse(winter.isUpcoming(on: after, timeZone: zone))
    }

    func testStudyPeriodsTwoPeriodsFinalMarkAndNonNumericMarks() throws {
        let json = """
        [
          {
            "subject_id": 10,
            "subject_name": "Физика",
            "periods": [
              {
                "title": "1 четверть",
                "value": "4.20",
                "fixed_value": "4",
                "start_iso": "2026-09-01",
                "end_iso": "2026-10-25",
                "marks": [{"id": 1, "value": "4", "date": "2026-09-15"}]
              },
              {
                "title": "2 четверть",
                "value": "",
                "fixed_value": " ",
                "start_iso": "2026-11-05",
                "end_iso": "2026-12-27",
                "marks": [
                  {"id": 2, "value": "5", "weight": 2, "date": "2026-11-10"},
                  {"id": 3, "value": "НВ", "weight": 1, "date": "2026-11-12"}
                ]
              }
            ]
          }
        ]
        """
        let subjects = try JSONDecoder().decode([SubjectAverage].self, from: Data(json.utf8))
        let periods = StudyPeriodResolver.resolve(subjects: subjects, corePeriods: [], today: "2026-11-20")
        XCTAssertEqual(periods.count, 2)
        XCTAssertFalse(periods[0].isCurrent)
        XCTAssertTrue(periods[1].isCurrent)

        let q1 = StudyPeriodResolver.scopeSubject(subjects[0], period: periods[0], allMarks: [], today: "2026-11-20")
        XCTAssertEqual(q1.averageText, "4.20")
        XCTAssertEqual(q1.finalMark, "4")

        let q2 = StudyPeriodResolver.scopeSubject(subjects[0], period: periods[1], allMarks: [], today: "2026-11-20")
        XCTAssertEqual(q2.averageText, "5.00")
        XCTAssertNil(q2.finalMark)
    }

    func testPortfolioSameNumericIDOptionalFieldsAndAttachments() throws {
        let rewardJSON = Data(#"{"id": 42, "name": "Грамота"}"#.utf8)
        let eventJSON = Data(#"{"id": 42, "name": "Олимпиада"}"#.utf8)
        let reward = try JSONDecoder().decode(PortfolioItem.self, from: rewardJSON)
        let event = try JSONDecoder().decode(PortfolioItem.self, from: eventJSON)
        XCTAssertEqual(reward.id, event.id)
        XCTAssertEqual(PortfolioItemKind.reward.defaultEntityType, "reward")
        XCTAssertEqual(PortfolioItemKind.event.defaultEntityType, "event")

        let minimalDetail = try JSONDecoder().decode(PortfolioItemDetailDTO.self, from: Data(#"{"id": 42}"#.utf8))
        XCTAssertEqual(minimalDetail.id, 42)
        XCTAssertNil(minimalDetail.description)

        let files = PortfolioAttachmentHelper.mergeFiles(
            detailFiles: [
                PortfolioFileRefDTO(id: 1, name: "doc.pdf", deleted: false),
                PortfolioFileRefDTO(id: 2, name: "old.pdf", deleted: true)
            ],
            itemFiles: [
                PortfolioFileRefDTO(id: 1, name: "doc.pdf", deleted: false),
                PortfolioFileRefDTO(id: 3, name: "doc.pdf", deleted: false)
            ]
        )
        XCTAssertEqual(files.map(\.effectiveID), [1, 3])
        XCTAssertEqual(
            PortfolioAttachmentHelper.resolvedFilename(
                contentDisposition: #"attachment; filename="../diploma.pdf""#,
                suggested: "fallback.pdf",
                fallbackID: 9
            ),
            ".._diploma.pdf"
        )
    }

    @MainActor
    func testPortfolioAttachmentDownloadHandlesAccessDeniedAndDuplicateNames() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FeatureMockURLProtocol.self]
        let diary = Diary(readSession: URLSession(configuration: config))
        diary.token = "tok"
        diary.student = Student(
            id: 500,
            first_name: "Иван",
            last_name: "Тестов",
            class_name: "9А",
            contingent_guid: "guid-1",
            class_unit_id: nil,
            class_level_id: nil
        )

        FeatureMockURLProtocol.handler = { req in
            let url = try XCTUnwrap(req.url)
            if url.query?.contains("id=99") == true {
                let resp = HTTPURLResponse(url: url, statusCode: 403, httpVersion: nil, headerFields: nil)!
                return (resp, Data())
            }
            let resp = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Disposition": #"attachment; filename="certificate.pdf""#]
            )!
            return (resp, Data("PDF-BYTES".utf8))
        }

        let fileA = PortfolioFileRefDTO(id: 10, name: "certificate.pdf", deleted: false)
        let fileB = PortfolioFileRefDTO(id: 11, name: "certificate.pdf", deleted: false)
        let urlA = try await diary.downloadPortfolioAttachment(file: fileA, studentGUID: "guid-1", studentID: 500)
        let urlB = try await diary.downloadPortfolioAttachment(file: fileB, studentGUID: "guid-1", studentID: 500)
        XCTAssertNotEqual(urlA, urlB)
        XCTAssertEqual(urlA.lastPathComponent, "certificate.pdf")
        XCTAssertEqual(urlB.lastPathComponent, "certificate.pdf")

        let denied = PortfolioFileRefDTO(id: 99, name: "secret.pdf", deleted: false)
        do {
            _ = try await diary.downloadPortfolioAttachment(file: denied, studentGUID: "guid-1", studentID: 500)
            XCTFail("Expected accessDenied error")
        } catch let error as PortfolioAttachmentError {
            if case .accessDenied(let code) = error {
                XCTAssertEqual(code, 403)
            } else {
                XCTFail("Unexpected PortfolioAttachmentError: \(error)")
            }
        }
    }

    func testStudentDecodesClassUidAndNestedSchoolForBackendCalls() throws {
        let json = """
        {
          "id": 1001,
          "first_name": "Мария",
          "last_name": "Иванова",
          "class_name": "10А",
          "class_uid": "class-uuid-1234",
          "class_unit_id": 555,
          "school": {
            "id": 77,
            "global_school_id": 888999,
            "name": "Школа № 1",
            "short_name": "Шк. 1"
          }
        }
        """
        let student = try JSONDecoder().decode(Student.self, from: Data(json.utf8))
        XCTAssertEqual(student.effectiveClassUID, "class-uuid-1234")
        XCTAssertEqual(student.effectiveSchoolID, 888999)
        XCTAssertEqual(student.school?.short_name, "Шк. 1")
    }
}
