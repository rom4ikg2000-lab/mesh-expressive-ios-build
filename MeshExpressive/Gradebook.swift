import SwiftUI
import QuickLook

// MARK: - Attestation / Gradebook DTOs

struct AttestationResponseDTO: Decodable {
    let years: [AttestationYearDTO]?
    let academic_years: [AttestationYearDTO]?
    let gia: AttestationGiaDTO?
    let diploma: AttestationDiplomaDTO?

    var resolvedYears: [AttestationYearDTO] {
        years ?? academic_years ?? []
    }
}

struct AttestationYearDTO: Decodable, Identifiable, Hashable {
    let id: Int?
    let academic_year_id: Int?
    let name: String?
    let title: String?
    let is_current: Bool?
    let current: Bool?
    let semesters: [AttestationSemesterDTO]?

    var resolvedID: Int { id ?? academic_year_id ?? 0 }
    var displayName: String { name ?? title ?? "Учебный год \(resolvedID)" }
    var isCurrent: Bool { is_current ?? current ?? false }

    static func == (lhs: AttestationYearDTO, rhs: AttestationYearDTO) -> Bool {
        lhs.resolvedID == rhs.resolvedID && lhs.displayName == rhs.displayName
    }
    func hash(into hasher: inout Hasher) {
        hasher.combine(resolvedID)
        hasher.combine(displayName)
    }
}

struct AttestationSemesterDTO: Decodable, Identifiable, Hashable {
    let id: Int?
    let number: Int?
    let name: String?
    let title: String?
    let forms: [AttestationFormDTO]?
    let subjects: [AttestationSubjectDTO]?

    var resolvedID: Int { id ?? number ?? 0 }
    var displayName: String {
        if let name, !name.isEmpty { return name }
        if let title, !title.isEmpty { return title }
        if let number { return "\(number) семестр" }
        return "Семестр \(resolvedID)"
    }

    var resolvedSubjects: [AttestationSubjectDTO] {
        if let subjects, !subjects.isEmpty { return subjects }
        return (forms ?? []).flatMap { form in
            (form.subjects ?? []).map { subject in
                if subject.resolvedForm != nil { return subject }
                return AttestationSubjectDTO(
                    id: subject.id,
                    subject_id: subject.subject_id,
                    name: subject.name,
                    subject_name: subject.subject_name,
                    form: form.resolvedCode ?? form.name,
                    attestation_form: subject.attestation_form,
                    hours: subject.hours,
                    total_hours: subject.total_hours,
                    teacher: subject.teacher,
                    teacher_name: subject.teacher_name,
                    date: subject.date,
                    mark: subject.mark,
                    marks: subject.marks,
                    academic_debt: subject.academic_debt
                )
            }
        }
    }

    static func == (lhs: AttestationSemesterDTO, rhs: AttestationSemesterDTO) -> Bool {
        lhs.resolvedID == rhs.resolvedID && lhs.displayName == rhs.displayName
    }
    func hash(into hasher: inout Hasher) {
        hasher.combine(resolvedID)
        hasher.combine(displayName)
    }
}

struct AttestationFormDTO: Decodable, Identifiable {
    let code: String?
    let type: String?
    let name: String?
    let title: String?
    let subjects: [AttestationSubjectDTO]?

    var id: String { resolvedCode ?? name ?? title ?? UUID().uuidString }
    var resolvedCode: String? { code ?? type }
}

struct AttestationSubjectDTO: Decodable, Identifiable {
    let id: Int64?
    let subject_id: Int64?
    let name: String?
    let subject_name: String?
    let form: String?
    let attestation_form: String?
    let hours: Int?
    let total_hours: Int?
    let teacher: String?
    let teacher_name: String?
    let date: String?
    let mark: AttestationMarkDTO?
    let marks: [AttestationMarkDTO]?
    let academic_debt: Bool?

