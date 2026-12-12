import XCTest
@testable import MeshExpressive

private final class SocialFeaturesMockURLProtocol: URLProtocol {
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

final class SocialFeaturesTests: XCTestCase {
    func testClassListExportSortsAndNumbersNames() throws {
        let json = #"[{"id":1,"lastName":"Яковлев","firstName":"Ян"},{"id":2,"lastName":"Андреева","firstName":"Анна"}]"#
        let people = try JSONDecoder().decode([PersonSearchItemDTO].self, from: Data(json.utf8))
        XCTAssertEqual(ClassListExport.text(people, className: "9А"), "Список класса 9А (2 уч.):\n1. Андреева Анна\n2. Яковлев Ян")
    }
    override func tearDown() {
        SocialFeaturesMockURLProtocol.handler = nil
        super.tearDown()
    }

    @MainActor
    private func makeMockDiary(region: RegionConfig = RegionRegistry.moscow) -> Diary {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SocialFeaturesMockURLProtocol.self]
        let session = URLSession(configuration: config)
        let diary = Diary(readSession: session)
        diary.token = "test-token"
        diary.region = region
        diary.student = Student(
            id: 1001,
            first_name: "Иван",
            last_name: "Петров",
            class_name: "10А",
            contingent_guid: "guid-1234",
            class_unit_id: 555,
            class_level_id: 10,
            school_id: 777
        )
        return diary
    }

    private func makeHTTPResponse(url: URL, statusCode: Int) -> HTTPURLResponse {
        HTTPURLResponse(
            url: url,
            statusCode: statusCode,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )!
    }

    func testDecodeStudentCardAndQrDTO() throws {
        let cardJSON = """
        {
          "id": 42,
          "student_id": 1001,
          "last_name": "Иванов",
          "first_name": "Алексей",
          "middle_name": "Сергеевич",
          "card_number": "СПО-2026-0091",
          "education_form": "Очная",
          "education_level": "Среднее профессиональное образование",
          "specialty": "Информационные системы и программирование",
          "specialty_code": "09.02.07",
          "group_name": "ИСП-21",
          "enrollment_order": "№ 145-к от 01.09.2025",
          "enrollment_date": "2025-09-01",
          "valid_until": "2029-06-30",
          "status": "Активен",
          "school": {
            "id": 900,
            "name": "ГБПОУ Колледж автоматизации и информационных технологий № 20",
            "short_name": "ГБПОУ КАИТ № 20",
            "address": "г. Москва, ул. Парковая, д. 1"
          }
        }
        """
        let card = try JSONDecoder().decode(StudentCardDTO.self, from: Data(cardJSON.utf8))
        XCTAssertEqual(card.id, 42)
        XCTAssertEqual(card.studentId, 1001)
        XCTAssertEqual(card.fullName, "Иванов Алексей Сергеевич")
        XCTAssertEqual(card.cardNumber, "СПО-2026-0091")
        XCTAssertEqual(card.specialtyDisplay, "09.02.07 Информационные системы и программирование")
        XCTAssertEqual(card.school?.shortName, "ГБПОУ КАИТ № 20")

        // 1x1 transparent PNG in base64
        let tinyPngBase64 = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
        let qrJSON = """
        {
          "qr_code": "data:image/png;base64,\(tinyPngBase64)",
          "qr_url": "https://school.mos.ru/qr/abc123",
          "expires_at": "2026-11-30T20:00:00Z"
        }
        """
        let qr = try JSONDecoder().decode(StudentCardQrDTO.self, from: Data(qrJSON.utf8))
        XCTAssertEqual(qr.qrUrl, "https://school.mos.ru/qr/abc123")
        XCTAssertEqual(qr.expiresAt, "2026-11-30T20:00:00Z")
        XCTAssertNotNil(qr.decodedImage)
    }

    func testDecodePersonSearchItemWithBirthdayFlag() throws {
        let json = """
        {
          "id": 5001,
          "gamificationId": "gid-5001",
          "firstName": "Мария",
          "lastName": "Соколова",
          "isReceiveRewardsAllowed": true,
          "isShowRewardsAllowed": false,
          "isBirthdayToday": true
        }
        """
        let person = try JSONDecoder().decode(PersonSearchItemDTO.self, from: Data(json.utf8))
        XCTAssertEqual(person.id, 5001)
        XCTAssertEqual(person.gamificationId, "gid-5001")
        XCTAssertEqual(person.fullName, "Соколова Мария")
        XCTAssertEqual(person.isReceiveRewardsAllowed, true)
        XCTAssertEqual(person.isShowRewardsAllowed, false)
        XCTAssertEqual(person.isBirthdayToday, true)
    }

