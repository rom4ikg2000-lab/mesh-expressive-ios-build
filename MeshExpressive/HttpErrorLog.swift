import SwiftUI
import Foundation

struct HttpErrorEvent: Identifiable, Codable {
    let id: UUID
    let timestamp: Date
    let status: Int
    let method: String
    let path: String
    let message: String
    let detail: String
    var screenshot: String?
    var isNetwork: Bool { status == 0 }

    var statusTitle: String { isNetwork ? "СЕТЬ" : "HTTP \(status)" }

    var shortPath: String {
        let components = path.split(separator: "/").map(String.init)
        return components.count > 2 ? "/" + components.suffix(3).joined(separator: "/") : path
    }
}

/// Журнал HTTP-ошибок «глазами пользователя»: код, что увидел человек,
/// и скриншот экрана в момент ошибки. Хранится в Documents как JSON.
@MainActor final class HttpErrorLog: ObservableObject {
    static let shared = HttpErrorLog()

    @Published var events: [HttpErrorEvent] = []
    private var lastCapture: [Int: Date] = [:]
    private static let maxEvents = 200

    private var file: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("http-error-log.json")
    }

    private init() { load() }

    func record(
        status: Int,
        method: String,
        path: String,
        detail: String = "",
        message: String,
        capture: Bool = true
    ) {
        let event = HttpErrorEvent(
            id: UUID(),
            timestamp: Date(),
            status: status,
            method: method,
            path: path,
            message: message,
            detail: String(detail.prefix(600)),
            screenshot: nil
        )
        var shouldCapture = false
        if capture {
            let now = Date()
            let key = max(status, 0)
            let previous = lastCapture[key] ?? Date.distantPast
            if now.timeIntervalSince(previous) > 45 || events.isEmpty {
                lastCapture[key] = now
                shouldCapture = true
            }
        }
        events.insert(event, at: 0)
        if events.count > Self.maxEvents { events = Array(events.prefix(Self.maxEvents)) }
        save()

        // Скриншот с небольшой задержкой: UI успевает показать сообщение об ошибке.
        if shouldCapture {
            let id = event.id
            let label = "http-\(status == 0 ? "network" : String(status))"
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 450_000_000)
                guard let url = ScreenCapture.capture(label: label) else { return }
                if let index = self.events.firstIndex(where: { $0.id == id }) {
                    self.events[index].screenshot = url.lastPathComponent
                    self.save()
                }
            }
        }
    }

    func clear() {
        events = []
        lastCapture = [:]
        try? FileManager.default.removeItem(at: file)
        for url in ScreenCapture.files where url.lastPathComponent.contains("http-") {
            try? FileManager.default.removeItem(at: url)
        }
    }

    var exportFile: URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("mesh-http-errors.json")
        let data = try? JSONEncoder().encode(events)
        try? data?.write(to: url, options: .atomic)
        return url
    }

    private func load() {
        guard let data = try? Data(contentsOf: file),
              let decoded = try? JSONDecoder().decode([HttpErrorEvent].self, from: data) else { return }
        events = decoded
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(events) else { return }
        try? data.write(to: file, options: .atomic)
    }
}


/// Разовый диагностический пробы: реальные запросы к сервисам, ответы которых
/// попадают в тот же журнал и через тот же пользовательский путь.
enum APIProbe {
    static func run() async {
        let targets: [(String, String)] = [
            ("GET", "https://app.obrkarta.ru/api/family/mobile/v1/profile"),
            ("GET", "https://ms-edu.tatar.ru/api/family/mobile/v1/profile"),
            ("GET", "https://school.mos.ru/api/family/mobile/v1/diagnostic-no-such-endpoint")
        ]
        for (method, raw) in targets {
            guard let url = URL(string: raw) else { continue }
            var request = URLRequest(url: url)
            request.httpMethod = method
            request.timeoutInterval = 15
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                let detail = String(data: data, encoding: .utf8) ?? ""
                let message = AuthError.serverDetail(status, detail).errorDescription ?? "HTTP \(status)"
                await MainActor.run {
                    HttpErrorLog.shared.record(status: status, method: method, path: raw, detail: detail, message: message)
                }
            } catch {
                await MainActor.run {
                    HttpErrorLog.shared.record(status: 0, method: method, path: raw, message: NetworkErrorMessage.describe(error))
                }
            }
        }
    }
}
