import SwiftUI

// Порт турниров за звёзды из Android: ui/screens/TournamentsScreen.kt,
// data/model/TournamentsModels.kt, data/repository/TournamentsRepository.kt.
// API: https://<school>/api/gamification/v1/profiles/{gamifId}/works/...

// MARK: - DTO

struct TournamentDTO: Decodable {
    let id: String?
    let name: String?
    let title: String?
    let description: String?
    let imageUrl: String?
    let points: Int?
    let pointsForSecond: Int?
    let pointsForThird: Int?
    let executionStatus: String?
    let executionResult: String?
    let executionScore: Int?
    let executionStartedAt: String?
    let executionEndedAt: String?
    let isPointsAvailable: Bool?
    let state: String?
    let subjects: [TournamentSubjectDTO]?
    let materials: [TournamentMaterialDTO]?

    enum CodingKeys: String, CodingKey {
        case id, name, title, description, imageUrl, points, pointsForSecond, pointsForThird
        case executionStatus, executionResult, executionScore, executionStartedAt, executionEndedAt
        case isPointsAvailable, state, subjects, materials
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let text = try? c.decode(String.self, forKey: .id) { id = text }
        else if let number = try? c.decode(Int64.self, forKey: .id) { id = String(number) }
        else { id = nil }
        name = try? c.decodeIfPresent(String.self, forKey: .name)
        title = try? c.decodeIfPresent(String.self, forKey: .title)
        description = try? c.decodeIfPresent(String.self, forKey: .description)
        imageUrl = try? c.decodeIfPresent(String.self, forKey: .imageUrl)
        points = flexInt(c, .points)
        pointsForSecond = flexInt(c, .pointsForSecond)
        pointsForThird = flexInt(c, .pointsForThird)
        executionStatus = try? c.decodeIfPresent(String.self, forKey: .executionStatus)
        executionResult = try? c.decodeIfPresent(String.self, forKey: .executionResult)
        executionScore = flexInt(c, .executionScore)
        executionStartedAt = try? c.decodeIfPresent(String.self, forKey: .executionStartedAt)
        executionEndedAt = try? c.decodeIfPresent(String.self, forKey: .executionEndedAt)
        isPointsAvailable = try? c.decodeIfPresent(Bool.self, forKey: .isPointsAvailable)
        state = try? c.decodeIfPresent(String.self, forKey: .state)
        subjects = try? c.decodeIfPresent([TournamentSubjectDTO].self, forKey: .subjects)
        materials = try? c.decodeIfPresent([TournamentMaterialDTO].self, forKey: .materials)
    }

}

/// Сервер отдаёт числа то числом, то строкой — читаем оба варианта.
func flexInt<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> Int? {
    if let value = try? c.decodeIfPresent(Int.self, forKey: key) { return value }
    if let value = try? c.decodeIfPresent(Double.self, forKey: key) { return Int(value) }
    if let text = try? c.decodeIfPresent(String.self, forKey: key) { return Int(text) }
    return nil
}

struct TournamentSubjectDTO: Decodable {
    let id: Int64?
    let name: String?
}

struct TournamentMaterialDTO: Decodable {
    let id: String?
    let workId: String?
    let externalId: String?
    let name: String?
    let title: String?
    let subsequence: Int?
    let executionResult: String?
    let imageUrl: String?

    enum CodingKeys: String, CodingKey { case id, workId, externalId, name, title, subsequence, executionResult, imageUrl }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let text = try? c.decode(String.self, forKey: .id) { id = text }
        else if let number = try? c.decode(Int64.self, forKey: .id) { id = String(number) }
        else { id = nil }
        workId = try? c.decodeIfPresent(String.self, forKey: .workId)
        externalId = try? c.decodeIfPresent(String.self, forKey: .externalId)
        name = try? c.decodeIfPresent(String.self, forKey: .name)
        title = try? c.decodeIfPresent(String.self, forKey: .title)
        subsequence = flexInt(c, .subsequence)
        executionResult = try? c.decodeIfPresent(String.self, forKey: .executionResult)
        imageUrl = try? c.decodeIfPresent(String.self, forKey: .imageUrl)
    }
}

