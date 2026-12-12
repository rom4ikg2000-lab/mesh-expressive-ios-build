import SwiftUI
import UIKit

struct PersonSearchItemDTO: Decodable, Identifiable, Hashable {
    let id: Int64?
    let gamificationId: String?
    let firstName: String?
    let lastName: String?
    let middleName: String?
    let isReceiveRewardsAllowed: Bool?
    let isShowRewardsAllowed: Bool?
    let isBirthdayToday: Bool?

    var stableId: String {
        if let id { return String(id) }
        if let gamificationId, !gamificationId.isEmpty { return gamificationId }
        return fullName.isEmpty ? UUID().uuidString : fullName
    }

    var fullName: String {
        let parts = [lastName, firstName, middleName]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return parts.joined(separator: " ")
    }

    var shortDisplayName: String {
        let parts = [firstName, lastName]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return parts.joined(separator: " ")
    }
}

struct SchoolClassSearchItemDTO: Decodable, Identifiable, Hashable {
    let uid: String?
    let id: Int64?
    let parallelId: Int?
    let letter: String?
    let name: String?

    var stableId: String {
        if let uid, !uid.isEmpty { return uid }
        if let id { return String(id) }
        return displayName
    }

    var displayName: String {
        if let name, !name.isEmpty { return name }
        let parallel = parallelId.map(String.init) ?? ""
        let lettr = letter ?? ""
        let combined = "\(parallel)\(lettr)"
        return combined.isEmpty ? "Класс" : combined
    }
}

struct PersonRatingItemDTO: Decodable, Identifiable, Hashable {
    let id: Int64?
    let personId: Int64?
    let gamificationId: String?
    let firstName: String?
    let lastName: String?
    let points: Int?
    let level: Int?
    let rank: Int?
    let place: Int?
    let balance: Int?

    var stableId: String {
        if let id { return String(id) }
        if let personId { return String(personId) }
        if let gamificationId, !gamificationId.isEmpty { return gamificationId }
        return fullName
    }

    var fullName: String {
        [lastName, firstName]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    var resolvedPlace: Int? {
        place ?? rank
    }
}

struct PersonsRatingResponseDTO: Decodable {
    let content: [PersonRatingItemDTO]?
    let items: [PersonRatingItemDTO]?
    let totalElements: Int?

    var entries: [PersonRatingItemDTO] {
        content ?? items ?? []
    }
}

private struct PersonsSearchResponseDTO: Decodable {
    let content: [PersonSearchItemDTO]?
    let items: [PersonSearchItemDTO]?

    var entries: [PersonSearchItemDTO] {
        content ?? items ?? []
    }
}

private struct SchoolClassesSearchResponseDTO: Decodable {
    let content: [SchoolClassSearchItemDTO]?
    let items: [SchoolClassSearchItemDTO]?

    var entries: [SchoolClassSearchItemDTO] {
        content ?? items ?? []
    }
}

extension Diary {
    func fetchClassmates(classUid: String) async throws -> [PersonSearchItemDTO] {
        let payload: [String: Any] = [
            "filters": [
                "classUid": classUid
            ],
            "sorting": [
                "orderBy": "firstName",
                "direction": "ASC"
            ]
        ]
        let body = try JSONSerialization.data(withJSONObject: payload)
        let (data, _) = try await requestData(
            "/api/gamification/v1/persons/search",
            method: "POST",
            body: body
        )
        let decoder = JSONDecoder()
        if let wrapped = try? decoder.decode(PersonsSearchResponseDTO.self, from: data),
           wrapped.content != nil || wrapped.items != nil {
            return wrapped.entries
        }
        return try decoder.decode([PersonSearchItemDTO].self, from: data)
    }

    func fetchSchoolClasses(organizationId: Int64) async throws -> [SchoolClassSearchItemDTO] {
        let payload: [String: Any] = [
            "filters": [
                "organizationId": organizationId
            ]
        ]
        let body = try JSONSerialization.data(withJSONObject: payload)
        let (data, _) = try await requestData(
            "/api/gamification/v1/classes/search",
            method: "POST",
            body: body
        )
        let decoder = JSONDecoder()
        if let wrapped = try? decoder.decode(SchoolClassesSearchResponseDTO.self, from: data),
           wrapped.content != nil || wrapped.items != nil {
            return wrapped.entries
        }
        return try decoder.decode([SchoolClassSearchItemDTO].self, from: data)
    }

