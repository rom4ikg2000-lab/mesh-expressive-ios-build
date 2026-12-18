import SwiftUI
import CoreImage.CIFilterBuiltins

// Порт входа по QR-ссылке из Android: ui/screens/QrLoginPanel.kt.
// Клиент повторяет headless-сценарий mos.ru: открывает OAuth-вход, опрашивает
// qrCode/pull, ждёт подтверждения, завершает вход и забирает aupd_token из
// cookie-банки. Доступно только для московского школьного контура.

enum QrLoginError: LocalizedError {
    case expired
    case noLink
    case unavailable(String)
    case noToken
    case notConfirmed
    case emailCancelled
    case trustRejected
    case schoolNoToken
    case unexpectedPage(String)
    case finishFailed
    case http(String)

    var errorDescription: String? {
        switch self {
        case .expired: return "Время подтверждения QR истекло"
        case .noLink: return "МЭШ не вернул QR-ссылку. Попробуйте ещё раз"
        case .unavailable(let reason): return "QR-вход недоступен: \(reason)"
        case .noToken: return "МЭШ не выдал токен. Проверьте вход и попробуйте снова"
        case .notConfirmed: return "Вход не подтверждён. Попробуйте снова"
        case .emailCancelled: return "Ввод кода отменён"
        case .trustRejected: return "Браузер отклонил доверие"
        case .schoolNoToken: return "school.mos.ru не выдал токен"
        case .unexpectedPage(let url): return "Неожиданная страница МЭШ: \(url)"
        case .finishFailed: return "Не удалось завершить QR-вход"
        case .http(let message): return message
        }
    }
}

private final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

private struct QrHttpResponse {
    let url: String
    let status: Int
    let location: String?
    let body: String
    let contentType: String?
}

final class QrLoginClient {
    private static let qrLogin = "https://login.mos.ru"
    private static let qrSchool = "https://school.mos.ru"
    private static let redirectURI = "https://school.mos.ru/v3/auth/sudir/callback"
    private static let clientID = "dnevnik.mos.ru"
    private static let scope = "openid profile birthday contacts snils blitz_user_rights blitz_change_password offline_access"
    private static let userAgent = "Mozilla/5.0 (X11; Linux x86_64; rv:159.0) Gecko/20100101 Firefox/159.0"
    private static let htmlAccept = "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8"
    private static let jsonAccept = "application/json, text/javascript, */*; q=0.01"

    private var cookies: [String: String] = [:]
    private let redirectDelegate = NoRedirectDelegate()

    private func encoded(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? value
    }

    private func authURL() -> String {
        let query = [
            ("response_type", "code"), ("access_type", "offline"), ("client_id", Self.clientID),
            ("scope", Self.scope), ("redirect_uri", Self.redirectURI)
        ].map { "\(encoded($0.0))=\(encoded($0.1))" }.joined(separator: "&")
        return Self.qrLogin + "/sps/oauth/ae?" + query
    }

    private func cookieHeader() -> String {
        cookies.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
    }

    private func storeCookies(url: URL, response: HTTPURLResponse) {
        var setCookie: String?
        for (key, value) in response.allHeaderFields {
            if let key = key as? String, key.lowercased() == "set-cookie" {
                setCookie = (value as? String) ?? String(describing: value)
                break
            }
        }
        guard let header = setCookie else { return }
        for cookie in HTTPCookie.cookies(withResponseHeaderFields: ["Set-Cookie": header], for: url) where !cookie.value.isEmpty {
            cookies[cookie.name] = cookie.value
        }
    }