    var resolvedID: Int64 { id ?? subject_id ?? 0 }
    var displayName: String { name ?? subject_name ?? "Дисциплина" }
    var resolvedForm: String? { attestation_form ?? form }
    var resolvedHours: Int? { total_hours ?? hours }
    var resolvedTeacher: String? { teacher_name ?? teacher }
    var resolvedMark: AttestationMarkDTO? { mark ?? marks?.first }
    var hasAcademicDebt: Bool { (academic_debt ?? false) || (resolvedMark?.academic_debt ?? false) }
}

struct AttestationMarkDTO: Decodable {
    let value: String?
    let name: String?
    let title: String?
    let scale: String?
    let type: String?
    let description: String?
    let date: String?
    let academic_debt: Bool?
    let passed: Bool?
}

struct AttestationGiaDTO: Decodable {
    let diploma: AttestationDiplomaDTO?
    let forms: [AttestationGiaFormDTO]?
}

struct AttestationGiaFormDTO: Decodable, Identifiable {
    let id: Int64?
    let name: String?
    let title: String?
    let form: String?
    let subject_name: String?
    let date: String?
    let mark: AttestationMarkDTO?
    let status: String?

    var resolvedID: Int64 { id ?? 0 }
    var displayName: String { name ?? title ?? subject_name ?? form ?? "ГИА" }
}

struct AttestationDiplomaDTO: Decodable {
    let series: String?
    let number: String?
    let registration_number: String?
    let issue_date: String?
    let qualification: String?
    let specialty: String?
    let honors: Bool?
    let with_honors: Bool?

    var isHonors: Bool { honors ?? with_honors ?? false }
}

// MARK: - Formatting & Categories

enum GradebookCategory: String, CaseIterable, Identifiable {
    case examsAndTests
    case courseWorks
    case practice
    case gia

    var id: String { rawValue }

    var title: String {
        switch self {
        case .examsAndTests: return "Экзамены и зачёты"
        case .courseWorks: return "Курсовые"
        case .practice: return "Практика"
        case .gia: return "ГИА"
        }
    }

    var attestationForms: [String] {
        switch self {
        case .examsAndTests: return ["EXAM", "TEST"]
        case .courseWorks: return ["COURSE_WORK"]
        case .practice: return ["PRACTICE"]
        case .gia: return ["GIA"]
        }
    }
}

struct FormattedAttestationMark: Equatable {
    let text: String
    let subtitle: String?
    let isDebt: Bool
    let isPositive: Bool?
}