    func fetchPersonsRating(classUid: String) async throws -> PersonsRatingResponseDTO {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let now = Date()
        let cal = Calendar(identifier: .gregorian)
        let year = cal.component(.year, from: now)
        let month = cal.component(.month, from: now)
        let startYear = month >= 9 ? year : year - 1
        let startDate = cal.date(from: DateComponents(year: startYear, month: 9, day: 1)) ?? now
        let payload: [String: Any] = [
            "filters": [
                "classUid": classUid,
                "startedAt": formatter.string(from: startDate),
                "endedAt": formatter.string(from: now)
            ],
            "pagination": [
                "pageNumber": 1,
                "pageSize": 999
            ],
            "sorting": [
                "orderBy": "rating",
                "direction": "ASC"
            ]
        ]
        let body = try JSONSerialization.data(withJSONObject: payload)
        let (data, _) = try await requestData(
            "/api/gamification/v1/persons/rating",
            method: "POST",
            body: body
        )
        let decoder = JSONDecoder()
        if let response = try? decoder.decode(PersonsRatingResponseDTO.self, from: data),
           response.content != nil || response.items != nil {
            return response
        }
        let array = try decoder.decode([PersonRatingItemDTO].self, from: data)
        return PersonsRatingResponseDTO(content: array, items: nil, totalElements: array.count)
    }
}

private enum ClassmatesLoadState {
    case idle
    case loading
    case loaded([PersonSearchItemDTO])
    case accessDenied
    case failed(String)
}

struct ClassmatesView: View {
    @EnvironmentObject var diary: Diary

    @State private var state: ClassmatesLoadState = .idle
    @State private var searchText = ""
    @State private var selectedPerson: PersonSearchItemDTO?
    @State private var copiedClassList = false

    private var classUnitIdString: String? {
        diary.student?.effectiveClassUID
    }

    var body: some View {
        Group {
            if let classUid = classUnitIdString {
                classmatesContent(classUid: classUid)
            } else {
                missingClassUnitView
            }
        }
        .expressiveListStyle()
        .navigationTitle("Одноклассники")
        .sheet(item: $selectedPerson) { person in
            NavigationStack {
                ClassmateDetailSheet(person: person)
            }
        }
    }

