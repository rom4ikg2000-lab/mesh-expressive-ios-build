import SwiftUI
import UIKit

struct StudentCardSchoolDTO: Decodable, Hashable {
    let id: Int64?
    let name: String?
    let shortName: String?
    let address: String?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case shortName = "short_name"
        case address
    }
}

struct StudentCardDTO: Decodable, Hashable {
    let id: Int64?
    let studentId: Int64?
    let lastName: String?
    let firstName: String?
    let middleName: String?
    let cardNumber: String?
    let educationForm: String?
    let educationLevel: String?
    let specialty: String?
    let specialtyCode: String?
    let groupName: String?
    let enrollmentOrder: String?
    let enrollmentDate: String?
    let validUntil: String?
    let status: String?
    let school: StudentCardSchoolDTO?

    enum CodingKeys: String, CodingKey {
        case id
        case studentId = "student_id"
        case lastName = "last_name"
        case firstName = "first_name"
        case middleName = "middle_name"
        case cardNumber = "card_number"
        case educationForm = "education_form"
        case educationLevel = "education_level"
        case specialty
        case specialtyCode = "specialty_code"
        case groupName = "group_name"
        case enrollmentOrder = "enrollment_order"
        case enrollmentDate = "enrollment_date"
        case validUntil = "valid_until"
        case status
        case school
    }

    var fullName: String {
        let parts = [lastName, firstName, middleName]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return parts.joined(separator: " ")
    }

    var specialtyDisplay: String? {
        switch (specialtyCode, specialty) {
        case let (code?, name?) where !code.isEmpty && !name.isEmpty:
            return "\(code) \(name)"
        case let (_, name?) where !name.isEmpty:
            return name
        case let (code?, _) where !code.isEmpty:
            return code
        default:
            return nil
        }
    }
}

struct StudentCardQrDTO: Decodable, Hashable {
    let qrCode: String?
    let qrUrl: String?
    let expiresAt: String?

    enum CodingKeys: String, CodingKey {
        case qrCode = "qr_code"
        case qrUrl = "qr_url"
        case expiresAt = "expires_at"
    }

    var decodedImage: UIImage? {
        guard var raw = qrCode?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        if let commaIndex = raw.firstIndex(of: ","), raw[..<commaIndex].contains("base64") {
            raw = String(raw[raw.index(after: commaIndex)...])
        }
        guard let data = Data(base64Encoded: raw, options: .ignoreUnknownCharacters) else {
            return nil
        }
        return UIImage(data: data)
    }
}

extension Diary {
    func fetchCollegeStudentCard(studentId: Int64? = nil) async throws -> StudentCardDTO? {
        guard let targetStudentId = studentId ?? student?.id else {
            throw AuthError.invalidResponse
        }
        do {
            let (data, _) = try await requestData(
                "student-card",
                method: "GET",
                queryItems: [URLQueryItem(name: "student_id", value: String(targetStudentId))]
            )
            return try JSONDecoder().decode(StudentCardDTO.self, from: data)
        } catch AuthError.server(404), AuthError.serverDetail(404, _) {
            return nil
        }
    }

    func createCollegeStudentCardQr(studentId: Int64? = nil) async throws -> StudentCardQrDTO {
        guard let targetStudentId = studentId ?? student?.id else {
            throw AuthError.invalidResponse
        }
        let (data, _) = try await requestData(
            "student-card/qr",
            method: "POST",
            queryItems: [URLQueryItem(name: "student_id", value: String(targetStudentId))]
        )
        return try JSONDecoder().decode(StudentCardQrDTO.self, from: data)
    }
}

private enum StudentCardLoadState {
    case idle
    case loading
    case loaded(StudentCardDTO?, StudentCardQrDTO?)
    case accessDenied
    case failed(String)
}

struct StudentCardView: View {
    @EnvironmentObject var diary: Diary
    @Environment(\.openURL) private var openURL

    @State private var state: StudentCardLoadState = .idle
    @State private var qrRefreshing = false
    @State private var qrError: String?
    @State private var copiedLabel: String?

    var body: some View {
        List {
            if !diary.region.isCollege {
                schoolSummarySection
            } else {
                collegeContent
            }
        }
        .expressiveListStyle()
        .navigationTitle("Студенческий билет")
        .task(id: "\(diary.region.id)/\(diary.student?.id ?? 0)/\(diary.currentSessionGeneration)") {
            guard diary.region.isCollege else { return }
            await loadCardAndQr()
        }
        .refreshable {
            guard diary.region.isCollege else { return }
            await loadCardAndQr()
        }
    }

    @ViewBuilder
    private var schoolSummarySection: some View {
        Section("Карточка обучающегося") {
            if let student = diary.student {
                LabeledContent("ФИО", value: student.title.isEmpty ? "—" : student.title)
                if let className = student.class_name, !className.isEmpty {
                    LabeledContent("Класс", value: className)
                }
                if let guid = student.contingent_guid, !guid.isEmpty {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Идентификатор контингента")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(guid)
                                .font(.footnote.monospaced())
                                .textSelection(.enabled)
                        }
                        Spacer()
                        Button {
                            copyValue(guid, label: "GUID скопирован")
                        } label: {
                            Image(systemName: copiedLabel == "GUID скопирован" ? "checkmark.circle.fill" : "doc.on.doc")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Скопировать GUID")
                    }
                }
            } else {
                Text("Профиль обучающегося пока не загружен.")
                    .foregroundStyle(.secondary)
            }
        }

