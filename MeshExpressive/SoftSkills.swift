import SwiftUI

// MARK: - Academic Years & Soft Skills DTOs

struct AcademicYearItemDTO: Decodable, Identifiable, Hashable {
    let id: Int?
    let academic_year_id: Int?
    let name: String?
    let title: String?
    let begin_date: String?
    let end_date: String?
    let current_year: Bool?
    let is_current: Bool?

    var resolvedID: Int { id ?? academic_year_id ?? 0 }
    var displayName: String {
        if let name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return name }
        if let title, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return title }
        return "Учебный год \(resolvedID)"
    }
    var isCurrent: Bool { current_year ?? is_current ?? false }

    private struct ItemsWrapper: Decodable { let items: [AcademicYearItemDTO]? }
    private struct DataWrapper: Decodable { let data: [AcademicYearItemDTO]? }

    static func decodeList(from data: Data) throws -> [AcademicYearItemDTO] {
        let decoder = JSONDecoder()
        if let array = try? decoder.decode([AcademicYearItemDTO].self, from: data) {
            return array
        }
        if let wrappedItems = try? decoder.decode(ItemsWrapper.self, from: data), let items = wrappedItems.items {
            return items
        }
        if let wrappedData = try? decoder.decode(DataWrapper.self, from: data), let items = wrappedData.data {
            return items
        }
        return try decoder.decode([AcademicYearItemDTO].self, from: data)
    }
}

struct SoftSkillsPeriodsResponseDTO: Decodable {
    let items: [SoftSkillsPeriodDTO]?
    let data: [SoftSkillsPeriodDTO]?
    let periods: [SoftSkillsPeriodDTO]?

    var resolvedPeriods: [SoftSkillsPeriodDTO] {
        items ?? data ?? periods ?? []
    }
}

struct SoftSkillsPeriodDTO: Decodable, Identifiable, Hashable {
    let id: Int?
    let period_id: Int?
    let name: String?
    let title: String?
    let period_name: String?
    let startDate: String?
    let endDate: String?
    let begin_date: String?
    let end_date: String?
    let isCurrent: Bool?
    let is_current: Bool?
    let current: Bool?
    let active: Bool?
    let exist_teacher_answer: Bool?
    let exist_student_answer: Bool?

    var resolvedID: Int { period_id ?? id ?? 0 }
    var displayName: String {
        if let period_name, !period_name.isEmpty { return period_name }
        if let name, !name.isEmpty { return name }
        if let title, !title.isEmpty { return title }
        return "Период \(resolvedID)"
    }
    var isActive: Bool { is_current ?? isCurrent ?? current ?? active ?? false }
}

struct SoftSkillsTeacherSubjectsResponseDTO: Decodable {
    let items: [SoftSkillsTeacherDTO]?
    let teachers: [SoftSkillsTeacherDTO]?
    let data: [SoftSkillsTeacherDTO]?

    var resolvedTeachers: [SoftSkillsTeacherDTO] {
        items ?? teachers ?? data ?? []
    }
}

struct SoftSkillsTeacherDTO: Decodable, Identifiable, Hashable {
    let id: Int64?
    let staff_id: Int64?
    let organization_id: Int64?
    let teacherId: Int64?
    let personId: String?
    let firstName: String?
    let lastName: String?
    let middleName: String?
    let fullName: String?
    let fio: String?
    let teacher_fio: String?
    let subjects: [SoftSkillsSubjectDTO]?

    var resolvedID: Int64 { staff_id ?? id ?? teacherId ?? 0 }
    var displayName: String {
        if let teacher_fio, !teacher_fio.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return teacher_fio }
        if let fullName, !fullName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return fullName }
        if let fio, !fio.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return fio }
        let parts = [lastName, firstName, middleName].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        return parts.isEmpty ? "Учитель #\(resolvedID)" : parts.joined(separator: " ")
    }
}

struct SoftSkillsSubjectDTO: Decodable, Identifiable, Hashable {
    let id: Int64?
    let subject_id: Int64?
    let subjectId: Int64?
    let name: String?
    let subject_name: String?
    let subjectName: String?
    let title: String?

    var resolvedID: Int64 { subject_id ?? id ?? subjectId ?? 0 }
    var displayName: String { subject_name ?? name ?? subjectName ?? title ?? "Предмет" }
}

