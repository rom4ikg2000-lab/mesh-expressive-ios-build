import SwiftUI

struct PortfolioData<Record: Decodable>: Decodable { let data: [Record] }

struct ExamRecord: Decodable, Identifiable {
    let id: Int64
    let name, date, formaGia: String?
    let approbation: Bool?
    let normalizedMarkValue, normalizedMarkBasis: String?
    let primaryMarkValue, primaryMarkBasis, positiveResultThreshold, percentMarkValue, isCredit: Int?
    let examResult: ExamResult?
    struct ExamResult: Decodable {
        let variant, scoreA, scoreB, scoreC, scoreD: Int?
        let url: String?
    }
    var tagLabel: String {
        let form = (formaGia ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !form.isEmpty else { return "Другое" }
        if approbation == true && (form.localizedCaseInsensitiveCompare("ОГЭ") == .orderedSame || form.localizedCaseInsensitiveCompare("ЕГЭ") == .orderedSame) {
            return "Пробный \(form.uppercased())"
        }
        return form
    }
}

struct DiagnosticYear: Decodable {
    let learningYear: String?
    let independentDiagnosticRating: [Diagnostic]?
}

struct Diagnostic: Decodable {
    let subject: String?
    let maxResult: Double?
    let ratingClass, ratingSchool, ratingRegion: Scope?
    struct Scope: Decodable {
        let studentPlace, studentResultMarkValue: Int?
        let studentResult, diagnosticPercentLowerOthers: Double?
        let studentLevel: String?
    }
}

private enum ResultsSection: String, CaseIterable {
    case exams = "Экзамены"
    case diagnostics = "Диагностики"
    case prep = "Подготовка"
}

struct ResultsView: View {
    @EnvironmentObject var diary: Diary
    @State private var section = ResultsSection.exams
    @State private var prepFilter = ExamPrepFilter.all
    @State private var examTag = "Все"
    @State private var revision = UUID()
    var body: some View {
        List {
            Picker("Раздел", selection: $section) {
                ForEach(ResultsSection.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented)
            if section == .prep {
                ExamPrepCatalogRows(filter: $prepFilter)
                    .id(revision)
            } else if let guid = diary.student?.contingent_guid, !guid.isEmpty {
                if section == .diagnostics {
                    LoadedRows(fetch: { () -> [DiagnosticYear] in
                        let result: PortfolioData<DiagnosticYear> = try await diary.get("/api/portfolio/app/persons/\(guid)/diagnostic/independent-rating")
                        return result.data.filter { !($0.independentDiagnosticRating ?? []).isEmpty }
                    }) { years in
                        if years.isEmpty { Text("Результатов независимых диагностик пока нет.").foregroundStyle(.secondary) }
                        ForEach(Array(years.enumerated()), id: \.offset) { _, year in
                            Section(year.learningYear ?? "Диагностики") {
                                ForEach(Array((year.independentDiagnosticRating ?? []).enumerated()), id: \.offset) { _, test in
                                    NavigationLink(test.subject ?? "Диагностика") { DiagnosticDetail(test: test) }
                                }
                            }
                        }
                    }.id("\(guid)/\(revision)")
                } else {
                    LoadedRows(fetch: { () -> [ExamRecord] in
                        let result: PortfolioData<ExamRecord> = try await diary.get("/api/portfolio/app/persons/\(guid)/govexams/list")
                        return result.data.sorted { ($0.date ?? "") > ($1.date ?? "") }
                    }) { exams in
                        if exams.isEmpty { Text("Результатов государственных экзаменов пока нет.").foregroundStyle(.secondary) }
                        if !exams.isEmpty {
                            let tags = Array(Set(exams.map(\.tagLabel))).sorted()
                            Section("Всего результатов: \(exams.count)") {
                                Picker("Вид экзамена", selection: $examTag) {
                                    Text("Все").tag("Все")
                                    ForEach(tags, id: \.self) { Text($0).tag($0) }
                                }
                            }
                        }
                        let filtered = examTag == "Все" ? exams : exams.filter { $0.tagLabel == examTag }
                        if filtered.isEmpty && !exams.isEmpty { Text("Результатов по выбранному виду нет.").foregroundStyle(.secondary) }
                        ForEach(filtered) { exam in
                            NavigationLink { ExamDetail(exam: exam) } label: {
                                VStack(alignment: .leading) {
                                    Text(exam.name ?? "Экзамен")
                                    Text([exam.tagLabel, exam.date.map(readableDate)].compactMap { $0 }.joined(separator: " · "))
                                        .font(.caption).foregroundStyle(.secondary)
                                    if let result = exam.normalizedMarkValue, !result.isEmpty {
                                        Text("Результат: \(result)").font(.caption.weight(.semibold))
                                    } else if let result = exam.percentMarkValue {
                                        Text("Выполнение: \(result)%").font(.caption.weight(.semibold))
                                    }
                                }
                            }
                        }
                    }.id("\(guid)/\(revision)")
                }
            } else { Text("В профиле отсутствует идентификатор ученика.").foregroundStyle(.secondary) }
        }.expressiveListStyle().navigationTitle("Результаты")
            .refreshable { revision = UUID() }
            .onChange(of: diary.student?.id) { _ in examTag = "Все" }
    }
}

private struct ExamDetail: View {
    let exam: ExamRecord
    var body: some View {
        List {
            if let date = exam.date { LabeledContent("Дата", value: readableDate(date)) }
            if let form = exam.formaGia { LabeledContent("Форма", value: form) }
            if exam.approbation == true { Text("Пробный экзамен") }
            if let score = exam.normalizedMarkValue {
                LabeledContent("Результат", value: [score, exam.normalizedMarkBasis].compactMap { $0 }.joined(separator: " из "))
            }
            if let score = exam.primaryMarkValue {
                LabeledContent("Первичный балл", value: [String(score), exam.primaryMarkBasis.map(String.init)].compactMap { $0 }.joined(separator: " из "))
            }
            if let pass = exam.positiveResultThreshold { LabeledContent("Порог", value: String(pass)) }
            if let percent = exam.percentMarkValue { LabeledContent("Процент выполнения", value: "\(percent)%") }
            if exam.isCredit == 1 { Text("Зачёт") }
            if let details = exam.examResult {
                if let variant = details.variant { LabeledContent("Вариант", value: String(variant)) }
                ForEach(Array([details.scoreA, details.scoreB, details.scoreC, details.scoreD].enumerated()), id: \.offset) { index, score in
                    if let score { LabeledContent("Часть " + ["A","B","C","D"][index], value: String(score)) }
                }
                if let url = webLink(details.url) { Link("Открыть протокол", destination: url) }
            }
        }.expressiveListStyle().navigationTitle(exam.name ?? "Экзамен")
    }
}

private struct DiagnosticDetail: View {
    let test: Diagnostic
    var body: some View {
        List {
            if let max = test.maxResult { LabeledContent("Максимальный балл", value: max.formatted()) }
            scope("Класс", test.ratingClass)
            scope("Школа", test.ratingSchool)
            scope("Регион", test.ratingRegion)
        }.expressiveListStyle().navigationTitle(test.subject ?? "Диагностика")
    }
    @ViewBuilder private func scope(_ title: String, _ value: Diagnostic.Scope?) -> some View {
        if let value {
            Section(title) {
                if let result = value.studentResult { LabeledContent("Балл", value: result.formatted()) }
                if let mark = value.studentResultMarkValue { LabeledContent("Оценка", value: String(mark)) }
                if let place = value.studentPlace { LabeledContent("Место", value: String(place)) }
                if let level = value.studentLevel { LabeledContent("Уровень", value: level) }
                if let percent = value.diagnosticPercentLowerOthers {
                    LabeledContent("Участников с результатом ниже", value: "\(percent.formatted())%")
                }
            }
        }
    }
}
