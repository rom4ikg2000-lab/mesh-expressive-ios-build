import SwiftUI
import WebKit

// Порт «Обркарты» для Татарстана из Android:
// data/remote/ObrkartaApi.kt, data/repository/ObrkartaRepository.kt,
// ui/components/ObrkartaCabinetDialog.kt и ui/screens/MoskvenokScreen.kt.
//
// Вход выполняется в официальном кабинете lk.obrkarta.ru внутри WKWebView.
// Сайт хранит пару token/deviceId в localStorage — перехватываем её и читаем
// баланс через app.obrkarta.ru/api/v2/accounts (только чтение).

struct ObrkartaCardInfo: Identifiable, Hashable {
    let type: Int?
    let number: String?
    let balanceKopecks: Int64?
    var id: String { number ?? "\(type ?? 0)-\(balanceKopecks ?? 0)" }
}

struct ObrkartaChild: Identifiable, Hashable {
    let contractId: String?
    let displayName: String
    let balanceKopecks: Int64?
    let cards: [ObrkartaCardInfo]
    var id: String { contractId ?? displayName }

    var primaryCard: ObrkartaCardInfo? {
        cards.first { $0.type == 1 } ?? cards.first
    }

    var balanceText: String {
        let value = balanceKopecks ?? primaryCard?.balanceKopecks ?? 0
        return String(format: "%.2f ₽", Double(value) / 100)
    }
}

enum ObrkartaError: LocalizedError {
    case requiresLogin
    case server(Int)
    case rejected(String)
    case badResponse

    var errorDescription: String? {
        switch self {
        case .requiresLogin: return "Сессия Обркарты истекла. Войдите в личный кабинет заново."
        case .server(let code): return "Сервис Обркарты вернул ошибку \(code)."
        case .rejected(let message): return message
        case .badResponse: return "Обркарта вернула неожиданный ответ."
        }
    }
}

enum ObrkartaSession {
    private static let tokenKey = "obrkarta_token"
    private static let deviceKey = "obrkarta_device_id"

    static var token: String { SecureStore.load(tokenKey) ?? "" }
    static var deviceId: String { SecureStore.load(deviceKey) ?? "" }
    static var hasSession: Bool { !token.isEmpty && !deviceId.isEmpty }

    static func save(token: String, deviceId: String) {
        try? SecureStore.save(token, key: tokenKey)
        try? SecureStore.save(deviceId, key: deviceKey)
    }

    static func clear() {
        SecureStore.delete(tokenKey)
        SecureStore.delete(deviceKey)
    }
}

enum ObrkartaAPI {
    private static let base = "https://app.obrkarta.ru/api/"