struct SoftSkillsTeacherSurveyResponseDTO: Decodable {
    let id: Int64?
    let surveyId: Int64?
    let teacherId: Int64?
    let teacher: SoftSkillsTeacherDTO?
    let groups: [SoftSkillsGroupResultDTO]?
    let results: [SoftSkillsGroupResultDTO]?
    let items: [SoftSkillsGroupResultDTO]?

    var resolvedGroups: [SoftSkillsGroupResultDTO] {
        groups ?? results ?? items ?? []
    }
}

struct SoftSkillsStudentSurveyResponseDTO: Decodable {
    let id: Int64?
    let surveyId: Int64?
    let studentPersonId: String?
    let periodId: Int?
    let academicYearId: Int?
    let groups: [SoftSkillsGroupResultDTO]?
    let results: [SoftSkillsGroupResultDTO]?
    let items: [SoftSkillsGroupResultDTO]?
    let answers: [SoftSkillsResultItemDTO]?

    var resolvedSurveyID: Int64? { surveyId ?? id }
    var resolvedGroups: [SoftSkillsGroupResultDTO] {
        groups ?? results ?? items ?? []
    }
}

struct SoftSkillsGroupResultDTO: Decodable, Identifiable {
    let id: Int64?
    let groupId: Int64?
    let name: String?
    let title: String?
    let percent: Double?
    let score: Double?
    let averagePercent: Double?
    let items: [SoftSkillsResultItemDTO]?
    let questions: [SoftSkillsResultItemDTO]?
    let answers: [SoftSkillsResultItemDTO]?

    var resolvedID: Int64 { id ?? groupId ?? 0 }
    var displayName: String { name ?? title ?? "Навык" }
    var resolvedPercent: Double? { percent ?? averagePercent ?? score }
    var resolvedItems: [SoftSkillsResultItemDTO] {
        items ?? questions ?? answers ?? []
    }
}

struct SoftSkillsResultItemDTO: Decodable, Identifiable {
    let id: Int64?
    let questionId: Int64?
    let answerId: Int64?
    let answerOptionId: Int64?
    let questionText: String?
    let title: String?
    let name: String?
    let answerText: String?
    let percent: Double?
    let score: Double?
    let value: Double?
    let weight: Double?

    var resolvedQuestionID: Int64 { questionId ?? id ?? 0 }
    var resolvedAnswerID: Int64? { answerId ?? answerOptionId }
    var displayQuestion: String { questionText ?? title ?? name ?? "Вопрос #\(resolvedQuestionID)" }
    var resolvedPercent: Double? { percent ?? score ?? value }
}

struct SoftSkillsQuestionsAnswersResponseDTO: Decodable {
    let groups: [SoftSkillsQuestionGroupTemplateDTO]?
    let items: [SoftSkillsQuestionGroupTemplateDTO]?
    let questionGroups: [SoftSkillsQuestionGroupTemplateDTO]?
    let data: [SoftSkillsQuestionGroupTemplateDTO]?

    var resolvedGroups: [SoftSkillsQuestionGroupTemplateDTO] {
        groups ?? questionGroups ?? items ?? data ?? []
    }
}

struct SoftSkillsQuestionGroupTemplateDTO: Decodable, Identifiable {
    let id: Int64?
    let name: String?
    let title: String?
    let description: String?
    let questions: [SoftSkillsQuestionTemplateDTO]?
    let items: [SoftSkillsQuestionTemplateDTO]?

    var resolvedID: Int64 { id ?? 0 }
    var displayName: String { name ?? title ?? "Группа" }
    var resolvedQuestions: [SoftSkillsQuestionTemplateDTO] {
        questions ?? items ?? []
    }
}

struct SoftSkillsQuestionTemplateDTO: Decodable, Identifiable {
    let id: Int64?
    let questionId: Int64?
    let text: String?
    let title: String?
    let name: String?
    let answers: [SoftSkillsAnswerOptionDTO]?
    let answerOptions: [SoftSkillsAnswerOptionDTO]?
    let options: [SoftSkillsAnswerOptionDTO]?

    var resolvedID: Int64 { questionId ?? id ?? 0 }
    var displayText: String { text ?? title ?? name ?? "Вопрос #\(resolvedID)" }
    var resolvedOptions: [SoftSkillsAnswerOptionDTO] {
        answers ?? answerOptions ?? options ?? []
    }
}

