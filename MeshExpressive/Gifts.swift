import SwiftUI

struct RewardItemDTO: Decodable, Identifiable, Hashable {
    let id: Int64?
    let name: String?
    let description: String?
    let points: Int?
    let imageUrl: String?
    let rewardType: String?
    let balance: Int?
    let isUnlocked: Bool?

    var stableId: String {
        if let id { return String(id) }
        return name ?? UUID().uuidString
    }
}

struct RewardsSearchResponseDTO: Decodable {
    let content: [RewardItemDTO]?
    let items: [RewardItemDTO]?
    let totalElements: Int?

    var entries: [RewardItemDTO] {
        content ?? items ?? []
    }
}

struct GiftPersonDTO: Decodable, Hashable {
    let id: Int64?
    let gamificationId: String?
    let firstName: String?
    let lastName: String?
    let middleName: String?

    enum CodingKeys: String, CodingKey {
        case id, gamificationId, firstName, lastName, middleName
    }

    init(id: Int64? = nil, gamificationId: String? = nil, firstName: String? = nil, lastName: String? = nil, middleName: String? = nil) {
        self.id = id
        self.gamificationId = gamificationId
        self.firstName = firstName
        self.lastName = lastName
        self.middleName = middleName
    }

    init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer() {
            if let num = try? single.decode(Int64.self) {
                self.init(id: num)
                return
            }
            if let text = try? single.decode(String.self) {
                self.init(firstName: text)
                return
            }
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try c.decodeIfPresent(Int64.self, forKey: .id),
            gamificationId: try c.decodeIfPresent(String.self, forKey: .gamificationId),
            firstName: try c.decodeIfPresent(String.self, forKey: .firstName),
            lastName: try c.decodeIfPresent(String.self, forKey: .lastName),
            middleName: try c.decodeIfPresent(String.self, forKey: .middleName)
        )
    }

    var displayName: String {
        let parts = [firstName, lastName]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if !parts.isEmpty { return parts.joined(separator: " ") }
        if let gamificationId, !gamificationId.isEmpty { return gamificationId }
        if let id { return "ID \(id)" }
        return "Неизвестно"
    }
}

struct ProfileRewardItemDTO: Decodable, Identifiable, Hashable {
    let id: Int64?
    let profileRewardId: Int64?
    let name: String?
    let comment: String?
    let sendingMode: String?
    let from: GiftPersonDTO?
    let to: GiftPersonDTO?
    let purchasedAt: String?
    let points: Int?
    let imageUrl: String?

    var stableId: String {
        if let profileRewardId { return String(profileRewardId) }
        if let id { return String(id) }
        return "\(name ?? "")_\(purchasedAt ?? UUID().uuidString)"
    }
}

struct ProfileRewardsResponseDTO: Decodable {
    let content: [ProfileRewardItemDTO]?
    let items: [ProfileRewardItemDTO]?
    let totalElements: Int?

    var entries: [ProfileRewardItemDTO] {
        content ?? items ?? []
    }
}

struct SystemGiftClaimResponseDTO: Decodable {
    let points: Int?
    let balance: Int?
    let message: String?
}

extension Diary {
    func claimDailySystemGift() async throws -> SystemGiftClaimResponseDTO? {
        let (data, _) = try await requestData(
            "/api/gamification/v1/rewards/system_gift",
            method: "POST",
            body: Data("{}".utf8)
        )
        if data.isEmpty { return nil }
        return try? JSONDecoder().decode(SystemGiftClaimResponseDTO.self, from: data)
    }

    func fetchGiftsShowcase() async throws -> [RewardItemDTO] {
        let payload: [String: Any] = [
            "pagination": [
                "pageNumber": 1,
                "pageSize": 50
            ],
            "filters": [
                "rewardTypes": ["GIFT"],
                "statuses": ["ACTIVE"],
                "isEmptyHidden": true
            ]
        ]
        let body = try JSONSerialization.data(withJSONObject: payload)
        let (data, _) = try await requestData(
            "/api/gamification/v1/rewards/search",
            method: "POST",
            body: body
        )
        let decoder = JSONDecoder()
        if let wrapped = try? decoder.decode(RewardsSearchResponseDTO.self, from: data),
           wrapped.content != nil || wrapped.items != nil {
            return wrapped.entries
        }
        return try decoder.decode([RewardItemDTO].self, from: data)
    }

