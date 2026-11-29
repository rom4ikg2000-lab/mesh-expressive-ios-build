import SwiftUI
import CryptoKit

struct Student: Decodable, Identifiable {
    let id: Int64
    let first_name: String?
    let last_name: String?
    let class_name: String?
    let contingent_guid: String?
    let class_unit_id: Int64?
    var title: String { [first_name, last_name].compactMap { $0 }.joined(separator: " ") }
}
struct ProfileResponse: Decodable { let profile: Student?; let children: [Student]? }
struct Lesson: Decodable, Identifiable {
    let id: Int64
    let subject_name: String?
    let begin_time: String?
    let end_time: String?
    let room_name: String?
}
struct Homework: Decodable, Identifiable {
    let homework_entry_student_id: Int64?
    let subject_name: String?
    let description: String?
    let date: String?
    let is_done: Bool?
    var id: Int64 { homework_entry_student_id ?? 0 }
}
struct Mark: Decodable, Identifiable {
    let id: Int64
    let value: String?
    let subject_name: String?
    let date: String?
    let control_form_name: String?
    let weight: Double?
}
struct SubjectAverage: Decodable, Identifiable {
    let subject_id: Int64?
    let subject_name: String?
    let average: String?
    let count: Int?
    let marks: [Mark]?
    var id: String { "\(subject_id ?? 0)-\(subject_name ?? "")" }
}
struct AttendanceDay: Decodable, Identifiable {
    let date: String
    let summary: String?
    let description: String?
    var id: String { date }
}
struct AttendanceResponse: Decodable { let attendance: [AttendanceDay]? }
struct VisitResponse: Decodable { let payload: [VisitDay]? }
struct VisitDay: Decodable, Identifiable { let date: String; let visits: [Visit]?; var id: String { date } }
struct Visit: Decodable { let `in`: String?; let out: String?; let duration: String? }
struct PortfolioResponse: Decodable { let data: [PortfolioItem]? }
struct PortfolioItem: Decodable, Identifiable { let id: Int64; let name: String?; let description: String?; let date: String?; let startDate: String? }
struct MealBalance: Decodable { let balance: Int?; let expenseConstraints: MealLimit? }
struct MealLimit: Decodable { let expenseDayLimit: Double?; let balanceThreshold: Double? }
struct MealOrderResponse: Decodable { let orders: [MealOrder]? }
struct MealOrder: Decodable, Identifiable { let orderId: Int64?; let createdAt: String?; let price: Int?; let totalPrice: Int?; let items: [MealOrderItem]?; var id: Int64 { orderId ?? 0 } }
struct MealOrderItem: Decodable { let complex: MealDish?; let dish: MealDish? }
struct MealDish: Decodable { let name: String?; let price: Int? }
struct ClassRank: Decodable, Identifiable {
    let personId: String?
    let rank: ClassRankDetail?
    var id: String { personId ?? UUID().uuidString }
}
struct ClassRankDetail: Decodable { let rankPlace: Int?; let averageMarkFive: Double?; let rankStatus: String? }
struct Payload<T: Decodable>: Decodable { let payload: [T]? }

