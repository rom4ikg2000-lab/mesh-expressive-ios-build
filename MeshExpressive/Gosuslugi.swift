import Foundation
import AuthenticationServices
import CryptoKit
import UIKit

struct EpguStudentInfoDTO: Decodable {
    let student_id: String?
    let kid_id: String?
    let student_oid: String?
    let first_name: String?
    let last_name: String?
    let middle_name: String?
    let permission_mark: Bool?
    let student_region: String?
    let student_region_active: Bool?
    let mdm_id: String?
    let mdm_universal_id: String?
    let student_college_region: String?
    let student_college_region_active: Bool?
}

struct EpguDatamartRequest: Encodable {
    let obj_type: String
    let student_id: String
    let interval_id: String?
    let hash: String?

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(obj_type, forKey: .obj_type)
        try c.encode(student_id, forKey: .student_id)
        if let interval_id, !interval_id.isEmpty {
            try c.encode(interval_id, forKey: .interval_id)
        }
        try c.encode(hash, forKey: .hash)
    }

    private enum CodingKeys: String, CodingKey {
        case obj_type, student_id, interval_id, hash
    }
}

struct EpguDatamartResponse: Decodable {
    let obj_type: String?
    let student_id: String?
    let interval_id: String?
    let hash: String?
    let data_status: String?
    let data: [[String: AnyCodableValue]]?
}

enum AnyCodableValue: Decodable {
    case string(String)
    case int(Int64)
    case double(Double)
    case bool(Bool)
    case array([AnyCodableValue])
    case object([String: AnyCodableValue])
    case null

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null; return }
        if let b = try? c.decode(Bool.self) { self = .bool(b); return }
        if let i = try? c.decode(Int64.self) { self = .int(i); return }
        if let d = try? c.decode(Double.self) { self = .double(d); return }
        if let s = try? c.decode(String.self) { self = .string(s); return }
        if let a = try? c.decode([AnyCodableValue].self) { self = .array(a); return }
        if let o = try? c.decode([String: AnyCodableValue].self) { self = .object(o); return }
        self = .null
    }

    var stringValue: String? {
        switch self {
        case .string(let s): return s
        case .int(let i): return String(i)
        case .double(let d): return String(d)
        case .bool(let b): return b ? "true" : "false"
        default: return nil
        }
    }

    var int64Value: Int64? {
        switch self {
        case .int(let i): return i
        case .double(let d): return Int64(d)
        case .string(let s): return Int64(s)
        default: return nil
        }
    }

    var doubleValue: Double? {
        switch self {
        case .double(let d): return d
        case .int(let i): return Double(i)
        case .string(let s): return Double(s.replacingOccurrences(of: ",", with: "."))
        default: return nil
        }
    }

    var boolValue: Bool? {
        switch self {
        case .bool(let b): return b
        case .int(let i): return i != 0
        case .string(let s): return s == "true" || s == "1"
        default: return nil
        }
    }

    var arrayValue: [[String: AnyCodableValue]]? {
        guard case .array(let arr) = self else { return nil }
        return arr.compactMap { if case .object(let o) = $0 { return o }; return nil }
    }
}

enum GosuslugiIntervalHelper {
    static func intervalID(for date: Date, timeZone: TimeZone = .autoupdatingCurrent) -> String {
        var calendar = Calendar(identifier: .iso8601)
        calendar.locale = Locale(identifier: "ru_RU")
        calendar.timeZone = timeZone
        calendar.firstWeekday = 2
        let week = calendar.component(.weekOfYear, from: date)
        let yearForWeek = calendar.component(.yearForWeekOfYear, from: date)
        return String(format: "%02d%04d", week, yearForWeek)
    }

    static func intervalIDs(from start: Date, to end: Date, timeZone: TimeZone = .autoupdatingCurrent) -> [String] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        var cursor = calendar.startOfDay(for: start)
        let limit = calendar.startOfDay(for: end)
        var result: [String] = []
        var seen = Set<String>()
        while cursor <= limit {
            let id = intervalID(for: cursor, timeZone: timeZone)
            if seen.insert(id).inserted { result.append(id) }
            guard let next = calendar.date(byAdding: .day, value: 7, to: cursor) else { break }
            cursor = next
        }
        let endID = intervalID(for: limit, timeZone: timeZone)
        if seen.insert(endID).inserted { result.append(endID) }
        return result
    }
}

