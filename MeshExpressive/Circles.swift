import SwiftUI

// Кружки и секции: мои группы (AE) и каталог с поиском.
// Android-эталон: ui/screens/CirclesScreen.kt, MeshRepository.refreshAeGroups /
// searchCircles.

struct AeGroup: Identifiable, Hashable {
    let id: Int64
    let name: String
    let organization: String
    let address: String
    let teacher: String
    let schedule: String
}

struct CircleAgeRange: Decodable { let minValue, maxValue: Int? }
struct CircleOrganization: Decodable { let name, inn: String? }
struct CircleAddress: Decodable { let fullAddress: String? }
struct CirclePlaceService: Decodable { let placeServiceId: Int64?; let name: String?; let address: CircleAddress? }
struct CirclePayment: Decodable { let sumPerPeriod, sumPerLesson: Double? }
struct CircleSlot: Decodable { let volume, volumeUsed: Int? }

struct CircleItem: Decodable, Identifiable, Hashable {
    let serviceId: Int64
    let isOpen: Bool?
    let classificatorName: String?
    let programmShortName: String?
    let programmService: String?
    let description: String?
    let educationType: String?
    let programmLevel: String?
    let financingDescription: String?
    let scheduleOfService: String?
    let availablePlaces: Int?
    let ageMale: CircleAgeRange?
    let organization: CircleOrganization?
    let placeService: CirclePlaceService?
    let slots: [CircleSlot]?
    let payment: CirclePayment?

    var id: Int64 { serviceId }
    var title: String { programmShortName?.isEmpty == false ? programmShortName! : (programmService ?? "Кружок") }

    var placesText: String? {
        let used = slots?.compactMap(\.volumeUsed).reduce(0, +) ?? 0
        let total = slots?.compactMap(\.volume).reduce(0, +) ?? 0
        if total > 0 { return "Мест: \(max(0, total - used)) из \(total)" }
        if let available = availablePlaces, available > 0 { return "Свободно мест: \(available)" }
        return nil
    }
    var priceText: String? {
        if let perPeriod = payment?.sumPerPeriod, perPeriod > 0 {
            return "\(Int(perPeriod)) ₽ / месяц"
        }
        if let perLesson = payment?.sumPerLesson, perLesson > 0 {
            return "\(Int(perLesson)) ₽ / занятие"
        }
        return financingDescription
    }
    var ageText: String? {
        guard let range = ageMale, let min = range.minValue, let max = range.maxValue else { return nil }
        return "\(min)–\(max) лет"
    }
}

struct CircleSearchResponse: Decodable {
    let searchState: Int?
    let searchMessage: String?
    let totalRowCount: Int?
    let searchResItems: [CircleItem]?
}

struct CirclesScreen: View {
    @EnvironmentObject var diary: Diary
    @Environment(\.colorScheme) private var colorScheme
    @State private var tab = 0
    @State private var groups: [AeGroup] = []
    @State private var results: [CircleItem] = []
    @State private var query = ""
    @State private var loading = false
    @State private var searching = false
    @State private var error: String?

    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Picker("Раздел", selection: $tab) {
                    Text("Мои").tag(0)
                    Text("Каталог").tag(1)
                }
                .pickerStyle(.segmented)
                .onChange(of: tab) { value in
                    if value == 1 && results.isEmpty { Task { await search() } }
                }