struct SoftSkillsAnswerOptionDTO: Decodable, Identifiable, Hashable {
    let id: Int64?
    let answerId: Int64?
    let text: String?
    let title: String?
    let name: String?
    let value: Double?
    let percent: Double?
    let score: Double?
    let order: Int?

    var resolvedID: Int64 { answerId ?? id ?? 0 }
    var displayText: String { text ?? title ?? name ?? "Вариант #\(resolvedID)" }
    var resolvedPercent: Double? { percent ?? score ?? value }
}

struct SoftSkillsSaveSurveyRequestDTO: Encodable {
    let studentPersonId: String
    let periodId: Int
    let academicYearId: Int
    let surveyId: Int64?
    let answers: [SoftSkillsAnswerInputDTO]
}

struct SoftSkillsAnswerInputDTO: Codable, Equatable, Hashable {
    let questionId: Int64
    let answerId: Int64
}

struct SoftSkillsSaveSurveyResponseDTO: Decodable {
    let id: Int64?
    let surveyId: Int64?
    let status: String?
    let success: Bool?

    var resolvedSurveyID: Int64? { surveyId ?? id }
}

// MARK: - Domain Snapshot & Helpers

struct SoftSkillsSnapshot {
    let periods: [SoftSkillsPeriodDTO]
    let selectedPeriodId: Int?
    let teachers: [SoftSkillsTeacherDTO]
    let questionGroups: [SoftSkillsQuestionGroupTemplateDTO]
    let studentSurvey: SoftSkillsStudentSurveyResponseDTO?
    let teacherSurveys: [Int64: SoftSkillsTeacherSurveyResponseDTO]
}

enum SoftSkillsSurveyHelper {
    static func changedAnswers(
        new: [SoftSkillsAnswerInputDTO],
        existing: [SoftSkillsAnswerInputDTO],
        isEditing: Bool
    ) -> [SoftSkillsAnswerInputDTO] {
        guard isEditing else { return new }
        let existingByQuestion = Dictionary(existing.map { ($0.questionId, $0.answerId) }, uniquingKeysWith: { _, latest in latest })
        return new.filter { item in
            existingByQuestion[item.questionId] != item.answerId
        }
    }

    static func extractStudentAnswers(from survey: SoftSkillsStudentSurveyResponseDTO?) -> [SoftSkillsAnswerInputDTO] {
        guard let survey else { return [] }
        let groupItems = survey.resolvedGroups.flatMap(\.resolvedItems)
        let allItems = groupItems + (survey.answers ?? [])
        var seen = Set<Int64>()
        var result: [SoftSkillsAnswerInputDTO] = []
        for item in allItems {
            let qid = item.resolvedQuestionID
            guard qid > 0, let aid = item.resolvedAnswerID, !seen.contains(qid) else { continue }
            seen.insert(qid)
            result.append(SoftSkillsAnswerInputDTO(questionId: qid, answerId: aid))
        }
        return result
    }
}

// MARK: - Diary Extension

extension Diary {
    private func softSkillsHeaders(academicYearId: Int) -> [String: String] {
        var headers: [String: String] = [
            "aid": String(academicYearId),
            "profile-id": currentProfileID,
            "X-Mes-Subsystem": region.mesSubsystem
        ]
        if let token, !token.isEmpty {
            headers["Auth-Token"] = token
        }
        return headers
    }

    func fetchAcademicYears() async throws -> [AcademicYearItemDTO] {
        let (data, _) = try await requestData("/api/ej/core/family/v1/academic_years")
        return try AcademicYearItemDTO.decodeList(from: data)
    }