func formatAttestationMark(_ mark: AttestationMarkDTO?, academicDebt: Bool? = nil) -> FormattedAttestationMark {
    let isDebt = (academicDebt ?? false) || (mark?.academic_debt ?? false)
    if isDebt {
        return FormattedAttestationMark(
            text: "АЗ",
            subtitle: mark?.description ?? "Академическая задолженность",
            isDebt: true,
            isPositive: false
        )
    }

    guard let mark else {
        return FormattedAttestationMark(text: "—", subtitle: nil, isDebt: false, isPositive: nil)
    }

    let scale = (mark.scale ?? mark.type ?? "").lowercased()
    let rawValue = (mark.value ?? mark.name ?? mark.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

    if scale == "approve" {
        let lower = rawValue.lowercased()
        let passed = mark.passed ?? ["1", "true", "passed", "зачет", "зачёт", "успешно"].contains(lower)
        return FormattedAttestationMark(
            text: passed ? "Зачёт" : "Незачёт",
            subtitle: mark.description,
            isDebt: false,
            isPositive: passed
        )
    }

    if scale == "five" {
        let defaultDesc: String? = switch rawValue {
        case "5": "Отлично"
        case "4": "Хорошо"
        case "3": "Удовлетворительно"
        case "2": "Неудовлетворительно"
        default: nil
        }
        let subtitle = (mark.description?.isEmpty == false) ? mark.description : defaultDesc
        let numeric = Int(rawValue)
        return FormattedAttestationMark(
            text: rawValue.isEmpty ? "—" : rawValue,
            subtitle: subtitle,
            isDebt: false,
            isPositive: numeric.map { $0 >= 3 }
        )
    }

    return FormattedAttestationMark(
        text: rawValue.isEmpty ? "—" : rawValue,
        subtitle: mark.description,
        isDebt: false,
        isPositive: nil
    )
}

// MARK: - Diary Extension

extension Diary {
    func fetchCollegeAttestation(
        forms: [String],
        academicYearId: Int? = nil,
        isCurrentYear: Bool? = nil
    ) async throws -> AttestationResponseDTO {
        guard let student else { throw AuthError.invalidResponse }

        if forms.isEmpty, academicYearId == nil, isCurrentYear == nil {
            return try await get("attestation", query: ["student_id": String(student.id)])
        }

        var queryItems = [URLQueryItem(name: "student_id", value: String(student.id))]
        for form in forms {
            queryItems.append(URLQueryItem(name: "attestation_forms", value: form))
        }
        if let academicYearId {
            queryItems.append(URLQueryItem(name: "academic_year_id", value: String(academicYearId)))
        }
        if let isCurrentYear {
            queryItems.append(URLQueryItem(name: "is_current_year", value: isCurrentYear ? "true" : "false"))
        }

        let (data, _) = try await requestData("attestation", method: "GET", queryItems: queryItems)
        return try JSONDecoder().decode(AttestationResponseDTO.self, from: data)
    }

    func downloadCollegeAttestationPdf() async throws -> URL {
        guard let student else { throw AuthError.invalidResponse }
        var queryItems = [URLQueryItem(name: "student_id", value: String(student.id))]
        if let guid = student.contingent_guid, !guid.isEmpty {
            queryItems.append(URLQueryItem(name: "person_id", value: guid))
        }
        if let schoolId = student.effectiveSchoolID, schoolId > 0 {
            queryItems.append(URLQueryItem(name: "school_id", value: String(schoolId)))
        }
        let (data, _) = try await requestData(
            "attestation/file",
            method: "GET",
            queryItems: queryItems
        )
        let dir = FileManager.default.temporaryDirectory
        let fileURL = dir.appendingPathComponent("attestation_\(student.id).pdf")
        try data.write(to: fileURL, options: .atomic)
        return fileURL
    }
}

// MARK: - QuickLook Wrapper

private struct GradebookQuickLookPreview: UIViewControllerRepresentable {
    let url: URL

    func makeCoordinator() -> Coordinator { Coordinator(url: url) }

    func makeUIViewController(context: Context) -> UINavigationController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        return UINavigationController(rootViewController: controller)
    }

    func updateUIViewController(_ uiViewController: UINavigationController, context: Context) {
        context.coordinator.url = url
        if let preview = uiViewController.topViewController as? QLPreviewController {
            preview.reloadData()
        }
    }

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        var url: URL
        init(url: URL) { self.url = url }
        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
            url as NSURL
        }
    }
}

private struct PreviewFileItem: Identifiable {
    let id = UUID()
    let url: URL
}

// MARK: - SwiftUI View

struct GradebookView: View {
    @ObservedObject var diary: Diary

    @State private var selectedCategory: GradebookCategory = .examsAndTests
    @State private var selectedYearId: Int?
    @State private var selectedSemesterId: Int?
    @State private var expandedSubjects: Set<String> = []

    @State private var response: AttestationResponseDTO?
    @State private var loading = false
    @State private var errorMessage: String?

    @State private var downloadingPdf = false
    @State private var previewFile: PreviewFileItem?