    func testDecodeRewardAndProfileRewardItemDTO() throws {
        let rewardJSON = """
        {
          "id": 77,
          "name": "Золотая звезда",
          "description": "Подарок лучшему другу",
          "points": 50,
          "imageUrl": "https://school.mos.ru/img/star.png",
          "rewardType": "GIFT",
          "balance": 10,
          "isUnlocked": true
        }
        """
        let reward = try JSONDecoder().decode(RewardItemDTO.self, from: Data(rewardJSON.utf8))
        XCTAssertEqual(reward.id, 77)
        XCTAssertEqual(reward.name, "Золотая звезда")
        XCTAssertEqual(reward.points, 50)
        XCTAssertEqual(reward.balance, 10)
        XCTAssertEqual(reward.isUnlocked, true)

        let feedJSON = """
        {
          "id": 77,
          "profileRewardId": 9901,
          "name": "Золотая звезда",
          "comment": "С днём рождения!",
          "sendingMode": "PUBLIC",
          "from": { "id": 1001, "gamificationId": "g1", "firstName": "Иван", "lastName": "Петров" },
          "to": { "id": 5001, "gamificationId": "g2", "firstName": "Мария", "lastName": "Соколова" },
          "purchasedAt": "2026-11-30T12:30:00Z"
        }
        """
        let item = try JSONDecoder().decode(ProfileRewardItemDTO.self, from: Data(feedJSON.utf8))
        XCTAssertEqual(item.profileRewardId, 9901)
        XCTAssertEqual(item.comment, "С днём рождения!")
        XCTAssertEqual(item.sendingMode, "PUBLIC")
        XCTAssertEqual(item.from?.displayName, "Иван Петров")
        XCTAssertEqual(item.to?.displayName, "Мария Соколова")
    }

    func testFetchCollegeStudentCardSuccessAndNotFound() async throws {
        let diary = await makeMockDiary(region: RegionRegistry.moscowCollege)

        SocialFeaturesMockURLProtocol.handler = { req in
            let url = try XCTUnwrap(req.url)
            XCTAssertTrue(url.path.contains("/api/profeducation/family/mobile/v1/student-card"))
            XCTAssertTrue(url.query?.contains("student_id=1001") ?? false)
            let json = """
            {
              "id": 1,
              "student_id": 1001,
              "first_name": "Иван",
              "last_name": "Петров",
              "card_number": "СПО-123"
            }
            """
            return (self.makeHTTPResponse(url: url, statusCode: 200), Data(json.utf8))
        }

        let card = try await diary.fetchCollegeStudentCard()
        XCTAssertEqual(card?.cardNumber, "СПО-123")

        SocialFeaturesMockURLProtocol.handler = { req in
            let url = try XCTUnwrap(req.url)
            return (self.makeHTTPResponse(url: url, statusCode: 404), Data("{\"message\":\"Not found\"}".utf8))
        }

        let missingCard = try await diary.fetchCollegeStudentCard()
        XCTAssertNil(missingCard)
    }

    func testFetchClassmates() async throws {
        let diary = await makeMockDiary()

        SocialFeaturesMockURLProtocol.handler = { req in
            let url = try XCTUnwrap(req.url)
            XCTAssertEqual(req.httpMethod, "POST")
            XCTAssertEqual(url.path, "/api/gamification/v1/persons/search")
            let json = """
            {
              "content": [
                {
                  "id": 201,
                  "gamificationId": "gid-201",
                  "firstName": "Анна",
                  "lastName": "Смирнова",
                  "isReceiveRewardsAllowed": true,
                  "isShowRewardsAllowed": true,
                  "isBirthdayToday": true
                }
              ]
            }
            """
            return (self.makeHTTPResponse(url: url, statusCode: 200), Data(json.utf8))
        }

        let classmates = try await diary.fetchClassmates(classUid: "555")
        XCTAssertEqual(classmates.count, 1)
        XCTAssertEqual(classmates.first?.isBirthdayToday, true)
        XCTAssertEqual(classmates.first?.fullName, "Смирнова Анна")
    }

    func testFetchGiftsShowcaseSendGiftAndFetchGiftFeed() async throws {
        let diary = await makeMockDiary()

        SocialFeaturesMockURLProtocol.handler = { req in
            let url = try XCTUnwrap(req.url)
            if url.path == "/api/gamification/v1/rewards/search" {
                let json = """
                {
                  "content": [
                    {
                      "id": 15,
                      "name": "Кубок",
                      "points": 30,
                      "balance": 5,
                      "isUnlocked": true
                    }
                  ]
                }
                """
                return (self.makeHTTPResponse(url: url, statusCode: 200), Data(json.utf8))
            }
            if url.path == "/api/gamification/v1/profiles/888/rewards/15" {
                XCTAssertEqual(req.httpMethod, "POST")
                return (self.makeHTTPResponse(url: url, statusCode: 200), Data("{}".utf8))
            }
            if url.path == "/api/gamification/v1/profiles/888/rewards" {
                XCTAssertEqual(req.httpMethod, "POST")
                let json = """
                {
                  "content": [
                    {
                      "profileRewardId": 3001,
                      "name": "Кубок",
                      "comment": "Молодец!",
                      "sendingMode": "PRIVATE",
                      "from": { "id": 888, "firstName": "Иван" },
                      "to": { "id": 201, "firstName": "Анна" },
                      "purchasedAt": "2026-11-30T15:00:00Z"
                    }
                  ]
                }
                """
                return (self.makeHTTPResponse(url: url, statusCode: 200), Data(json.utf8))
            }
            return (self.makeHTTPResponse(url: url, statusCode: 500), Data())
        }

        let showcase = try await diary.fetchGiftsShowcase()
        XCTAssertEqual(showcase.count, 1)
        XCTAssertEqual(showcase.first?.id, 15)

        try await diary.sendGift(
            senderProfileId: 888,
            rewardId: 15,
            recipientProfileId: 201,
            comment: "Молодец!",
            isAnonymous: true
        )

        let feed = try await diary.fetchGiftFeed(profileId: 888, from: "ME", to: "OTHERS")
        XCTAssertEqual(feed.count, 1)
        XCTAssertEqual(feed.first?.sendingMode, "PRIVATE")
        XCTAssertEqual(feed.first?.comment, "Молодец!")
    }
}