    func fetchSoftSkills(academicYearId: Int, periodId: Int?) async throws -> SoftSkillsSnapshot {
        guard !region.isGosuslugiProvider else {
            throw AuthError.invalidResponse
        }
        guard let studentPersonId = student?.contingent_guid, !studentPersonId.isEmpty else {
            throw AuthError.invalidResponse
        }

        let headers = softSkillsHeaders(academicYearId: academicYearId)
        let decoder = JSONDecoder()

        let (periodsData, _) = try await requestData(
            "/api/soft_skills/v1/periods",
            queryItems: [URLQueryItem(name: "student_person_id", value: studentPersonId)],
            headers: headers
        )
        let periods = try decoder.decode(SoftSkillsPeriodsResponseDTO.self, from: periodsData).resolvedPeriods
        let resolvedPeriodId = periodId ?? periods.first(where: { $0.isActive })?.resolvedID ?? periods.first?.resolvedID

        var teacherQuery = [URLQueryItem(name: "student_person_id", value: studentPersonId)]
        if let resolvedPeriodId {
            teacherQuery.append(URLQueryItem(name: "period_id", value: String(resolvedPeriodId)))
        }
        let (teachersData, _) = try await requestData(
            "/api/soft_skills/v1/teacherSubjects/forStudent",
            queryItems: teacherQuery,
            headers: headers
        )
        let teachers = try decoder.decode(SoftSkillsTeacherSubjectsResponseDTO.self, from: teachersData).resolvedTeachers

        let questionGroups = try await fetchSoftSkillsQuestions(
            classLevelId: student?.class_level_id,
            headers: headers,
            decoder: decoder
        )

        let studentOrgID: Int64? = student.flatMap { $0.effectiveSchoolID }
        let teacherOrgID: Int64? = teachers.compactMap { $0.organization_id }.first { $0 > 0 }
        let orgId: Int64 = studentOrgID ?? teacherOrgID ?? 0

        var surveyQuery = [URLQueryItem(name: "student_person_id", value: studentPersonId)]
        if let resolvedPeriodId {
            surveyQuery.append(URLQueryItem(name: "period_id", value: String(resolvedPeriodId)))
        }
        if orgId > 0 {
            surveyQuery.append(URLQueryItem(name: "organization_id", value: String(orgId)))
        }

        let studentSurvey: SoftSkillsStudentSurveyResponseDTO?
        if let (studentData, _) = try? await requestData(
            "/api/soft_skills/v1/survey/studentSurvey",
            queryItems: surveyQuery,
            headers: headers
        ) {
            studentSurvey = try? decoder.decode(SoftSkillsStudentSurveyResponseDTO.self, from: studentData)
        } else {
            studentSurvey = nil
        }

        var teacherSurveys: [Int64: SoftSkillsTeacherSurveyResponseDTO] = [:]
        for teacher in teachers {
            let tid = teacher.resolvedID
            guard tid > 0 else { continue }
            let tOrgId = teacher.organization_id.flatMap { $0 > 0 ? $0 : nil } ?? orgId
            var tQuery = [URLQueryItem(name: "student_person_id", value: studentPersonId), URLQueryItem(name: "staff_id", value: String(tid))]
            if let resolvedPeriodId { tQuery.append(URLQueryItem(name: "period_id", value: String(resolvedPeriodId))) }
            if tOrgId > 0 { tQuery.append(URLQueryItem(name: "organization_id", value: String(tOrgId))) }
            if let (tData, _) = try? await requestData(
                "/api/soft_skills/v1/survey/teacherSurvey",
                queryItems: tQuery,
                headers: headers
            ), let decoded = try? decoder.decode(SoftSkillsTeacherSurveyResponseDTO.self, from: tData) {
                teacherSurveys[tid] = decoded
            }
        }

        return SoftSkillsSnapshot(
            periods: periods,
            selectedPeriodId: resolvedPeriodId,
            teachers: teachers,
            questionGroups: questionGroups,
            studentSurvey: studentSurvey,
            teacherSurveys: teacherSurveys
        )
    }

    private func fetchSoftSkillsQuestions(
        classLevelId: Int?,
        headers: [String: String],
        decoder: JSONDecoder
    ) async throws -> [SoftSkillsQuestionGroupTemplateDTO] {
        // First request with parallel=nil (no parallel query parameter); fall back to classLevel if needed.
        if let (data, _) = try? await requestData(
            "/api/soft_skills/v1/survey/questionsAnswers",
            queryItems: [],
            headers: headers
        ), let decoded = try? decoder.decode(SoftSkillsQuestionsAnswersResponseDTO.self, from: data),
           !decoded.resolvedGroups.isEmpty {
            return decoded.resolvedGroups
        }

        guard let classLevelId else { return [] }
        let (fallbackData, _) = try await requestData(
            "/api/soft_skills/v1/survey/questionsAnswers",
            queryItems: [URLQueryItem(name: "parallel", value: String(classLevelId))],
            headers: headers
        )
        return try decoder.decode(SoftSkillsQuestionsAnswersResponseDTO.self, from: fallbackData).resolvedGroups
    }

