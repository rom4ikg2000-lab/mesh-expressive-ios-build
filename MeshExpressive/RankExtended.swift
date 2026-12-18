import SwiftUI

// Рейтинг класса с именами, динамикой места и карточкой ученика.
// Android-эталон: ui/screens/RatingScreen.kt, MeshRepository.getClassRank /
// fetchSubjectClassRank / fetchLessonClassRank.
//
// Поля ответа `rank/class` объявлены в DTO Android (ClassRankPersonItem),
// поэтому декодируем их через JSONSerialization: сервер отдаёт часть полей
// строками, часть числами.

struct RankRow: Identifiable, Hashable {
    let personId: String?
    let firstName: String?
    let lastName: String?
    let imageId: String?
    let place: Int?
    let place30: Int?
    let average: Double?
    let average30: Double?

    var id: String { personId ?? "\(firstName ?? "")-\(lastName ?? "")-\(place ?? 0)" }
    var name: String {
        let parts = [firstName, lastName].compactMap { $0?.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return parts.isEmpty ? "Ученик" : parts.joined(separator: " ")
    }
    var shortName: String {
        guard let first = firstName, !first.isEmpty else { return name }
        guard let last = lastName, !last.isEmpty else { return first }
        return "\(first) \(last.prefix(1))."
    }
    var delta: Int? {
        guard let place, let place30 else { return nil }
        let diff = place30 - place
        return diff == 0 ? nil : diff
    }
}

enum RankParser {
    static func rows(from data: Data) -> [RankRow] {
        let any = (try? JSONSerialization.jsonObject(with: data)) ?? []
        let list = (any as? [[String: Any]]) ?? ((any as? [String: Any])?["items"] as? [[String: Any]]) ?? []
        return list.map { item in
            let rank = (item["rank"] as? [String: Any]) ?? item
            return RankRow(
                personId: string(item["personId"]),
                firstName: string(item["firstName"]),
                lastName: string(item["lastName"]),
                imageId: string(item["imageId"]),
                place: int(rank["rankPlace"]),
                place30: int(rank["rankPlace30"]),
                average: double(rank["averageMarkFive"]),
                average30: double(rank["averageMarkFive30"])
            )
        }
    }

