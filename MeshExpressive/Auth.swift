import Foundation
import AuthenticationServices
import CryptoKit
import Security
import UIKit

enum AuthError: LocalizedError {
    case invalidResponse
    case invalidState
    case missingCode
    case server(Int)
    case serverDetail(Int, String)
    case missingToken
    case unsupported
    case network(String)

    var errorDescription: String? {
        switch self {
        case .invalidResponse: return "Некорректный ответ сервера."
        case .invalidState: return "Не удалось проверить ответ авторизации. Попробуйте войти ещё раз."
        case .missingCode: return "Сервер входа не вернул код авторизации."
        case .missingToken: return "Сервер не вернул токен МЭШ."
        case .unsupported: return "Этот способ входа пока не поддерживается на iPhone. Используйте вход через mos.ru."
        case .server(let status):
            return AuthError.describe(status: status, detail: "")
        case .serverDetail(let status, let detail):
            return AuthError.describe(status: status, detail: detail)
        case .network(let message):
            return message
        }
    }

    /// Превращает ответ сервера в понятное человеку сообщение:
    /// раньше на экране оставалось голое «HTTP 400», по которому нельзя понять причину.
    private static func describe(status: Int, detail: String) -> String {
        let body = detail.lowercased()
        if body.contains("e1112") {
            return "Учётная запись МЭШ не найдена (E1112). Проверьте на mos.ru ФИО, СНИЛС, телефон и почту."
        }
        if body.contains("e1110") {
            return "Доступ ограничен (E1110): учётная запись ЕСИА неполная или временно недоступна для МЭШ."
        }
        if body.contains("invalid_client") || body.contains("unauthorized_client") {
            return "Сервер отклонил регистрацию приложения. Войдите ещё раз — клиент будет зарегистрирован заново."
        }
        if body.contains("invalid_grant") {
            return "Код авторизации устарел или уже использован. Попробуйте войти снова."
        }
        let serverMessage = extractMessage(detail)
        let suffix = serverMessage.map { " Подробности: \($0)" } ?? ""
        switch status {
        case 400:
            return "Некорректный запрос (HTTP 400)." + suffix
        case 401:
            return "Сессия истекла. Войдите снова." + suffix
        case 403:
            return "Доступ запрещён (HTTP 403). Возможно, у профиля нет прав на этот раздел." + suffix
        case 404:
            return "Раздел не найден (HTTP 404). Возможно, он недоступен для вашего региона или типа аккаунта." + suffix
        case 409:
            return "Конфликт состояния (HTTP 409). Обновите данные и попробуйте снова." + suffix
        case 422:
            return "Сервер отклонил данные запроса (HTTP 422)." + suffix
        case 429:
            return "Слишком много запросов (HTTP 429). Подождите минуту и повторите."
        case 500...599:
            return "Сервер МЭШ временно недоступен (HTTP \(status)). Попробуйте позже."
        default:
            return "Сервер вернул ошибку HTTP \(status)." + suffix
        }
    }

    /// Достаёт человекочитаемое сообщение из JSON/HTML-тела ответа.
    static func extractMessage(_ detail: String) -> String? {
        let trimmed = detail.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let data = trimmed.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data) {
            if let dict = object as? [String: Any] {
                for key in ["message", "error_description", "detail", "error", "title", "reason"] {
                    if let text = dict[key] as? String, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        return cleanMessage(text)
                    }
                    if let nested = dict[key] as? [String: Any], let text = nested["message"] as? String, !text.isEmpty {
                        return cleanMessage(text)
                    }
                }
            }
            if let text = object as? String { return cleanMessage(text) }
        }
        // HTML-страницы ошибок: убираем теги и лишние пробелы.
        var text = trimmed
        if text.contains("<") && text.contains(">") {
            text = text.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            text = text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        }
        return cleanMessage(text)
    }

    private static func cleanMessage(_ raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        return String(text.prefix(200))
    }
}

/// Понятные сообщения о сетевых сбоях вместо системных «The request timed out».
enum NetworkErrorMessage {
    static func describe(_ error: Error) -> String {
        if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet: return "Нет подключения к интернету. Проверьте сеть и повторите."
            case .timedOut: return "Сервер не ответил вовремя. Попробуйте ещё раз."
            case .networkConnectionLost: return "Соединение прервалось. Попробуйте ещё раз."
            case .cannotFindHost, .dnsLookupFailed: return "Не удалось найти сервер. Проверьте интернет или VPN."
            case .cannotConnectToHost: return "Не удалось подключиться к серверу. Попробуйте позже."
            case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot:
                return "Не удалось установить защищённое соединение. Проверьте дату на устройстве и VPN."
            case .cancelled: return "Запрос отменён."
            default: return "Ошибка сети: \(urlError.localizedDescription)"
            }
        }
        if error is DecodingError { return "Сервер вернул неожиданный формат данных." }
        return error.localizedDescription
    }
}