    @discardableResult
    func saveSoftSkillsSurvey(
        studentPersonId: String,
        periodId: Int,
        academicYearId: Int,
        answers: [SoftSkillsAnswerInputDTO],
        existingAnswers: [SoftSkillsAnswerInputDTO],
        surveyId: Int64?
    ) async throws -> SoftSkillsSaveSurveyResponseDTO {
        let payloadAnswers = SoftSkillsSurveyHelper.changedAnswers(
            new: answers,
            existing: existingAnswers,
            isEditing: surveyId != nil
        )
        let requestDTO = SoftSkillsSaveSurveyRequestDTO(
            studentPersonId: studentPersonId,
            periodId: periodId,
            academicYearId: academicYearId,
            surveyId: surveyId,
            answers: payloadAnswers
        )
        let body = try JSONEncoder().encode(requestDTO)
        let (data, _) = try await requestData(
            "/api/soft_skills/v1/survey",
            method: "POST",
            headers: softSkillsHeaders(academicYearId: academicYearId),
            body: body
        )
        if data.isEmpty {
            return SoftSkillsSaveSurveyResponseDTO(id: surveyId, surveyId: surveyId, status: "ok", success: true)
        }
        return (try? JSONDecoder().decode(SoftSkillsSaveSurveyResponseDTO.self, from: data))
            ?? SoftSkillsSaveSurveyResponseDTO(id: surveyId, surveyId: surveyId, status: "ok", success: true)
    }

    func deleteSoftSkillsSurvey(surveyId: Int64, academicYearId: Int) async throws {
        _ = try await requestData(
            "/api/soft_skills/v1/survey/\(surveyId)",
            method: "DELETE",
            headers: softSkillsHeaders(academicYearId: academicYearId)
        )
    }
}

// MARK: - SwiftUI Views

struct SoftSkillsView: View {
    @ObservedObject var diary: Diary

    @State private var years: [AcademicYearItemDTO] = []
    @State private var selectedYearId: Int?
    @State private var selectedPeriodId: Int?
    @State private var selectedTeacherId: Int64? // nil = Все учителя

    @State private var snapshot: SoftSkillsSnapshot?
    @State private var loading = false
    @State private var errorMessage: String?
    @State private var showSelfEvaluation = false
    @State private var showDeleteConfirmation = false
    @State private var actionBusy = false

    var body: some View {
        Group {
            if diary.region.isGosuslugiProvider {
                unavailableView(
                    icon: "person.badge.shield.checkmark",
                    title: "Недоступно для данного региона",
                    message: "Раздел «Гибкие навыки» поддерживается только для профилей МЭШ."
                )
            } else if diary.student?.contingent_guid?.isEmpty ?? true {
                unavailableView(
                    icon: "person.crop.circle.badge.exclamationmark",
                    title: "Профиль ученика неполный",
                    message: "Отсутствует идентификатор ученика (contingent_guid). Попробуйте обновить профиль."
                )
            } else {
                contentView
            }
        }
        .expressiveListStyle()
        .navigationTitle("Гибкие навыки")
        .task(id: diary.student?.id) {
            await loadInitial()
        }
        .sheet(isPresented: $showSelfEvaluation) {
            if let snapshot,
               let yearId = selectedYearId,
               let periodId = snapshot.selectedPeriodId ?? selectedPeriodId,
               let guid = diary.student?.contingent_guid {
                SelfEvaluationSheet(
                    diary: diary,
                    studentPersonId: guid,
                    academicYearId: yearId,
                    periodId: periodId,
                    questionGroups: snapshot.questionGroups,
                    existingSurvey: snapshot.studentSurvey
                ) {
                    Task { await reloadSnapshot() }
                }
            }
        }
        .alert("Удалить самооценку?", isPresented: $showDeleteConfirmation) {
            Button("Отмена", role: .cancel) {}
            Button("Удалить", role: .destructive) {
                Task { await deleteSurvey() }
            }
        } message: {
            Text("Ваши ответы за выбранный период будут удалены.")
        }
    }

