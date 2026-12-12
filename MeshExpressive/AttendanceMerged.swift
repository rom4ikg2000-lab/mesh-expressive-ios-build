import SwiftUI

// Посещаемость с причинами пропусков и справками ЕМИАС.
// Android-эталон: ui/screens/AttendanceScreen.kt, util/AttendanceUtils.kt,
// MeshRepository.getEmiasMedicalRecommendations / updateMergedAttendance.

/// День посещаемости после мержа ответов школы и семейного контура.
struct AttendanceEntry: Identifiable, Hashable {
    let date: String
    let state: AttendanceState
    let reason: String?
    let lesson: String?

    var id: String { "\(date)-\(lesson ?? "")-\(reason ?? "")" }
}

enum AttendanceState: String, Hashable {
    case present, valid, invalid, planned, pending, unknown

    var title: String {
        switch self {
        case .present: return "Был"
        case .valid: return "Уважительная"
        case .invalid: return "Без уважительной"
        case .planned: return "Запланировано"
        case .pending: return "На согласовании"
        case .unknown: return "Нет уведомления"
        }
    }

    var color: Color {
        switch self {
        case .present: return .green
        case .valid: return .blue
        case .invalid: return .red
        case .planned: return .orange
        case .pending: return .purple
        case .unknown: return .secondary
        }
    }
}

enum AttendanceFilter: String, CaseIterable, Identifiable {
    case all = "Все", absences = "Пропуски", valid = "Уважительные", invalid = "Без уважительной", planned = "Запланированные", pending = "На согласовании"
    var id: String { rawValue }
    func includes(_ state: AttendanceState) -> Bool {
        switch self {
        case .all: return true
        case .absences: return state != .present
        case .valid: return state == .valid
        case .invalid: return state == .invalid
        case .planned: return state == .planned
        case .pending: return state == .pending
        }
    }
}

struct AttendanceTotals {
    let total, valid, invalid, planned: Int
}

enum AttendanceMerge {
    /// Причины отсутствия по коду/тексту, как resolveAbsenceType в Android.
    static func state(of day: AttendanceDay) -> AttendanceState {
        let summary = (day.summary ?? "").lowercased()
        let description = (day.description ?? "").lowercased()
        let text = summary + " " + description
        if text.contains("неуваж") || text.contains("без уваж") { return .invalid }
        if text.contains("уваж") { return .valid }
        if text.contains("соглас") { return .pending }
        if text.contains("заплан") || text.contains("будет") { return .planned }
        if text.isEmpty { return .unknown }
        if text.contains("нет увед") { return .unknown }
        if text.contains("болел") || text.contains("освобожд") || text.contains("справк") { return .valid }
        if text.contains("присутств") || text.contains("был") || text.contains("посетил") { return .present }
        return day.description?.isEmpty == false ? .invalid : .unknown
    }

    /// Объединяет две выдачи без дублей: приоритет у записи с причиной.
    static func merge(_ school: [AttendanceDay], _ family: [AttendanceDay]) -> [AttendanceEntry] {
        var byKey: [String: AttendanceEntry] = [:]
        for day in school + family {
            let entry = AttendanceEntry(
                date: String(day.date.prefix(10)),
                state: state(of: day),
                reason: ((day.description ?? day.summary)?.trimmingCharacters(in: .whitespacesAndNewlines)).attendanceNonEmpty,
                lesson: nil
            )
            if let existing = byKey[entry.date], existing.reason != nil, entry.reason == nil { continue }
            byKey[entry.date] = entry
        }
        return byKey.values.sorted { $0.date > $1.date }
    }

    static func totals(_ entries: [AttendanceEntry]) -> AttendanceTotals {
        AttendanceTotals(
            total: entries.count,
            valid: entries.filter { $0.state == .valid }.count,
            invalid: entries.filter { $0.state == .invalid }.count,
            planned: entries.filter { $0.state == .planned }.count
        )
    }
}

/// Справка ЕМИАС: диагноз, клиника, период, освобождение от физкультуры.
struct EmiasRecommendation: Decodable, Identifiable {
    let id: Int64?
    let diagnosisName: String?
    let organizationName: String?
    let startDate: String?
    let endDate: String?
    let isProlonged: Bool?
    let recommendations: String?
    let physicalEducationExemptionEndDate: String?

    enum CodingKeys: String, CodingKey {
        case id, diagnosisName, organizationName, startDate, endDate, isProlonged, recommendations
        case physicalEducationExemptionEndDate = "physicalEducationExemptionEndDate"
    }

    var period: String? {
        guard let startDate else { return nil }
        if let endDate, !endDate.isEmpty { return "\(readableDate(startDate)) — \(readableDate(endDate))" }
        return readableDate(startDate)
    }
}

struct EmiasPayload: Decodable {
    let payload: [EmiasRecommendation]?
    let content: [EmiasRecommendation]?
    var items: [EmiasRecommendation] { payload ?? content ?? [] }
}