    static func fetchChildren() async throws -> [ObrkartaChild] {
        guard ObrkartaSession.hasSession else { throw ObrkartaError.requiresLogin }
        guard let url = URL(string: base + "v2/accounts") else { throw ObrkartaError.badResponse }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 25
        request.setValue(ObrkartaSession.token, forHTTPHeaderField: "ZToken")
        request.setValue(ObrkartaSession.deviceId, forHTTPHeaderField: "ZDeviceId")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ObrkartaError.badResponse }
        if http.statusCode == 401 || http.statusCode == 403 { throw ObrkartaError.requiresLogin }
        guard (200...299).contains(http.statusCode) else { throw ObrkartaError.server(http.statusCode) }
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw ObrkartaError.badResponse }
        if let success = root["success"] as? Bool, success == false {
            let message = (root["message"] as? String) ?? ((root["data"] as? [String: Any])?["message"] as? String)
            throw ObrkartaError.rejected((message?.isEmpty == false) ? message! : "Обркарта отклонила запрос.")
        }
        return parseChildren(root)
    }

    static func parseChildren(_ root: [String: Any]) -> [ObrkartaChild] {
        let data = root["data"]
        let contracts: [[String: Any]]
        if let array = data as? [[String: Any]] {
            contracts = array
        } else if let object = data as? [String: Any], let array = object["contracts"] as? [[String: Any]] {
            contracts = array
        } else {
            contracts = []
        }
        return contracts.map { obj in
            let cards = (obj["cards"] as? [[String: Any]] ?? []).map { card in
                ObrkartaCardInfo(
                    type: intValue(card["type"]),
                    number: stringValue(card["number"]),
                    balanceKopecks: longValue(card["balance"])
                )
            }
            let parts = [stringValue(obj["firstName"]), stringValue(obj["lastName"]), stringValue(obj["middleName"])].compactMap { $0 }
            let name = parts.isEmpty ? "Ученик" : parts.joined(separator: " ")
            return ObrkartaChild(
                contractId: stringValue(obj["contractId"]),
                displayName: name,
                balanceKopecks: longValue(obj["balance"]),
                cards: cards
            )
        }
    }

    private static func stringValue(_ any: Any?) -> String? {
        if let text = any as? String, !text.isEmpty { return text }
        if let number = any as? NSNumber { return number.stringValue }
        return nil
    }

    private static func longValue(_ any: Any?) -> Int64? {
        if let number = any as? NSNumber { return number.int64Value }
        if let text = any as? String { return Int64(Double(text.replacingOccurrences(of: ",", with: ".")) ?? 0) }
        return nil
    }

    private static func intValue(_ any: Any?) -> Int? {
        if let number = any as? NSNumber { return number.intValue }
        if let text = any as? String { return Int(text) }
        return nil
    }
}

// MARK: - Кабинет (WKWebView)

struct ObrkartaCabinetView: UIViewRepresentable {
    let url: URL
    let onSession: (String, String) -> Void
    let onClose: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.load(URLRequest(url: url))
        context.coordinator.startPolling(webView)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        coordinator.stopPolling()
        webView.stopLoading()
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        let parent: ObrkartaCabinetView
        private var timer: Timer?
        private var captured = false

        init(_ parent: ObrkartaCabinetView) { self.parent = parent }

        func startPolling(_ webView: WKWebView) {
            timer?.invalidate()
            timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self, weak webView] _ in
                guard let self, let webView, !self.captured else { return }
                webView.evaluateJavaScript(Self.captureJS) { result, _ in
                    guard let text = result as? String, !text.isEmpty,
                          let data = text.data(using: .utf8),
                          let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                          let token = object["token"] as? String, !token.isEmpty,
                          let device = object["deviceId"] as? String, !device.isEmpty else { return }
                    self.captured = true
                    self.timer?.invalidate()
                    DispatchQueue.main.async { self.parent.onSession(token, device) }
                }
            }
        }

        func stopPolling() { timer?.invalidate(); timer = nil }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            if let url = webView.url, url.path.contains("obrkarta") {
                webView.evaluateJavaScript("document.documentElement.style.webkitTextSizeAdjust='100%'", completionHandler: nil)
            }
        }

        private static let captureJS = """
        (function() {
          try {
            function asText(value) {
              if (typeof value === 'string') return value;
              if (typeof value === 'number' && isFinite(value)) return String(value);
              return '';
            }
            var keys = ['_obrazAccessToken', '_obrAccessToken'];
            try {
              for (var i = 0; i < localStorage.length; i++) {
                var k = localStorage.key(i);
                if (k && keys.indexOf(k) < 0) keys.push(k);
              }
            } catch (e) {}
            for (var j = 0; j < keys.length; j++) {
              var key = keys[j];
              if (!key) continue;
              var raw = null;
              try { raw = localStorage.getItem(key); } catch (e) { continue; }
              if (!raw || raw.indexOf('token') < 0) continue;
              try {
                var value = JSON.parse(raw);
                if (!value || typeof value !== 'object') continue;
                var token = asText(value.token || value.accessToken || value.access_token);
                var device = asText(value.deviceId || value.device_id || value.deviceID);
                if (token && device) return JSON.stringify({ token: token, deviceId: device });
              } catch (e) {}
            }
          } catch (e) {}
          return '';
        })()
        """
    }
}