    private var missingClassUnitView: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Label("class_unit_id отсутствует в профиле", systemImage: "person.2.slash")
                        .font(.headline)
                    Text("Невозможно загрузить список одноклассников без идентификатора класса (class_unit_id).")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if let guid = diary.student?.contingent_guid, !guid.isEmpty {
                        Text("contingent_guid: \(guid)")
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private func classmatesContent(classUid: String) -> some View {
        List {
            switch state {
            case .idle, .loading:
                Section {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Загрузка одноклассников...")
                            .foregroundStyle(.secondary)
                    }
                }
            case .accessDenied:
                Section {
                    Label("Доступ к списку одноклассников ограничен (401/403).", systemImage: "lock.shield")
                        .foregroundStyle(.orange)
                }
            case .failed(let message):
                Section {
                    Text(message)
                        .foregroundStyle(.red)
                    Button("Повторить") {
                        Task { await loadClassmates(classUid: classUid) }
                    }
                }
            case .loaded(let people):
                if !people.isEmpty {
                    Section {
                        Button {
                            UIPasteboard.general.string = ClassListExport.text(people, className: diary.student?.class_name)
                            copiedClassList = true
                        } label: {
                            Label(copiedClassList ? "Список скопирован" : "Скопировать список класса", systemImage: copiedClassList ? "checkmark" : "doc.on.doc")
                        }
                    }
                }
                let birthdayPeople = people.filter { $0.isBirthdayToday == true }
                if !birthdayPeople.isEmpty {
                    Section {
                        HStack(spacing: 12) {
                            Image(systemName: "birthday.cake.fill")
                                .font(.title2)
                                .foregroundStyle(.pink)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Сегодня день рождения!")
                                    .font(.headline)
                                Text(birthdayPeople.map { $0.fullName.isEmpty ? "Одноклассник" : $0.fullName }.joined(separator: ", "))
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                let filtered = filteredAndSorted(people)
                if filtered.isEmpty {
                    Section {
                        Text(searchText.isEmpty ? "Список одноклассников пуст." : "Никого не найдено по запросу «\(searchText)».")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Section("Класс (\(filtered.count))") {
                        ForEach(filtered, id: \.stableId) { person in
                            Button {
                                selectedPerson = person
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack(spacing: 6) {
                                            Text(person.fullName.isEmpty ? "Без имени" : person.fullName)
                                                .foregroundStyle(.primary)
                                            if person.isBirthdayToday == true {
                                                Image(systemName: "birthday.cake.fill")
                                                    .font(.caption)
                                                    .foregroundStyle(.pink)
                                            }
                                        }
                                        if let gid = person.gamificationId, !gid.isEmpty {
                                            Text("ID: \(gid)")
                                                .font(.caption.monospaced())
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    Spacer()
                                    if person.isReceiveRewardsAllowed == false {
                                        Image(systemName: "gift.slash")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Image(systemName: "chevron.right")
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                        }
                    }
                }
            }
        }
        .searchable(text: $searchText, prompt: "Имя или gamificationId")
        .task(id: "\(classUid)/\(diary.currentSessionGeneration)") {
            await loadClassmates(classUid: classUid)
        }
        .refreshable {
            await loadClassmates(classUid: classUid)
        }
    }

    private func filteredAndSorted(_ people: [PersonSearchItemDTO]) -> [PersonSearchItemDTO] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let matching = query.isEmpty ? people : people.filter { person in
            person.fullName.lowercased().contains(query) ||
            (person.gamificationId?.lowercased().contains(query) ?? false) ||
            (person.id.map(String.init)?.contains(query) ?? false)
        }
        return matching.sorted { lhs, rhs in
            let lb = lhs.isBirthdayToday == true
            let rb = rhs.isBirthdayToday == true
            if lb != rb { return lb && !rb }
            return lhs.fullName.localizedCaseInsensitiveCompare(rhs.fullName) == .orderedAscending
        }
    }

    private func loadClassmates(classUid: String) async {
        copiedClassList = false
        state = .loading
        do {
            let people = try await diary.fetchClassmates(classUid: classUid)
            state = .loaded(people)
        } catch is CancellationError {
            return
        } catch AuthError.server(401), AuthError.server(403), AuthError.serverDetail(401, _), AuthError.serverDetail(403, _) {
            state = .accessDenied
        } catch {
            state = .failed(error.localizedDescription)
        }
    }
}

enum ClassListExport {
    static func text(_ people: [PersonSearchItemDTO], className: String?) -> String {
        let sorted = people.sorted { $0.fullName.localizedCaseInsensitiveCompare($1.fullName) == .orderedAscending }
        let name = (className ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let header = name.isEmpty ? "Список класса (\(sorted.count) уч.):" : "Список класса \(name) (\(sorted.count) уч.):"
        return ([header] + sorted.enumerated().map { "\($0.offset + 1). \($0.element.fullName.isEmpty ? "Без имени" : $0.element.fullName)" }).joined(separator: "\n")
    }
}

private struct ClassmateDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    let person: PersonSearchItemDTO
    @State private var copiedText: String?

    var body: some View {
        List {
            Section("Профиль") {
                LabeledContent("ФИО", value: person.fullName.isEmpty ? "—" : person.fullName)
                if let gid = person.gamificationId, !gid.isEmpty {
                    HStack {
                        LabeledContent("gamificationId", value: gid)
                        Button {
                            UIPasteboard.general.string = gid
                            copiedText = "gamificationId скопирован"
                        } label: {
                            Image(systemName: "doc.on.doc")
                        }
                        .buttonStyle(.borderless)
                    }
                }
                if let id = person.id {
                    HStack {
                        LabeledContent("ID профиля", value: String(id))
                        Button {
                            UIPasteboard.general.string = String(id)
                            copiedText = "ID скопирован"
                        } label: {
                            Image(systemName: "doc.on.doc")
                        }
                        .buttonStyle(.borderless)
                    }
                }
                if person.isBirthdayToday == true {
                    Label("Сегодня день рождения!", systemImage: "birthday.cake.fill")
                        .foregroundStyle(.pink)
                }
                if let allowed = person.isReceiveRewardsAllowed {
                    LabeledContent("Приём подарков", value: allowed ? "Разрешён" : "Отключён")
                }
            }

            if let copiedText {
                Section {
                    Text(copiedText)
                        .font(.caption)
                        .foregroundStyle(.green)
                }
            }

            Section {
                NavigationLink {
                    GiftSendView(preselectedRecipient: person)
                } label: {
                    Label("Отправить подарок", systemImage: "gift.fill")
                }
                .disabled(person.isReceiveRewardsAllowed == false)
            }
        }
        .expressiveListStyle()
        .navigationTitle(person.shortDisplayName.isEmpty ? "Одноклассник" : person.shortDisplayName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Закрыть") { dismiss() }
            }
        }
    }
}
