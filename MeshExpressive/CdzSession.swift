import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Cookie-based session for uchebnik.mos.ru (ЦДЗ).
// Mirrors CdzSessionBootstrap.kt / CdzSolveClient.kt / CdzCookieJar.kt.
// MESH token is seeded as aupd_token; SSO bootstrap upgrades the jar to
// Session-Id-External + accessTokenEom when the school requires it.

enum CdzError: LocalizedError {
    case noChallenge
    case noSession
    case badResponse(String)
    case server(Int, String)
    case emptyAttempt

    var errorDescription: String? {
        switch self {
        case .noChallenge: return "В ссылке запуска нет задания ЦДЗ."
        case .noSession: return "Не удалось открыть сессию ЦДЗ. Войдите в дневник заново."
        case .badResponse(let detail): return detail.isEmpty ? "Некорректный ответ ЦДЗ." : detail
        case .server(let code, let body):
            let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "Сервер ЦДЗ ответил HTTP \(code)." : "HTTP \(code): \(trimmed.prefix(240))"
        case .emptyAttempt: return "В попытке нет заданий."
        }
    }
}

final class CdzNoRedirectDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

struct CdzJWTClaims {
    let userID: String
    let subject: String
    let obrID: String
    let profiles: [CdzJSON]
    let raw: CdzJSON

    static func parse(_ token: String) -> CdzJWTClaims? {
        let parts = token.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var payload = String(parts[1])
        payload = payload.replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while payload.count % 4 != 0 { payload += "=" }
        guard let data = Data(base64Encoded: payload),
              let json = try? JSONSerialization.jsonObject(with: data) as? CdzJSON else { return nil }
        let profiles = (json["prf"] as? [Any])?.compactMap { CdzValue.dict($0) } ?? []
        return CdzJWTClaims(
            userID: CdzValue.string(json["usr"]),
            subject: CdzValue.string(json["sub"]),
            obrID: CdzValue.string(json["obr_id"]),
            profiles: profiles,
            raw: json
        )
    }

    var preferredProfile: CdzJSON? {
        profiles.first(where: { CdzValue.string($0["type"]) == "student" }) ?? profiles.first
    }
}

