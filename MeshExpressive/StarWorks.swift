import SwiftUI

enum WorkGroup: String { case available = "ACCESSIBLE", won = "WON" }
struct WorkPage: Decodable { let content: [GameWork] }
struct GameWork: Decodable, Identifiable {
    let id: String
    let name, title, description: String?
    let points, coinsCount: Int?
    let isPointsAvailable: Bool?
    let materials: [Material]?
    struct Material: Decodable {
        let externalId, title, name: String?
    }
    var label: String { name ?? title ?? "Задание" }
}

extension Diary {
    private func worksURL() throws -> URL {
        guard let gameID else { throw AuthError.invalidResponse }
        return URL(string: "https://school.mos.ru/api/gamification/v1/profiles/\(gameID)/works")!
    }

    func works(group: WorkGroup) async throws -> [GameWork] {
        let url = try worksURL().appendingPathComponent("search")
        let owner = student?.id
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
            guard student?.id == owner else { throw CancellationError() }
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
        let url = try worksURL().appendingPathComponent(work.id).appendingPathComponent("points")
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

    var body: some View {
        List {
            Picker("Задания", selection: $group) {
                Text("Доступные").tag(WorkGroup.available)
                Text("Завершённые").tag(WorkGroup.won)
            }.pickerStyle(.segmented)
            LoadedRows(fetch: { try await diary.works(group: group) }) { works in
                if works.isEmpty {
                    Text(group == .available ? "Доступных заданий пока нет." : "Завершённых заданий пока нет.")
                        .foregroundStyle(.secondary)
                }
                ForEach(works) { work in
                    Section {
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
        }.navigationTitle("Задания за звёзды")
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
