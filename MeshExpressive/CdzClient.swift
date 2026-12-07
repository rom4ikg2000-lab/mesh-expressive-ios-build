import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct CdzCredentials {
    let token: String
    let personID: String
    let profileID: String
}

struct CdzHistoryPayload {
    let assignments: CdzJSON
    let attempts: [CdzHistoryAttempt]
}

actor CdzClient {
    private let session = CdzSession()

    private func json(_ data: Data) throws -> CdzJSON {
        if data.isEmpty { return [:] }
        do {
            let value = try JSONSerialization.jsonObject(with: data)
            return CdzValue.dict(value) ?? [:]
        } catch {
            throw CdzError.badResponse("Ответ ЦДЗ не является JSON.")
        }
    }

    private func check(_ data: Data, _ http: HTTPURLResponse) throws -> CdzJSON {
        guard (200...299).contains(http.statusCode) else {
            throw CdzError.server(http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }
        return try json(data)
    }

    func refresh(_ credentials: CdzCredentials) async -> Bool {
        await session.ensureSession(diaryToken: credentials.token, personID: credentials.personID, fallbackProfileID: credentials.profileID)
    }

    func material(_ id: String, credentials: CdzCredentials) async throws -> CdzJSON {
        let (data, http) = try await session.request(
            "/cms/api/v5/materials/\(id)",
            credentials: credentials
        )
        return try check(data, http)
    }

    func challengeInfo(_ challenge: String, pageURL: String, credentials: CdzCredentials) async throws -> CdzJSON {
        let (data, http) = try await session.request(
            "/webtests/exam/rest/secure/challenge/\(challenge)/info",
            pageURL: pageURL,
            credentials: credentials
        )
        if http.statusCode == 404 { return [:] }
        return try check(data, http)
    }

    func startAttempt(_ challenge: String, pageURL: String, credentials: CdzCredentials) async throws -> CdzJSON {
        let actor: CdzJSON = [
            "objectType": "Agent",
            "account": ["name": "77:\(credentials.personID)"]
        ]
        let actorData = try JSONSerialization.data(withJSONObject: actor)
        let actorString = String(data: actorData, encoding: .utf8) ?? "{}"
        let activity = CdzParser.queryValue(pageURL, "activityId").isEmpty
            ? "https://uchebnik.mos.ru/exam/challenge/\(challenge)"
            : CdzParser.queryValue(pageURL, "activityId")
        let body: CdzJSON = [
            "actorParam": actorString,
            "registrationParam": CdzParser.queryValue(pageURL, "registration"),
            "activityIdParam": activity,
            "resultOverviewUrl": "https://uchebnik.mos.ru/exam/challenge/\(challenge)/attempt/{attemptId}",
            "resultManagementUrl": "https://uchebnik.mos.ru/exam/challenge/\(challenge)/context/{assignmentContextId}/attempt/{attemptId}",
            "context": CdzParser.queryValue(pageURL, "context"),
            "contextCorrupted": false
        ]
        let payload = try JSONSerialization.data(withJSONObject: body)
        let (data, http) = try await session.request(
            "/webtests/exam/rest/secure/challenge/\(challenge)/start-attempt",
            method: "POST",
            pageURL: pageURL,
            body: payload,
            credentials: credentials
        )
        return try check(data, http)
    }

    func answer(taskID: Int64, attemptID: Int64, answer: CdzJSON, pageURL: String, credentials: CdzCredentials) async throws {
        let request: CdzJSON = [
            "challenge_task_id": taskID,
            "challenge_attempt_id": attemptID,
            "answer": answer
        ]
        let payload = try JSONSerialization.data(withJSONObject: request)
        let (data, http) = try await session.multipart(
            "/webtests/exam/rest/secure/challenge/task/answer",
            fieldName: "request",
            fileName: "blob",
            payload: payload,
            pageURL: pageURL,
            credentials: credentials
        )
        _ = try check(data, http)
    }

    func complete(_ challenge: String, pageURL: String, credentials: CdzCredentials) async throws {
        let payload = try JSONSerialization.data(withJSONObject: ["challenge_id": Int(challenge) ?? 0])
        let (data, http) = try await session.request(
            "/webtests/exam/rest/secure/challenge/\(challenge)/complete_attempt",
            method: "POST",
            pageURL: pageURL,
            body: payload,
            credentials: credentials
        )
        _ = try check(data, http)
    }

    func result(_ challenge: String, attempt: Int64, pageURL: String, credentials: CdzCredentials) async throws -> CdzJSON {
        let (data, http) = try await session.request(
            "/webtests/exam/rest/secure/challenge/\(challenge)/attempt/\(attempt)/result",
            pageURL: pageURL,
            credentials: credentials
        )
        return try check(data, http)
    }

    func history(_ challenge: String, pageURL: String, credentials: CdzCredentials) async throws -> CdzHistoryPayload {
        let (mineData, mineHTTP) = try await session.request(
            "/webtests/exam/rest/secure/challenge/\(challenge)/assignments/my",
            pageURL: pageURL,
            credentials: credentials
        )
        let mine = try check(mineData, mineHTTP)
        let contextID = mine.cdzDict("assignment")?.cdzInt64("assignment_context_id") ?? 0
        var attempts: [CdzHistoryAttempt] = []
        if contextID > 0 {
            let (data, http) = try await session.request(
                "/webtests/exam/rest/secure/challenge/assignment/context/\(contextID)/result",
                pageURL: pageURL,
                credentials: credentials
            )
            if (200...299).contains(http.statusCode), let history = try? json(data) {
                for group in history.cdzDicts("user_results") {
                    for attempt in group.cdzDicts("attempts") {
                        let id = attempt.cdzInt64("attempt_id")
                        guard id > 0 else { continue }
                        attempts.append(CdzHistoryAttempt(
                            id: id,
                            number: attempt.cdzInt("attempt_num"),
                            score: attempt.cdzDouble("got_score"),
                            maxScore: attempt.cdzDouble("max_score"),
                            startedAt: attempt.cdzString("started_at"),
                            completed: !attempt.cdzString("completed_at").isEmpty
                        ))
                    }
                }
            }
        }
        attempts.sort { $0.id > $1.id }
        return CdzHistoryPayload(assignments: mine, attempts: attempts)
    }
}

private extension CdzSession {
    func request(
        _ path: String,
        method: String = "GET",
        query: [URLQueryItem] = [],
        pageURL: String = "",
        body: Data? = nil,
        contentType: String = "application/json",
        credentials: CdzCredentials
    ) async throws -> (Data, HTTPURLResponse) {
        try await request(
            path,
            method: method,
            query: query,
            pageURL: pageURL,
            body: body,
            contentType: contentType,
            diaryToken: credentials.token,
            personID: credentials.personID,
            fallbackProfileID: credentials.profileID
        )
    }

    func multipart(
        _ path: String,
        fieldName: String,
        fileName: String,
        payload: Data,
        pageURL: String,
        credentials: CdzCredentials
    ) async throws -> (Data, HTTPURLResponse) {
        try await multipart(
            path,
            fieldName: fieldName,
            fileName: fileName,
            payload: payload,
            pageURL: pageURL,
            diaryToken: credentials.token,
            personID: credentials.personID,
            fallbackProfileID: credentials.profileID
        )
    }
}