struct TournamentsSearchResponse: Decodable {
    let content: [TournamentDTO]?
    let items: [TournamentDTO]?
    var resolvedItems: [TournamentDTO] { content ?? items ?? [] }
}

struct LeagueMemberDTO: Decodable {
    let profileId: Int64?
    let firstName: String?
    let lastName: String?
    let rating: Int?
    let executionScore: Int?

    enum CodingKeys: String, CodingKey { case profileId, firstName, lastName, rating, executionScore }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let value = try? c.decodeIfPresent(Int64.self, forKey: .profileId) { profileId = value }
        else if let text = try? c.decodeIfPresent(String.self, forKey: .profileId) { profileId = Int64(text) }
        else { profileId = nil }
        firstName = try? c.decodeIfPresent(String.self, forKey: .firstName)
        lastName = try? c.decodeIfPresent(String.self, forKey: .lastName)
        rating = flexInt(c, .rating)
        executionScore = flexInt(c, .executionScore)
    }
}

struct LeagueMembersResponse: Decodable {
    let content: [LeagueMemberDTO]?
    let items: [LeagueMemberDTO]?
    var resolvedMembers: [LeagueMemberDTO] { content ?? items ?? [] }
}

// MARK: - UI-модели

enum TournamentTaskStatus {
    case pending, completed, incomplete
}

struct TournamentTask: Identifiable, Hashable {
    let id: String
    let title: String
    let description: String
    let materialId: String?
    let workId: String?
    let status: TournamentTaskStatus
    let subsequence: Int
}

struct TournamentParticipant: Identifiable, Hashable {
    let profileId: Int64
    let name: String
    let initials: String
    let place: Int
    let score: Int
    let isCurrentUser: Bool
    var id: Int64 { profileId }
    var scoreText: String { "\(score) \(RussianPlural.plural(score, "балл", "балла", "баллов"))" }
}

struct TournamentItem: Identifiable, Hashable {
    let id: String
    let name: String
    let description: String
    let imageUrl: String?
    let statusLabel: String
    let executionStatus: String
    let executionResult: String
    let datesText: String
    let subjectsText: String
    let tasksQuantityText: String
    let pointsForFirstPlace: Int
    let pointsForSecondPlace: Int
    let pointsForThirdPlace: Int
    let receivedPoints: Int
    let score: Int
    let place: Int
    let isPrizePlace: Bool
    let hasStarted: Bool
    let hasEndedByDate: Bool
    let hasEndedByStatus: Bool
    let hasSignedUp: Bool
    let hasSuccessByResult: Bool
    let canClaimCoins: Bool
    let buttonText: String
    let rewardBannerTitle: String
    let rewardBannerText: String
    let ratingTitle: String
    let ratingDescription: String
    let tasks: [TournamentTask]

    var isCompleted: Bool { hasEndedByStatus || hasEndedByDate }
}

enum RussianPlural {
    static func plural(_ count: Int, _ one: String, _ few: String, _ many: String) -> String {
        let n = abs(count) % 100
        let d = n % 10
        if n > 10 && n < 20 { return many }
        if d > 1 && d < 5 { return few }
        if d == 1 { return one }
        return many
    }
}