    private func request(method: String, url: String, headers: [String: String] = [:], form: [(String, String)]? = nil) async throws -> QrHttpResponse {
        guard let target = URL(string: url) else { throw QrLoginError.http("Некорректная ссылка входа") }
        var req = URLRequest(url: target)
        req.httpMethod = method
        req.timeoutInterval = 30
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("ru-RU,ru;q=0.9,en-US;q=0.8,en;q=0.7", forHTTPHeaderField: "Accept-Language")
        if !cookies.isEmpty { req.setValue(cookieHeader(), forHTTPHeaderField: "Cookie") }
        for (key, value) in headers { req.setValue(value, forHTTPHeaderField: key) }
        if let form {
            let body = form.map { "\(encoded($0.0))=\(encoded($0.1))" }.joined(separator: "&")
            req.httpBody = Data(body.utf8)
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await URLSession.shared.data(for: req, delegate: redirectDelegate)
        guard let http = response as? HTTPURLResponse else { throw QrLoginError.http("Сервер входа не ответил") }
        storeCookies(url: target, response: http)
        return QrHttpResponse(
            url: url,
            status: http.statusCode,
            location: http.value(forHTTPHeaderField: "Location"),
            body: String(data: data, encoding: .utf8) ?? "",
            contentType: http.value(forHTTPHeaderField: "Content-Type")
        )
    }

    private func resolve(_ base: String, _ location: String) -> String {
        URL(string: location, relativeTo: URL(string: base))?.absoluteString ?? location
    }

    private func isRedirect(_ response: QrHttpResponse) -> Bool {
        (300...399).contains(response.status) && !(response.location ?? "").isEmpty
    }

    private func openAuth() async throws -> String {
        var response = try await request(method: "GET", url: authURL(), headers: [
            "Accept": Self.htmlAccept, "Referer": Self.qrSchool + "/",
            "Sec-Fetch-Dest": "document", "Sec-Fetch-Mode": "navigate", "Sec-Fetch-Site": "same-site"
        ])
        var hops = 0
        while isRedirect(response), hops < 10, let location = response.location {
            let next = resolve(response.url, location)
            hops += 1
            if next.hasPrefix(Self.qrSchool) { return next }
            response = try await request(method: "GET", url: next, headers: [
                "Accept": Self.htmlAccept, "Sec-Fetch-Dest": "document", "Sec-Fetch-Mode": "navigate", "Sec-Fetch-Site": "same-site"
            ])
        }
        return response.url
    }

    private func getPage(_ url: String, referer: String?) async throws -> QrHttpResponse {
        try await request(method: "GET", url: url, headers: [
            "Accept": Self.htmlAccept, "Referer": referer ?? url,
            "Sec-Fetch-Dest": "document", "Sec-Fetch-Mode": "navigate",
            "Sec-Fetch-Site": url.hasPrefix(Self.qrSchool) ? "cross-site" : "same-site",
            "Upgrade-Insecure-Requests": "1"
        ])
    }

    private func postPage(_ url: String, data: [(String, String)], referer: String) async throws -> QrHttpResponse {
        try await request(method: "POST", url: url, headers: [
            "Accept": Self.htmlAccept, "Referer": referer, "Origin": Self.qrLogin,
            "Sec-Fetch-Dest": "document", "Sec-Fetch-Mode": "navigate",
            "Sec-Fetch-Site": "same-origin", "Upgrade-Insecure-Requests": "1"
        ], form: data)
    }

    private func pull(_ pageUrl: String) async throws -> [String: Any]? {
        let url = Self.qrLogin + "/sps/login/methods/headless/qrCode/pull?_=\(Int(Date().timeIntervalSince1970 * 1000))"
        let response = try await request(method: "GET", url: url, headers: [
            "Accept": Self.jsonAccept, "X-Requested-With": "XMLHttpRequest", "Referer": pageUrl
        ])
        return (try? JSONSerialization.jsonObject(with: Data(response.body.utf8))) as? [String: Any]
    }

    private func refreshQr(_ pageUrl: String) async throws -> [String: Any]? {
        let response = try await request(method: "POST", url: Self.qrLogin + "/sps/login/methods/headless/qrCode/refresh", headers: [
            "Accept": Self.jsonAccept, "X-Requested-With": "XMLHttpRequest", "Referer": pageUrl, "Origin": Self.qrLogin
        ], form: [])
        return (try? JSONSerialization.jsonObject(with: Data(response.body.utf8))) as? [String: Any]
    }

    private func completeQr(_ pageUrl: String) async throws -> QrHttpResponse {
        try await request(method: "POST", url: Self.qrLogin + "/sps/login/methods/qrCode/complete", headers: [
            "Accept": Self.htmlAccept, "Referer": pageUrl, "Origin": Self.qrLogin,
            "Sec-Fetch-Dest": "document", "Sec-Fetch-Mode": "navigate",
            "Sec-Fetch-Site": "same-origin", "Upgrade-Insecure-Requests": "1"
        ], form: [])
    }

    private func htmlUnescape(_ value: String) -> String {
        value.replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
    }

    private func formAction(_ html: String, formId: String, fallback: String) -> String {
        let tag: String
        if let range = html.range(of: "id=\"\(formId)\"", options: .caseInsensitive) {
            let start = html.startIndex
            let open = html[..<range.lowerBound].range(of: "<form", options: [.backwards, .caseInsensitive])?.lowerBound ?? start
            let close = html[range.upperBound...].range(of: ">")?.upperBound ?? html.endIndex
            tag = String(html[open..<close])
        } else {
            tag = html
        }
        if let range = tag.range(of: "action=\"([^\"]*)\"", options: .regularExpression) {
            let matched = String(tag[range])
            let action = matched.replacingOccurrences(of: "action=\"", with: "").replacingOccurrences(of: "\"", with: "")
            let cleaned = htmlUnescape(action).trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleaned.isEmpty { return resolve(Self.qrLogin, cleaned) }
        }
        return fallback
    }

    private var hasToken: Bool { !(cookies["aupd_token"] ?? "").isEmpty }

    func run(
        timeout: TimeInterval,
        onLink: @escaping (String) -> Void,
        onStatus: @escaping (String) -> Void,
        onEmailCode: @escaping () async -> String?
    ) async throws -> String {
        let page = try await openAuth()
        if page.hasPrefix(Self.qrSchool) {
            try await follow(page)
        } else {
            let pageUrl = page.isEmpty ? Self.qrLogin + "/sps/login/methods/password" : page
            let confirmed = try await poll(pageUrl, timeout: timeout, onLink: onLink, onStatus: onStatus)
            if !confirmed { throw QrLoginError.expired }
            try await finish(pageUrl, onStatus: onStatus, onEmailCode: onEmailCode)
        }
        guard let token = cookies["aupd_token"], !token.isEmpty else { throw QrLoginError.noToken }
        return token
    }

    private func follow(_ url: String) async throws {
        var response = try await getPage(url, referer: nil)
        var hops = 0
        while isRedirect(response), hops < 25, let location = response.location {
            let next = resolve(response.url, location)
            hops += 1
            response = try await getPage(next, referer: response.url)
        }
    }

    private func poll(_ pageUrl: String, timeout: TimeInterval, onLink: @escaping (String) -> Void, onStatus: @escaping (String) -> Void) async throws -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        var lastCommand = ""
        var lastLink = ""
        var lastRefresh = Date.distantPast
        var failures = 0
        var unexpected = 0
        while Date() < deadline {
            try Task.checkCancellation()
            let started = Date()
            let data = try? await pull(pageUrl)
            if data == nil {
                failures += 1
                if failures >= 15 && lastLink.isEmpty { throw QrLoginError.noLink }
            } else {
                failures = 0
            }
            if let data {
                let command = data["command"] as? String ?? ""
                let known = ["showQRCode", "askForConfirm", "needComplete", "needRefresh"].contains(command)
                if !known {
                    unexpected += 1
                    if unexpected >= 5 && lastLink.isEmpty {
                        let reason = (data["inquire"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? (command.isEmpty ? "неизвестный ответ" : command)
                        throw QrLoginError.unavailable(reason)
                    }
                } else {
                    unexpected = 0
                }
                switch command {
                case "showQRCode":
                    let link = data["link"] as? String ?? ""
                    if !link.isEmpty && link != lastLink {
                        lastLink = link
                        onLink(link)
                        onStatus("Отсканируйте QR или откройте ссылку и подтвердите вход в МЭШ")
                    }
                case "askForConfirm":
                    if lastCommand != command { onStatus("Код отсканирован. Подтвердите вход в приложении МЭШ") }
                case "needComplete":
                    onStatus("Вход подтверждён, получаем токен…")
                    return true
                case "needRefresh":
                    if Date().timeIntervalSince(lastRefresh) >= 3 {
                        lastRefresh = Date()
                        onStatus("Ссылка устарела, запрашиваем новую…")
                        _ = try? await refreshQr(pageUrl)
                    }
                default: break
                }
                if !command.isEmpty { lastCommand = command }
            }
            let elapsed = Date().timeIntervalSince(started)
            if elapsed < 1.0 { try await Task.sleep(nanoseconds: UInt64((1.0 - elapsed) * 1_000_000_000)) }
        }
        return false
    }

    private func finish(_ pageUrl: String, onStatus: @escaping (String) -> Void, onEmailCode: @escaping () async -> String?) async throws {
        var response = try await completeQr(pageUrl)
        if (response.contentType ?? "").lowercased().contains("json") { throw QrLoginError.notConfirmed }
        var trustDone = false
        for _ in 0..<40 {
            try Task.checkCancellation()
            if isRedirect(response), let location = response.location {
                let next = resolve(response.url, location)
                response = try await getPage(next, referer: response.url)
                continue
            }
            if hasToken { return }
            let html = response.body
            if html.contains("verifyDiv") || html.contains("email-code") {
                onStatus("Введите код из письма МЭШ")
                guard let code = await onEmailCode(), !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw QrLoginError.emailCancelled }
                let action = formAction(html, formId: "verifyDiv", fallback: Self.qrLogin + "/sps/login/methods/email")
                response = try await postPage(action, data: [("email-code", code.trimmingCharacters(in: .whitespacesAndNewlines))], referer: response.url)
                continue
            }
            if response.url.contains("askToTrust") || html.contains("id=\"decision\"") {
                if trustDone { throw QrLoginError.trustRejected }
                trustDone = true
                onStatus("Авторизуем устройство…")
                let action = formAction(html, formId: "decision", fallback: Self.qrLogin + "/sps/login/ur/askToTrust")
                response = try await postPage(action, data: [("action", "trust")], referer: response.url)
                continue
            }
            if response.url.hasPrefix(Self.qrSchool) { throw QrLoginError.schoolNoToken }
            throw QrLoginError.unexpectedPage(response.url)
        }
        if hasToken { return }
        throw QrLoginError.finishFailed
    }
}

// MARK: - Контроллер экрана

@MainActor final class QrLoginController: ObservableObject {
    @Published var running = false
    @Published var link: String?
    @Published var status = ""
    @Published var error: String?
    @Published var awaitingEmail = false
    @Published var emailCode = ""

