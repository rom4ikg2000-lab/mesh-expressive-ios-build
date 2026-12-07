import Foundation

/// Протокол ЦДЗ (uchebnik.mos.ru), перенесённый по CDZ-HANDOFF.md.
/// Сеть не логируется: токены и cookie не должны попадать в журналы.
enum Cdz {
    static let base = "https://uchebnik.mos.ru"
    static let secure = base + "/webtests/exam/rest/secure"
    static let userAgent = "Mozilla/5.0 (X11; Linux x86_64; rv:160.0) Gecko/20100101 Firefox/160.0"

    /// Достаёт challenge из ссылки запуска: /exam/challenge/<digits>.
    static func challengeOf(_ url: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: "/exam/challenge/([0-9]+)"),
              let match = regex.firstMatch(in: url, range: NSRange(url.startIndex..., in: url)),
              let range = Range(match.range(at: 1), in: url) else { return nil }
        return String(url[range])
    }

    /// Из launcher-ссылки вида ...?activity_url=https%3A%2F%2F...&registration=...
    /// возвращает страницу задания и остальные параметры.
    static func derivePageURL(from startURL: String) -> (page: String, params: [String: String])? {
        guard let components = URLComponents(string: startURL),
              let items = components.queryItems else { return nil }
        var params: [String: String] = [:]
        for item in items {
            if let value = item.value { params[item.name] = value }
        }
        guard let activity = params.removeValue(forKey: "activity_url"),
              activity.hasPrefix("http://") || activity.hasPrefix("https://") else { return nil }
        guard challengeOf(activity) != nil else { return nil }
        return (activity, params)
    }
}

/// Разбор JWT без проверки подписи: подпись проверяет сервер, нам нужны
/// только usr/sub/prf для заголовков защищённых запросов.
enum CdzJWT {
    static func payload(_ token: String) -> [String: Any]? {
        let parts = token.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var encoded = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let remainder = encoded.count % 4
        if remainder > 0 { encoded += String(repeating: "=", count: 4 - remainder) }
        guard let data = Data(base64Encoded: encoded),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return object
    }

    static func userID(_ token: String) -> String? {
        guard let payload = payload(token) else { return nil }
        return (payload["usr"] as? String) ?? (payload["sub"] as? String) ?? (payload["obr_id"] as? String)
    }

    static func profileID(_ token: String) -> String? {
        guard let payload = payload(token),
              let profiles = payload["prf"] as? [[String: Any]] else { return nil }
        return profiles.first { ($0["type"] as? String) == "student" }?["id"] as? String
    }
}

/// Простое хранилище cookie с сохранением между запусками.
struct CdzCookieJar {
    private(set) var cookies: [String: String]

    init(cookies: [String: String] = [:]) { self.cookies = cookies }

    static func load() -> CdzCookieJar {
        let url = Self.fileURL
        guard let data = try? Data(contentsOf: url),
              let stored = try? JSONDecoder().decode([String: String].self, from: data) else { return CdzCookieJar() }
        return CdzCookieJar(cookies: stored)
    }

    func save() {
        guard let data = try? JSONEncoder().encode(cookies) else { return }
        try? FileManager.default.createDirectory(at: Self.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: Self.fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    var header: String { cookies.map { "\($0.key)=\($0.value)" }.joined(separator: "; ") }

    mutating func update(from response: HTTPURLResponse) {
        guard let fields = response.allHeaderFields as? [String: String] else { return }
        for (name, value) in fields where name.lowercased() == "set-cookie" {
            let pairs = value.split(separator: ";")
            guard let first = pairs.first else { continue }
            let parts = first.split(separator: "=", maxSplits: 1)
            if parts.count == 2 { cookies[String(parts[0]).trimmingCharacters(in: .whitespaces)] = String(parts[1]) }
        }
    }

    private static var fileURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("cdz-cookies.json")
    }
}

/// Сетевой клиент ЦДЗ. Сессия и cookie живут в CdzSessionStore.
actor CdzClient {
    private var token: String?
    private var cookies: CdzCookieJar
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
        self.cookies = .load()
    }