struct AttendanceScreen: View {
    @EnvironmentObject var diary: Diary
    @Environment(\.colorScheme) private var colorScheme
    @State private var entries: [AttendanceEntry] = []
    @State private var recommendations: [EmiasRecommendation] = []
    @State private var loading = false
    @State private var error: String?
    @State private var filter = AttendanceFilter.all
    @State private var loadVersion = 0
    @State private var loadedSelection: Int?

    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }
    private var visible: [AttendanceEntry] {
        entries.filter { filter.includes($0.state) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let totals = entries.isEmpty ? nil : AttendanceMerge.totals(entries) {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        counter("Всего дней", totals.total, .primary)
                        counter("Уважительных", totals.valid, .blue)
                        counter("Без уважительной", totals.invalid, .red)
                        counter("Запланировано", totals.planned, .orange)
                    }
                }

                if !recommendations.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Справки ЕМИАС").font(.headline)
                        ForEach(recommendations) { item in
                            recommendationCard(item)
                        }
                    }
                }

                Text("Хроника").font(.headline)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(AttendanceFilter.allCases) { option in
                            Button { filter = option } label: {
                                Text(option.rawValue).font(.caption.weight(.semibold))
                                    .padding(.horizontal, 12).padding(.vertical, 8)
                                    .foregroundStyle(filter == option ? palette.onPrimary : palette.onSurfaceVariant)
                                    .background(filter == option ? palette.primary : palette.surfaceContainerHigh, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(filter == option ? [.isSelected] : [])
                        }
                    }
                }

                if loading && entries.isEmpty {
                    HStack(spacing: 10) { ProgressView(); Text("Загружаем посещаемость…").font(.footnote).foregroundStyle(.secondary) }
                } else if let error, entries.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(error).font(.footnote).foregroundStyle(.red)
                        Button("Повторить") { Task { await load() } }.buttonStyle(.bordered)
                    }
                } else if visible.isEmpty {
                    Text(filter == .all ? "За выбранный период записей нет." : "Записей по выбранному фильтру нет.").font(.footnote).foregroundStyle(.secondary)
                } else {
                    VStack(spacing: 0) {
                        ForEach(visible) { entry in
                            HStack(spacing: 12) {
                                Circle().fill(entry.state.color).frame(width: 9, height: 9)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(readableDate(entry.date)).font(.subheadline.weight(.medium))
                                    if let reason = entry.reason {
                                        Text(reason).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                    }
                                }
                                Spacer()
                                Text(entry.state.title)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(entry.state.color)
                            }
                            .padding(.vertical, 9)
                            if entry.id != visible.last?.id { Divider() }
                        }
                    }
                    .padding(.horizontal, 14)
                    .background(palette.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
            }
            .padding(16)
        }
        .background(palette.surface.ignoresSafeArea())
        .navigationTitle("Посещаемость")
        .task(id: "\(diary.currentStudentGeneration)/\(diary.currentSessionGeneration)") { await load() }
        .refreshable { await load() }
    }

    private func counter(_ title: String, _ value: Int, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(String(value)).font(.title2.bold()).foregroundStyle(color)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(palette.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func recommendationCard(_ item: EmiasRecommendation) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(item.diagnosisName ?? "Справка").font(.subheadline.weight(.semibold))
            if let organization = item.organizationName { Text(organization).font(.caption).foregroundStyle(.secondary) }
            if let period = item.period { Text(period).font(.caption).foregroundStyle(.secondary) }
            if let exemption = item.physicalEducationExemptionEndDate, !exemption.isEmpty {
                Label("Физкультура до \(readableDate(exemption))", systemImage: "figure.run")
                    .font(.caption).foregroundStyle(.orange)
            }
            if let text = item.recommendations, !text.isEmpty {
                Text(text).font(.caption)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(palette.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func load() async {
        guard let student = diary.student else { return }
        let selection = diary.currentStudentGeneration
        let session = diary.currentSessionGeneration
        loadVersion += 1
        let version = loadVersion
        if loadedSelection != selection { entries = []; recommendations = []; loadedSelection = selection; filter = .all }
        loading = true; error = nil
        defer { if loadVersion == version { loading = false } }
        func current() -> Bool { !Task.isCancelled && loadVersion == version && diary.currentStudentGeneration == selection && diary.currentSessionGeneration == session && diary.student?.id == student.id }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd"
        let to = Date()
        let from = Calendar.current.date(byAdding: .month, value: -3, to: to) ?? to
        do {
            let response: AttendanceResponse = try await diary.get(
                "attendance",
                query: ["student_id": String(student.id), "from": format.string(from: from), "to": format.string(from: to)]
            )
            guard current() else { return }
            entries = AttendanceMerge.merge(response.attendance ?? [], [])
            if let guid = student.contingent_guid, !guid.isEmpty, !diary.region.isGosuslugiProvider {
                let query = [
                    "person_ids": guid,
                    "start_date": format.string(from: from),
                    "end_date": format.string(from: to),
                    "page": "0",
                    "per_page": "50"
                ]
                if let data = try? await diary.requestData(
                    "/api/ej/core/family/v1/emias_medical_recommendations",
                    queryItems: query.map { URLQueryItem(name: $0.key, value: $0.value) },
                    headers: ["client-type": "diary-mobile"]
                ).0 {
                    guard current() else { return }
                    recommendations = (try? JSONDecoder().decode(EmiasPayload.self, from: data))?.items ?? []
                }
            }
        } catch is CancellationError {
            return
        } catch {
            guard current() else { return }
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}

extension Optional where Wrapped == String {
    var attendanceNonEmpty: String? {
        guard let self else { return nil }
        return self.isEmpty ? nil : self
    }
}