actor CdzSession {
    static let baseURL = "https://uchebnik.mos.ru"
    static let userAgent = "Mozilla/5.0 (X11; Linux x86_64; rv:160.0) Gecko/20100101 Firefox/160.0"

    private let session: URLSession
    private let redirectDelegate: CdzNoRedirectDelegate
    private var jar: [String: String] = [:]
    private var token: String?
    private var profileID = ""
    private var profileJSON = ""
    private var userID = ""
    private var personID = ""
    private var loadedPerson = ""
    private var bootstrapInFlight = false

    init() {
        let delegate = CdzNoRedirectDelegate()
        redirectDelegate = delegate
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = true
        config.httpCookieStorage = HTTPCookieStorage.shared
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 60
        config.httpAdditionalHeaders = ["User-Agent": Self.userAgent]
        self.session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
    }

    // MARK: public

    func configure(diaryToken: String, personID: String, fallbackProfileID: String) async {
        if !personID.isEmpty, personID != loadedPerson {
            loadedPerson = personID
            self.personID = personID
            loadJar()
        }
        if jar["aupd_token"]?.isEmpty != false, !diaryToken.isEmpty {
            jar["aupd_token"] = diaryToken
        }
        if jar["student_person_id"]?.isEmpty != false, !personID.isEmpty {
            jar["student_person_id"] = personID
        }
        if self.profileID.isEmpty {
            self.profileID = fallbackProfileID
            self.profileJSON = "{\"id\":\"\(fallbackProfileID)\",\"type\":\"student\"}"
        }
        persistJar()
    }

    func ensureSession(diaryToken: String, personID: String, fallbackProfileID: String) async -> Bool {
        await configure(diaryToken: diaryToken, personID: personID, fallbackProfileID: fallbackProfileID)
        if token?.isEmpty == false { return true }
        if bootstrapInFlight { return token?.isEmpty == false }
        bootstrapInFlight = true
        defer { bootstrapInFlight = false }

        // Fast path: existing session cookies can be refreshed without SSO.
        var refreshed = false
        if hasSessionCookies() {
            refreshed = await refresh()
        }
        if !refreshed {
            jar.removeValue(forKey: "Session-Id-External")
            jar.removeValue(forKey: "Session-Eom-Profile")
            persistJar()
            _ = await bootstrap()
            refreshed = await refresh()
        }
        if token == nil {
            let fallback = jar["aupd_token"] ?? diaryToken
            if !fallback.isEmpty {
                adoptToken(fallback, profileIDOverride: nil)
            }
        }
        if token == nil, !fallbackProfileID.isEmpty, !diaryToken.isEmpty {
            adoptToken(diaryToken, profileIDOverride: fallbackProfileID)
        }
        return token?.isEmpty == false
    }

    func forceRefresh(diaryToken: String, personID: String, fallbackProfileID: String) async -> Bool {
        token = nil
        jar.removeValue(forKey: "accessTokenEom")
        let ok = await ensureSession(diaryToken: diaryToken, personID: personID, fallbackProfileID: fallbackProfileID)
        return ok
    }

    func headerSnapshot(pageURL: String) -> [String: String] {
        var headers: [String: String] = [
            "User-Agent": Self.userAgent,
            "Accept": "application/json;charset=UTF-8",
            "Accept-Language": "ru-RU,ru;q=0.9",
            "X-Mes-Subsystem": "testw",
            "Origin": Self.baseURL,
            "Referer": pageURL.isEmpty ? Self.baseURL + "/exam/" : pageURL,
            "Cookie": cookieHeader()
        ]
        if let token, !token.isEmpty {
            headers["Authorization"] = "Bearer \(token)"
        }
        if !userID.isEmpty { headers["User-Id"] = userID }
        if !profileID.isEmpty { headers["Profile-Id"] = profileID }
        if !profileJSON.isEmpty { headers["Profile"] = profileJSON }
        return headers
    }

    func request(
        _ path: String,
        method: String = "GET",
        query: [URLQueryItem] = [],
        pageURL: String = "",
        body: Data? = nil,
        contentType: String = "application/json",
        diaryToken: String,
        personID: String,
        fallbackProfileID: String
    ) async throws -> (Data, HTTPURLResponse) {
        guard await ensureSession(diaryToken: diaryToken, personID: personID, fallbackProfileID: fallbackProfileID) else {
            throw CdzError.noSession
        }
        let first = try await perform(path, method: method, query: query, pageURL: pageURL, body: body, contentType: contentType)
        if [401, 403, 500].contains(first.1.statusCode) {
            _ = await forceRefresh(diaryToken: diaryToken, personID: personID, fallbackProfileID: fallbackProfileID)
            return try await perform(path, method: method, query: query, pageURL: pageURL, body: body, contentType: contentType)
        }
        return first
    }

    func multipart(
        _ path: String,
        fieldName: String,
        fileName: String,
        payload: Data,
        pageURL: String,
        diaryToken: String,
        personID: String,
        fallbackProfileID: String
    ) async throws -> (Data, HTTPURLResponse) {
        guard await ensureSession(diaryToken: diaryToken, personID: personID, fallbackProfileID: fallbackProfileID) else {
            throw CdzError.noSession
        }
        let boundary = "----CdzBoundary\(UUID().uuidString)"
        var body = Data()
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"\(fieldName)\"; filename=\"\(fileName)\"\r\n".utf8))
        body.append(Data("Content-Type: application/json\r\n\r\n".utf8))
        body.append(payload)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        let contentType = "multipart/form-data; boundary=\(boundary)"
        let first = try await perform(path, method: "POST", query: [], pageURL: pageURL, body: body, contentType: contentType)
        if [401, 403, 500].contains(first.1.statusCode) {
            _ = await forceRefresh(diaryToken: diaryToken, personID: personID, fallbackProfileID: fallbackProfileID)
            return try await perform(path, method: "POST", query: [], pageURL: pageURL, body: body, contentType: contentType)
        }
        return first
    }

    // MARK: internals

    private func perform(
        _ path: String,
        method: String,
        query: [URLQueryItem],
        pageURL: String,
        body: Data?,
        contentType: String
    ) async throws -> (Data, HTTPURLResponse) {
        var components = URLComponents(string: Self.baseURL + path)
        if !query.isEmpty { components?.queryItems = query }
        guard let url = components?.url else { throw CdzError.badResponse("Некорректный путь ЦДЗ.") }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.httpBody = body
        for (key, value) in headerSnapshot(pageURL: pageURL) {
            req.setValue(value, forHTTPHeaderField: key)
        }
        if body != nil { req.setValue(contentType, forHTTPHeaderField: "Content-Type") }
        let (data, response) = try await session.data(for: req)
        absorbCookies(for: url)
        guard let http = response as? HTTPURLResponse else { throw CdzError.badResponse("") }
        return (data, http)
    }

    private func hasSessionCookies() -> Bool {
        !(jar["Session-Id-External"] ?? "").isEmpty || !(jar["Session-Eom-Profile"] ?? "").isEmpty
    }

    private func cookieHeader() -> String {
        jar.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
    }

    private func adoptToken(_ token: String, profileIDOverride: String?) {
        self.token = token
        guard let claims = CdzJWTClaims.parse(token) else {
            if let profileIDOverride, !profileIDOverride.isEmpty {
                profileID = profileIDOverride
                profileJSON = "{\"id\":\"\(profileIDOverride)\",\"type\":\"student\"}"
            }
            return
        }
        userID = claims.userID.isEmpty ? (claims.subject.isEmpty ? claims.obrID : claims.subject) : claims.userID
        let preferred = claims.preferredProfile
        var id = profileIDOverride ?? ""
        if id.isEmpty { id = preferred.map { CdzValue.string($0["id"]) } ?? "" }
        if id.isEmpty { id = claims.subject }
        profileID = id
        if let preferred, !CdzValue.string(preferred["id"]).isEmpty {
            if let data = try? JSONSerialization.data(withJSONObject: preferred),
               let string = String(data: data, encoding: .utf8) {
                profileJSON = string
            }
        } else {
            profileJSON = "{\"id\":\"\(id)\",\"type\":\"student\"}"
        }
    }

    private func refresh() async -> Bool {
        let url = URL(string: Self.baseURL + "/acl/api/session/v2/refresh")!
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.httpBody = Data("null".utf8)
        for (key, value) in headerSnapshot(pageURL: Self.baseURL + "/exam/") {
            req.setValue(value, forHTTPHeaderField: key)
        }
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        do {
            let (data, response) = try await session.data(for: req)
            absorbCookies(for: url)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return false }
            let result = parseRefreshPayload(data)
            if let token = result.token, !token.isEmpty {
                adoptToken(token, profileIDOverride: result.profileID)
                persistJar()
                return true
            }
            if let cookie = jar["aupd_token"], CdzJWTClaims.parse(cookie) != nil {
                adoptToken(cookie, profileIDOverride: result.profileID)
                return true
            }
        } catch {
            return false
        }
        return false
    }

    private struct RefreshResult { let token: String?; let profileID: String? }

    private func parseRefreshPayload(_ data: Data) -> RefreshResult {
        guard let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            return RefreshResult(token: nil, profileID: nil)
        }
        if text.split(separator: ".").count == 3, text.count > 40 {
            return RefreshResult(token: text, profileID: nil)
        }
        if let json = try? JSONSerialization.jsonObject(with: data) {
            if let string = json as? String, !string.isEmpty {
                return RefreshResult(token: string, profileID: nil)
            }
            if let dict = CdzValue.dict(json) {
                let token = dict.cdzString("accessTokenEom").isEmpty
                    ? (dict.cdzString("access_token").isEmpty ? dict.cdzString("token") : dict.cdzString("access_token"))
                    : dict.cdzString("accessTokenEom")
                let profile = dict.cdzString("profileId").isEmpty ? dict.cdzString("profile_id") : dict.cdzString("profileId")
                return RefreshResult(token: token.isEmpty ? nil : token, profileID: profile.isEmpty ? nil : profile)
            }
        }
        return RefreshResult(token: nil, profileID: nil)
    }

    private func bootstrap() async -> Bool {
        let state = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        let redirect = "https://uchebnik.mos.ru/authenticate?backurl=%2Fexam%2F&role=student&rgn=77"
        guard var components = URLComponents(string: "https://school.mos.ru/v1/oauth/sudir/authorize") else { return false }
        components.queryItems = [
            URLQueryItem(name: "client_id", value: "library"),
            URLQueryItem(name: "scope", value: "email phone profile oic_given_name oic_family_name oic_middle_name oic_birthdate"),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "response_mode", value: "query"),
            URLQueryItem(name: "redirect_uri", value: redirect),
            URLQueryItem(name: "role", value: "student"),
            URLQueryItem(name: "rgn", value: "77"),
            URLQueryItem(name: "state", value: state)
        ]
        guard var url = components.url else { return false }

        var callbackURL: URL?
        for _ in 0..<8 {
            var req = URLRequest(url: url)
            req.httpMethod = "GET"
            for (key, value) in headerSnapshot(pageURL: "https://uchebnik.mos.ru/exam/") {
                req.setValue(value, forHTTPHeaderField: key)
            }
            req.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
            guard let result = try? await session.data(for: req) else { return false }
            let data = result.0
            let response = result.1
            absorbCookies(for: url)
            guard let http = response as? HTTPURLResponse else { return false }

            if let location = http.value(forHTTPHeaderField: "Location"),
               let next = URL(string: location, relativeTo: url)?.absoluteURL {
                if isCallback(next) { callbackURL = next; break }
                url = next
                continue
            }
            if let html = String(data: data, encoding: .utf8), let meta = metaRefreshURL(html, base: url) {
                if isCallback(meta) { callbackURL = meta; break }
                url = meta
                continue
            }
            // A callback can also answer with 200 and a token body; handled below.
            if isCallback(url) { callbackURL = url; break }
            return false
        }

        guard let callback = callbackURL,
              let callbackComponents = URLComponents(url: callback, resolvingAgainstBaseURL: false),
              let code = callbackComponents.queryItems?.first(where: { $0.name == "code" })?.value,
              let returnedState = callbackComponents.queryItems?.first(where: { $0.name == "state" })?.value,
              returnedState == state else { return false }

        guard var callbackPath = URLComponents(string: Self.baseURL + "/acl/api/session/callback") else { return false }
        callbackPath.queryItems = [
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "code", value: code),
            URLQueryItem(name: "rgn", value: "77"),
            URLQueryItem(name: "aupd_current_role", value: "student")
        ]
        guard let callbackURL = callbackPath.url else { return false }
        var req = URLRequest(url: callbackURL)
        for (key, value) in headerSnapshot(pageURL: "https://uchebnik.mos.ru/authenticate") {
            req.setValue(value, forHTTPHeaderField: key)
        }
        req.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        guard let responseData = try? await session.data(for: req),
              let http = responseData.1 as? HTTPURLResponse,
              (200...299).contains(http.statusCode) else { return false }
        let data = responseData.0
        absorbCookies(for: callbackURL)
        let result = parseRefreshPayload(data)
        if let token = result.token, !token.isEmpty {
            adoptToken(token, profileIDOverride: result.profileID)
            return true
        }
        if let cookie = jar["aupd_token"], CdzJWTClaims.parse(cookie) != nil {
            adoptToken(cookie, profileIDOverride: result.profileID)
            return true
        }
        return false
    }

    private func isCallback(_ url: URL) -> Bool {
        url.host == "uchebnik.mos.ru" && url.path == "/authenticate"
            && URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.contains(where: { $0.name == "code" }) == true
    }

    private func metaRefreshURL(_ html: String, base: URL) -> URL? {
        let pattern = #"<meta[^>]+http-equiv\s*=\s*["']?refresh["']?[^>]*content\s*=\s*["']?\s*\d+\s*;\s*url=([^"'>\s]+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let range = Range(match.range(at: 1), in: html) else { return nil }
        let value = String(html[range]).replacingOccurrences(of: "&amp;", with: "&")
        return URL(string: value, relativeTo: base)?.absoluteURL
    }

    private func absorbCookies(for url: URL) {
        var changed = false
        for cookie in HTTPCookieStorage.shared.cookies(for: url) ?? [] where cookie.domain.contains("mos.ru") {
            if jar[cookie.name] != cookie.value { jar[cookie.name] = cookie.value; changed = true }
        }
        if changed { persistJar() }
    }

    private func cookieFile() -> URL? {
        guard !loadedPerson.isEmpty else { return nil }
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("cdz", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("cookies-\(loadedPerson).json")
    }

    private func loadJar() {
        guard let file = cookieFile(),
              let data = try? Data(contentsOf: file),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: String] else { return }
        jar.merge(json) { current, _ in current }
    }

    private func persistJar() {
        guard let file = cookieFile(),
              let data = try? JSONSerialization.data(withJSONObject: jar) else { return }
        try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