    var body: some View {
        Group {
            if !diary.region.isCollege {
                VStack(spacing: 12) {
                    Image(systemName: "books.vertical")
                        .font(.system(size: 40))
                        .foregroundStyle(.secondary)
                    Text("Только для профиля Колледж")
                        .font(.headline)
                    Text("Зачётная книжка доступна только для профиля Колледж МЭШ / СПО.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                contentView
            }
        }
        .expressiveListStyle()
        .navigationTitle("Зачётная книжка")
        .toolbar {
            if diary.region.isCollege {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await downloadPdf() }
                    } label: {
                        if downloadingPdf {
                            ProgressView()
                        } else {
                            Label("PDF", systemImage: "doc.richtext")
                        }
                    }
                    .disabled(downloadingPdf)
                }
            }
        }
        .sheet(item: $previewFile) { item in
            GradebookQuickLookPreview(url: item.url)
        }
        .task(id: diary.student?.id) {
            if diary.region.isCollege {
                await loadAttestation()
            }
        }
    }

    @ViewBuilder
    private var contentView: some View {
        List {
            Section {
                Picker("Раздел", selection: $selectedCategory) {
                    ForEach(GradebookCategory.allCases) { category in
                        Text(category.title).tag(category)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: selectedCategory) { _ in
                    selectedSemesterId = nil
                    Task { await loadAttestation() }
                }

                if let years = response?.resolvedYears, !years.isEmpty, selectedCategory != .gia {
                    Picker("Учебный год", selection: Binding(
                        get: { selectedYearId ?? years.first?.resolvedID ?? 0 },
                        set: { newValue in
                            selectedYearId = newValue
                            selectedSemesterId = nil
                            Task { await loadAttestation() }
                        }
                    )) {
                        ForEach(years, id: \.resolvedID) { year in
                            Text(year.displayName).tag(year.resolvedID)
                        }
                    }

                    if let semesters = activeYear?.semesters, !semesters.isEmpty {
                        Picker("Семестр", selection: Binding(
                            get: { selectedSemesterId ?? semesters.first?.resolvedID ?? 0 },
                            set: { selectedSemesterId = $0 }
                        )) {
                            ForEach(semesters, id: \.resolvedID) { semester in
                                Text(semester.displayName).tag(semester.resolvedID)
                            }
                        }
                    }
                }
            }

            if loading {
                Section {
                    HStack {
                        Spacer()
                        ProgressView("Загрузка аттестации...")
                        Spacer()
                    }
                    .padding(.vertical, 16)
                }
            } else if let errorMessage {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Ошибка загрузки")
                            .font(.headline)
                        Text(errorMessage)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Button("Повторить") {
                            Task { await loadAttestation() }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding(.vertical, 8)
                }
            } else if selectedCategory == .gia {
                giaContent
            } else {
                subjectsContent
            }
        }
        .refreshable {
            await loadAttestation()
        }
    }

    private var activeYear: AttestationYearDTO? {
        guard let years = response?.resolvedYears, !years.isEmpty else { return nil }
        if let selectedYearId, let match = years.first(where: { $0.resolvedID == selectedYearId }) {
            return match
        }
        return years.first(where: { $0.isCurrent }) ?? years.first
    }

    private var activeSemester: AttestationSemesterDTO? {
        guard let semesters = activeYear?.semesters, !semesters.isEmpty else { return nil }
        if let selectedSemesterId, let match = semesters.first(where: { $0.resolvedID == selectedSemesterId }) {
            return match
        }
        return semesters.first
    }

    @ViewBuilder
    private var subjectsContent: some View {
        let subjects = activeSemester?.resolvedSubjects ?? []
        if subjects.isEmpty {
            Section {
                Text("Нет записей за выбранный период.")
                    .foregroundStyle(.secondary)
            }
        } else {
            Section(activeSemester?.displayName ?? "Дисциплины") {
                ForEach(Array(subjects.enumerated()), id: \.offset) { idx, subject in
                    let key = "\(subject.resolvedID)-\(idx)-\(subject.displayName)"
                    let formatted = formatAttestationMark(subject.resolvedMark, academicDebt: subject.hasAcademicDebt)
                    let isExpanded = expandedSubjects.contains(key)

                    DisclosureGroup(
                        isExpanded: Binding(
                            get: { isExpanded },
                            set: { expanded in
                                if expanded { expandedSubjects.insert(key) }
                                else { expandedSubjects.remove(key) }
                            }
                        )
                    ) {
                        VStack(alignment: .leading, spacing: 4) {
                            if let form = subject.resolvedForm, !form.isEmpty {
                                LabeledContent("Форма", value: form)
                            }
                            if let hours = subject.resolvedHours {
                                LabeledContent("Часы", value: "\(hours)")
                            }
                            if let teacher = subject.resolvedTeacher, !teacher.isEmpty {
                                LabeledContent("Преподаватель", value: teacher)
                            }
                            if let date = subject.date ?? subject.resolvedMark?.date, !date.isEmpty {
                                LabeledContent("Дата", value: readableDate(date))
                            }
                            if let subtitle = formatted.subtitle, !subtitle.isEmpty {
                                LabeledContent("Комментарий", value: subtitle)
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(subject.displayName)
                                    .font(.subheadline.weight(.medium))
                                if let form = subject.resolvedForm, !form.isEmpty {
                                    Text(form)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            markBadge(formatted)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var giaContent: some View {
        let diploma = response?.gia?.diploma ?? response?.diploma
        if let diploma {
            Section("Диплом") {
                if let specialty = diploma.specialty, !specialty.isEmpty {
                    LabeledContent("Специальность", value: specialty)
                }
                if let qualification = diploma.qualification, !qualification.isEmpty {
                    LabeledContent("Квалификация", value: qualification)
                }
                let serialNumber = [diploma.series, diploma.number].compactMap { $0 }.joined(separator: " ")
                if !serialNumber.isEmpty {
                    LabeledContent("Серия и номер", value: serialNumber)
                }
                if let reg = diploma.registration_number, !reg.isEmpty {
                    LabeledContent("Рег. номер", value: reg)
                }
                if let issueDate = diploma.issue_date, !issueDate.isEmpty {
                    LabeledContent("Дата выдачи", value: readableDate(issueDate))
                }
                if diploma.isHonors {
                    Label("Диплом с отличием", systemImage: "star.fill")
                        .foregroundStyle(.orange)
                }
            }
        }

        let forms = response?.gia?.forms ?? []
        if forms.isEmpty && diploma == nil {
            Section {
                Text("Данные ГИА пока отсутствуют.")
                    .foregroundStyle(.secondary)
            }
        } else if !forms.isEmpty {
            Section("Формы ГИА") {
                ForEach(Array(forms.enumerated()), id: \.offset) { _, item in
                    let formatted = formatAttestationMark(item.mark)
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.displayName)
                                .font(.subheadline.weight(.medium))
                            if let date = item.date ?? item.mark?.date, !date.isEmpty {
                                Text(readableDate(date))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        markBadge(formatted)
                    }
                }
            }
        }
    }

    private func markBadge(_ formatted: FormattedAttestationMark) -> some View {
        let color: Color = formatted.isDebt
            ? .red
            : (formatted.isPositive == true ? .green : (formatted.isPositive == false ? .orange : .primary))
        return Text(formatted.text)
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(color.opacity(0.14))
            .foregroundStyle(color)
            .clipShape(Capsule())
    }

    private func loadAttestation() async {
        guard diary.region.isCollege else { return }
        loading = true
        errorMessage = nil
        do {
            let fetched = try await diary.fetchCollegeAttestation(
                forms: selectedCategory.attestationForms,
                academicYearId: selectedYearId,
                isCurrentYear: selectedYearId == nil ? true : nil
            )
            response = fetched
            if selectedYearId == nil {
                selectedYearId = fetched.resolvedYears.first(where: { $0.isCurrent })?.resolvedID
                    ?? fetched.resolvedYears.first?.resolvedID
            }
            if selectedSemesterId == nil {
                selectedSemesterId = activeYear?.semesters?.first?.resolvedID
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        loading = false
    }

    private func downloadPdf() async {
        downloadingPdf = true
        errorMessage = nil
        do {
            let url = try await diary.downloadCollegeAttestationPdf()
            previewFile = PreviewFileItem(url: url)
        } catch {
            errorMessage = error.localizedDescription
        }
        downloadingPdf = false
    }
}