@MainActor final class GosuslugiAuth: NSObject, ASWebAuthenticationPresentationContextProviding {
    static let clientID = "PGU"
    static let redirectURI = "gosuslugi-school://delegatedauth"
    static let tokenRedirectURI = "https://www.gosuslugi.ru/tut-nichego-net"
    static let scope = "http://esia.gosuslugi.ru/usr_inf?mode=w http://esia.gosuslugi.ru/usr_sec?mode=w"
    static let userAgent = "mp_gosuslugi_android_school/5.3.0.486"
    static let signEndpoint = "https://www.gosuslugi.ru/auth-provider/mobile/sign"
    static let authorizeEndpoint = "https://esia.gosuslugi.ru/aas/oauth2/fc"
    static let tokenEndpoint = "https://esia.gosuslugi.ru/aas/oauth2/te"
    static let saveTokenEndpoint = "https://www.gosuslugi.ru/auth-provider/mobile/saveToken"
    static let createSessionEndpoint = "https://www.gosuslugi.ru/auth-provider/mobile/v2/createSession"

    private var webSession: ASWebAuthenticationSession?

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first { $0.isKeyWindow } ?? ASPresentationAnchor()
    }

    private func deviceID() -> String {
        if let stored = SecureStore.load("epgu_device_id"), !stored.isEmpty { return stored }
        let created = UUID().uuidString
        try? SecureStore.save(created, key: "epgu_device_id")
        return created
    }

    private func buildEntToken(deviceID: String) -> String {
        let payload: [String: String] = [
            "persistent": deviceID,
            "rnd_id": UUID().uuidString,
            "app_name": "MP_SCHOOL",
            "phone_model": UIDevice.current.model,
            "os_type": "iOS",
            "os_version": UIDevice.current.systemVersion
        ]
        let data = (try? JSONSerialization.data(withJSONObject: payload)) ?? Data("{}".utf8)
        return data.base64EncodedString()
    }

    private func pkceVerifier() -> String {
        let chars = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return String((0..<43).map { _ in chars.randomElement()! })
    }

    private func postJSON(_ urlString: String, body: [String: Any]) async throws -> ([String: Any], HTTPURLResponse) {
        guard let url = URL(string: urlString) else { throw AuthError.invalidResponse }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw AuthError.invalidResponse }
        guard (200...299).contains(http.statusCode) else { throw AuthError.server(http.statusCode) }
        let obj = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        return (obj, http)
    }

    private func postForm(_ urlString: String, params: [String: String]) async throws -> [String: Any] {
        guard let url = URL(string: urlString) else { throw AuthError.invalidResponse }
        var components = URLComponents()
        components.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.httpBody = Data((components.percentEncodedQuery ?? "").utf8)
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw AuthError.invalidResponse }
        guard (200...299).contains(http.statusCode) else { throw AuthError.server(http.statusCode) }
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw AuthError.invalidResponse }
        return obj
    }

    func login() async throws -> String {
        let devID = deviceID()
        let entToken = buildEntToken(deviceID: devID)
        if let pingURL = URL(string: "https://esia.gosuslugi.ru/esia-rs/api/public/v1/trm/ping?deviceId=\(entToken.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")") {
            var pingReq = URLRequest(url: pingURL)
            pingReq.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
            _ = try? await URLSession.shared.data(for: pingReq)
        }

        let (sign, _) = try await postJSON(Self.signEndpoint, body: ["scope": Self.scope, "client_id": Self.clientID])
        guard let secret = sign["secret"] as? String,
              let time = sign["time"] as? String else { throw AuthError.invalidResponse }
        let state = (sign["stateMarker"] as? String) ?? UUID().uuidString
        let verifier = pkceVerifier()
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")

        guard var authComponents = URLComponents(string: Self.authorizeEndpoint) else { throw AuthError.invalidResponse }
        authComponents.queryItems = [
            URLQueryItem(name: "client_id", value: Self.clientID),
            URLQueryItem(name: "client_secret", value: secret),
            URLQueryItem(name: "redirect_uri", value: Self.redirectURI),
            URLQueryItem(name: "scope", value: Self.scope),
            URLQueryItem(name: "response_type", value: "fat_code"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "timestamp", value: time),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "instanceId", value: entToken)
        ]
        guard let authURL = authComponents.url else { throw AuthError.invalidResponse }

        let callback: URL = try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(url: authURL, callbackURLScheme: "gosuslugi-school") { cb, err in
                if let err { continuation.resume(throwing: err) }
                else if let cb { continuation.resume(returning: cb) }
                else { continuation.resume(throwing: AuthError.invalidResponse) }
            }
            session.presentationContextProvider = self
            self.webSession = session
            if !session.start() { continuation.resume(throwing: AuthError.invalidResponse) }
        }

        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if let returnedState = items.first(where: { $0.name == "state" })?.value, returnedState != state {
            throw AuthError.invalidState
        }
        guard let fatCode = items.first(where: { $0.name == "fat_code" || $0.name == "code" })?.value, !fatCode.isEmpty else {
            throw AuthError.missingCode
        }

        let tokenObj = try await postForm(Self.tokenEndpoint, params: [
            "client_id": Self.clientID,
            "client_secret": secret,
            "scope": Self.scope,
            "state": state,
            "timestamp": time,
            "instanceId": entToken,
            "redirect_uri": Self.tokenRedirectURI,
            "fat_code": fatCode,
            "grant_type": "fat_code",
            "token_type": "Bearer",
            "terminal_name": UIDevice.current.model,
            "terminal_type": "iOS",
            "code_verifier": verifier
        ])
        guard let accessToken = tokenObj["access_token"] as? String, !accessToken.isEmpty else { throw AuthError.missingToken }
        let refreshToken = tokenObj["refresh_token"] as? String ?? ""
        let expiresIn = (tokenObj["expires_in"] as? Int) ?? 3600
        let oid = (tokenObj["oid"] as? String) ?? Self.extractOID(from: accessToken) ?? ""

        let (saved, _) = try await postJSON(Self.saveTokenEndpoint, body: [
            "id": devID,
            "userId": oid,
            "name": UIDevice.current.model,
            "expires": expiresIn,
            "accessToken": accessToken,
            "type": "iOS",
            "refreshToken": refreshToken,
            "entToken": entToken
        ])
        let sessionID = (saved["sessionId"] as? String) ?? ""
        let finalAccess = (saved["accessToken"] as? String) ?? accessToken

        try SecureStore.save(finalAccess, key: "mesh_token")
        try SecureStore.save(finalAccess, key: "epgu_access_token")
        if !refreshToken.isEmpty { try SecureStore.save(refreshToken, key: "epgu_refresh_token") }
        if !sessionID.isEmpty { try SecureStore.save(sessionID, key: "epgu_session_id") }
        if !oid.isEmpty { try SecureStore.save(oid, key: "epgu_user_id") }
        try SecureStore.save(secret, key: "epgu_client_secret")
        try SecureStore.save(time, key: "epgu_time_marker")
        return finalAccess
    }

    func refreshSession() async throws -> String {
        let devID = deviceID()
        let entToken = buildEntToken(deviceID: devID)
        let oid = SecureStore.load("epgu_user_id") ?? ""
        let currentAccess = SecureStore.load("epgu_access_token") ?? SecureStore.load("mesh_token") ?? ""
        guard !currentAccess.isEmpty else { throw AuthError.missingToken }

        if let (created, _) = try? await postJSON(Self.createSessionEndpoint, body: [
            "userId": oid,
            "accessToken": currentAccess,
            "entToken": entToken,
            "id": devID,
            "name": UIDevice.current.model,
            "type": "iOS"
        ]), let newAccess = created["accessToken"] as? String, !newAccess.isEmpty {
            try SecureStore.save(newAccess, key: "mesh_token")
            try SecureStore.save(newAccess, key: "epgu_access_token")
            if let sid = created["sessionId"] as? String, !sid.isEmpty {
                try SecureStore.save(sid, key: "epgu_session_id")
            }
            return newAccess
        }

        guard let refreshToken = SecureStore.load("epgu_refresh_token"),
              let secret = SecureStore.load("epgu_client_secret"),
              let time = SecureStore.load("epgu_time_marker") else {
            throw AuthError.missingToken
        }
        let tokenObj = try await postForm(Self.tokenEndpoint, params: [
            "grant_type": "refresh_token",
            "refresh_token": refreshToken,
            "client_id": Self.clientID,
            "client_secret": secret,
            "scope": Self.scope,
            "state": UUID().uuidString,
            "timestamp": time,
            "instanceId": entToken,
            "redirect_uri": Self.tokenRedirectURI,
            "token_type": "Bearer"
        ])
        guard let newAccess = tokenObj["access_token"] as? String, !newAccess.isEmpty else { throw AuthError.missingToken }
        let newRefresh = (tokenObj["refresh_token"] as? String) ?? refreshToken
        let (saved, _) = try await postJSON(Self.saveTokenEndpoint, body: [
            "id": devID,
            "userId": oid,
            "name": UIDevice.current.model,
            "expires": (tokenObj["expires_in"] as? Int) ?? 3600,
            "accessToken": newAccess,
            "type": "iOS",
            "refreshToken": newRefresh,
            "entToken": entToken
        ])
        let finalAccess = (saved["accessToken"] as? String) ?? newAccess
        try SecureStore.save(finalAccess, key: "mesh_token")
        try SecureStore.save(finalAccess, key: "epgu_access_token")
        try SecureStore.save(newRefresh, key: "epgu_refresh_token")
        if let sid = saved["sessionId"] as? String, !sid.isEmpty {
            try SecureStore.save(sid, key: "epgu_session_id")
        }
        return finalAccess
    }

    private static func extractOID(from jwt: String) -> String? {
        let parts = jwt.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var b64 = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b64.count % 4 != 0 { b64 += "=" }
        guard let data = Data(base64Encoded: b64),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if let sbj = obj["urn:esia:sbj_id"] { return "\(sbj)" }
        if let sub = obj["sub"] { return "\(sub)" }
        return nil
    }
}

