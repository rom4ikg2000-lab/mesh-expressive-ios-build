import SwiftUI

enum WorkGroup: String { case available = "ACCESSIBLE", won = "WON" }
enum GameWorkStatus { case incomplete, pending, completed }
struct WorkPage: Decodable { let content: [GameWork] }
struct GameWork: Decodable, Identifiable {
    let id: String
    let name, title, description: String?
    let points, coinsCount: Int?
    let isPointsAvailable: Bool?
    let state: String?
    let isCompleted: Bool?
    let workSubType: WorkSubType?
    let materials: [Material]?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Сервер отдаёт числа то числом, то строкой — жёсткий декодинг падал
        // с «Данные не удалось прочитать, так как они имеют неверный формат».
        id = GameWork.flexString(c, .id) ?? UUID().uuidString
        name = GameWork.flexString(c, .name)
        title = GameWork.flexString(c, .title)
        description = GameWork.flexString(c, .description)
        points = GameWork.flexInt(c, .points)
        coinsCount = GameWork.flexInt(c, .coinsCount)
        isPointsAvailable = GameWork.flexBool(c, .isPointsAvailable)
        state = GameWork.flexString(c, .state)
        isCompleted = GameWork.flexBool(c, .isCompleted)
        workSubType = try? c.decodeIfPresent(WorkSubType.self, forKey: .workSubType)
        materials = try? c.decodeIfPresent([Material].self, forKey: .materials)
    }

    enum CodingKeys: String, CodingKey {
        case id, name, title, description, points, coinsCount, isPointsAvailable, state, isCompleted, workSubType, materials
    }

    static func flexString(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> String? {
        if let v = try? c.decode(String.self, forKey: key) { return v }
        if let v = try? c.decode(Int64.self, forKey: key) { return String(v) }
        if let v = try? c.decode(Double.self, forKey: key) { return String(v) }
        return nil
    }
    static func flexInt(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Int? {
        if let v = try? c.decode(Int.self, forKey: key) { return v }
        if let v = try? c.decode(Double.self, forKey: key) { return Int(v) }
        if let v = try? c.decode(String.self, forKey: key) { return Int(v) ?? (Double(v).flatMap(Int.init)) }
        return nil
    }
    static func flexBool(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Bool? {
        if let v = try? c.decode(Bool.self, forKey: key) { return v }
        if let v = try? c.decode(String.self, forKey: key) { return ["true", "1", "yes"].contains(v.lowercased()) }
        if let v = try? c.decode(Int.self, forKey: key) { return v != 0 }
        return nil
    }
    struct Material: Decodable {
        let externalId, title, name: String?
    }
    struct WorkSubType: Decodable { let id: Int?; let name: String? }
    var label: String { name ?? title ?? "Задание" }
    var status: GameWorkStatus {
        if let state {
            if state == "ACCESSIBLE" && isPointsAvailable == true { return .pending }
            if state == "ACCESSIBLE" && (materials ?? []).contains(where: { !($0.externalId ?? "").isEmpty }) { return .incomplete }
            return .completed
        }
        if isCompleted == true { return .completed }
        return (materials ?? []).contains(where: { !($0.externalId ?? "").isEmpty }) ? .incomplete : .pending
    }
    var completed: Bool { status == .completed }
    var periodLabel: String? {
        guard let id = workSubType?.id, id > 0 else { return nil }
        return id == 1 ? "Задание дня" : "Задание недели"
    }
}

extension Diary {
    private func ensureGameID() async throws -> Int64 {
        if let id = gameProfile?.id, id > 0 { return id }
        await refreshServices(section: "game")
        if let id = gameProfile?.id, id > 0 { return id }
        guard let id = gameID else { throw AuthError.invalidResponse }
        return id
    }

    private func worksURL() async throws -> URL {
        let id = try await ensureGameID()
        let baseURL = region.apiSchoolUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return URL(string: "\(baseURL)/api/gamification/v1/profiles/\(id)/works")!
    }

    func works(group: WorkGroup) async throws -> [GameWork] {
        let owner = student?.id
        let selection = currentStudentGeneration
        let session = currentSessionGeneration
        let regionID = region.id
        let url = try await worksURL().appendingPathComponent("search")
        guard student?.id == owner, currentStudentGeneration == selection, currentSessionGeneration == session, region.id == regionID else { throw CancellationError() }
        var filters: [String: Any] = ["states": [group.rawValue], "workTypeIds": [0]]
        if let level = student?.class_level_id, level > 0 { filters["parallelIds"] = [level] }
        var page = 1
        var items = [GameWork]()
        var seen = Set<String>()
        while true {
            try Task.checkCancellation()
            let data = try await schoolData(url, method: "POST", body: [
                "pagination": ["pageNumber": page, "pageSize": 20], "filters": filters
            ])
            guard student?.id == owner, currentStudentGeneration == selection, currentSessionGeneration == session, region.id == regionID else { throw CancellationError() }
            let records = try JSONDecoder().decode(WorkPage.self, from: data).content
            let fresh = records.filter { seen.insert($0.id).inserted }
            items.append(contentsOf: fresh)
            if records.count < 20 || fresh.isEmpty { return items }
            page += 1
        }
    }

    func claimStars(_ work: GameWork) async throws {
        guard work.isPointsAvailable == true, !work.id.isEmpty,
              work.id.range(of: #"^[A-Za-z0-9_-]+$"#, options: .regularExpression) != nil else {
            throw AuthError.invalidResponse
        }
        let owner = student?.id
        let selection = currentStudentGeneration
        let session = currentSessionGeneration
        let regionID = region.id
        let url = try await worksURL().appendingPathComponent(work.id).appendingPathComponent("points")
        guard student?.id == owner, currentStudentGeneration == selection, currentSessionGeneration == session, region.id == regionID else { throw CancellationError() }
        _ = try await schoolData(url, method: "PATCH")
    }
}

final class PartnerRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

func webLink(_ text: String?, relativeTo base: URL? = nil) -> URL? {
    guard let text, !text.isEmpty,
          let url = URL(string: text, relativeTo: base)?.absoluteURL,
          ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host != nil else { return nil }
    return url
}

struct GameWorksView: View {
    @EnvironmentObject var diary: Diary
    @Environment(\.openURL) var openURL
    @State private var group = WorkGroup.available
    @State private var revision = UUID()
    @State private var activeWork: String?
    @State private var message: String?
    @AppStorage(StudyPreferences.key) private var preferencesData = Data()

    var body: some View {
        List {
            Picker("Задания", selection: $group) {
                Text("Доступные").tag(WorkGroup.available)
                Text("Завершённые").tag(WorkGroup.won)
            }.pickerStyle(.segmented)
            LoadedRows(fetch: { try await diary.works(group: group) }) { works in
                let visible = StudyPreferences.decode(preferencesData).hideCompletedQuests ? works.filter { group != .won && !$0.completed } : works
                if visible.isEmpty {
                    Text(!works.isEmpty ? "Выполненные задания скрыты настройкой." : (group == .available ? "Доступных заданий пока нет." : "Завершённых заданий пока нет."))
                        .foregroundStyle(.secondary)
                }
                ForEach(visible) { work in
                    Section {
                        if let period = work.periodLabel { Label(period, systemImage: "calendar").font(.caption).foregroundStyle(.secondary) }
                        switch group == .won ? .completed : work.status {
                        case .incomplete: Label("Нужно выполнить", systemImage: "circle").font(.caption).foregroundStyle(.secondary)
                        case .pending: Label("Можно получить звёзды", systemImage: "star.circle").font(.caption).foregroundStyle(.secondary)
                        case .completed: Label("Выполнено", systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(.green)
                        }
                        if let description = work.description { Text(description) }
                        if let amount = work.points ?? work.coinsCount {
                            LabeledContent("Награда", value: "\(amount) ★")
                        }
                        if group == .available {
                            if work.isPointsAvailable == true {
                                Button("Получить звёзды") { perform(work) {
                                    try await diary.claimStars(work)
                                    message = "Звёзды получены."
                                    revision = UUID()
                                    await diary.refreshServices(section: "game")
                                } }
                            } else {
                                ForEach(Array((work.materials ?? []).enumerated()), id: \.offset) { _, item in
                                    if let material = item.externalId, !material.isEmpty {
                                        Button(item.title ?? item.name ?? "Открыть задание") { perform(work) {
                                            let url = try await diary.partnerLink(work: work.id, material: material)
                                            openURL(url)
                                        } }
                                    }
                                }
                            }
                            if activeWork == work.id { ProgressView() }
                        }
                    } header: { Text(work.label) }
                    .disabled(activeWork != nil)
                }
            }.id("\(diary.student?.id ?? 0)/\(group.rawValue)/\(revision)")
        }.expressiveListStyle().navigationTitle("Задания за звёзды")
        .refreshable { revision = UUID() }
        .alert("Задания за звёзды", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("Закрыть") { message = nil }
        } message: { Text(message ?? "") }
    }

    private func perform(_ item: GameWork, action: @escaping @MainActor () async throws -> Void) {
        guard activeWork == nil else { return }
        activeWork = item.id
        Task { @MainActor in
            defer { activeWork = nil }
            do { try await action() } catch { message = error.localizedDescription }
        }
    }
}