@MainActor final class Diary: ObservableObject {
    @Published var token: String? = SecureStore.load("mesh_token")
    @Published var error: String?
    @Published var busy = false
    @Published var offline = false
    @Published var students: [Student] = []
    @Published var student: Student?
    @Published var lessons: [Lesson] = []
    @Published var homeworks: [Homework] = []
    @Published var marks: [Mark] = []
    @Published var subjects: [SubjectAverage] = []
    @Published var attendance: [AttendanceDay] = []
    @Published var visits: [VisitDay] = []
    @Published var rewards: [PortfolioItem] = []
    @Published var events: [PortfolioItem] = []
    @Published var mealBalance: MealBalance?
    @Published var mealOrders: [MealOrder] = []
    @Published var ranks: [ClassRank] = []
    @Published var servicesErrors: [String: String] = [:]
    @Published var additionalError: String?
    @Published var date = Date()
    private let auth = MeshAuth()
    private var refreshTask: Task<String, Error>?
    private var profileID = SecureStore.load("profile_id") ?? "0"
    private let formatter: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; return f }()

    func login() async {
        busy = true; error = nil; defer { busy = false }
        do { token = try await auth.login(); profileID = SecureStore.load("profile_id") ?? "0"; try await loadProfile() }
        catch { self.error = error.localizedDescription }
    }
    func logout() {
        for key in ["mesh_token", "profile_id", "mesh_refresh", "mos_refresh", "client_id", "client_secret"] { SecureStore.delete(key) }
        try? FileManager.default.removeItem(at: cacheDirectory)
        token = nil; students = []; student = nil; lessons = []; homeworks = []; marks = []; subjects = []; attendance = []; visits = []; rewards = []; events = []; mealBalance = nil; mealOrders = []; ranks = []; servicesErrors = [:]; error = nil; offline = false
    }
    private var cacheDirectory: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("diary-cache", isDirectory: true) }
    private func cacheURL(_ url: URL) -> URL {
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let sortedItems = components?.queryItems?.sorted { ($0.name, $0.value ?? "") < ($1.name, $1.value ?? "") }
        components?.queryItems = sortedItems
        let identity = (url.path.hasSuffix("/profile") ? "profile" : profileID) + "|" + (components?.string ?? url.absoluteString)
        let digest = SHA256.hash(data: Data(identity.utf8)).map { String(format: "%02x", $0) }.joined()
        return cacheDirectory.appendingPathComponent(digest)
    }
    private func cache(_ data: Data, for url: URL) {
        do {
            try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
            try data.write(to: cacheURL(url), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch { /* A cache failure must not affect a successful server request. */ }
    }
    private func get<T: Decodable>(_ path: String, query: [String: String] = [:]) async throws -> T {
        guard let token else { throw AuthError.missingToken }
        let absolutePath = path.hasPrefix("/") ? path : "/api/family/mobile/v1/" + path
        var components = URLComponents(string: "https://school.mos.ru" + absolutePath)!
        components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = components.url else { throw AuthError.invalidResponse }
        var req = URLRequest(url: url)
        req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        req.setValue(profileID, forHTTPHeaderField: "Profile-Id")
        req.setValue("familymp", forHTTPHeaderField: "x-mes-subsystem")
        req.setValue("diary-mobile", forHTTPHeaderField: "client-type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("ru", forHTTPHeaderField: "Accept-Language")
        if path.hasPrefix("/api/portfolio/") { req.setValue("aupd_current_role=4:2", forHTTPHeaderField: "Cookie") }
        let rowDigits = profileID + (query["student_id"] ?? "")
        let rowLimit = rowDigits.compactMap { $0.wholeNumberValue }.reduce(0, +)
        req.setValue(profileID == "0" && query["student_id"] == nil ? "" : String(rowLimit), forHTTPHeaderField: "x-row-limit")
        var data: Data
        var response: URLResponse
        do { (data, response) = try await URLSession.shared.data(for: req) }
        catch {
            if let network = error as? URLError, [.notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed].contains(network.code), let stored = try? Data(contentsOf: cacheURL(url)) {
                let decoded = try JSONDecoder().decode(T.self, from: stored)
                offline = true
                return decoded
            }
            throw error
        }
        if (response as? HTTPURLResponse)?.statusCode == 401 {
            let task: Task<String, Error>
            if let existing = refreshTask { task = existing }
            else { task = Task { try await auth.refresh() }; refreshTask = task }
            do {
                let newToken = try await task.value
                refreshTask = nil; self.token = newToken
                req.setValue("Bearer " + newToken, forHTTPHeaderField: "Authorization")
                (data, response) = try await URLSession.shared.data(for: req)
            } catch { refreshTask = nil; throw error }
        }
        guard let http = response as? HTTPURLResponse else { throw AuthError.invalidResponse }
        guard (200...299).contains(http.statusCode) else { throw AuthError.server(http.statusCode) }
        let decoded = try JSONDecoder().decode(T.self, from: data)
        cache(data, for: url)
        return decoded
    }
    func loadProfile() async throws {
        let result: ProfileResponse = try await get("profile")
        if let profile = result.profile { profileID = String(profile.id); try SecureStore.save(profileID, key: "profile_id") }
        students = result.children ?? []
        student = students.first ?? result.profile
        guard student != nil else { throw AuthError.invalidResponse }
        await refresh()
    }
    func refresh() async {
        guard let student else { return }
        busy = true; error = nil; offline = false; defer { busy = false }
        let day = formatter.string(from: date), id = String(student.id)
        let start = formatter.string(from: Calendar.current.date(byAdding: .day, value: -30, to: date) ?? date)
        let end = formatter.string(from: Calendar.current.date(byAdding: .day, value: 30, to: date) ?? date)
        var errors: [String] = []
        do { lessons = try await get("lesson_schedule_items", query: ["student_id": id, "person_id": id, "date": day]) }
        catch { errors.append("Расписание: \(error.localizedDescription)") }
        do { let result: Payload<Homework> = try await get("homeworks/short", query: ["student_id": id, "from": start, "to": end, "sort_column": "date", "sort_direction": "asc"]); homeworks = result.payload ?? [] }
        catch { errors.append("Задания: \(error.localizedDescription)") }
        do { let result: Payload<Mark> = try await get("marks", query: ["student_id": id, "from": start, "to": end]); marks = result.payload ?? [] }
        catch { errors.append("Оценки: \(error.localizedDescription)") }
        do { let result: Payload<SubjectAverage> = try await get("subject_marks/short", query: ["student_id": id]); subjects = result.payload ?? [] }
        catch { errors.append("Средние оценки: \(error.localizedDescription)") }
        do { let result: AttendanceResponse = try await get("attendance", query: ["student_id": id, "from": start, "to": end]); attendance = result.attendance ?? []; additionalError = nil }
        catch { additionalError = error.localizedDescription }
        self.error = errors.isEmpty ? nil : errors.joined(separator: "\n")
    }
    func setHomeworkDone(_ homework: Homework) async {
        guard let id = homework.homework_entry_student_id, let token else { return }
        var req = URLRequest(url: URL(string: "https://school.mos.ru/api/family/mobile/v1/homeworks/\(id)/done")!)
        req.httpMethod = homework.is_done == true ? "DELETE" : "POST"
        req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        req.setValue(profileID, forHTTPHeaderField: "Profile-Id")
        req.setValue("familymp", forHTTPHeaderField: "x-mes-subsystem")
        req.setValue("diary-mobile", forHTTPHeaderField: "client-type")
        do {
            let (_, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse else { throw AuthError.invalidResponse }
            guard (200...299).contains(http.statusCode) else { throw AuthError.server(http.statusCode) }
            await refresh()
        } catch { self.error = error.localizedDescription }
    }
    func refreshServices() async {
        guard let student else { return }
        guard let guid = student.contingent_guid, !guid.isEmpty else { servicesErrors["identity"] = "Профиль не содержит идентификатор ученика."; return }
        servicesErrors = [:]
        let jsonObject = (try? JSONSerialization.data(withJSONObject: ["personId": guid])).flatMap { String(data: $0, encoding: .utf8) } ?? ""
        let jsonArray = (try? JSONSerialization.data(withJSONObject: [["personId": guid]])).flatMap { String(data: $0, encoding: .utf8) } ?? ""
        let start = formatter.string(from: Calendar.current.date(byAdding: .day, value: -30, to: date) ?? date)
        let end = formatter.string(from: date)
        do { let result: VisitResponse = try await get("/api/pass/entrances/v1/visit_durations", query: ["personId": guid, "from": start, "to": end]); visits = result.payload ?? [] }
        catch { servicesErrors["visits"] = error.localizedDescription }
        do { let result: PortfolioResponse = try await get("/api/portfolio/app/persons/\(guid)/rewards/list", query: ["size": "50"]); rewards = result.data ?? [] }
        catch { servicesErrors["rewards"] = error.localizedDescription }
        do { let result: PortfolioResponse = try await get("/api/portfolio/app/persons/\(guid)/events/list", query: ["size": "50"]); events = result.data ?? [] }
        catch { servicesErrors["events"] = error.localizedDescription }
        do { let result: [MealBalance] = try await get("/api/food/meals/v3/clients/balance", query: ["clientIds": jsonArray]); mealBalance = result.first }
        catch { servicesErrors["meals"] = error.localizedDescription }
        do { let result: MealOrderResponse = try await get("/api/food/meals/v3/orders", query: ["clientId": jsonObject, "from": start, "to": end]); mealOrders = result.orders ?? [] }
        catch { servicesErrors["orders"] = error.localizedDescription }
        if let classId = student.class_unit_id, classId > 0 {
            do { ranks = try await get("/api/ej/rating/v1/rank/class", query: ["personId": guid, "classUnitId": String(classId), "date": end]) }
            catch { servicesErrors["rank"] = error.localizedDescription }
        } else { servicesErrors["rank"] = "В профиле отсутствует идентификатор класса." }
    }
}

@main struct MeshExpressiveApp: App {
    @StateObject private var diary = Diary()
    var body: some Scene { WindowGroup { ContentView().environmentObject(diary) } }
}
struct ContentView: View {
    @EnvironmentObject var diary: Diary
    var body: some View {
        Group {
            if diary.token == nil {
                VStack(spacing: 20) {
                    Image(systemName: "book.closed.fill").font(.system(size: 55)).foregroundStyle(.indigo)
                    Text("Дневник").font(.largeTitle.bold())
                    Text("Войдите через mos.ru, чтобы открыть свой дневник МЭШ.").multilineTextAlignment(.center).foregroundStyle(.secondary)
                    Button("Войти через mos.ru") { Task { await diary.login() } }.buttonStyle(.borderedProminent).controlSize(.large).disabled(diary.busy)
                    if diary.busy { ProgressView() }
                    if let error = diary.error { Text(error).foregroundStyle(.red).font(.footnote) }
                }.padding(32)
            } else {
                TabView {
                    NavigationStack {
                        List {
                            DatePicker("Дата", selection: $diary.date, displayedComponents: .date).onChange(of: diary.date) { _ in Task { await diary.refresh() } }
                            if diary.lessons.isEmpty && !diary.busy { Text("Нет занятий за выбранный день").foregroundStyle(.secondary) }
                            ForEach(diary.lessons) { lesson in VStack(alignment: .leading, spacing: 5) { Text(lesson.subject_name ?? "Урок").font(.headline); Text([lesson.begin_time, lesson.end_time, lesson.room_name].compactMap { $0 }.joined(separator: "  ")).font(.subheadline).foregroundStyle(.secondary) } }
                        }.navigationTitle("Расписание").refreshable { await diary.refresh() }
                    }.tabItem { Label("Расписание", systemImage: "calendar") }
                    NavigationStack {
                        List(diary.homeworks) { homework in HStack(alignment: .top) { VStack(alignment: .leading, spacing: 5) { Text(homework.subject_name ?? "Задание").font(.headline); if let text = homework.description { Text(text) }; Text([homework.date, homework.is_done == true ? "Выполнено" : nil].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary) }; Spacer(); if homework.homework_entry_student_id != nil { Button { Task { await diary.setHomeworkDone(homework) } } label: { Image(systemName: homework.is_done == true ? "checkmark.circle.fill" : "circle").font(.title2) }.buttonStyle(.plain).accessibilityLabel(homework.is_done == true ? "Отметить невыполненным" : "Отметить выполненным") } } }.navigationTitle("Задания").refreshable { await diary.refresh() }
                    }.tabItem { Label("Задания", systemImage: "checklist") }
                    NavigationStack {
                        List {
                            if !diary.subjects.isEmpty { Section("Предметы") { ForEach(diary.subjects) { subject in NavigationLink { SubjectDetail(subject: subject) } label: { HStack { Text(subject.subject_name ?? "Предмет"); Spacer(); Text(subject.average ?? "—").foregroundStyle(.secondary) } } } } }
                            Section("Последние оценки") { ForEach(diary.marks) { mark in HStack { Text(mark.value ?? "—").font(.title2.bold()).foregroundStyle(.indigo).frame(width: 40); VStack(alignment: .leading) { Text(mark.subject_name ?? "Предмет"); Text([mark.date, mark.control_form_name].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary) } } } }
                        }.navigationTitle("Оценки").refreshable { await diary.refresh() }
                    }.tabItem { Label("Оценки", systemImage: "star") }
                    NavigationStack {
                        Form {
                            NavigationLink("Посещаемость") { AttendanceView() }
                            NavigationLink("Проходы в школу") { VisitsView() }
                            NavigationLink("Питание") { MealsView() }
                            NavigationLink("Портфолио") { PortfolioView() }
                            NavigationLink("Рейтинг класса") { RankView() }
                            if diary.students.count > 1 { Picker("Ученик", selection: Binding(get: { diary.student?.id ?? 0 }, set: { id in diary.student = diary.students.first { $0.id == id }; Task { await diary.refresh() } })) { ForEach(diary.students) { Text($0.title).tag($0.id) } } }
                            if let student = diary.student { LabeledContent("Ученик", value: student.title); if let grade = student.class_name { LabeledContent("Класс", value: grade) } }
                            if let error = diary.error { Text(error).foregroundStyle(.red) }
                            if diary.offline { Text("Нет сети: показаны сохранённые данные.").foregroundStyle(.secondary) }
                            Button("Обновить") { Task { if diary.student == nil { do { try await diary.loadProfile() } catch { diary.error = error.localizedDescription } } else { await diary.refresh() } } }
                            Button("Выйти", role: .destructive) { diary.logout() }
                        }.navigationTitle("Профиль")
                    }.tabItem { Label("Профиль", systemImage: "person") }
                }.task { if diary.student == nil { do { try await diary.loadProfile() } catch { diary.error = error.localizedDescription } } }
            }
        }.tint(.indigo)
    }
}
struct AttendanceView: View {
    @EnvironmentObject var diary: Diary
    var body: some View {
        List {
            if let message = diary.additionalError { Text(message).foregroundStyle(.red) }
            if diary.attendance.isEmpty && diary.additionalError == nil { Text("Нет записей за выбранный период").foregroundStyle(.secondary) }
            ForEach(diary.attendance) { day in VStack(alignment: .leading, spacing: 4) { Text(day.date).font(.headline); if let summary = day.summary { Text(summary) }; if let detail = day.description { Text(detail).foregroundStyle(.secondary) } } }
        }.navigationTitle("Посещаемость").refreshable { await diary.refresh() }
    }
}
struct VisitsView: View {
    @EnvironmentObject var diary: Diary
    var body: some View {
        List {
            if let error = diary.servicesErrors["identity"] ?? diary.servicesErrors["visits"] { Text(error).foregroundStyle(.red) }
            ForEach(diary.visits) { day in Section(day.date) { ForEach(Array((day.visits ?? []).enumerated()), id: \.offset) { _, visit in VStack(alignment: .leading) { if let entry = visit.in { Text("Вход: \(entry)") }; if let exit = visit.out { Text("Выход: \(exit)") }; if let duration = visit.duration { Text("Время в школе: \(duration)").foregroundStyle(.secondary) } } } } }
        }.navigationTitle("Проходы").task { await diary.refreshServices() }.refreshable { await diary.refreshServices() }
    }
}
struct MealsView: View {
    @EnvironmentObject var diary: Diary
    var body: some View {
        List {
            if let error = diary.servicesErrors["identity"] ?? diary.servicesErrors["meals"] { Text(error).foregroundStyle(.red) }
            if let balance = diary.mealBalance?.balance { LabeledContent("Баланс", value: String(format: "%.2f ₽", Double(balance) / 100)) }
            if let limit = diary.mealBalance?.expenseConstraints?.expenseDayLimit { LabeledContent("Лимит в день", value: String(format: "%.2f ₽", limit)) }
            Section("Покупки") {
                if let error = diary.servicesErrors["orders"] { Text(error).foregroundStyle(.red) }
                ForEach(diary.mealOrders) { order in VStack(alignment: .leading, spacing: 4) { Text(order.items?.first?.complex?.name ?? order.items?.first?.dish?.name ?? "Покупка"); if let amount = order.price ?? order.totalPrice { Text(String(format: "%.2f ₽", Double(amount) / 100)).foregroundStyle(.secondary) }; if let date = order.createdAt { Text(date).font(.caption).foregroundStyle(.secondary) } } }
            }
        }.navigationTitle("Питание").task { await diary.refreshServices() }.refreshable { await diary.refreshServices() }
    }
}
struct PortfolioView: View {
    @EnvironmentObject var diary: Diary
    var body: some View {
        List {
            if let error = diary.servicesErrors["identity"] { Text(error).foregroundStyle(.red) }
            Section("Достижения") { if let error = diary.servicesErrors["rewards"] { Text(error).foregroundStyle(.red) }; ForEach(diary.rewards) { item in portfolioRow(item) } }
            Section("Мероприятия") { if let error = diary.servicesErrors["events"] { Text(error).foregroundStyle(.red) }; ForEach(diary.events) { item in portfolioRow(item) } }
        }.navigationTitle("Портфолио").task { await diary.refreshServices() }.refreshable { await diary.refreshServices() }
    }
    private func portfolioRow(_ item: PortfolioItem) -> some View {
        VStack(alignment: .leading, spacing: 4) { Text(item.name ?? "Без названия").font(.headline); if let text = item.description { Text(text) }; if let date = item.date ?? item.startDate { Text(date).font(.caption).foregroundStyle(.secondary) } }
    }
}
struct RankView: View {
    @EnvironmentObject var diary: Diary
    var body: some View {
        List {
            if let error = diary.servicesErrors["identity"] ?? diary.servicesErrors["rank"] { Text(error).foregroundStyle(.red) }
            ForEach(Array(diary.ranks.enumerated()), id: \.offset) { index, item in
                HStack {
                    Text(item.rank?.rankPlace.map(String.init) ?? "—").font(.headline).frame(width: 35)
                    VStack(alignment: .leading) { Text(item.personId == diary.student?.contingent_guid ? "Вы" : "Ученик \(index + 1)"); if let average = item.rank?.averageMarkFive { Text(String(format: "Средний балл: %.2f", average)).font(.caption).foregroundStyle(.secondary) } }
                }
            }
        }.navigationTitle("Рейтинг класса").task { await diary.refreshServices() }.refreshable { await diary.refreshServices() }
    }
}
struct SubjectDetail: View {
    let subject: SubjectAverage
    @State private var target = 4.5
    private var projection: String {
        let values = (subject.marks ?? []).compactMap { mark -> (Double, Double)? in
            guard let text = mark.value, let value = Double(text.replacingOccurrences(of: ",", with: ".")), (1...5).contains(value) else { return nil }
            let weight = mark.weight ?? 1
            return weight > 0 ? (value, weight) : nil
        }
        guard !values.isEmpty else { return "Для расчёта нужны числовые оценки." }
        let weightedSum = values.reduce(0) { $0 + $1.0 * $1.1 }
        let totalWeight = values.reduce(0) { $0 + $1.1 }
        guard weightedSum / totalWeight < target else { return "Целевой средний балл уже достигнут." }
        let n = Int(ceil((target * totalWeight - weightedSum) / (5 - target)))
        return "Потребуется пятёрок с весом 1: \(n)."
    }
    var body: some View {
        List {
            Section("Успеваемость") {
                LabeledContent("Средний балл", value: subject.average ?? "—")
                if let count = subject.count { LabeledContent("Оценок", value: String(count)) }
            }
            Section("Оценки") { ForEach(subject.marks ?? []) { mark in HStack { Text(mark.value ?? "—").bold(); Spacer(); Text(mark.date ?? "").foregroundStyle(.secondary) } } }
            Section("Калькулятор") {
                Stepper("Цель: \(target, specifier: "%.1f")", value: $target, in: 2.0...4.9, step: 0.1)
                Text(projection).font(.subheadline).foregroundStyle(.secondary)
            }
        }.navigationTitle(subject.subject_name ?? "Предмет")
    }
}