enum GosuslugiMapper {
    static func mapStudents(_ dtos: [EpguStudentInfoDTO]) -> [Student] {
        dtos.enumerated().map { idx, dto in
            let id = Int64(dto.student_id ?? "") ?? Int64(dto.kid_id ?? "") ?? Int64(idx + 1)
            return Student(
                id: id,
                first_name: dto.first_name,
                last_name: dto.last_name,
                class_name: nil,
                contingent_guid: dto.student_oid ?? dto.student_id,
                class_unit_id: nil,
                class_level_id: nil
            )
        }
    }

    static func extractItems(from responses: [EpguDatamartResponse], objType: String) -> [[String: AnyCodableValue]] {
        var result: [[String: AnyCodableValue]] = []
        for resp in responses where resp.obj_type == objType && resp.data_status != "error" {
            for row in resp.data ?? [] {
                if row["obj_action"]?.stringValue == "delete" { continue }
                result.append(row)
            }
        }
        return result
    }

    static func mapLessons(from responses: [EpguDatamartResponse]) -> [Lesson] {
        let rows = extractItems(from: responses, objType: "student_lessons")
        return rows.compactMap { row -> Lesson? in
            if row["active"]?.boolValue == false { return nil }
            let start = row["start_datetime"]?.stringValue ?? ""
            let finish = row["end_datetime"]?.stringValue ?? ""
            let id = row["lesson_id"]?.stringValue ?? row["object_id"]?.stringValue ?? UUID().uuidString
            let subject = row["subject_name"]?.stringValue ?? row["discipline_name"]?.stringValue
            let beginTime = start.count >= 16 ? String(start.dropFirst(11).prefix(5)) : nil
            let endTime = finish.count >= 16 ? String(finish.dropFirst(11).prefix(5)) : nil
            let dayKey = start.count >= 10 ? String(start.prefix(10)) : nil
            let room = row["cabinet"]?.stringValue ?? row["room_number"]?.stringValue
            let teacher = row["teacher_fio"]?.stringValue
            var lesson = Lesson(event: CalendarEvent(
                id: Int64(id),
                source: "epgu",
                start_at: start,
                finish_at: finish,
                subject_name: subject,
                title: subject,
                room_number: room,
                room_name: room,
                lesson_theme: row["topic"]?.stringValue,
                cancelled: false,
                teacher: teacher.map { LessonTeacher(first_name: $0, last_name: nil, middle_name: nil) },
                author: nil,
                homework: nil,
                marks: nil
            ))
            lesson.dayKey = dayKey
            return lesson
        }.sorted { ($0.dayKey ?? "", $0.begin_time ?? "") < ($1.dayKey ?? "", $1.begin_time ?? "") }
    }

