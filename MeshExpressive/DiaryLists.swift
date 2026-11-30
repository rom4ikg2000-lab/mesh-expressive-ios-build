import SwiftUI

/// Keeps each response with the screen and the exact filter that requested it.
struct LoadedRows<Value, Rows: View>: View {
    let fetch: () async throws -> Value
    @ViewBuilder let rows: (Value) -> Rows
    @State private var result: Result<Value, Error>?
    @State private var request = UUID()

    var body: some View {
        Group {
            switch result {
            case nil:
                ProgressView("Загрузка")
            case .success(let value):
                rows(value)
            case .failure(let error):
                Text(error.localizedDescription).foregroundStyle(.red)
                Button("Повторить") { Task { await load() } }
            }
        }.task { await load() }
    }

    @MainActor private func load() async {
        let id = UUID()
        request = id
        result = nil
        let response: Result<Value, Error>
        do { response = .success(try await fetch()) }
        catch { response = .failure(error) }
        if request == id && !Task.isCancelled { result = response }
    }
}

struct DiaryDatePicker: View {
    @Binding var selection: Date
    @State private var expanded = false
    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            DatePicker("Дата", selection: $selection, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .environment(\.locale, Locale(identifier: "ru_RU"))
                .onChange(of: selection) { _ in expanded = false }
        } label: {
            LabeledContent("Дата", value: selection.formatted(
                Date.FormatStyle(date: .abbreviated, time: .omitted, locale: Locale(identifier: "ru_RU"))
            ))
        }
    }
}

struct RankView: View {
    @EnvironmentObject var diary: Diary
    @State private var day = Date()
    @State private var subjectID: Int64?
    @State private var month = false
    @State private var refresh = UUID()

    var body: some View {
        List {
            Section {
                DiaryDatePicker(selection: $day)
                Picker("Предмет", selection: $subjectID) {
                    Text("Все предметы").tag(nil as Int64?)
                    ForEach(diary.subjects) { subject in
                        if let id = subject.subject_id {
                            Text(subject.subject_name ?? "Предмет").tag(Optional(id))
                        }
                    }
                }
                Picker("Период", selection: $month) {
                    Text("Общий").tag(false)
                    Text("За 30 дней").tag(true)
                }.pickerStyle(.segmented)
            }
            LoadedRows(fetch: getRanks) { ranks in
                let sorted = ranks.filter { place($0) != nil }.sorted { (place($0) ?? 0) < (place($1) ?? 0) }
                if sorted.isEmpty {
                    Text("За выбранную дату и период мест в рейтинге нет.").foregroundStyle(.secondary)
                }
                ForEach(Array(sorted.enumerated()), id: \.offset) { _, row in
                    HStack {
                        Text(place(row).map(String.init) ?? "—").bold().frame(minWidth: 30)
                        Text(row.personId?.lowercased() == diary.student?.contingent_guid?.lowercased() && row.personId != nil ? "Вы" : "Одноклассник")
                        Spacer()
                        if let average = month ? row.rank?.averageMarkFive30 : row.rank?.averageMarkFive {
                            Text(average, format: .number.precision(.fractionLength(2)))
                        }
                    }
                }
            }.id("\(day.timeIntervalSince1970)/\(subjectID ?? 0)/\(diary.student?.id ?? 0)/\(refresh)")
        }.navigationTitle("Рейтинг класса").refreshable { refresh = UUID() }
    }

    private func place(_ item: ClassRank) -> Int? {
        let value = month ? item.rank?.rankPlace30 : item.rank?.rankPlace
        return value.flatMap { $0 > 0 ? $0 : nil }
    }

    private func getRanks() async throws -> [ClassRank] {
        guard let student = diary.student, let id = student.class_unit_id, let guid = student.contingent_guid else {
            throw AuthError.invalidResponse
        }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd"
        var query = ["personId": guid, "classUnitId": String(id), "date": format.string(from: day)]
        if let subjectID { query["subjectId"] = String(subjectID) }
        return try await diary.get("/api/ej/rating/v1/rank/class", query: query)
    }
}