    @ViewBuilder
    private var contentView: some View {
        List {
            if !years.isEmpty || !(snapshot?.periods.isEmpty ?? true) {
                Section("Фильтры") {
                    if !years.isEmpty {
                        Picker("Учебный год", selection: Binding(
                            get: { selectedYearId ?? years.first?.resolvedID ?? 0 },
                            set: { newValue in
                                selectedYearId = newValue
                                selectedPeriodId = nil
                                Task { await reloadSnapshot() }
                            }
                        )) {
                            ForEach(years, id: \.resolvedID) { year in
                                Text(year.displayName).tag(year.resolvedID)
                            }
                        }
                    }

                    if let periods = snapshot?.periods, !periods.isEmpty {
                        Picker("Период", selection: Binding(
                            get: { selectedPeriodId ?? snapshot?.selectedPeriodId ?? periods.first?.resolvedID ?? 0 },
                            set: { newValue in
                                selectedPeriodId = newValue
                                Task { await reloadSnapshot() }
                            }
                        )) {
                            ForEach(periods, id: \.resolvedID) { period in
                                Text(period.displayName).tag(period.resolvedID)
                            }
                        }
                    }

                    if let teachers = snapshot?.teachers, !teachers.isEmpty {
                        Picker("Учитель", selection: $selectedTeacherId) {
                            Text("Все учителя").tag(Int64?.none)
                            ForEach(teachers, id: \.resolvedID) { teacher in
                                Text(teacher.displayName).tag(Optional(teacher.resolvedID))
                            }
                        }
                    }
                }
            }

            if loading {
                Section {
                    HStack {
                        Spacer()
                        ProgressView("Загрузка навыков...")
                        Spacer()
                    }
                    .padding(.vertical, 16)
                }
            } else if let errorMessage {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Не удалось загрузить данные")
                            .font(.headline)
                        Text(errorMessage)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Button("Повторить") {
                            Task { await loadInitial() }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding(.vertical, 8)
                }
            } else if let snapshot {
                actionSection(snapshot: snapshot)
                groupsSection(snapshot: snapshot)
            }
        }
        .refreshable {
            await reloadSnapshot()
        }
    }

    @ViewBuilder
    private func actionSection(snapshot: SoftSkillsSnapshot) -> some View {
        let hasSurvey = snapshot.studentSurvey?.resolvedSurveyID != nil
        Section {
            if !snapshot.questionGroups.isEmpty {
                Button {
                    showSelfEvaluation = true
                } label: {
                    Label(
                        hasSurvey ? "Редактировать самооценку" : "Пройти самооценку",
                        systemImage: hasSurvey ? "pencil.circle.fill" : "checkmark.circle.fill"
                    )
                }
                .disabled(actionBusy)
            }

            if hasSurvey {
                Button(role: .destructive) {
                    showDeleteConfirmation = true
                } label: {
                    Label("Удалить самооценку", systemImage: "trash")
                }
                .disabled(actionBusy)
            }
        }
    }