    static func mapHomeworks(from responses: [EpguDatamartResponse]) -> [Homework] {
        let rows = extractItems(from: responses, objType: "student_homeworks_materials")
        return rows.map { row in
            let id = row["homeworks_id"]?.int64Value ?? row["object_id"]?.int64Value ?? 0
            let due = row["plan_ready_date"]?.stringValue ?? row["create_datetime"]?.stringValue
            return Homework(
                homework_entry_student_id: id,
                materials_amount: nil,
                lesson_date_time: due,
                subject_name: row["subject_name"]?.stringValue,
                description: row["text"]?.stringValue ?? row["description"]?.stringValue,
                date: due,
                is_done: row["is_done"]?.boolValue ?? false,
                attachments: nil
            )
        }
    }

    static func mapMarks(from responses: [EpguDatamartResponse]) -> [Mark] {
        let rows = extractItems(from: responses, objType: "student_marks")
        return rows.enumerated().map { idx, row in
            let id = row["marks_id"]?.int64Value ?? row["object_id"]?.int64Value ?? Int64(idx + 1)
            let value = row["mark_value1"]?.stringValue ?? row["mark_value_1"]?.stringValue ?? row["students_test"]?.stringValue
            return Mark(
                id: id,
                value: value,
                subject_name: row["subject_name"]?.stringValue,
                date: row["mark_date"]?.stringValue ?? row["date"]?.stringValue ?? row["start_datetime"]?.stringValue,
                control_form_name: row["work_kind"]?.stringValue ?? row["work_name"]?.stringValue,
                weight: row["weight"]?.doubleValue ?? 1.0,
                subject_id: row["subject_id"]?.int64Value
            )
        }
    }