    func fetchGiftFeed(
        profileId: Int64,
        from: String? = nil,
        to: String? = nil
    ) async throws -> [ProfileRewardItemDTO] {
        var queryItems: [URLQueryItem] = []
        if let from, !from.isEmpty { queryItems.append(URLQueryItem(name: "from", value: from)) }
        if let to, !to.isEmpty { queryItems.append(URLQueryItem(name: "to", value: to)) }
        let payload: [String: Any] = [
            "pagination": [
                "pageNumber": 1,
                "pageSize": 50
            ],
            "sorting": [
                "orderBy": "purchasedAt",
                "direction": "DESC"
            ]
        ]
        let body = try JSONSerialization.data(withJSONObject: payload)
        let (data, _) = try await requestData(
            "/api/gamification/v1/profiles/\(profileId)/rewards",
            method: "POST",
            queryItems: queryItems,
            body: body
        )
        let decoder = JSONDecoder()
        if let wrapped = try? decoder.decode(ProfileRewardsResponseDTO.self, from: data),
           wrapped.content != nil || wrapped.items != nil {
            return wrapped.entries
        }
        return try decoder.decode([ProfileRewardItemDTO].self, from: data)
    }

    func lookupPersonByGamificationId(_ gamificationId: String) async throws -> PersonSearchItemDTO {
        let trimmed = gamificationId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw AuthError.invalidResponse }
        let (data, _) = try await requestData(
            "/api/gamification/v1/persons",
            method: "GET",
            queryItems: [URLQueryItem(name: "gamificationId", value: trimmed)]
        )
        let decoder = JSONDecoder()
        if let single = try? decoder.decode(PersonSearchItemDTO.self, from: data),
           single.id != nil || single.gamificationId != nil {
            return single
        }
        if let array = try? decoder.decode([PersonSearchItemDTO].self, from: data),
           let first = array.first {
            return first
        }
        if let wrapped = try? decoder.decode(PersonsRatingResponseDTO.self, from: data),
           let first = wrapped.entries.first {
            return PersonSearchItemDTO(
                id: first.id ?? first.personId,
                gamificationId: first.gamificationId,
                firstName: first.firstName,
                lastName: first.lastName,
                middleName: nil,
                isReceiveRewardsAllowed: nil,
                isShowRewardsAllowed: nil,
                isBirthdayToday: nil
            )
        }
        throw AuthError.invalidResponse
    }

    func sendGift(
        senderProfileId: Int64,
        rewardId: Int64,
        recipientProfileId: Int64,
        comment: String?,
        isAnonymous: Bool
    ) async throws {
        let trimmed = String((comment?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "").prefix(150))
        let payload: [String: Any] = [
            "recipientProfileIds": [recipientProfileId],
            "sendingMode": isAnonymous ? "PRIVATE" : "PUBLIC",
            "comment": trimmed
        ]
        let body = try JSONSerialization.data(withJSONObject: payload)
        _ = try await requestData(
            "/api/gamification/v1/profiles/\(senderProfileId)/rewards/\(rewardId)",
            method: "POST",
            body: body
        )
    }
}

private enum GiftsTab: String, CaseIterable, Identifiable {
    case showcase = "Витрина"
    case history = "История"
    case leaders = "Лидеры"

    var id: String { rawValue }
}

private enum GiftFeedScope: String, CaseIterable, Identifiable {
    case all = "Все"
    case mine = "Мои"

    var id: String { rawValue }
}

struct GiftsView: View {
    @EnvironmentObject var diary: Diary

    @State private var selectedTab: GiftsTab = .showcase
    @State private var feedScope: GiftFeedScope = .all

    @State private var rewards: [RewardItemDTO] = []
    @State private var showcaseLoading = false
    @State private var showcaseError: String?

    @State private var feedItems: [ProfileRewardItemDTO] = []
    @State private var feedLoading = false
    @State private var feedError: String?