    @ViewBuilder
    private func groupsSection(snapshot: SoftSkillsSnapshot) -> some View {
        let rows = buildGroupRows(snapshot: snapshot)
        if rows.isEmpty {
            Section {
                Text("За выбранный период оценок по гибким навыкам пока нет.")
                    .foregroundStyle(.secondary)
            }
        } else {
            ForEach(rows) { group in
                Section {
                    ForEach(group.questions) { question in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(question.title)
                                .font(.subheadline.weight(.medium))
                            HStack(spacing: 12) {
                                metricBadge(title: "Учителя", value: question.teacherPercent)
                                metricBadge(title: "Ученик", value: question.studentPercent)
                                if let delta = question.delta {
                                    deltaBadge(delta: delta)
                                }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                } header: {
                    HStack {
                        Text(group.title)
                        Spacer()
                        if let tAvg = group.teacherPercent {
                            Text("Учителя: \(Int(tAvg.rounded()))%")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private func metricBadge(title: String, value: Double?) -> some View {
        HStack(spacing: 4) {
            Text(title + ":")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value.map { "\(Int($0.rounded()))%" } ?? "—")
                .font(.caption.weight(.semibold))
        }
    }

    private func deltaBadge(delta: Double) -> some View {
        let rounded = Int(delta.rounded())
        let prefix = rounded > 0 ? "+" : ""
        let color: Color = rounded > 0 ? .green : (rounded < 0 ? .orange : .secondary)
        return Text("Δ \(prefix)\(rounded)%")
            .font(.caption.weight(.semibold))
            .foregroundStyle(color)
    }

    private func unavailableView(icon: String, title: String, message: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text(title)
                .font(.headline)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Data Loading

    private func loadInitial() async {
        guard !diary.region.isGosuslugiProvider,
              let guid = diary.student?.contingent_guid, !guid.isEmpty else { return }
        loading = true
        errorMessage = nil
        do {
            let fetchedYears = try await diary.fetchAcademicYears()
            years = fetchedYears
            if selectedYearId == nil {
                selectedYearId = fetchedYears.first(where: { $0.isCurrent })?.resolvedID ?? fetchedYears.first?.resolvedID
            }
            if let yearId = selectedYearId {
                snapshot = try await diary.fetchSoftSkills(academicYearId: yearId, periodId: selectedPeriodId)
                selectedPeriodId = snapshot?.selectedPeriodId
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        loading = false
    }

    private func reloadSnapshot() async {
        guard let yearId = selectedYearId else {
            await loadInitial()
            return
        }
        loading = true
        errorMessage = nil
        do {
            let result = try await diary.fetchSoftSkills(academicYearId: yearId, periodId: selectedPeriodId)
            snapshot = result
            selectedPeriodId = result.selectedPeriodId
        } catch {
            errorMessage = error.localizedDescription
        }
        loading = false
    }

    private func deleteSurvey() async {
        guard let surveyId = snapshot?.studentSurvey?.resolvedSurveyID,
              let yearId = selectedYearId else { return }
        actionBusy = true
        do {
            try await diary.deleteSoftSkillsSurvey(surveyId: surveyId, academicYearId: yearId)
            await reloadSnapshot()
        } catch {
            errorMessage = error.localizedDescription
        }
        actionBusy = false
    }

    // MARK: - Aggregation

    private struct GroupDisplayRow: Identifiable {
        let id: String
        let title: String
        let teacherPercent: Double?
        let questions: [QuestionDisplayRow]
    }

    private struct QuestionDisplayRow: Identifiable {
        let id: String
        let title: String
        let teacherPercent: Double?
        let studentPercent: Double?
        var delta: Double? {
            guard let s = studentPercent, let t = teacherPercent else { return nil }
            return s - t
        }
    }

    private func buildGroupRows(snapshot: SoftSkillsSnapshot) -> [GroupDisplayRow] {
        let activeTeacherSurveys: [SoftSkillsTeacherSurveyResponseDTO]
        if let selectedTeacherId {
            activeTeacherSurveys = snapshot.teacherSurveys[selectedTeacherId].map { [$0] } ?? []
        } else {
            activeTeacherSurveys = Array(snapshot.teacherSurveys.values)
        }

        var teacherQuestionScores: [Int64: [Double]] = [:]
        var teacherQuestionTitles: [Int64: String] = [:]
        var teacherGroupScores: [Int64: [Double]] = [:]

        for survey in activeTeacherSurveys {
            for group in survey.resolvedGroups {
                if let gp = group.resolvedPercent {
                    teacherGroupScores[group.resolvedID, default: []].append(gp)
                }
                for item in group.resolvedItems {
                    let qid = item.resolvedQuestionID
                    if teacherQuestionTitles[qid] == nil {
                        teacherQuestionTitles[qid] = item.displayQuestion
                    }
                    if let p = item.resolvedPercent {
                        teacherQuestionScores[qid, default: []].append(p)
                    }
                }
            }
        }

        var studentQuestionScores: [Int64: Double] = [:]
        if let studentSurvey = snapshot.studentSurvey {
            for group in studentSurvey.resolvedGroups {
                for item in group.resolvedItems {
                    if let p = item.resolvedPercent {
                        studentQuestionScores[item.resolvedQuestionID] = p
                    }
                }
            }
            for item in studentSurvey.answers ?? [] {
                if let p = item.resolvedPercent {
                    studentQuestionScores[item.resolvedQuestionID] = p
                }
            }
        }

        if !snapshot.questionGroups.isEmpty {
            return snapshot.questionGroups.map { group in
                let questions = group.resolvedQuestions.map { q -> QuestionDisplayRow in
                    let tScores = teacherQuestionScores[q.resolvedID] ?? []
                    let tAvg = tScores.isEmpty ? nil : tScores.reduce(0, +) / Double(tScores.count)
                    let sScore = studentQuestionScores[q.resolvedID]
                    return QuestionDisplayRow(
                        id: "q-\(q.resolvedID)",
                        title: q.displayText,
                        teacherPercent: tAvg,
                        studentPercent: sScore
                    )
                }
                let gScores = teacherGroupScores[group.resolvedID] ?? []
                let gAvg: Double?
                if !gScores.isEmpty {
                    gAvg = gScores.reduce(0, +) / Double(gScores.count)
                } else {
                    let qAvgs = questions.compactMap(\.teacherPercent)
                    gAvg = qAvgs.isEmpty ? nil : qAvgs.reduce(0, +) / Double(qAvgs.count)
                }
                return GroupDisplayRow(
                    id: "g-\(group.resolvedID)-\(group.displayName)",
                    title: group.displayName,
                    teacherPercent: gAvg,
                    questions: questions
                )
            }
        }

        // Fallback when template groups are empty but survey results exist
        let mergedGroups = activeTeacherSurveys.flatMap(\.resolvedGroups) + (snapshot.studentSurvey?.resolvedGroups ?? [])
        var seenGroupTitles = Set<String>()
        var result: [GroupDisplayRow] = []
        for group in mergedGroups {
            let key = group.displayName
            guard !seenGroupTitles.contains(key) else { continue }
            seenGroupTitles.insert(key)
            let qRows = group.resolvedItems.map { item -> QuestionDisplayRow in
                let qid = item.resolvedQuestionID
                let tScores = teacherQuestionScores[qid] ?? []
                let tAvg = tScores.isEmpty ? nil : tScores.reduce(0, +) / Double(tScores.count)
                return QuestionDisplayRow(
                    id: "q-\(qid)-\(item.displayQuestion)",
                    title: teacherQuestionTitles[qid] ?? item.displayQuestion,
                    teacherPercent: tAvg,
                    studentPercent: studentQuestionScores[qid]
                )
            }
            let gScores = teacherGroupScores[group.resolvedID] ?? []
            let gAvg = gScores.isEmpty ? nil : gScores.reduce(0, +) / Double(gScores.count)
            result.append(GroupDisplayRow(id: "g-\(key)", title: key, teacherPercent: gAvg, questions: qRows))
        }
        return result
    }
}

private struct SelfEvaluationSheet: View {
    @Environment(\.dismiss) private var dismiss

    let diary: Diary
    let studentPersonId: String
    let academicYearId: Int
    let periodId: Int
    let questionGroups: [SoftSkillsQuestionGroupTemplateDTO]
    let existingSurvey: SoftSkillsStudentSurveyResponseDTO?
    let onSaved: () -> Void

    @State private var selections: [Int64: Int64] = [:]
    @State private var saving = false
    @State private var errorMessage: String?

    private var existingAnswers: [SoftSkillsAnswerInputDTO] {
        SoftSkillsSurveyHelper.extractStudentAnswers(from: existingSurvey)
    }

    var body: some View {
        NavigationStack {
            List {
                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                    }
                }
                ForEach(questionGroups, id: \.resolvedID) { group in
                    Section(group.displayName) {
                        ForEach(group.resolvedQuestions, id: \.resolvedID) { question in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(question.displayText)
                                    .font(.subheadline.weight(.medium))
                                ForEach(question.resolvedOptions, id: \.resolvedID) { option in
                                    Button {
                                        selections[question.resolvedID] = option.resolvedID
                                    } label: {
                                        HStack {
                                            Image(systemName: selections[question.resolvedID] == option.resolvedID ? "largecircle.fill.circle" : "circle")
                                                .foregroundStyle(selections[question.resolvedID] == option.resolvedID ? Color.accentColor : Color.secondary)
                                            Text(option.displayText)
                                                .foregroundStyle(.primary)
                                            Spacer()
                                            if let p = option.resolvedPercent {
                                                Text("\(Int(p.rounded()))%")
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
            .expressiveListStyle()
            .navigationTitle(existingSurvey?.resolvedSurveyID != nil ? "Редактировать самооценку" : "Самооценка")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") {
                        Task { await save() }
                    }
                    .disabled(saving || selections.isEmpty)
                }
            }
            .onAppear {
                if selections.isEmpty {
                    for item in existingAnswers {
                        selections[item.questionId] = item.answerId
                    }
                }
            }
        }
    }

    private func save() async {
        saving = true
        errorMessage = nil
        let inputs = selections
            .map { SoftSkillsAnswerInputDTO(questionId: $0.key, answerId: $0.value) }
            .sorted { $0.questionId < $1.questionId }
        do {
            _ = try await diary.saveSoftSkillsSurvey(
                studentPersonId: studentPersonId,
                periodId: periodId,
                academicYearId: academicYearId,
                answers: inputs,
                existingAnswers: existingAnswers,
                surveyId: existingSurvey?.resolvedSurveyID
            )
            onSaved()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
        saving = false
    }
}