    /// ЕСИА часто кладёт поля не в саму строку, а во вложенный массив student[].
    private static func epguRow(_ row: [String: AnyCodableValue]) -> [String: AnyCodableValue] {
        if let nested = row["student"]?.arrayValue?.first {
            return row.merging(nested) { _, nestedValue in nestedValue }
        }
        return row
    }

    static func mapSubjects(from responses: [EpguDatamartResponse], marks: [Mark]) -> [SubjectAverage] {
        let stats = extractItems(from: responses, objType: "student_statsubject").map(epguRow)
        let pmarks = extractItems(from: responses, objType: "student_pmarks").map(epguRow)
        let ymarks = extractItems(from: responses, objType: "student_ymarks").map(epguRow)
        var names = Set<String>()
        marks.compactMap(\.subject_name).forEach { names.insert($0) }
        stats.compactMap { $0["subject_name"]?.stringValue }.forEach { names.insert($0) }
        pmarks.compactMap { $0["subject_name"]?.stringValue }.forEach { names.insert($0) }

        return names.sorted().enumerated().map { idx, name in
            let subjMarks = marks.filter { $0.subject_name == name }
            let statRow = stats.first { $0["subject_name"]?.stringValue == name }
            let yRow = ymarks.first { $0["subject_name"]?.stringValue == name }
            let avg = statRow?["fivepoint_total"]?.stringValue ?? statRow?["total"]?.stringValue
            let fixed = yRow?["final_fact"]?.stringValue ?? yRow?["fact"]?.stringValue
            let pRows = pmarks.filter { $0["subject_name"]?.stringValue == name }
            let periods = pRows.map { p in
                SubjectPeriodDTO(
                    title: p["period_name"]?.stringValue ?? "Период",
                    value: p["avg"]?.stringValue,
                    fixed_value: p["fact"]?.stringValue,
                    count: nil,
                    start: p["begin_date"]?.stringValue,
                    end: p["end_date"]?.stringValue,
                    start_iso: p["begin_date"]?.stringValue,
                    end_iso: p["end_date"]?.stringValue,
                    marks: nil
                )
            }
            return SubjectAverage(
                subject_id: Int64(idx + 1),
                subject_name: name,
                average: avg,
                count: subjMarks.count,
                fixed_value: fixed,
                period: nil,
                marks: subjMarks,
                periods: periods.isEmpty ? nil : periods,
                start: nil,
                end: nil
            )
        }
    }

    static func mapAttendance(from responses: [EpguDatamartResponse]) -> [AttendanceDay] {
        let rows = extractItems(from: responses, objType: "student_lessons")
        var byDay: [String: [String]] = [:]
        for row in rows where row["active"]?.boolValue != false {
            guard let skip = row["skipping_id"]?.stringValue, !skip.isEmpty else { continue }
            let rawDate = row["skip_date"]?.stringValue ?? row["start_datetime"]?.stringValue ?? ""
            let day = String(rawDate.prefix(10))
            guard !day.isEmpty else { continue }
            let typeText: String
            switch row["type_value"]?.int64Value {
            case 1: typeText = "Болезнь"
            case 2: typeText = "Уважительная причина"
            case 3: typeText = "Неуважительная причина"
            case 4: typeText = "Опоздание"
            default: typeText = "Пропуск"
            }
            let subj = row["subject_name"]?.stringValue ?? "Урок"
            byDay[day, default: []].append("\(subj): \(typeText)")
        }
        return byDay.keys.sorted(by: >).map { day in
            let items = byDay[day] ?? []
            return AttendanceDay(date: day, summary: "Пропусков: \(items.count)", description: items.joined(separator: "; "))
        }
    }