    @State private var leaders: [PersonRatingItemDTO] = []
    @State private var leadersLoading = false
    @State private var leadersError: String?

    @State private var claimingDaily = false
    @State private var claimStatus: String?
    @State private var claimError: String?

    private var activeProfileId: Int64? {
        diary.gameID
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Раздел", selection: $selectedTab) {
                ForEach(GiftsTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .padding()

            switch selectedTab {
            case .showcase:
                showcaseView
            case .history:
                historyView
            case .leaders:
                leadersView
            }
        }
        .expressiveListStyle()
        .navigationTitle("Подарки")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    GiftSendView()
                } label: {
                    Image(systemName: "paperplane.fill")
                }
                .accessibilityLabel("Отправить подарок")
            }
        }
        .task(id: "\(selectedTab.rawValue)/\(feedScope.rawValue)/\(diary.currentSessionGeneration)") {
            await loadActiveTab()
        }
    }

    private var showcaseView: some View {
        ScrollView {
            VStack(spacing: 16) {
                dailyGiftCard

                if let balance = diary.gameProfile?.balance {
                    HStack {
                        Label("Баланс: \(diary.starBalance) звёзд", systemImage: "star.fill")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.orange)
                        if diary.infiniteStarsEnabled {
                            Text("∞")
                                .font(.caption.weight(.bold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Color.orange.opacity(0.15), in: Capsule())
                                .foregroundStyle(.orange)
                        }
                        Spacer()
                    }
                    .padding(.horizontal)
                }

                if showcaseLoading && rewards.isEmpty {
                    ProgressView("Загрузка витрины...")
                        .padding(.top, 24)
                } else if let showcaseError {
                    VStack(spacing: 8) {
                        Text(showcaseError)
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                        Button("Повторить") {
                            Task { await loadShowcase() }
                        }
                    }
                    .padding()
                } else if rewards.isEmpty {
                    Text("Витрина подарков пока пуста.")
                        .foregroundStyle(.secondary)
                        .padding(.top, 24)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 155), spacing: 12)], spacing: 12) {
                        ForEach(rewards, id: \.stableId) { reward in
                            NavigationLink {
                                GiftSendView(preselectedReward: reward)
                            } label: {
                                RewardCardView(reward: reward)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                if !diary.isRewardUnlocked(reward) {
                                    Button {
                                        if !diary.unlockReward(reward) {
                                            claimError = "Не хватает звёзд на «\(reward.name ?? "подарок")»."
                                        }
                                    } label: {
                                        Label("Открыть за \(reward.points ?? 0) ★", systemImage: "lock.open")
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal)
                }
                if let claimError {
                    Text(claimError)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal)
                }
            }
            .padding(.bottom, 20)
        }
        .refreshable {
            await loadShowcase()
        }
    }

    private var dailyGiftCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Ежедневный подарок")
                        .font(.headline)
                    Text("Получите +150 звёзд на баланс")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    Task { await claimDaily() }
                } label: {
                    if claimingDaily {
                        ProgressView()
                            .frame(minWidth: 96)
                    } else {
                        Text("+150 звёзд")
                            .fontWeight(.semibold)
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(claimingDaily)
            }

            if let claimStatus {
                Text(claimStatus)
                    .font(.caption)
                    .foregroundStyle(.green)
            }
            if let claimError {
                Text(claimError)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .padding()
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .padding(.horizontal)
    }

    private var historyView: some View {
        List {
            Section {
                Picker("Фильтр", selection: $feedScope) {
                    ForEach(GiftFeedScope.allCases) { scope in
                        Text(scope.rawValue).tag(scope)
                    }
                }
                .pickerStyle(.segmented)
            }

            if feedLoading && feedItems.isEmpty {
                Section {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Загрузка истории...")
                            .foregroundStyle(.secondary)
                    }
                }
            } else if let feedError {
                Section {
                    Text(feedError)
                        .foregroundStyle(.red)
                    Button("Повторить") {
                        Task { await loadFeed() }
                    }
                }
            } else if feedItems.isEmpty {
                Section {
                    Text("История подарков пока пуста.")
                        .foregroundStyle(.secondary)
                }
            } else {
                Section("События (\(feedItems.count))") {
                    ForEach(feedItems, id: \.stableId) { item in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(item.name ?? "Подарок")
                                    .font(.headline)
                                Spacer()
                                if let mode = item.sendingMode, mode.uppercased() == "PRIVATE" {
                                    Label("Анонимно", systemImage: "eye.slash")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }

                            HStack(spacing: 4) {
                                Text(item.from?.displayName ?? "Отправитель")
                                Image(systemName: "arrow.right")
                                    .font(.caption2)
                                Text(item.to?.displayName ?? "Получатель")
                            }
                            .font(.subheadline)
                            .foregroundStyle(.secondary)

                            if let comment = item.comment, !comment.isEmpty {
                                Text("«\(comment)»")
                                    .font(.subheadline)
                            }

                            if let purchasedAt = item.purchasedAt, !purchasedAt.isEmpty {
                                Text(readableDate(purchasedAt))
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
        }
        .refreshable {
            await loadFeed()
        }
    }

    private var leadersView: some View {
        List {
            if diary.student?.effectiveClassUID == nil {
                Section {
                    Text("Идентификатор класса отсутствует в профиле — рейтинг класса недоступен.")
                        .foregroundStyle(.secondary)
                }
            } else if leadersLoading && leaders.isEmpty {
                Section {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Загрузка рейтинга...")
                            .foregroundStyle(.secondary)
                    }
                }
            } else if let leadersError {
                Section {
                    Text(leadersError)
                        .foregroundStyle(.red)
                    Button("Повторить") {
                        Task { await loadLeaders() }
                    }
                }
            } else if leaders.isEmpty {
                Section {
                    Text("Рейтинг класса пока пуст.")
                        .foregroundStyle(.secondary)
                }
            } else {
                Section("Лидеры класса") {
                    ForEach(Array(leaders.enumerated()), id: \.element.stableId) { index, leader in
                        HStack(spacing: 12) {
                            Text("#\(leader.resolvedPlace ?? (index + 1))")
                                .font(.headline.monospacedDigit())
                                .foregroundStyle(index < 3 ? .orange : .secondary)
                                .frame(width: 36, alignment: .leading)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(leader.fullName.isEmpty ? (leader.gamificationId ?? "Ученик") : leader.fullName)
                                    .font(.body)
                                if let level = leader.level {
                                    Text("Уровень \(level)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }

                            Spacer()

                            if let points = leader.points ?? leader.balance {
                                Label("\(points)", systemImage: "star.fill")
                                    .font(.subheadline.monospacedDigit())
                                    .foregroundStyle(.orange)
                            }
                        }
                    }
                }
            }
        }
        .refreshable {
            await loadLeaders()
        }
    }

    private func loadActiveTab() async {
        switch selectedTab {
        case .showcase:
            await loadShowcase()
        case .history:
            await loadFeed()
        case .leaders:
            await loadLeaders()
        }
    }

    private func claimDaily() async {
        claimingDaily = true
        claimStatus = nil
        claimError = nil
        defer { claimingDaily = false }
        do {
            let result = try await diary.claimDailySystemGift()
            if let points = result?.points {
                claimStatus = "Начислено +\(points) звёзд!"
            } else {
                claimStatus = result?.message ?? "Ежедневный подарок получен!"
            }
        } catch is CancellationError {
            return
        } catch {
            claimError = error.localizedDescription
        }
    }

    private func loadShowcase() async {
        showcaseLoading = true
        showcaseError = nil
        defer { showcaseLoading = false }
        do {
            rewards = try await diary.fetchGiftsShowcase()
        } catch is CancellationError {
            return
        } catch {
            showcaseError = error.localizedDescription
        }
    }

    private func loadFeed() async {
        guard let profileId = activeProfileId else {
            feedError = "Идентификатор игрового профиля недоступен."
            return
        }
        feedLoading = true
        feedError = nil
        defer { feedLoading = false }
        do {
            switch feedScope {
            case .all:
                feedItems = try await diary.fetchGiftFeed(profileId: profileId, from: nil, to: nil)
            case .mine:
                async let incoming = diary.fetchGiftFeed(profileId: profileId, from: "ALL", to: "ME")
                async let outgoing = diary.fetchGiftFeed(profileId: profileId, from: "ME", to: "OTHERS")
                let combined = try await (incoming + outgoing)
                var seen = Set<String>()
                let deduplicated = combined.filter { seen.insert($0.stableId).inserted }
                feedItems = deduplicated.sorted { ($0.purchasedAt ?? "") > ($1.purchasedAt ?? "") }
            }
        } catch is CancellationError {
            return
        } catch {
            feedError = error.localizedDescription
        }
    }

    private func loadLeaders() async {
        guard let classUid = diary.student?.effectiveClassUID else { return }
        leadersLoading = true
        leadersError = nil
        defer { leadersLoading = false }
        do {
            let response = try await diary.fetchPersonsRating(classUid: classUid)
            leaders = response.entries.sorted {
                ($0.resolvedPlace ?? Int.max) < ($1.resolvedPlace ?? Int.max)
            }
        } catch is CancellationError {
            return
        } catch {
            leadersError = error.localizedDescription
        }
    }
}

private struct RewardCardView: View {
    @EnvironmentObject var diary: Diary
    let reward: RewardItemDTO

    private var unlocked: Bool { diary.isRewardUnlocked(reward) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if let url = webLink(reward.imageUrl) {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().scaledToFit()
                        default:
                            Image(systemName: "gift.fill")
                                .font(.title2)
                                .foregroundStyle(.pink)
                        }
                    }
                    .frame(width: 40, height: 40)
                } else {
                    Image(systemName: "gift.fill")
                        .font(.title2)
                        .foregroundStyle(.pink)
                        .frame(width: 40, height: 40)
                }
                Spacer()
                if !unlocked {
                    Image(systemName: "lock.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Text(reward.name ?? "Подарок")
                .font(.subheadline.weight(.semibold))
                .lineLimit(2)
                .foregroundStyle(.primary)

            if let description = reward.description, !description.isEmpty {
                Text(description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 0)

            HStack {
                if let points = reward.points {
                    Label("\(points)", systemImage: "star.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.orange)
                }
                Spacer()
                if let balance = reward.balance {
                    Text("Ост: \(balance)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 148, alignment: .topLeading)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

private enum RecipientSourceMode: String, CaseIterable, Identifiable {
    case classmates = "Одноклассники"
    case schoolClasses = "Классы школы"
    case manualId = "По ID"

    var id: String { rawValue }
}

struct GiftSendView: View {
    @EnvironmentObject var diary: Diary
    @Environment(\.dismiss) private var dismiss

    let preselectedRecipient: PersonSearchItemDTO?
    let preselectedReward: RewardItemDTO?

    @State private var sourceMode: RecipientSourceMode = .classmates
    @State private var selectedRecipient: PersonSearchItemDTO?
    @State private var selectedReward: RewardItemDTO?

    @State private var classmates: [PersonSearchItemDTO] = []
    @State private var schoolClasses: [SchoolClassSearchItemDTO] = []
    @State private var selectedClassUid: String?
    @State private var classMembers: [PersonSearchItemDTO] = []

    @State private var manualGamificationId = ""
    @State private var lookupLoading = false
    @State private var lookupError: String?

    @State private var rewards: [RewardItemDTO] = []
    @State private var comment = ""
    @State private var isAnonymous = false

    @State private var loadingOptions = false
    @State private var sending = false
    @State private var sendError: String?
    @State private var sendSuccess = false

    init(preselectedRecipient: PersonSearchItemDTO? = nil, preselectedReward: RewardItemDTO? = nil) {
        self.preselectedRecipient = preselectedRecipient
        self.preselectedReward = preselectedReward
    }

    private var trimmedComment: String {
        String(comment.prefix(150))
    }

    private var userBalance: Int? {
        diary.gameProfile?.balance
    }

    private var validationError: String? {
        if diary.gameID == nil {
            return "Идентификатор отправителя (gameID) не найден."
        }
        guard let recipient = selectedRecipient, recipient.id != nil else {
            return "Выберите получателя."
        }
        if recipient.isReceiveRewardsAllowed == false {
            return "Получатель отключил приём подарков."
        }
        guard let reward = selectedReward, reward.id != nil else {
            return "Выберите подарок."
        }
        if let cost = reward.points, let balance = userBalance, balance < cost {
            return "Недостаточно звёзд: требуется \(cost), доступно \(balance)."
        }
        return nil
    }

    var body: some View {
        Form {
            Section("Получатель") {
                Picker("Способ выбора", selection: $sourceMode) {
                    ForEach(RecipientSourceMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                switch sourceMode {
                case .classmates:
                    if diary.student?.effectiveClassUID == nil {
                        Text("Идентификатор класса отсутствует в профиле.")
                            .foregroundStyle(.secondary)
                    } else if classmates.isEmpty {
                        Text(loadingOptions ? "Загрузка одноклассников..." : "Одноклассники не найдены.")
                            .foregroundStyle(.secondary)
                    } else {
                        Picker("Одноклассник", selection: $selectedRecipient) {
                            Text("Не выбран").tag(Optional<PersonSearchItemDTO>.none)
                            ForEach(classmates, id: \.stableId) { person in
                                Text(person.fullName.isEmpty ? (person.gamificationId ?? "Ученик") : person.fullName)
                                    .tag(Optional(person))
                            }
                        }
                    }

                case .schoolClasses:
                    if diary.student?.effectiveSchoolID == nil {
                        Text("Идентификатор школы отсутствует в профиле.")
                            .foregroundStyle(.secondary)
                    } else if schoolClasses.isEmpty {
                        Text(loadingOptions ? "Загрузка классов школы..." : "Классы не найдены.")
                            .foregroundStyle(.secondary)
                    } else {
                        Picker("Класс", selection: $selectedClassUid) {
                            Text("Выберите класс").tag(Optional<String>.none)
                            ForEach(schoolClasses, id: \.stableId) { schoolClass in
                                Text(schoolClass.displayName)
                                    .tag(schoolClass.uid ?? schoolClass.id.map(String.init))
                            }
                        }
                        .onChange(of: selectedClassUid) { newUid in
                            guard let newUid else {
                                classMembers = []
                                return
                            }
                            Task { await loadClassMembers(classUid: newUid) }
                        }

                        if !classMembers.isEmpty {
                            Picker("Ученик", selection: $selectedRecipient) {
                                Text("Не выбран").tag(Optional<PersonSearchItemDTO>.none)
                                ForEach(classMembers, id: \.stableId) { person in
                                    Text(person.fullName.isEmpty ? (person.gamificationId ?? "Ученик") : person.fullName)
                                        .tag(Optional(person))
                                }
                            }
                        }
                    }

                case .manualId:
                    HStack {
                        TextField("gamificationId", text: $manualGamificationId)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button("Найти") {
                            Task { await lookupManualRecipient() }
                        }
                        .disabled(lookupLoading || manualGamificationId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    if lookupLoading {
                        ProgressView("Поиск...")
                    }
                    if let lookupError {
                        Text(lookupError)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }

                if let recipient = selectedRecipient {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Выбран: \(recipient.fullName.isEmpty ? (recipient.gamificationId ?? "Профиль") : recipient.fullName)")
                            .font(.subheadline.weight(.medium))
                        if recipient.isReceiveRewardsAllowed == false {
                            Label("Этот пользователь запретил получение подарков", systemImage: "exclamationmark.triangle.fill")
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                    }
                }
            }

            Section("Подарок") {
                if rewards.isEmpty {
                    Text(loadingOptions ? "Загрузка подарков..." : "Подарки не загружены.")
                        .foregroundStyle(.secondary)
                } else {
                    Picker("Выберите подарок", selection: $selectedReward) {
                        Text("Не выбран").tag(Optional<RewardItemDTO>.none)
                        ForEach(rewards, id: \.stableId) { reward in
                            let costText = reward.points.map { " (\($0)★)" } ?? ""
                            Text((reward.name ?? "Подарок") + costText)
                                .tag(Optional(reward))
                        }
                    }
                }

                if let balance = userBalance {
                    LabeledContent("Ваш баланс", value: "\(balance) ★")
                }
                if let cost = selectedReward?.points {
                    LabeledContent("Стоимость", value: "\(cost) ★")
                }
            }

            Section("Сообщение") {
                TextField("Комментарий (до 150 символов)", text: $comment, axis: .vertical)
                    .lineLimit(3...5)
                    .onChange(of: comment) { newValue in
                        if newValue.count > 150 {
                            comment = String(newValue.prefix(150))
                        }
                    }
                HStack {
                    Spacer()
                    Text("\(trimmedComment.count)/150")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(trimmedComment.count >= 150 ? .orange : .secondary)
                }
                Toggle("Отправить анонимно (PRIVATE)", isOn: $isAnonymous)
            }

            if let validationError {
                Section {
                    Text(validationError)
                        .font(.subheadline)
                        .foregroundStyle(.orange)
                }
            }

            if let sendError {
                Section {
                    Text(sendError)
                        .font(.subheadline)
                        .foregroundStyle(.red)
                }
            }

            if sendSuccess {
                Section {
                    Label("Подарок успешно отправлен!", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
            }

            Section {
                Button {
                    Task { await submitGift() }
                } label: {
                    if sending {
                        HStack {
                            Spacer()
                            ProgressView()
                            Text("Отправка...")
                            Spacer()
                        }
                    } else {
                        Text("Отправить подарок")
                            .frame(maxWidth: .infinity)
                            .fontWeight(.semibold)
                    }
                }
                .disabled(sending || validationError != nil)
            }
        }
        .expressiveListStyle()
        .navigationTitle("Отправка подарка")
        .task {
            if selectedRecipient == nil { selectedRecipient = preselectedRecipient }
            if selectedReward == nil { selectedReward = preselectedReward }
            await loadInitialOptions()
        }
    }

    @MainActor
    private func loadInitialOptions() async {
        loadingOptions = true
        defer { loadingOptions = false }

        let classUid = diary.student?.effectiveClassUID
        let schoolId = diary.student?.effectiveSchoolID
        async let showcaseTask: [RewardItemDTO]? = try? diary.fetchGiftsShowcase()
        async let classmatesTask: [PersonSearchItemDTO]? = {
            guard let classUid else { return nil }
            return try? await diary.fetchClassmates(classUid: classUid)
        }()
        async let classesTask: [SchoolClassSearchItemDTO]? = {
            guard let schoolId else { return nil }
            return try? await diary.fetchSchoolClasses(organizationId: schoolId)
        }()

        if let loadedRewards = await showcaseTask {
            rewards = loadedRewards
            if let preselectedReward, selectedReward == nil {
                selectedReward = preselectedReward
            }
        }
        if let loadedClassmates = await classmatesTask {
            classmates = loadedClassmates
        }
        if let loadedClasses = await classesTask {
            schoolClasses = loadedClasses
        }
    }

    private func loadClassMembers(classUid: String) async {
        do {
            classMembers = try await diary.fetchClassmates(classUid: classUid)
        } catch {
            sendError = error.localizedDescription
        }
    }

    private func lookupManualRecipient() async {
        lookupLoading = true
        lookupError = nil
        defer { lookupLoading = false }
        do {
            selectedRecipient = try await diary.lookupPersonByGamificationId(manualGamificationId)
        } catch is CancellationError {
            return
        } catch {
            lookupError = "Пользователь не найден: \(error.localizedDescription)"
        }
    }

    private func submitGift() async {
        guard let senderId = diary.gameID,
              let rewardId = selectedReward?.id,
              let recipientId = selectedRecipient?.id else {
            return
        }
        sending = true
        sendError = nil
        sendSuccess = false
        defer { sending = false }
        do {
            try await diary.sendGift(
                senderProfileId: senderId,
                rewardId: rewardId,
                recipientProfileId: recipientId,
                comment: trimmedComment,
                isAnonymous: isAnonymous
            )
            sendSuccess = true
            try? await Task.sleep(nanoseconds: 700_000_000)
            dismiss()
        } catch is CancellationError {
            return
        } catch {
            sendError = error.localizedDescription
        }
    }
}