    private static func string(_ any: Any?) -> String? {
        if let value = any as? String, !value.isEmpty { return value }
        if let value = any as? NSNumber { return value.stringValue }
        return nil
    }
    private static func int(_ any: Any?) -> Int? {
        if let value = any as? Int { return value }
        if let value = any as? Double { return Int(value) }
        if let value = any as? String { return Int(value) }
        return nil
    }
    private static func double(_ any: Any?) -> Double? {
        if let value = any as? Double { return value }
        if let value = any as? Int { return Double(value) }
        if let value = any as? String { return Double(value.replacingOccurrences(of: ",", with: ".")) }
        return nil
    }
}

struct RankOverviewView: View {
    @EnvironmentObject var diary: Diary
    @Environment(\.colorScheme) private var colorScheme
    @State private var day = Date()
    @State private var subjectID: Int64?
    @State private var period30 = false
    @State private var rows: [RankRow] = []
    @State private var loading = false
    @State private var error: String?

    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        DatePicker("", selection: $day, displayedComponents: .date)
                            .labelsHidden()
                            .environment(\.locale, Locale(identifier: "ru_RU"))
                        Spacer()
                        Picker("Период", selection: $period30) {
                            Text("Общий").tag(false)
                            Text("30 дней").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 170)
                    }
                    HStack(spacing: 8) {
                        periodPreset("За год", date: Date())
                        periodPreset("За полугодие", date: semesterEnd)
                        periodPreset("За месяц", date: Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date())
                    }
                    Picker("Предмет", selection: $subjectID) {
                        Text("Все предметы").tag(nil as Int64?)
                        ForEach(diary.subjects) { subject in
                            if let id = subject.subject_id {
                                Text(subject.subject_name ?? "Предмет").tag(Optional(id))
                            }
                        }
                    }
                    .pickerStyle(.menu)
                }
                .padding(14)
                .background(palette.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 20, style: .continuous))

                summary
                list
            }
            .padding(16)
        }
        .background(palette.surface.ignoresSafeArea())
        .navigationTitle("Рейтинг класса")
        .task(id: "\(day.timeIntervalSince1970)/\(subjectID ?? 0)/\(period30)") { await load() }
        .refreshable { await load() }
    }

    private var semesterEnd: Date {
        let calendar = Calendar.current
        let now = Date()
        let year = calendar.component(.year, from: now)
        let month = calendar.component(.month, from: now)
        if month >= 9 { return calendar.date(from: DateComponents(year: year, month: 12, day: 30)) ?? now }
        return calendar.date(from: DateComponents(year: year, month: 5, day: 31)) ?? now
    }

    private func periodPreset(_ title: String, date: Date) -> some View {
        let calendar = Calendar.current
        let active = calendar.isDate(day, inSameDayAs: date)
        return Button {
            day = date
        } label: {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(active ? palette.primary.opacity(0.16) : palette.surfaceContainerHigh.opacity(0.7), in: Capsule())
                .foregroundStyle(active ? palette.primary : palette.onSurfaceVariant)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var place: (RankRow) -> Int? { period30 ? { $0.place30 } : { $0.place } }
    private var average: (RankRow) -> Double? { period30 ? { $0.average30 } : { $0.average } }

    private var myRow: RankRow? {
        let guid = diary.student?.contingent_guid?.lowercased()
        return rows.first { $0.personId?.lowercased() == guid && guid != nil }
    }

    @ViewBuilder private var summary: some View {
        if let mine = myRow, let place = place(mine) {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Ваше место").font(.caption).foregroundStyle(.secondary)
                    Text("\(place) из \(rows.count)").font(.title3.bold())
                }
                Divider().frame(height: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Средний балл").font(.caption).foregroundStyle(.secondary)
                    Text(average(mine).map { $0.formatted(.number.precision(.fractionLength(2)).locale(Locale(identifier: "ru_RU"))) } ?? "—")
                        .font(.title3.bold())
                }
                Spacer()
                if let delta = mine.delta {
                    Label(delta > 0 ? "▲ \(delta)" : "▼ \(abs(delta))", systemImage: delta > 0 ? "arrow.up.right" : "arrow.down.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(delta > 0 ? Color.green : Color.red)
                }
            }
            .padding(14)
            .background(palette.primaryContainer.opacity(0.6), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    @ViewBuilder private var list: some View {
        if loading && rows.isEmpty {
            HStack(spacing: 10) { ProgressView(); Text("Считаем места…").font(.footnote).foregroundStyle(.secondary) }
        } else if let error, rows.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(error).font(.footnote).foregroundStyle(.red)
                Button("Повторить") { Task { await load() } }.buttonStyle(.bordered)
            }
        } else if rows.isEmpty {
            Text("За выбранную дату рейтинга нет: возможно, в классе ещё нет оценок с весом.")
                .font(.footnote).foregroundStyle(.secondary)
        } else {
            let sorted = rows.filter { place($0) != nil }.sorted { (place($0) ?? 0) < (place($1) ?? 0) }
            VStack(spacing: 0) {
                ForEach(sorted) { row in
                    NavigationLink {
                        RankPersonView(row: row, rankDate: day, subjectID: subjectID)
                    } label: {
                        rowView(row)
                    }
                    .buttonStyle(.plain)
                    if row.id != sorted.last?.id { Divider().padding(.leading, 44) }
                }
            }
            .padding(.horizontal, 14)
            .background(palette.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            Text("Всего в рейтинге: \(sorted.count)")
                .font(.caption).foregroundStyle(.secondary).padding(.leading, 4)
        }
    }

    private func rowView(_ row: RankRow) -> some View {
        let isMe = row.personId?.lowercased() == diary.student?.contingent_guid?.lowercased() && row.personId != nil
        return HStack(spacing: 12) {
            Text(place(row).map(String.init) ?? "—")
                .font(.subheadline.bold())
                .frame(width: 28, alignment: .leading)
                .foregroundStyle(isMe ? palette.primary : .primary)
            VStack(alignment: .leading, spacing: 1) {
                Text(isMe ? "\(row.shortName) · вы" : row.shortName)
                    .font(.subheadline.weight(isMe ? .semibold : .regular))
                if let delta = row.delta {
                    Text(delta > 0 ? "Поднялись на \(delta)" : "Опустились на \(abs(delta))")
                        .font(.caption2).foregroundStyle(delta > 0 ? .green : .red)
                }
            }
            Spacer()
            if let value = average(row) {
                Text(value.formatted(.number.precision(.fractionLength(2)).locale(Locale(identifier: "ru_RU"))))
                    .font(.subheadline.weight(.medium))
            }
            Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 9)
        .contentShape(Rectangle())
    }

    private func load() async {
        guard let student = diary.student, let classUnit = student.class_unit_id, let guid = student.contingent_guid else {
            error = "В профиле нет класса — рейтинг недоступен."
            return
        }
        loading = true; error = nil
        defer { loading = false }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd"
        var query: [URLQueryItem] = [
            URLQueryItem(name: "personId", value: guid),
            URLQueryItem(name: "classUnitId", value: String(classUnit)),
            URLQueryItem(name: "date", value: format.string(from: day))
        ]
        if let subjectID { query.append(URLQueryItem(name: "subjectId", value: String(subjectID))) }
        do {
            let (data, _) = try await diary.requestData("/api/ej/rating/v1/rank/class", queryItems: query, headers: ["X-Mes-Subsystem": "familymp", "client-type": "diary-mobile"])
            rows = RankParser.rows(from: data)
        } catch is CancellationError {
            return
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}

/// Карточка одноклассника: KPI, средний балл, место. Свои оценки — переход в журнал.
struct RankPersonView: View {
    let row: RankRow
    let rankDate: Date
    let subjectID: Int64?
    @EnvironmentObject var diary: Diary
    @Environment(\.colorScheme) private var colorScheme
    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                VStack(spacing: 8) {
                    Circle()
                        .fill(palette.primary.opacity(0.14))
                        .frame(width: 74, height: 74)
                        .overlay {
                            Text(row.name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined())
                                .font(.title3.bold())
                                .foregroundStyle(palette.primary)
                        }
                    Text(row.name).font(.title3.bold())
                    if let subject = subjectName {
                        Text(subject).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 8)

                HStack(spacing: 12) {
                    metric("Место", row.place.map(String.init) ?? "—", palette.primary)
                    metric("Средний", row.average.map { $0.formatted(.number.precision(.fractionLength(2)).locale(Locale(identifier: "ru_RU"))) } ?? "—", .orange)
                    metric("За 30 дней", row.place30.map(String.init) ?? "—", .blue)
                }

                if let delta = row.delta {
                    Label(
                        delta > 0 ? "Поднялись на \(delta) позиций за 30 дней" : "Опустились на \(abs(delta)) позиций за 30 дней",
                        systemImage: delta > 0 ? "arrow.up.right.circle" : "arrow.down.right.circle"
                    )
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(delta > 0 ? .green : .red)
                }

                Text("Подробные оценки других учеников МЭШ не отдаёт: доступны только место и средний балл.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }
            .padding(16)
        }
        .background(palette.surface.ignoresSafeArea())
        .navigationTitle(row.shortName)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var subjectName: String? {
        guard let subjectID else { return nil }
        return diary.subjects.first { $0.subject_id == subjectID }?.subject_name
    }

    private func metric(_ title: String, _ value: String, _ color: Color) -> some View {
        VStack(spacing: 3) {
            Text(value).font(.title3.bold()).foregroundStyle(color)
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(palette.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
