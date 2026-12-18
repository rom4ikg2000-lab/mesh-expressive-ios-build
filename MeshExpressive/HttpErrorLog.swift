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
    private var lastRecord: [String: Date] = [:]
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
        // Один и тот же path+status чаще раза в минуту (поллинг, повторы) —
        // дубликат: не захламляем журнал и не дёргаем баннер.
        let dedupeKey = "\(max(status, 0))|\(path)"
        let now = Date()
        if let previous = lastRecord[dedupeKey], now.timeIntervalSince(previous) < 60 { return }
        lastRecord[dedupeKey] = now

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


/// Разовый диагностический тур «по всем разделам»: с живой сессией приложения
/// обходим все основные экраны-эндпоинты, результаты пишем в probe-report.json.
/// Ошибки (>=400) параллельно попадают в пользовательский журнал HttpErrorLog.
@MainActor
enum APIProbe {
    struct Result: Codable {
        let label: String
        let path: String
        let status: Int
        let ok: Bool
        let ms: Int
        let note: String
    }

    static func run(_ diary: Diary) async {
        var results: [Result] = []
        let dayFormat = DateFormatter()
        dayFormat.locale = Locale(identifier: "en_US_POSIX")
        dayFormat.dateFormat = "yyyy-MM-dd"
        let today = dayFormat.string(from: Date())
        let weekEnd = dayFormat.string(from: Calendar.current.date(byAdding: .day, value: 7, to: Date()) ?? Date())
        let monthAgo = dayFormat.string(from: Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date())

        func probe(_ label: String, _ path: String, method: String = "GET",
                   query: [URLQueryItem] = [], headers: [String: String] = [:], body: Data? = nil) async {
            let start = Date()
            do {
                let (_, http) = try await diary.requestData(path, method: method, queryItems: query, headers: headers, body: body)
                results.append(Result(label: label, path: path, status: http.statusCode,
                                      ok: (200...299).contains(http.statusCode),
                                      ms: Int(Date().timeIntervalSince(start) * 1000), note: "OK"))
            } catch let error as AuthError {
                let status = status(of: error)
                results.append(Result(label: label, path: path, status: status, ok: false,
                                      ms: Int(Date().timeIntervalSince(start) * 1000),
                                      note: error.localizedDescription))
            } catch {
                results.append(Result(label: label, path: path, status: 0, ok: false,
                                      ms: Int(Date().timeIntervalSince(start) * 1000),
                                      note: NetworkErrorMessage.describe(error)))
            }
        }

        func jsonProbe(_ label: String, _ path: String, query: [String: String] = [:]) async -> [String: Any]? {
            let start = Date()
            do {
                let (data, http) = try await diary.requestData(path, queryItems: query.map { URLQueryItem(name: $0.key, value: $0.value) })
                results.append(Result(label: label, path: path, status: http.statusCode,
                                      ok: (200...299).contains(http.statusCode),
                                      ms: Int(Date().timeIntervalSince(start) * 1000), note: "OK"))
                let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
                return json ?? [:]
            } catch let error as AuthError {
                results.append(Result(label: label, path: path, status: status(of: error), ok: false,
                                      ms: Int(Date().timeIntervalSince(start) * 1000),
                                      note: error.localizedDescription))
                return nil
            } catch {
                results.append(Result(label: label, path: path, status: 0, ok: false,
                                      ms: Int(Date().timeIntervalSince(start) * 1000),
                                      note: NetworkErrorMessage.describe(error)))
                return nil
            }
        }

        // 1. Профиль и ученики
        let acl = await jsonProbe("Профиль (ACL)", "/api/ej/acl/v1/mod-acl/users/profile_info")
        let profile = await jsonProbe("Профиль", "/api/family/mobile/v1/profile")
        var guid = ""
        var studentID = ""
        var classUnitID = ""
        func jsonInt(_ any: Any?) -> Int64 {
            if let v = any as? Int64 { return v }
            if let v = any as? Int { return Int64(v) }
            if let s = any as? String, let v = Int64(s) { return v }
            return 0
        }
        if let json = profile {
            // Данные ученика с guid/классом живут в children, у "profile" их нет.
            let student = (json["children"] as? [[String: Any]])?.first ?? (json["profile"] as? [String: Any])
            if let student {
                studentID = String(jsonInt(student["id"]))
                guid = student["contingent_guid"] as? String ?? ""
                classUnitID = String(jsonInt(student["class_unit_id"]))
            }
        }
        guard !studentID.isEmpty, !guid.isEmpty else {
            writeReport(results)
            return
        }

        // 2. Расписание, уроки, ДЗ, оценки
        _ = await probe("Периоды", "/api/ej/core/family/v1/periods_schedules",
                        query: [URLQueryItem(name: "student_profile_id", value: studentID)])
        let eventsJSON = await jsonProbe("Расписание (неделя)", "/api/eventcalendar/v1/api/events", query: [
            "person_ids": guid, "begin_date": today, "end_date": weekEnd, "expand": "homework,materials,marks"
        ])
        var lessonID = ""
        if let list = eventsJSON?["response"] as? [[String: Any]], let first = list.first {
            if let id = first["id"] as? Int64 { lessonID = String(id) }
            else if let id = first["id"] as? Int { lessonID = String(id) }
            else if let id = first["id"] as? String { lessonID = id }
        }
        if !lessonID.isEmpty {
            await probe("Урок (подробно)", "/api/eventcalendar/v1/api/events/\(lessonID)")
        }
        _ = await probe("Домашние задания", "homeworks/short", query: [
            URLQueryItem(name: "student_id", value: studentID),
            URLQueryItem(name: "from", value: monthAgo),
            URLQueryItem(name: "to", value: weekEnd),
            URLQueryItem(name: "sort_column", value: "date"),
            URLQueryItem(name: "sort_direction", value: "asc")
        ])
        _ = await probe("Оценки", "marks", query: [
            URLQueryItem(name: "student_id", value: studentID),
            URLQueryItem(name: "from", value: monthAgo),
            URLQueryItem(name: "to", value: today)
        ])

        // 3. Рейтинг и геймификация
        if !classUnitID.isEmpty {
            _ = await probe("Рейтинг класса", "/api/ej/rating/v1/rank/class", query: [
                URLQueryItem(name: "personId", value: guid),
                URLQueryItem(name: "classUnitId", value: classUnitID),
                URLQueryItem(name: "date", value: today)
            ])
        }
        let gameJSON = await jsonProbe("Геймификация (профиль)", "/api/gamification/v1/profiles", query: ["personId": guid])
        var gamifID = 0
        if let list = gameJSON?["data"] as? [[String: Any]], let first = list.first {
            gamifID = first["id"] as? Int ?? 0
        }
        if gamifID > 0 {
            await probe("Награды профиля", "/api/gamification/v1/profiles/\(gamifID)/rewards")
            do {
                let items = try await diary.loadTournaments()
                results.append(Result(label: "Турниры", path: "/api/gamification/v1/profiles/\(gamifID)/works", status: 200,
                                      ok: true, ms: 0, note: "OK, турниров: \(items.count)"))
            } catch let error as AuthError {
                results.append(Result(label: "Турниры", path: "/api/gamification/v1/profiles/\(gamifID)/works",
                                      status: status(of: error), ok: false, ms: 0, note: error.localizedDescription))
            } catch {
                results.append(Result(label: "Турниры", path: "/api/gamification/v1/profiles/\(gamifID)/works",
                                      status: 0, ok: false, ms: 0, note: error.localizedDescription))
            }
        }

        // 4. Питание, проходная, портфолио
        let clientArray = "[{\"personId\":\"\(guid)\"}]"
        let clientObject = "{\"personId\":\"\(guid)\"}"
        _ = await probe("Питание (баланс)", "/api/food/meals/v3/clients/balance",
                        query: [URLQueryItem(name: "clientIds", value: clientArray)])
        _ = await probe("Питание (история)", "/api/food/meals/v3/orders", query: [
            URLQueryItem(name: "clientId", value: clientObject),
            URLQueryItem(name: "from", value: monthAgo),
            URLQueryItem(name: "to", value: today),
            URLQueryItem(name: "limit", value: "30")
        ])
        _ = await probe("Питание (меню)", "/api/food/meals/v3/menu/complexes",
                        query: [URLQueryItem(name: "onDate", value: today), URLQueryItem(name: "personId", value: guid)])
        _ = await probe("Проходная (входы)", "/api/pass/entrances/v1/visit_durations", query: [
            URLQueryItem(name: "personId", value: guid),
            URLQueryItem(name: "from", value: monthAgo),
            URLQueryItem(name: "to", value: today)
        ])
        _ = await probe("Портфолио (награды)", "/api/portfolio/app/persons/\(guid)/rewards/list",
                        query: [URLQueryItem(name: "size", value: "50")])
        _ = await probe("Портфолио (события)", "/api/portfolio/app/persons/\(guid)/events/list",
                        query: [URLQueryItem(name: "size", value: "50")])

        // 5. Прочее: медицина, настройки, аватар
        _ = await probe("Мед. рекомендации", "/api/ej/core/family/v1/emias_medical_recommendations", query: [
            URLQueryItem(name: "person_ids", value: guid),
            URLQueryItem(name: "start_date", value: monthAgo),
            URLQueryItem(name: "end_date", value: today),
            URLQueryItem(name: "page", value: "0"),
            URLQueryItem(name: "per_page", value: "50")
        ], headers: ["client-type": "diary-mobile"])
        _ = await probe("Настройки округления", "/api/ej/core/family/v1/school_settings/rounding_limits")
        _ = await probe("Аватар", "/api/avatarmanagement/v1/\(guid)")

        writeReport(results)
    }

    private static func status(of error: AuthError) -> Int {
        if case let .serverDetail(code, _) = error { return code }
        return 0
    }

    private static func writeReport(_ results: [Result]) {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("probe-report.json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(results) {
            try? data.write(to: url, options: .atomic)
        }
    }
}