        Section {
            Label(
                "Электронный студенческий билет с QR доступен в режиме «Колледж МЭШ / СПО».",
                systemImage: "qrcode"
            )
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }

        if let copiedLabel {
            Section {
                Text(copiedLabel)
                    .font(.caption)
                    .foregroundStyle(.green)
            }
        }
    }

    @ViewBuilder
    private var collegeContent: some View {
        switch state {
        case .idle, .loading:
            Section {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Загрузка студенческого билета...")
                        .foregroundStyle(.secondary)
                }
            }
        case .accessDenied:
            Section {
                Label("Нет доступа к электронному студенческому билету (401/403).", systemImage: "lock.shield")
                    .foregroundStyle(.orange)
            }
        case .failed(let message):
            Section {
                Text(message)
                    .foregroundStyle(.red)
                Button("Повторить") {
                    Task { await loadCardAndQr() }
                }
            }
        case .loaded(let card, let qr):
            if let card {
                Section("Электронный студенческий билет") {
                    if !card.fullName.isEmpty {
                        LabeledContent("ФИО", value: card.fullName)
                    }
                    if let cardNumber = card.cardNumber, !cardNumber.isEmpty {
                        LabeledContent("Номер билета", value: cardNumber)
                    }
                    if let status = card.status, !status.isEmpty {
                        LabeledContent("Статус", value: status)
                    }
                    if let validUntil = card.validUntil, !validUntil.isEmpty {
                        LabeledContent("Действителен до", value: readableDate(validUntil))
                    }
                }

                Section("Обучение") {
                    if let schoolName = card.school?.shortName ?? card.school?.name, !schoolName.isEmpty {
                        LabeledContent("Колледж", value: schoolName)
                    }
                    if let address = card.school?.address, !address.isEmpty {
                        LabeledContent("Адрес", value: address)
                    }
                    if let form = card.educationForm, !form.isEmpty {
                        LabeledContent("Форма обучения", value: form)
                    }
                    if let level = card.educationLevel, !level.isEmpty {
                        LabeledContent("Уровень", value: level)
                    }
                    if let specialty = card.specialtyDisplay {
                        LabeledContent("Специальность", value: specialty)
                    }
                    if let groupName = card.groupName, !groupName.isEmpty {
                        LabeledContent("Группа", value: groupName)
                    }
                    if let order = card.enrollmentOrder, !order.isEmpty {
                        LabeledContent("Приказ о зачислении", value: order)
                    }
                    if let date = card.enrollmentDate, !date.isEmpty {
                        LabeledContent("Дата зачисления", value: readableDate(date))
                    }
                }
            } else {
                Section {
                    Label(
                        "Студенческий билет не найден для текущего профиля (404).",
                        systemImage: "person.text.rectangle"
                    )
                    .foregroundStyle(.secondary)
                }
            }

            Section("QR-код") {
                if let qr, let image = qr.decodedImage {
                    HStack {
                        Spacer()
                        Image(uiImage: image)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: 220, maxHeight: 220)
                            .padding(8)
                            .background(Color.white)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        Spacer()
                    }
                } else if card != nil {
                    Text("QR-код не сформирован или не удалось декодировать изображение.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                if let expiresAt = qr?.expiresAt, !expiresAt.isEmpty {
                    LabeledContent("Действителен до", value: readableDate(expiresAt))
                }

                if let qrUrl = qr?.qrUrl, !qrUrl.isEmpty {
                    HStack {
                        Button {
                            copyValue(qrUrl, label: "Ссылка QR скопирована")
                        } label: {
                            Label("Копировать ссылку", systemImage: "doc.on.doc")
                        }
                        Spacer()
                        if let url = webLink(qrUrl) {
                            Button {
                                openURL(url)
                            } label: {
                                Label("Открыть", systemImage: "arrow.up.right.square")
                            }
                        }
                    }
                }

                Button {
                    Task { await refreshQrOnly() }
                } label: {
                    if qrRefreshing {
                        HStack {
                            ProgressView()
                            Text("Обновление QR...")
                        }
                    } else {
                        Label("Обновить QR-код", systemImage: "arrow.clockwise")
                    }
                }
                .disabled(qrRefreshing || card == nil)

                if let qrError {
                    Text(qrError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                if let copiedLabel {
                    Text(copiedLabel)
                        .font(.caption)
                        .foregroundStyle(.green)
                }
            }
        }
    }

    private func loadCardAndQr() async {
        state = .loading
        qrError = nil
        do {
            let card = try await diary.fetchCollegeStudentCard()
            guard let card else {
                state = .loaded(nil, nil)
                return
            }
            var qr: StudentCardQrDTO?
            do {
                qr = try await diary.createCollegeStudentCardQr()
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                qrError = error.localizedDescription
            }
            state = .loaded(card, qr)
        } catch is CancellationError {
            return
        } catch AuthError.server(401), AuthError.server(403), AuthError.serverDetail(401, _), AuthError.serverDetail(403, _) {
            state = .accessDenied
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    private func refreshQrOnly() async {
        guard case .loaded(let card, _) = state else { return }
        qrRefreshing = true
        qrError = nil
        defer { qrRefreshing = false }
        do {
            let qr = try await diary.createCollegeStudentCardQr()
            state = .loaded(card, qr)
        } catch is CancellationError {
            return
        } catch {
            qrError = error.localizedDescription
        }
    }

    private func copyValue(_ value: String, label: String) {
        UIPasteboard.general.string = value
        copiedLabel = label
    }
}