    private var task: Task<Void, Never>?
    private var emailContinuation: CheckedContinuation<String?, Never>?

    func start(onToken: @escaping (String) -> Void) {
        guard !running else { return }
        running = true
        error = nil
        link = nil
        status = "Готовим QR-сессию…"
        awaitingEmail = false
        emailCode = ""
        let client = QrLoginClient()
        task = Task { [weak self] in
            guard let self else { return }
            do {
                let token = try await client.run(
                    timeout: 300,
                    onLink: { value in Task { @MainActor in self.link = value } },
                    onStatus: { value in Task { @MainActor in self.status = value } },
                    onEmailCode: { [weak self] in await self?.waitForEmailCode() }
                )
                await MainActor.run {
                    self.running = false
                    self.link = nil
                    self.status = ""
                    self.awaitingEmail = false
                    self.emailCode = ""
                    onToken(token)
                }
            } catch is CancellationError {
                await MainActor.run { self.reset() }
            } catch {
                await MainActor.run {
                    self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                    self.link = nil
                    self.running = false
                    self.awaitingEmail = false
                }
            }
        }
    }

    func submitEmailCode() {
        let code = emailCode
        awaitingEmail = false
        emailCode = ""
        let continuation = emailContinuation
        emailContinuation = nil
        continuation?.resume(returning: code)
    }