    static func mapVacations(from responses: [EpguDatamartResponse]) -> [VacationPeriodInfo] {
        let classes = extractItems(from: responses, objType: "student_classes")
        var items: [PeriodScheduleItemDTO] = []
        for cls in classes {
            for p in cls["periods"]?.arrayValue ?? [] {
                if p["period_is_study"]?.boolValue == false,
                   let begin = p["begin_date"]?.stringValue,
                   let end = p["end_date"]?.stringValue {
                    let name = p["period_name"]?.stringValue ?? "Каникулы"
                    items.append(PeriodScheduleItemDTO(date: begin, type: "vacation", title: name))
                    items.append(PeriodScheduleItemDTO(date: end, type: "vacation", title: name))
                }
            }
        }
        return VacationSchedule.calculate(from: items)
    }
}

extension Diary {
    func gosuslugiRequest(_ path: String, method: String = "GET", body: Data? = nil) async throws -> (Data, HTTPURLResponse) {
        guard let token else { throw AuthError.missingToken }
        let session = currentSessionGeneration
        let url = URL(string: "https://www.gosuslugi.ru/" + path.trimmingCharacters(in: CharacterSet(charactersIn: "/")))!
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.httpBody = body
        req.setValue(GosuslugiAuth.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if body != nil { req.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        let uid = SecureStore.load("epgu_user_id") ?? ""
        let sid = SecureStore.load("epgu_session_id") ?? ""
        req.setValue("u=\(uid); sp_session=\(sid); acc_t=\(token)", forHTTPHeaderField: "Cookie")
        var (data, response) = try await readSession.data(for: req)
        if (response as? HTTPURLResponse)?.statusCode == 401 {
            let newToken = try await gosuslugiAuth.refreshSession()
            guard session == currentSessionGeneration else { throw CancellationError() }
            self.token = newToken
            req.setValue("Bearer " + newToken, forHTTPHeaderField: "Authorization")
            let newSid = SecureStore.load("epgu_session_id") ?? sid
            req.setValue("u=\(uid); sp_session=\(newSid); acc_t=\(newToken)", forHTTPHeaderField: "Cookie")
            (data, response) = try await readSession.data(for: req)
            guard session == currentSessionGeneration else { throw CancellationError() }
        }
        guard let http = response as? HTTPURLResponse else { throw AuthError.invalidResponse }
        guard (200...299).contains(http.statusCode) else { throw AuthError.server(http.statusCode) }
        return (data, http)
    }

    func fetchGosuslugiStudents() async throws -> [Student] {
        let (data, _) = try await gosuslugiRequest("api/myschool/v2/auth/student?role=STUDENT")
        var dtos = (try? JSONDecoder().decode([EpguStudentInfoDTO].self, from: data)) ?? []
        if dtos.isEmpty {
            let (parentData, _) = try await gosuslugiRequest("api/myschool/v2/auth/student?role=PARENT")
            dtos = (try? JSONDecoder().decode([EpguStudentInfoDTO].self, from: parentData)) ?? []
        }
        // Раньше приложение само отправляло prn_mark=true, меняя согласие
        // на обработку оценок без вопроса пользователю. Этого делать нельзя:
        // согласие меняется только на сайте Госуслуг.
        return GosuslugiMapper.mapStudents(dtos)
    }

    func fetchGosuslugiDatamart(requests: [EpguDatamartRequest]) async throws -> [EpguDatamartResponse] {
        let body = try JSONEncoder().encode(requests)
        var attempts = 0
        while attempts < 10 {
            attempts += 1
            let (data, http) = try await gosuslugiRequest("api/myschool/v1/datamart", method: "POST", body: body)
            if http.statusCode == 202 {
                if attempts == 10 {
                    throw AuthError.serverDetail(202, "Данные Госуслуг ещё готовятся. Попробуйте обновить позже.")
                }
                try await Task.sleep(nanoseconds: 2_000_000_000)
                continue
            }
            return try JSONDecoder().decode([EpguDatamartResponse].self, from: data)
        }
        throw AuthError.serverDetail(202, "Данные Госуслуг ещё готовятся.")
    }
}