struct ObrkartaCabinetSheet: View {
    let url: URL
    let onCaptured: (String, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var title = "Обркарта"

    var body: some View {
        NavigationStack {
            ObrkartaCabinetView(
                url: url,
                onSession: { token, device in
                    onCaptured(token, device)
                    dismiss()
                },
                onClose: { dismiss() }
            )
            .ignoresSafeArea(edges: .bottom)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Закрыть") { dismiss() } }
            }
        }
    }
}

// MARK: - Секция для экрана питания

struct ObrkartaSection: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.openURL) private var openURL
    @State private var children: [ObrkartaChild] = []
    @State private var loading = false
    @State private var error: String?
    @State private var showCabinet = false
    @State private var didLoad = false

    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "creditcard.fill")
                    .foregroundStyle(palette.primary)
                    .frame(width: 38, height: 38)
                    .background(palette.primary.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Обркарта").font(.headline)
                    Text("Школьная карта питания и прохода").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }

            if !ObrkartaSession.hasSession {
                Text("Войдите в личный кабинет Обркарты — баланс и карты подтянутся автоматически. Платёжные данные вводятся на защищённой странице и приложением не сохраняются.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button {
                    showCabinet = true
                } label: {
                    Label("Войти в личный кабинет", systemImage: "person.crop.circle.badge.checkmark")
                        .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            } else {
                if loading && children.isEmpty {
                    HStack(spacing: 10) { ProgressView(); Text("Загружаем Обркарту…").font(.footnote).foregroundStyle(.secondary) }
                } else if let error {
                    Text(error).font(.footnote).foregroundStyle(.red)
                    Button("Повторить") { Task { await load() } }.buttonStyle(.bordered)
                } else if children.isEmpty {
                    Text("В аккаунте Обркарты пока нет привязанных карт.").font(.footnote).foregroundStyle(.secondary)
                } else {
                    ForEach(children) { child in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(child.displayName).font(.subheadline.weight(.semibold))
                                Spacer()
                                Text(child.balanceText).font(.subheadline.bold().monospacedDigit()).foregroundStyle(palette.primary)
                            }
                            if let card = child.primaryCard, let number = card.number, !number.isEmpty {
                                Text("Карта · \(number)").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(palette.surfaceContainerHigh.opacity(0.7), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }
                HStack(spacing: 8) {
                    Button {
                        if let url = URL(string: "https://lk.obrkarta.ru/replenish-obrcard") { openURL(url) }
                    } label: { Label("Пополнить", systemImage: "plus").font(.caption.weight(.semibold)) }
                        .buttonStyle(.borderedProminent)
                    Button {
                        Task { await load() }
                    } label: { Label("Обновить", systemImage: "arrow.clockwise").font(.caption.weight(.semibold)) }
                        .buttonStyle(.bordered)
                    Button(role: .destructive) {
                        ObrkartaSession.clear()
                        children = []
                        error = nil
                    } label: { Label("Выйти", systemImage: "rectangle.portrait.and.arrow.right").font(.caption.weight(.semibold)) }
                        .buttonStyle(.bordered)
                }
            }
            if let error, !ObrkartaSession.hasSession { Text(error).font(.footnote).foregroundStyle(.red) }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surfaceContainerLow, in: ExpressiveShapes.card)
        .task {
            if ObrkartaSession.hasSession && !didLoad { didLoad = true; await load() }
        }
        .sheet(isPresented: $showCabinet) {
            if let url = URL(string: "https://lk.obrkarta.ru") {
                ObrkartaCabinetSheet(url: url) { token, device in
                    ObrkartaSession.save(token: token, deviceId: device)
                    didLoad = true
                    Task { await load() }
                }
            }
        }
    }

    private func load() async {
        loading = true; error = nil
        defer { loading = false }
        do {
            children = try await ObrkartaAPI.fetchChildren()
        } catch ObrkartaError.requiresLogin {
            ObrkartaSession.clear()
            children = []
            error = ObrkartaError.requiresLogin.errorDescription
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}