    func cancel() {
        task?.cancel()
        task = nil
        let continuation = emailContinuation
        emailContinuation = nil
        continuation?.resume(returning: nil)
        reset()
    }

    private func waitForEmailCode() async -> String? {
        await withCheckedContinuation { continuation in
            emailContinuation = continuation
            awaitingEmail = true
        }
    }

    private func reset() {
        running = false
        link = nil
        status = ""
        awaitingEmail = false
        emailCode = ""
    }
}

// MARK: - Экран QR-входа

struct QrLoginView: View {
    let onToken: (String) -> Void
    @StateObject private var controller = QrLoginController()
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.openURL) private var openURL
    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Вход по QR-ссылке").font(.headline)
            Text("Отсканируйте QR телефоном или откройте ссылку на другом устройстве, где уже выполнен вход в МЭШ.")
                .font(.footnote).foregroundStyle(.secondary)

            if let link = controller.link, let image = Self.qrImage(from: link) {
                VStack(spacing: 10) {
                    Image(uiImage: image)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 210, height: 210)
                        .padding(12)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .accessibilityLabel("QR-код для входа")
                    Button {
                        if let url = URL(string: link) { openURL(url) }
                    } label: {
                        Label("Открыть ссылку на этом устройстве", systemImage: "safari").font(.footnote.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                }
                .frame(maxWidth: .infinity)
            }

            if controller.awaitingEmail {
                VStack(alignment: .leading, spacing: 8) {
                    Text("МЭШ просит код из письма").font(.subheadline.weight(.semibold))
                    TextField("Код из письма", text: $controller.emailCode)
                        .textFieldStyle(.roundedBorder)
                        .keyboardType(.numberPad)
                        .textContentType(.oneTimeCode)
                    Button("Подтвердить код") { controller.submitEmailCode() }
                        .buttonStyle(.borderedProminent)
                        .disabled(controller.emailCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }

            if !controller.status.isEmpty {
                HStack(spacing: 8) {
                    if controller.running { ProgressView().controlSize(.small) }
                    Text(controller.status).font(.caption).foregroundStyle(.secondary)
                }
            }
            if let error = controller.error {
                Text(error).font(.footnote).foregroundStyle(.red)
            }

            HStack(spacing: 10) {
                Button(controller.running ? "Обновить QR" : "Получить QR-код") {
                    controller.start { token in onToken(token) }
                }
                .buttonStyle(.borderedProminent)
                if controller.running {
                    Button("Отменить", role: .cancel) { controller.cancel() }
                        .buttonStyle(.bordered)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surfaceContainerLow, in: ExpressiveShapes.card)
        .onDisappear { controller.cancel() }
    }

    static func qrImage(from string: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)) else { return nil }
        let context = CIContext()
        guard let cg = context.createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}