                if tab == 0 { myGroups } else { catalog }
            }
            .padding(16)
        }
        .background(palette.surface.ignoresSafeArea())
        .navigationTitle("Кружки и секции")
        .task { await loadGroups() }
        .refreshable {
            if tab == 0 { await loadGroups() } else { await search() }
        }
    }

    @ViewBuilder private var myGroups: some View {
        if loading && groups.isEmpty {
            HStack(spacing: 10) { ProgressView(); Text("Загружаем группы…").font(.footnote).foregroundStyle(.secondary) }
        } else if groups.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Групп дополнительного образования не нашлось.").font(.footnote).foregroundStyle(.secondary)
                if let error { Text(error).font(.caption2).foregroundStyle(.red) }
            }
        } else {
            VStack(spacing: 10) {
                ForEach(groups) { group in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(group.name).font(.subheadline.weight(.semibold))
                        if !group.organization.isEmpty { Text(group.organization).font(.caption).foregroundStyle(.secondary) }
                        if !group.schedule.isEmpty { Label(group.schedule, systemImage: "clock").font(.caption) }
                        if !group.teacher.isEmpty { Label(group.teacher, systemImage: "person").font(.caption).foregroundStyle(.secondary) }
                        if !group.address.isEmpty { Label(group.address, systemImage: "mappin.and.ellipse").font(.caption2).foregroundStyle(.secondary) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(palette.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
            }
        }
    }

    @ViewBuilder private var catalog: some View {
        HStack(spacing: 8) {
            TextField("Название или ID кружка", text: $query)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .onSubmit { Task { await search() } }
                .padding(11)
                .background(palette.surfaceContainerHigh, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            Button {
                Task { await search() }
            } label: {
                Image(systemName: "magnifyingglass")
                    .frame(width: 42, height: 42)
                    .background(palette.primaryContainer, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(searching)
        }

        if searching && results.isEmpty {
            HStack(spacing: 10) { ProgressView(); Text("Ищем кружки…").font(.footnote).foregroundStyle(.secondary) }
        } else if let error, results.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(error).font(.footnote).foregroundStyle(.red)
                Button("Повторить") { Task { await search() } }.buttonStyle(.bordered)
            }
        } else if results.isEmpty {
            Text("Пустой запрос показывает открытые наборы. Введите название или номер кружка.")
                .font(.footnote).foregroundStyle(.secondary)
        } else {
            VStack(spacing: 10) {
                ForEach(results) { item in
                    NavigationLink {
                        CircleDetailView(item: item)
                    } label: {
                        circleCard(item)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func circleCard(_ item: CircleItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(item.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                Spacer()
                if item.isOpen == true {
                    Text("Набор").font(.caption2.weight(.bold))
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Color.green.opacity(0.16), in: Capsule())
                        .foregroundStyle(.green)
                }
            }
            if let category = item.classificatorName { Text(category).font(.caption).foregroundStyle(.secondary) }
            if let organization = item.organization?.name { Text(organization).font(.caption).foregroundStyle(.secondary) }
            HStack(spacing: 10) {
                if let price = item.priceText { Text(price).font(.caption.weight(.medium)) }
                if let places = item.placesText { Text(places).font(.caption).foregroundStyle(.secondary) }
                if let age = item.ageText { Text(age).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(palette.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func loadGroups() async {
        guard let student = diary.student else { return }
        loading = true
        defer { loading = false }
        do {
            let (data, _) = try await diary.requestData(
                "/ae_groups",
                queryItems: [URLQueryItem(name: "student_id", value: String(student.id))],
                headers: ["X-Mes-Subsystem": "familymp", "client-type": "mobile"]
            )
            groups = Self.parseGroups(data)
            error = groups.isEmpty ? nil : nil
        } catch is CancellationError {
            return
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    /// `/ae_groups` отдаёт JsonElement: массив, либо объект с items/groups/payload.
    static func parseGroups(_ data: Data) -> [AeGroup] {
        guard let any = try? JSONSerialization.jsonObject(with: data) else { return [] }
        var list: [[String: Any]] = []
        if let array = any as? [[String: Any]] { list = array }
        else if let object = any as? [String: Any] {
            for key in ["items", "groups", "payload"] {
                if let array = object[key] as? [[String: Any]] { list = array; break }
            }
        }
        func str(_ object: [String: Any], _ keys: [String]) -> String {
            for key in keys {
                if let value = object[key] as? String, !value.trimmingCharacters(in: .whitespaces).isEmpty { return value }
                if let number = object[key] as? NSNumber { return number.stringValue }
            }
            return ""
        }
        return list.compactMap { object in
            let id = (object["id"] as? NSNumber)?.int64Value ?? (object["group_id"] as? NSNumber)?.int64Value ?? 0
            let name = str(object, ["name", "title", "group_name", "association_name"])
            guard id > 0 || !name.isEmpty else { return nil }
            return AeGroup(
                id: id,
                name: name.isEmpty ? "Группа #\(id)" : name,
                organization: str(object, ["organization_name", "school_name"]),
                address: str(object, ["address"]),
                teacher: str(object, ["teacher_name", "teacher"]),
                schedule: str(object, ["schedule", "schedule_string"])
            )
        }
    }

    private func search() async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleaned = trimmed.replacingOccurrences(of: "#", with: "")
            .replacingOccurrences(of: "id:", with: "", options: .caseInsensitive)
            .trimmingCharacters(in: .whitespaces)
        let numeric = Int64(cleaned).flatMap { $0 > 0 ? $0 : nil }
        searching = true; error = nil
        defer { searching = false }
        var combined: [Int64: CircleItem] = [:]
        if let numeric {
            if let (data, _) = try? await diary.requestData(
                "/circles/ids",
                queryItems: [
                    URLQueryItem(name: "ids", value: String(numeric)),
                    URLQueryItem(name: "excludeScheduleSlots", value: "false")
                ],
                headers: ["X-Mes-Subsystem": "familymp"]
            ), let response = try? JSONDecoder().decode(CircleSearchResponse.self, from: data) {
                for item in response.searchResItems ?? [] { combined[item.serviceId] = item }
            }
        }
        if numeric == nil || cleaned.count <= 5 {
            var body: [String: Any] = [
                "searchResultLimit": ["start": 1, "count": 25],
                "excludeScheduleSlots": false
            ]
            if !trimmed.isEmpty { body["searchString"] = trimmed }
            if trimmed.isEmpty { body["isOpen"] = true }
            do {
                let payload = try JSONSerialization.data(withJSONObject: body)
                let (data, _) = try await diary.requestData(
                    "/circles",
                    method: "POST",
                    headers: ["x-mes-subsystem": "familymp"],
                    body: payload
                )
                let response = try JSONDecoder().decode(CircleSearchResponse.self, from: data)
                for item in response.searchResItems ?? [] where combined[item.serviceId] == nil {
                    combined[item.serviceId] = item
                }
            } catch is CancellationError {
                return
            } catch {
                if combined.isEmpty { self.error = "Ошибка поиска кружков: \(error.localizedDescription)" }
            }
        }
        results = combined.values.sorted { ($0.title.lowercased()) < ($1.title.lowercased()) }
    }
}

struct CircleDetailView: View {
    let item: CircleItem
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.openURL) private var openURL
    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(item.title).font(.title3.bold())
                    if let category = item.classificatorName { Text(category).font(.subheadline).foregroundStyle(.secondary) }
                    if let level = item.programmLevel, !level.isEmpty { Text("Уровень: \(level)").font(.caption).foregroundStyle(.secondary) }
                }

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    if let price = item.priceText { chip("Оплата", price, .orange) }
                    if let places = item.placesText { chip("Места", places, .green) }
                    if let age = item.ageText { chip("Возраст", age, .blue) }
                    if let type = item.educationType, !type.isEmpty { chip("Тип", type, palette.primary) }
                }

                if let organization = item.organization?.name {
                    infoRow("Организация", organization, "building.columns")
                }
                if let place = item.placeService {
                    infoRow("Площадка", [place.name, place.address?.fullAddress].compactMap { $0 }.joined(separator: " · "), "mappin.and.ellipse")
                }
                if let schedule = item.scheduleOfService, !schedule.isEmpty {
                    infoRow("Расписание", schedule, "clock")
                }
                if let description = item.description, !description.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Описание").font(.subheadline.weight(.semibold))
                        Text(description).font(.footnote).foregroundStyle(.secondary)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }

                Text("Запись в кружок оформляется в МЭШ на сайте — приложение показывает карточку программы.")
                    .font(.caption2).foregroundStyle(.secondary)
                Button {
                    if let url = URL(string: "https://school.mos.ru/parents/circles") { openURL(url) }
                } label: {
                    Label("Открыть запись в МЭШ", systemImage: "safari")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            .padding(16)
        }
        .background(palette.surface.ignoresSafeArea())
        .navigationTitle("Кружок")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func chip(_ title: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.footnote.weight(.semibold)).foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(11)
        .background(palette.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func infoRow(_ title: String, _ value: String, _ icon: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).font(.footnote).foregroundStyle(palette.primary).frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.caption2).foregroundStyle(.secondary)
                Text(value).font(.footnote)
            }
        }
    }
}