    var isAuthorized: Bool { token != nil }

    func authorize(token: String) {
        self.token = token
    }

    /// POST /acl/api/session/v2/refresh, тело — литерал `null`.
    func refresh(pageURL: String = Cdz.base + "/exam/") async throws -> String {
        guard let url = URL(string: Cdz.secure.replacingOccurrences(of: "/webtests/exam/rest/secure", with: "") + "/acl/api/session/v2/refresh") else {
            throw AuthError.invalidResponse
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = Data("null".utf8)
        request.setValue(Cdz.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json;charset=UTF-8", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("testw", forHTTPHeaderField: "X-Mes-Subsystem")
        request.setValue(Cdz.base, forHTTPHeaderField: "Origin")
        request.setValue(pageURL, forHTTPHeaderField: "Referer")
        request.setValue(cookies.header, forHTTPHeaderField: "Cookie")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw AuthError.invalidResponse }
        cookies.update(from: http)
        cookies.save()
        guard (200...299).contains(http.statusCode) else {
            throw AuthError.server((response as? HTTPURLResponse)?.statusCode ?? 0)
        }
        let next = Self.parseToken(data) ?? token
        guard let next, !next.isEmpty else { throw AuthError.missingToken }
        token = next
        return next
    }

    static func parseToken(_ data: Data) -> String? {
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let token = object["accessTokenEom"] as? String { return token }
            if let wrapped = object["token"] as? String { return wrapped }
            return nil
        }
        let raw = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return raw?.isEmpty == false ? raw : nil
    }

    private func headers(pageURL: String) -> [String: String] {
        var result: [String: String] = [
            "User-Agent": Cdz.userAgent,
            "Accept": "application/json;charset=UTF-8",
            "Content-Type": "application/json",
            "X-Mes-Subsystem": "testw",
            "Origin": Cdz.base,
            "Referer": pageURL,
            "Cookie": cookies.header
        ]
        if let token {
            result["Authorization"] = "Bearer " + token
            if let user = CdzJWT.userID(token) { result["User-Id"] = user }
            if let profile = CdzJWT.profileID(token) {
                result["Profile-Id"] = profile
                result["Profile"] = "{\"id\":\"\(profile)\",\"type\":\"student\"}"
            }
        }
        return result
    }

    private func get(_ path: String, pageURL: String) async throws -> Data {
        guard let url = URL(string: Cdz.base + path) else { throw AuthError.invalidResponse }
        var request = URLRequest(url: url)
        headers(pageURL: pageURL).forEach { request.setValue($0.value, forHTTPHeaderField: $0.key) }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw AuthError.invalidResponse }
        cookies.update(from: http)
        guard (200...299).contains(http.statusCode) else {
            throw AuthError.serverDetail((response as? HTTPURLResponse)?.statusCode ?? 0, String(data: data, encoding: .utf8) ?? "")
        }
        return data
    }

    func challengeInfo(_ challenge: String, pageURL: String) async throws -> Data {
        try await get("/webtests/exam/rest/secure/challenge/\(challenge)/info", pageURL: pageURL)
    }

    func attemptHistory(_ challenge: String, pageURL: String) async throws -> Data {
        try await get("/webtests/exam/rest/secure/challenge/\(challenge)/assignments/my", pageURL: pageURL)
    }

    func result(challenge: String, attempt: Int64, pageURL: String) async throws -> Data {
        try await get("/webtests/exam/rest/secure/challenge/\(challenge)/attempt/\(attempt)/result", pageURL: pageURL)
    }

    func material(id: String, pageURL: String) async throws -> Data {
        try await get("/cms/api/v5/materials/\(id)", pageURL: pageURL)
    }
}