enum SecureStore {
    static func save(_ value: String, key: String) throws {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "ru.mesh.expressive.ios", kSecAttrAccount as String: key]
        SecItemDelete(query as CFDictionary)
        var item = query
        item[kSecValueData as String] = Data(value.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    }
    static func load(_ key: String) -> String? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "ru.mesh.expressive.ios", kSecAttrAccount as String: key, kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    static func delete(_ key: String) {
        SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "ru.mesh.expressive.ios", kSecAttrAccount as String: key] as CFDictionary)
    }
}

@MainActor final class MeshAuth: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var webSession: ASWebAuthenticationSession?

    /// Зарегистрированный OAuth-клиент живёт час. Раньше клиент регистрировался заново
    /// на каждый вход: лишние запросы к mos.ru и риск упереться в лимит регистраций.
    private static let clientTTL: TimeInterval = 3600

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first { $0.isKeyWindow } ?? ASPresentationAnchor()
    }

    private func random() throws -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { throw AuthError.invalidResponse }
        return Data(bytes).base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    private func request(_ url: String, body: Data, headers: [String: String]) async throws -> [String: Any] {
        guard let url = URL(string: url) else { throw AuthError.invalidResponse }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.httpBody = body
        req.timeoutInterval = 30
        headers.forEach { req.setValue($0.value, forHTTPHeaderField: $0.key) }
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw AuthError.invalidResponse }
        guard (200...299).contains(http.statusCode) else {
            throw AuthError.serverDetail(http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw AuthError.invalidResponse }
        return obj
    }

    // MARK: - Регистрация клиента

    private func cachedClient() -> (String, String)? {
        guard let id = SecureStore.load("client_id"), let secret = SecureStore.load("client_secret"),
              let stamp = SecureStore.load("client_stamp").flatMap(Double.init),
              Date().timeIntervalSince1970 - stamp < Self.clientTTL else { return nil }
        return (id, secret)
    }

    private func storeClient(_ id: String, _ secret: String) {
        try? SecureStore.save(id, key: "client_id")
        try? SecureStore.save(secret, key: "client_secret")
        try? SecureStore.save(String(Date().timeIntervalSince1970), key: "client_stamp")
    }

    private func clearClient() {
        SecureStore.delete("client_id")
        SecureStore.delete("client_secret")
        SecureStore.delete("client_stamp")
    }

    private func registerClient(softwareID: String, statement: String, initToken: String) async throws -> (String, String) {
        let registration = try JSONSerialization.data(withJSONObject: ["software_id": softwareID, "device_type": "android_phone", "software_statement": statement])
        let client = try await request(
            "https://login.mos.ru/sps/oauth/register",
            body: registration,
            headers: ["Authorization": "Bearer \(initToken)", "Content-Type": "application/json"]
        )
        guard let id = client["client_id"] as? String, let secret = client["client_secret"] as? String else { throw AuthError.invalidResponse }
        storeClient(id, secret)
        return (id, secret)
    }

    private func client(softwareID: String, statement: String, initToken: String, force: Bool = false) async throws -> (String, String) {
        if !force, let cached = cachedClient() { return cached }
        return try await registerClient(softwareID: softwareID, statement: statement, initToken: initToken)
    }

    private func exchangeCode(code: String, verifier: String, redirect: String, client: (String, String)) async throws -> [String: Any] {
        var form = URLComponents()
        form.queryItems = [
            URLQueryItem(name: "grant_type", value: "authorization_code"),
            URLQueryItem(name: "code", value: code),
            URLQueryItem(name: "redirect_uri", value: redirect),
            URLQueryItem(name: "code_verifier", value: verifier)
        ]
        let basic = Data("\(client.0):\(client.1)".utf8).base64EncodedString()
        return try await request(
            "https://login.mos.ru/sps/oauth/te",
            body: Data((form.percentEncodedQuery ?? "").utf8),
            headers: ["Authorization": "Basic \(basic)", "Content-Type": "application/x-www-form-urlencoded"]
        )
    }

    // MARK: - Вход

    func login(region: RegionConfig = RegionRegistry.current) async throws -> String {
        if region.isGosuslugiProvider { throw AuthError.unsupported }
        if !region.usesMosRuOAuth { return try await loginRegional(region: region) }
        let isCollege = region.isCollege
        let softwareID = isCollege ? "diary-po" : "dnevnik-mes"
        let statement = isCollege ? MeshConfig.statementPO : MeshConfig.statement
        let initToken = isCollege ? MeshConfig.initialTokenPO : MeshConfig.initialToken
        let scheme = region.deeplinkScheme
        let redirect = "\(scheme)://oauth2redirect"
        let scopes = isCollege
            ? "openid profile snils birthday contacts blitz_qr_auth"
            : "birthday contacts openid profile snils blitz_change_password blitz_user_rights blitz_qr_auth"

        let registered = try await client(softwareID: softwareID, statement: statement, initToken: initToken)
        let verifier = try random(), state = try random()
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        guard var components = URLComponents(string: "https://login.mos.ru/sps/oauth/ae") else { throw AuthError.invalidResponse }
        components.queryItems = ["scope": scopes, "access_type": "offline", "response_type": "code", "state": state, "client_id": registered.0, "redirect_uri": redirect, "prompt": "login", "code_challenge": challenge, "code_challenge_method": "S256"].map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = components.url else { throw AuthError.invalidResponse }
        let callback: URL = try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: scheme) { callback, error in
                if let error { continuation.resume(throwing: error) }
                else if let callback { continuation.resume(returning: callback) }
                else { continuation.resume(throwing: AuthError.invalidResponse) }
            }
            session.presentationContextProvider = self
            self.webSession = session
            if !session.start() { continuation.resume(throwing: AuthError.invalidResponse) }
        }
        let params = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard params.first(where: { $0.name == "state" })?.value == state else { throw AuthError.invalidState }
        guard let code = params.first(where: { $0.name == "code" })?.value else { throw AuthError.missingCode }

        // Если сервер отклонил сохранённый клиент — регистрируем новый и пробуем ещё раз.
        var mos: [String: Any]
        do {
            mos = try await exchangeCode(code: code, verifier: verifier, redirect: redirect, client: registered)
        } catch AuthError.serverDetail(let status, let detail)
            where (status == 400 || status == 401) && detail.lowercased().contains("client") {
            clearClient()
            let fresh = try await client(softwareID: softwareID, statement: statement, initToken: initToken, force: true)
            mos = try await exchangeCode(code: code, verifier: verifier, redirect: redirect, client: fresh)
        }

        guard let access = mos["access_token"] as? String else { throw AuthError.missingToken }
        let body = try JSONSerialization.data(withJSONObject: ["user_authentication_for_mobile_request": ["mos_access_token": access]])
        let mesh = try await request("\(region.apiSchoolUrl)/v3/auth/sudir/auth", body: body, headers: ["Content-Type": "application/json"])
        let data = mesh["user_authentication_for_mobile_response"] as? [String: Any] ?? mesh
        guard let token = (data["mesh_access_token"] ?? data["token"] ?? data["access_token"]) as? String, !token.isEmpty else { throw AuthError.missingToken }
        try SecureStore.save(token, key: "mesh_token")
        if let refresh = (data["mesh_refresh_token"] ?? data["refreshToken"] ?? data["refresh_token"]) as? String { try SecureStore.save(refresh, key: "mesh_refresh") }
        if let refresh = mos["refresh_token"] as? String { try SecureStore.save(refresh, key: "mos_refresh") }
        if let id = data["profile_id"] ?? mesh["profile_id"] { try SecureStore.save("\(id)", key: "profile_id") }
        return token
    }

    private func getJSON(_ url: URL, headers: [String: String] = [:]) async throws -> [String: Any] {
        var req = URLRequest(url: url)
        req.timeoutInterval = 30
        headers.forEach { req.setValue($0.value, forHTTPHeaderField: $0.key) }
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw AuthError.invalidResponse }
        guard (200...299).contains(http.statusCode) else {
            throw AuthError.serverDetail(http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw AuthError.invalidResponse }
        return object
    }

    private func loginRegional(region: RegionConfig) async throws -> String {
        let state = try random()
        let scheme = region.deeplinkScheme
        let base = region.authBaseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard var components = URLComponents(string: "\(base)/v3/auth/esia/login") else { throw AuthError.invalidResponse }
        components.queryItems = [
            URLQueryItem(name: "redirect_url", value: "\(scheme)://authRegionRedirect"),
            URLQueryItem(name: "state", value: state)
        ]
        guard let url = components.url else { throw AuthError.invalidResponse }
        let callback: URL = try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: scheme) { callback, error in
                if let error { continuation.resume(throwing: error) }
                else if let callback { continuation.resume(returning: callback) }
                else { continuation.resume(throwing: AuthError.invalidResponse) }
            }
            session.presentationContextProvider = self
            self.webSession = session
            if !session.start() { continuation.resume(throwing: AuthError.invalidResponse) }
        }
        let params = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if let error = params.first(where: { $0.name == "error" })?.value {
            throw AuthError.serverDetail(0, error)
        }
        // state обязателен: без него callback может подсунуть любое приложение.
        guard let returnedState = params.first(where: { $0.name == "state" })?.value,
              returnedState == state else { throw AuthError.invalidState }

        var token: String
        if let code = params.first(where: { $0.name == "code" })?.value, !code.isEmpty {
            // Как в Android: код меняется на токен через /v3/auth/token на хосте региона.
            let apiBase = region.apiSchoolUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            guard var tokenComponents = URLComponents(string: "\(apiBase)/v3/auth/token") else { throw AuthError.invalidResponse }
            tokenComponents.queryItems = [
                URLQueryItem(name: "code", value: code),
                URLQueryItem(name: "state", value: returnedState)
            ]
            guard let tokenURL = tokenComponents.url else { throw AuthError.invalidResponse }
            let parsed = try await getJSON(tokenURL)
            token = try saveResponse(parsed)
            if let id = parsed["profile_id"] ?? (parsed["user_authentication_for_mobile_response"] as? [String: Any])?["profile_id"] {
                try SecureStore.save("\(id)", key: "profile_id")
            }
        } else if let direct = params.first(where: { ["token", "access_token", "mesh_access_token"].contains($0.name) })?.value,
                  !direct.isEmpty {
            token = direct
            try SecureStore.save(token, key: "mesh_token")
            if let refresh = params.first(where: { ["refresh_token", "mesh_refresh_token"].contains($0.name) })?.value {
                try SecureStore.save(refresh, key: "mesh_refresh")
            }
            if let id = params.first(where: { $0.name == "profile_id" })?.value {
                try SecureStore.save(id, key: "profile_id")
            }
        } else {
            throw AuthError.missingToken
        }
        return token
    }

    func saveManualToken(_ raw: String) throws -> String {
        let cleaned = raw.replacingOccurrences(of: "Bearer ", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { throw AuthError.missingToken }
        try SecureStore.save(cleaned, key: "mesh_token")
        return cleaned
    }

    func refresh(region: RegionConfig = RegionRegistry.current) async throws -> String {
        let base = region.apiSchoolUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if let refresh = SecureStore.load("mesh_refresh") {
            var form = URLComponents(); form.queryItems = [URLQueryItem(name: "refresh_token", value: refresh)]
            if let response = try? await request("\(base)/v3/token/refresh", body: Data((form.percentEncodedQuery ?? "").utf8), headers: ["Content-Type": "application/x-www-form-urlencoded"]), let token = try? saveResponse(response) { return token }
        }
        guard region.usesMosRuOAuth, let refresh = SecureStore.load("mos_refresh"), let id = SecureStore.load("client_id"), let secret = SecureStore.load("client_secret") else { throw AuthError.missingToken }
        var form = URLComponents(); form.queryItems = [URLQueryItem(name: "grant_type", value: "refresh_token"), URLQueryItem(name: "refresh_token", value: refresh)]
        let basic = Data("\(id):\(secret)".utf8).base64EncodedString()
        let mos = try await request("https://login.mos.ru/sps/oauth/te", body: Data((form.percentEncodedQuery ?? "").utf8), headers: ["Authorization": "Basic \(basic)", "Content-Type": "application/x-www-form-urlencoded"])
        guard let access = mos["access_token"] as? String else { throw AuthError.missingToken }
        try Task.checkCancellation()
        if let next = mos["refresh_token"] as? String { try SecureStore.save(next, key: "mos_refresh") }
        let body = try JSONSerialization.data(withJSONObject: ["user_authentication_for_mobile_request": ["mos_access_token": access]])
        return try saveResponse(await request("\(base)/v3/auth/sudir/auth", body: body, headers: ["Content-Type": "application/json"]))
    }

    private func saveResponse(_ response: [String: Any]) throws -> String {
        try Task.checkCancellation()
        let data = response["user_authentication_for_mobile_response"] as? [String: Any] ?? response
        guard let token = (data["mesh_access_token"] ?? data["token"] ?? data["access_token"]) as? String, !token.isEmpty else { throw AuthError.missingToken }
        try SecureStore.save(token, key: "mesh_token")
        if let refresh = (data["mesh_refresh_token"] ?? data["refreshToken"] ?? data["refresh_token"]) as? String { try SecureStore.save(refresh, key: "mesh_refresh") }
        return token
    }
}