enum TournamentMapper {
    static func parseDate(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: raw) { return date }
        iso.formatOptions = [.withInternetDateTime]
        if let date = iso.date(from: raw) { return date }
        let formats = ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss.SSS", "yyyy-MM-dd"]
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "Europe/Moscow")
        for format in formats {
            f.dateFormat = format
            if let date = f.date(from: raw) { return date }
        }
        return nil
    }

    private static func monthTitle(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = "d MMMM"
        return f.string(from: date)
    }

    static func dateRange(start: String?, end: String?) -> String {
        let s = parseDate(start)
        let e = parseDate(end)
        switch (s, e) {
        case let (s?, e?):
            let cal = Calendar(identifier: .gregorian)
            if cal.component(.month, from: s) == cal.component(.month, from: e) && cal.component(.year, from: s) == cal.component(.year, from: e) {
                let day = String(cal.component(.day, from: s))
                let f = DateFormatter()
                f.locale = Locale(identifier: "ru_RU")
                f.dateFormat = "d MMMM"
                return "\(day) – \(f.string(from: e))"
            }
            return "\(monthTitle(s)) – \(monthTitle(e))"
        case let (s?, nil):
            return "с \(monthTitle(s))"
        case let (nil, e?):
            return "до \(monthTitle(e))"
        default:
            return ""
        }
    }

    static func toItem(_ dto: TournamentDTO, currentUserPlace: Int?, isFemale: Bool = false) -> TournamentItem {
        let statusCode = dto.executionStatus ?? "NEW"
        let resultCode = dto.executionResult ?? "FAILED"
        let effectivePlace = currentUserPlace ?? -1
        let points1 = dto.points ?? 0
        let points2 = dto.pointsForSecond ?? 0
        let points3 = dto.pointsForThird ?? 0
        let pointsForPlace: Int
        switch effectivePlace {
        case 1: pointsForPlace = points1
        case 2: pointsForPlace = points2
        case 3: pointsForPlace = points3
        default: pointsForPlace = 0
        }
        let canClaim = dto.isPointsAvailable == true
        let buttonText: String
        if canClaim && pointsForPlace > 0 { buttonText = "Получить \(pointsForPlace)" }
        else if canClaim { buttonText = "Получить награду" }
        else { buttonText = "Принять участие" }

        let stars: (Int) -> String = { "\($0) \(RussianPlural.plural($0, "звезда", "звезды", "звёзд"))" }
        let rewardTitle: String
        let rewardText: String
        if statusCode == "COMPLETED" && resultCode == "SUCCESS" {
            rewardTitle = "Твоя награда"; rewardText = stars(pointsForPlace)
        } else if statusCode == "COMPLETED" {
            rewardTitle = "Можно было получить"; rewardText = "от \(stars(points3))"
        } else {
            rewardTitle = "Лидеры рейтинга получат"; rewardText = "от \(stars(points3))"
        }
        let suffix = isFemale ? "а" : ""
        let ratingTitle = resultCode == "SUCCESS" ? "Поздравляем!" : "Турнир завершен!"
        let ratingDescription = resultCode == "SUCCESS" ? "Ты занял\(suffix) призовое место" : "Ты принял\(suffix) участие в турнире"
        let statusLabel: String
        switch statusCode {
        case "COMPLETED": statusLabel = "Завершен"
        case "READY": statusLabel = "Участвую"
        case "NEW": statusLabel = "Новый"
        default: statusLabel = statusCode
        }
        let subjectsText = (dto.subjects ?? []).compactMap { subject -> String? in
            let trimmed = subject.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return trimmed.isEmpty ? nil : trimmed
        }.joined(separator: ", ")
        let tasks = (dto.materials ?? []).enumerated().sorted { ($0.element.subsequence ?? 0) < ($1.element.subsequence ?? 0) }.enumerated().map { index, pair -> TournamentTask in
            let mat = pair.element
            let seq = mat.subsequence ?? (index + 1)
            let status: TournamentTaskStatus
            switch mat.executionResult {
            case "SUCCESS": status = .completed
            case "FAILED": status = .incomplete
            default: status = .pending
            }
            let materialId = mat.externalId?.trimmingCharacters(in: .whitespacesAndNewlines)
            return TournamentTask(
                id: mat.id ?? String(index),
                title: "Задание \(seq)",
                description: mat.name ?? mat.title ?? "",
                materialId: (materialId?.isEmpty == false) ? materialId : nil,
                workId: mat.workId ?? dto.id,
                status: status,
                subsequence: seq
            )
        }
        let taskCount = tasks.count
        let tasksQtyText = taskCount > 0 ? "\(taskCount) \(RussianPlural.plural(taskCount, "задание", "задания", "заданий"))" : ""
        let now = Date()
        let startDate = parseDate(dto.executionStartedAt)
        let endDate = parseDate(dto.executionEndedAt)
        return TournamentItem(
            id: dto.id ?? "",
            name: dto.name ?? dto.title ?? "Турнир",
            description: dto.description ?? "",
            imageUrl: dto.imageUrl,
            statusLabel: statusLabel,
            executionStatus: statusCode,
            executionResult: resultCode,
            datesText: dateRange(start: dto.executionStartedAt, end: dto.executionEndedAt),
            subjectsText: subjectsText,
            tasksQuantityText: tasksQtyText,
            pointsForFirstPlace: points1,
            pointsForSecondPlace: points2,
            pointsForThirdPlace: points3,
            receivedPoints: pointsForPlace,
            score: dto.executionScore ?? 0,
            place: effectivePlace > 0 ? effectivePlace : 0,
            isPrizePlace: (1...3).contains(effectivePlace),
            hasStarted: startDate.map { $0 <= now } ?? false,
            hasEndedByDate: endDate.map { $0 <= now } ?? false,
            hasEndedByStatus: statusCode == "COMPLETED",
            hasSignedUp: statusCode != "NEW",
            hasSuccessByResult: resultCode == "SUCCESS",
            canClaimCoins: canClaim,
            buttonText: buttonText,
            rewardBannerTitle: rewardTitle,
            rewardBannerText: rewardText,
            ratingTitle: ratingTitle,
            ratingDescription: ratingDescription,
            tasks: tasks
        )
    }

    static func participants(_ members: [LeagueMemberDTO], currentGamificationProfileId: Int64?) -> [TournamentParticipant] {
        members.map { member in
            let first = (member.firstName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let last = (member.lastName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            var display = ""
            if !first.isEmpty && !last.isEmpty { display = "\(first) \(last.prefix(1))." }
            else if !last.isEmpty { display = "\(last.prefix(1))." }
            else { display = first }
            if display.isEmpty { display = "Участник" }
            var initials = ""
            if let c = first.first { initials.append(c) }
            if let c = last.first { initials.append(c) }
            let upper = initials.uppercased()
            let pid = member.profileId ?? 0
            return TournamentParticipant(
                profileId: pid,
                name: display,
                initials: upper.isEmpty ? "?" : upper,
                place: member.rating ?? 0,
                score: member.executionScore ?? 0,
                isCurrentUser: currentGamificationProfileId != nil && pid == currentGamificationProfileId
            )
        }
    }
}

// MARK: - API

extension Diary {
    private func tournamentGamificationID() async -> Int64 {
        if let existing = gameProfile?.id, existing > 0 { return existing }
        await refreshServices(section: "game")
        if let loaded = gameProfile?.id, loaded > 0 { return loaded }
        return gameID ?? 0
    }

    private func tournamentBase(_ gamifID: Int64, workID: String? = nil) -> String {
        let tail = workID.map { "/works/\($0)" } ?? "/works/search"
        return "/api/gamification/v1/profiles/\(gamifID)\(tail)"
    }

    func loadTournaments() async throws -> [TournamentItem] {
        let gamifID = await tournamentGamificationID()
        guard gamifID > 0 else { throw AuthError.missingToken }
        let classLevel = student?.class_level_id
        var filters: [String: Any] = ["workTypeIds": [3]]
        if let classLevel, classLevel > 0 { filters["parallelIds"] = [classLevel] }
        let body: [String: Any] = [
            "pagination": ["pageNumber": 1, "pageSize": 50],
            "sorting": ["orderBy": "publishedAt", "direction": "Desc"],
            "filters": filters
        ]
        let payload = try JSONSerialization.data(withJSONObject: body)
        let (data, _) = try await requestData(tournamentBase(gamifID), method: "POST", body: payload)
        let response = try JSONDecoder().decode(TournamentsSearchResponse.self, from: data)
        return response.resolvedItems.map { TournamentMapper.toItem($0, currentUserPlace: nil) }
    }

    func loadTournamentDetail(id workID: String) async throws -> (TournamentItem, [TournamentParticipant]) {
        let gamifID = await tournamentGamificationID()
        guard gamifID > 0 else { throw AuthError.missingToken }
        let (data, _) = try await requestData(tournamentBase(gamifID, workID: workID))
        let dto = try JSONDecoder().decode(TournamentDTO.self, from: data)
        let preliminary = TournamentMapper.toItem(dto, currentUserPlace: nil)
        var participants: [TournamentParticipant] = []
        if preliminary.hasStarted && preliminary.hasSignedUp {
            let body = try JSONSerialization.data(withJSONObject: ["pagination": ["pageNumber": 1, "pageSize": 100]])
            if let (memberData, _) = try? await requestData(tournamentBase(gamifID, workID: workID) + "/leagueMembers", method: "POST", body: body),
               let decoded = try? JSONDecoder().decode(LeagueMembersResponse.self, from: memberData) {
                participants = TournamentMapper.participants(decoded.resolvedMembers, currentGamificationProfileId: gamifID)
            }
        }
        let myPlace = participants.first(where: \.isCurrentUser)?.place
        return (TournamentMapper.toItem(dto, currentUserPlace: myPlace), participants.sorted { ($0.place == 0 ? Int.max : $0.place) < ($1.place == 0 ? Int.max : $1.place) })
    }

    func signUpTournament(id workID: String) async throws {
        let gamifID = await tournamentGamificationID()
        guard gamifID > 0 else { throw AuthError.missingToken }
        _ = try await requestData(tournamentBase(gamifID, workID: workID), method: "POST")
    }

    func claimTournamentPoints(id workID: String) async throws {
        let gamifID = await tournamentGamificationID()
        guard gamifID > 0 else { throw AuthError.missingToken }
        _ = try await requestData(tournamentBase(gamifID, workID: workID) + "/points", method: "PATCH")
    }

    func launchTournamentTask(_ task: TournamentTask, tournamentID: String) async throws -> URL {
        guard let materialId = task.materialId else { throw AuthError.invalidResponse }
        return try await partnerLink(work: task.workId ?? tournamentID, material: materialId, homework: false)
    }
}

// MARK: - Экран

struct TournamentsView: View {
    @EnvironmentObject var diary: Diary
    @Environment(\.colorScheme) private var colorScheme
    @State private var items: [TournamentItem] = []
    @State private var loading = false
    @State private var error: String?
    @State private var filter = 0

    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }
    private var active: [TournamentItem] { items.filter { !$0.isCompleted } }
    private var completed: [TournamentItem] { items.filter { $0.isCompleted } }
    private var displayed: [TournamentItem] { filter == 0 ? active : completed }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                header
                Picker("Фильтр", selection: $filter) {
                    Text(active.isEmpty ? "Активные" : "Активные (\(active.count))").tag(0)
                    Text(completed.isEmpty ? "Завершённые" : "Завершённые (\(completed.count))").tag(1)
                }
                .pickerStyle(.segmented)

                if loading && items.isEmpty {
                    ProgressView("Загружаем турниры…").padding(.top, 30)
                } else if let error, items.isEmpty {
                    ExpressiveEmptyState(icon: "exclamationmark.triangle", title: "Не удалось загрузить турниры", subtitle: error)
                    Button("Повторить") { Task { await load() } }.buttonStyle(ExpressiveBounceButtonStyle())
                } else if displayed.isEmpty {
                    ExpressiveEmptyState(
                        icon: "medal",
                        title: filter == 0 ? "Нет активных турниров" : "Нет завершённых турниров",
                        subtitle: filter == 0 ? "Загляните позже — новые турниры появляются регулярно." : "Здесь появятся турниры, в которых вы участвовали."
                    )
                } else {
                    ForEach(displayed) { item in
                        NavigationLink { TournamentDetailView(item: item, onChanged: { Task { await load(silent: true) } }) } label: {
                            TournamentCard(item: item)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .background { ExpressiveWallpaperBackground() }
        .navigationTitle("Турниры")
        .task { if items.isEmpty { await load() } }
        .refreshable { await load() }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "star.fill").foregroundStyle(.yellow)
            VStack(alignment: .leading, spacing: 2) {
                Text("Звёзды за турниры").font(.subheadline.weight(.semibold))
                Text("Решайте задания и получайте награды").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text("\(diary.gameProfile?.balance ?? 0)").font(.title3.bold().monospacedDigit())
        }
        .padding(14)
        .background(palette.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func load(silent: Bool = false) async {
        if !silent { loading = true }
        error = nil
        defer { loading = false }
        do {
            items = try await diary.loadTournaments()
        } catch is CancellationError {
            return
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}

struct TournamentCard: View {
    let item: TournamentItem
    @Environment(\.colorScheme) private var colorScheme
    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: item.isCompleted ? "flag.checkered" : "medal.fill")
                    .font(.title3)
                    .foregroundStyle(item.isCompleted ? palette.onSurfaceVariant : palette.primary)
                    .frame(width: 40, height: 40)
                    .background(palette.primary.opacity(item.isCompleted ? 0.06 : 0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.name).font(.headline).multilineTextAlignment(.leading)
                    if !item.datesText.isEmpty {
                        Text(item.datesText).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                Text(item.statusLabel)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(palette.primary.opacity(0.12), in: Capsule())
                    .foregroundStyle(palette.primary)
            }
            if !item.subjectsText.isEmpty {
                Label(item.subjectsText, systemImage: "book").font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 12) {
                if !item.tasksQuantityText.isEmpty { Label(item.tasksQuantityText, systemImage: "checklist").font(.caption).foregroundStyle(.secondary) }
                Spacer()
                Text("от \(item.pointsForThirdPlace) ★").font(.caption.weight(.semibold)).foregroundStyle(palette.primary)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

struct TournamentDetailView: View {
    let item: TournamentItem
    var onChanged: () -> Void = {}
    @EnvironmentObject var diary: Diary
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.openURL) private var openURL
    @State private var detail: TournamentItem
    @State private var participants: [TournamentParticipant] = []
    @State private var loading = true
    @State private var error: String?
    @State private var actionMessage: String?
    @State private var busy = false
    @State private var openedTaskID: String?

    init(item: TournamentItem, onChanged: @escaping () -> Void = {}) {
        self.item = item
        self.onChanged = onChanged
        _detail = State(initialValue: item)
    }

    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                hero
                if !detail.description.isEmpty {
                    Text(detail.description).font(.subheadline).foregroundStyle(palette.onSurfaceVariant)
                }
                if !detail.tasks.isEmpty { tasksSection }
                if detail.hasStarted && detail.hasSignedUp { ratingSection }
                if let actionMessage {
                    Text(actionMessage).font(.footnote).foregroundStyle(.secondary)
                }
                if let error {
                    Text(error).font(.footnote).foregroundStyle(.red)
                }
            }
            .padding(16)
            .padding(.bottom, 24)
        }
        .background { ExpressiveWallpaperBackground() }
        .navigationTitle(detail.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await loadDetail() }
        .refreshable { await loadDetail() }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(detail.name).font(.title3.bold())
                    if !detail.datesText.isEmpty { Text(detail.datesText).font(.caption).foregroundStyle(.secondary) }
                    if !detail.subjectsText.isEmpty { Text(detail.subjectsText).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer(minLength: 0)
                Text(detail.statusLabel)
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(palette.primary.opacity(0.14), in: Capsule())
                    .foregroundStyle(palette.primary)
            }
            if detail.hasStarted && detail.hasSignedUp && detail.place > 0 {
                HStack(spacing: 14) {
                    stat("Место", detail.place > 0 ? "\(detail.place)" : "—")
                    stat("Баллы", "\(detail.score)")
                    stat("Награда", detail.receivedPoints > 0 ? "+\(detail.receivedPoints) ★" : "—")
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(detail.rewardBannerTitle).font(.caption.weight(.semibold)).foregroundStyle(palette.primary)
                Text(detail.rewardBannerText).font(.subheadline.weight(.semibold))
                if detail.isCompleted {
                    Text(detail.ratingDescription).font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.primaryContainer.opacity(0.55), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

            if !detail.hasSignedUp {
                Button {
                    Task { await signUp() }
                } label: {
                    HStack {
                        if busy { ProgressView().tint(.white) }
                        Text(busy ? "Отправляем…" : "Принять участие").font(.subheadline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(busy)
            } else if detail.canClaimCoins {
                Button {
                    Task { await claim() }
                } label: {
                    Text(busy ? "Получаем…" : detail.buttonText).font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(busy)
            }
        }
        .padding(16)
        .background(palette.surfaceContainerLow, in: ExpressiveShapes.card)
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.headline.monospacedDigit())
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(palette.surfaceContainerHigh.opacity(0.7), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var tasksSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Задания").font(.headline)
            if !detail.hasStarted {
                Text("Задания появятся после начала турнира").font(.footnote).foregroundStyle(.secondary)
            } else {
                ForEach(detail.tasks) { task in
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: icon(for: task.status))
                            .foregroundStyle(color(for: task.status))
                            .frame(width: 28, height: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(task.title).font(.subheadline.weight(.semibold))
                            if !task.description.isEmpty { Text(task.description).font(.caption).foregroundStyle(.secondary) }
                            Text(statusText(task.status)).font(.caption2).foregroundStyle(color(for: task.status))
                        }
                        Spacer(minLength: 0)
                        if task.status != .completed && task.materialId != nil && detail.hasSignedUp {
                            Button {
                                Task { await openTask(task) }
                            } label: {
                                if openedTaskID == task.id { ProgressView().controlSize(.small) }
                                else { Text(task.status == .incomplete ? "Повторить" : "Решить").font(.caption.weight(.semibold)) }
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    .padding(12)
                    .background(palette.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }
        }
    }

    private var ratingSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Рейтинг").font(.headline)
            if !detail.hasStarted {
                Text("Результаты появятся после старта турнира").font(.footnote).foregroundStyle(.secondary)
            } else if participants.isEmpty {
                Text("Рейтинг пока пуст").font(.footnote).foregroundStyle(.secondary)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(participants.enumerated()), id: \.element.id) { index, participant in
                        HStack(spacing: 12) {
                            Text(participant.place > 0 ? "\(participant.place)" : "—")
                                .font(.subheadline.bold().monospacedDigit())
                                .frame(width: 26, alignment: .leading)
                                .foregroundStyle(participant.isCurrentUser ? palette.primary : .primary)
                            Circle()
                                .fill(palette.primary.opacity(0.14))
                                .frame(width: 32, height: 32)
                                .overlay { Text(participant.initials).font(.caption.bold()).foregroundStyle(palette.primary) }
                            Text(participant.isCurrentUser ? "\(participant.name) · вы" : participant.name)
                                .font(.subheadline.weight(participant.isCurrentUser ? .semibold : .regular))
                            Spacer()
                            Text(participant.scoreText).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 8)
                        if index < participants.count - 1 { Divider().padding(.leading, 38) }
                    }
                }
                .padding(.horizontal, 12)
                .background(palette.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        }
    }

    private func icon(for status: TournamentTaskStatus) -> String {
        switch status {
        case .completed: return "checkmark.circle.fill"
        case .incomplete: return "xmark.circle.fill"
        case .pending: return "circle"
        }
    }

    private func color(for status: TournamentTaskStatus) -> Color {
        switch status {
        case .completed: return .green
        case .incomplete: return .red
        case .pending: return palette.onSurfaceVariant
        }
    }

    private func statusText(_ status: TournamentTaskStatus) -> String {
        switch status {
        case .completed: return "Выполнено"
        case .incomplete: return "Не пройдено"
        case .pending: return "Ожидает"
        }
    }

    private func loadDetail() async {
        loading = true; error = nil
        defer { loading = false }
        do {
            let (loaded, members) = try await diary.loadTournamentDetail(id: detail.id)
            detail = loaded
            participants = members
        } catch is CancellationError {
            return
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func signUp() async {
        busy = true; error = nil; defer { busy = false }
        do {
            try await diary.signUpTournament(id: detail.id)
            actionMessage = "Вы приняли участие в турнире."
            await loadDetail()
            onChanged()
        } catch { self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription }
    }

    private func claim() async {
        busy = true; error = nil; defer { busy = false }
        do {
            try await diary.claimTournamentPoints(id: detail.id)
            actionMessage = "Награда получена."
            await diary.refreshServices(section: "game")
            await loadDetail()
            onChanged()
        } catch { self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription }
    }

    private func openTask(_ task: TournamentTask) async {
        openedTaskID = task.id; error = nil
        defer { openedTaskID = nil }
        do {
            let url = try await diary.launchTournamentTask(task, tournamentID: detail.id)
            openURL(url)
        } catch { self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription }
    }
}
