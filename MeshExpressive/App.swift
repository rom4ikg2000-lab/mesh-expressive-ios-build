import SwiftUI
import CryptoKit
import UniformTypeIdentifiers
import UserNotifications

struct StudentSchool: Decodable {
    let id: Int64?
    let global_school_id: Int64?
    let name: String?
    let short_name: String?
}

struct Student: Decodable, Identifiable {
    var class_uid: String? = nil
    let id: Int64
    let first_name: String?
    let last_name: String?
    let class_name: String?
    let contingent_guid: String?
    let class_unit_id: Int64?
    let class_level_id: Int?
    let school_id: Int64?
    let school: StudentSchool?
    let grade_book_number: String?
    let grade_book_date: String?
    let profession_specialty_name: String?
    let profession_specialty_code: String?
    var title: String { [first_name, last_name].compactMap { $0 }.joined(separator: " ") }
    var effectiveSchoolID: Int64? { school_id ?? school?.global_school_id ?? school?.id }
    var effectiveClassUID: String? { (class_uid?.isEmpty == false ? class_uid : nil) ?? class_unit_id.map(String.init) }

    init(
        id: Int64,
        first_name: String?,
        last_name: String?,
        class_name: String?,
        contingent_guid: String?,
        class_unit_id: Int64?,
        class_level_id: Int?,
        school_id: Int64? = nil,
        class_uid: String? = nil,
        school: StudentSchool? = nil
    ) {
        self.id = id
        self.first_name = first_name
        self.last_name = last_name
        self.class_name = class_name
        self.contingent_guid = contingent_guid
        self.class_unit_id = class_unit_id
        self.class_level_id = class_level_id
        self.school_id = school_id
        self.class_uid = class_uid
        self.school = school
        self.grade_book_number = nil
        self.grade_book_date = nil
        self.profession_specialty_name = nil
        self.profession_specialty_code = nil
    }
}
struct ProfileResponse: Decodable { let profile: Student?; let children: [Student]? }
struct ProfileCandidate: Decodable { let id: Int64; let type: String? }
struct Lesson: Decodable, Identifiable {
    let id: String
    let subject_name: String?
    let begin_time: String?
    let end_time: String?
    let room_name: String?
    var dayKey: String?
    var cancelled = false
    var teacherName: String?
    var homeworkCount: Int?
    var eventSource: String? = nil
    var topic: String? = nil
    var homeworkPreview: String? = nil
    var marks: [LessonMark] = []
    var isControlWork = false
    var lessonFormName: String? = nil
    var originEvent: CalendarEvent? = nil
    enum CodingKeys: String, CodingKey { case id, subject_name, begin_time, end_time, room_name }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let number = try? c.decode(Int64.self, forKey: .id) { id = String(number) }
        else { id = (try? c.decode(String.self, forKey: .id)) ?? UUID().uuidString }
        subject_name = try c.decodeIfPresent(String.self, forKey: .subject_name)
        begin_time = try c.decodeIfPresent(String.self, forKey: .begin_time)
        end_time = try c.decodeIfPresent(String.self, forKey: .end_time)
        room_name = try c.decodeIfPresent(String.self, forKey: .room_name)
    }
    init(event: CalendarEvent) {
        id = event.id.map(String.init) ?? UUID().uuidString
        subject_name = event.subject_name ?? event.title
        begin_time = event.start_at.map { String($0.dropFirst(11).prefix(5)) }
        end_time = event.finish_at.map { String($0.dropFirst(11).prefix(5)) }
        room_name = event.room_number ?? event.room_name
        dayKey = event.start_at.map { String($0.prefix(10)) }
        cancelled = event.cancelled == true || event.is_missed_lesson == true
        let teacher = event.teacher ?? event.author
        teacherName = [teacher?.last_name, teacher?.first_name].compactMap { $0 }.joined(separator: " ")
        homeworkCount = event.homework?.total_count
        eventSource = event.source ?? ""
        topic = event.lesson_theme
        homeworkPreview = event.homework?.descriptions?.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.joined(separator: "\n")
        marks = event.marks ?? []
        lessonFormName = event.lesson_form?.name
        isControlWork = ["THEMATIC_TEST", "MODULE_TEST"].contains(event.course_lesson_type ?? "") || (event.lesson_form?.name?.localizedCaseInsensitiveContains("контрольн") ?? false)
        originEvent = event
    }
}
struct CalendarEvents: Decodable { let response: [CalendarEvent]? }
struct CalendarEvent: Decodable {
    let id: Int64?; let source: String?; let start_at: String?; let finish_at: String?
    let subject_name: String?; let title: String?; let room_number: String?; let room_name: String?
    let lesson_theme: String?; let cancelled: Bool?
    let teacher: LessonTeacher?; let author: LessonTeacher?; let homework: CalendarHomework?; let marks: [LessonMark]?
    var is_missed_lesson: Bool? = nil
    var course_lesson_type: String? = nil
    var lesson_form: LessonForm? = nil
}
struct LessonForm: Decodable { let name: String? }
struct CalendarHomework: Decodable { let descriptions: [String]?; let total_count: Int?; let execute_count: Int? }
struct LessonTeacher: Decodable { let first_name: String?; let last_name: String?; let middle_name: String? }
struct LessonDetail: Decodable {
    let subject_name: String?; let room_number: String?; let room_name: String?; let building_name: String?; let teacher: LessonTeacher?; let details: LessonInner?; let lesson_homeworks: [LessonHomework]?; let marks: [LessonMark]?
    init(event: CalendarEvent) {
        subject_name = event.subject_name ?? event.title; room_number = event.room_number; room_name = event.room_name
        building_name = nil; teacher = event.teacher ?? event.author; details = LessonInner(lesson_topic: event.lesson_theme, additional_materials: nil)
        if let homework = event.homework {
            let isDone = homework.total_count.map { $0 > 0 && (homework.execute_count ?? 0) >= $0 }
            lesson_homeworks = (homework.descriptions ?? []).map { LessonHomework(homework: $0, is_done: isDone, additional_materials: nil) }
        } else { lesson_homeworks = nil }
        marks = event.marks
    }
}
struct LessonInner: Decodable { let lesson_topic: String?; let additional_materials: [LessonMaterial]? }
struct LessonHomework: Decodable { let homework: String?; let is_done: Bool?; let additional_materials: [LessonMaterial]? }
struct LessonMark: Decodable {
    let value: String?; let weight: Double?; let comment: String?; let control_form_name: String?
    enum CodingKeys: String, CodingKey { case value, weight, comment, control_form_name }
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let text = try? container.decode(String.self, forKey: .value) { value = text }
        else if let number = try? container.decode(Double.self, forKey: .value) { value = number.rounded() == number ? String(format: "%.0f", number) : String(number) }
        else { value = nil }
        weight = try container.decodeIfPresent(Double.self, forKey: .weight)
        comment = try container.decodeIfPresent(String.self, forKey: .comment)
        control_form_name = try container.decodeIfPresent(String.self, forKey: .control_form_name)
    }
}
struct LessonMaterial: Decodable { let title: String?; let type_name: String?; let urls: [LessonMaterialURL]? }
struct LessonMaterialURL: Decodable { let url: String?; let type: String? }
struct Homework: Decodable, Identifiable {
    let homework_entry_student_id: Int64?
    let materials_amount: HomeworkMaterialSummary?
    let lesson_date_time: String?
    let subject_name: String?
    let description: String?
    let date: String?
    let is_done: Bool?
    let attachments: [HomeworkAttachment]?
    var id: Int64 { homework_entry_student_id ?? 0 }
}
struct HomeworkAttachment: Decodable { let id: Int64?; let file_id: Int64?; let name: String?; let file_name: String?; let link: String?; let url: String? }
struct Mark: Codable, Identifiable {
    let id: Int64
    let value: String?
    let subject_name: String?
    let date: String?
    let control_form_name: String?
    let weight: Double?
    let subject_id: Int64?
    var is_exam: Bool? = nil
    var is_point: Bool? = nil
    var point_date: String? = nil
    var comment: String? = nil
    var created_at: String? = nil
}
struct SubjectAverage: Codable, Identifiable {
    let subject_id: Int64?
    let subject_name: String?
    let average: String?
    let count: Int?
    let fixed_value: String?
    let period: String?
    let marks: [Mark]?
    let periods: [SubjectPeriodDTO]?
    let start: String?
    let end: String?
    var id: String { "\(subject_id ?? 0)-\(subject_name ?? "")" }
}
struct AttendanceDay: Decodable, Identifiable {
    let date: String
    let summary: String?
    let description: String?
    var id: String { date }
}
struct AttendanceResponse: Decodable { let attendance: [AttendanceDay]? }
struct VisitResponse: Decodable { let payload: [VisitDay]? }
struct VisitDay: Decodable, Identifiable { let date: String; let visits: [Visit]?; var id: String { date } }
struct Visit: Decodable { let `in`: String?; let out: String?; let duration: String? }
struct PortfolioResponse: Decodable { let data: [PortfolioItem]? }
struct PortfolioLabel: Decodable { let value: String? }
struct PortfolioItem: Decodable, Identifiable {
    let id: Int64
    let name: String?
    let description: String?
    let date: String?
    let startDate: String?
    let endDate: String?
    let rewardNumber: String?
    let entityType: String?
    let entityId: String?
    let category: PortfolioLabel?
    let levelReward: PortfolioLabel?
    let levelEvent: PortfolioLabel?
    let rewardType: PortfolioLabel?
    let fileReferences: [PortfolioFileRefDTO]?
}
struct MealBalance: Decodable { let balance: Int?; let expenseConstraints: MealLimit? }
struct MealLimit: Decodable { let expenseDayLimit: Double?; let balanceThreshold: Double? }
struct MealOrderResponse: Decodable { let orders: [MealOrder]? }
struct MealOrder: Decodable, Identifiable { let orderId: Int64?; let createdAt: String?; let price: Int?; let totalPrice: Int?; let items: [MealOrderItem]?; var id: Int64 { orderId ?? 0 } }
struct MealOrderItem: Decodable { let complex: MealDish?; let dish: MealDish? }
struct MealDish: Decodable { let name: String?; let price: Int? }
struct ClassRank: Decodable {
    let personId: String?
    let rank: ClassRankDetail?
}
struct ClassRankDetail: Decodable {
    let rankPlace, rankPlace30: Int?
    let averageMarkFive, averageMarkFive30: Double?
}
struct GameProfile: Decodable { let id: Int64?; let gamificationId: String?; let firstName: String?; let lastName: String?; let balance: Int?; let spentPoints: Int?; let level: Int?; let points: Int?; let nextLevelXp: Int? }
struct Payload<T: Decodable>: Decodable { let payload: [T]? }
private enum ReadableDateFormatters {
    static let input: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
    static let output: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = "d MMMM yyyy"
        return f
    }()
}

func readableDate(_ raw: String) -> String {
    let prefix = String(raw.prefix(10))
    guard let day = ReadableDateFormatters.input.date(from: prefix) else { return raw }
    let date = ReadableDateFormatters.output.string(from: day)
    if raw.count >= 16 { return date + ", " + String(raw.dropFirst(11).prefix(5)) }
    return date
}
func visitDateWindows(ending end: Date, calendar: Calendar = .current) -> [(Date, Date)] {
    (0..<4).map { chunk in
        let to = calendar.date(byAdding: .day, value: -7 * chunk, to: end) ?? end
        let from = calendar.date(byAdding: .day, value: -6, to: to) ?? to
        return (from, to)
    }
}
func marksForSubject(_ subject: SubjectAverage, from marks: [Mark]) -> [Mark] {
    marks.filter { mark in
        if let target = subject.subject_id, let actual = mark.subject_id { return target == actual }
        guard let expected = subject.subject_name, let actual = mark.subject_name else { return false }
        return expected.localizedCaseInsensitiveCompare(actual) == .orderedSame
    }
}

@MainActor final class Diary: ObservableObject {
    var lessonWorkIDs: [String: Int64] = [:]
    var notificationPollActive = false
    @Published var token: String? = SecureStore.load("mesh_token")
    @Published var region: RegionConfig = RegionRegistry.current
    @Published var error: String?
    @Published var scheduleError: String?
    @Published var homeworkError: String?
    @Published var homeworkListError: String?
    @Published var serviceLoading = false
    @Published var busy = false
    @Published var offline = false
    @Published var sessionExpired = false
    @Published var students: [Student] = []
    @Published var student: Student?
    @Published var avatarRevision = 0
    @Published var lessons: [Lesson] = []
    @Published var homeworks: [Homework] = []
    @Published var marks: [Mark] = []
    @Published var subjects: [SubjectAverage] = []
    @Published var corePeriods: [CorePeriodDTO] = []
    @Published var selectedPeriodID: String?
    @Published var vacations: [VacationPeriodInfo] = []
    @Published var vacationsLoading = false
    @Published var vacationsError: String?
    @Published var attendance: [AttendanceDay] = []
    @Published var visits: [VisitDay] = []
    @Published var rewards: [PortfolioItem] = []
    @Published var events: [PortfolioItem] = []
    @Published var mealBalance: MealBalance?
    @Published var mealOrders: [MealOrder] = []
    @Published var gameProfile: GameProfile?
    @Published var servicesErrors: [String: String] = [:]
    @Published var additionalError: String?
    @Published var selectedDay = Date()
    @Published var loadedSchedule: WeekRequest?
    @Published var loadedHomework: WeekRequest?
    private var weekGeneration = 0
    private var lastPhoneDay = SchoolWeek.key(Date())
    var weekRequest: WeekRequest? {
        student.map { WeekRequest(student: $0.id, monday: SchoolWeek(containing: selectedDay).startKey) }
    }

    func followPhoneDay() {
        let now = Date()
        if SchoolWeek.key(selectedDay) == lastPhoneDay { selectedDay = now }
        lastPhoneDay = SchoolWeek.key(now)
    }
    private let auth = MeshAuth()
    let gosuslugiAuth = GosuslugiAuth()
    let readSession: URLSession
    init(readSession: URLSession = .shared) { self.readSession = readSession }
    private var refreshTask: Task<String, Error>?
    private var refreshGeneration = 0
    private var studentGeneration = 0
    private var sessionGeneration = 0
    private var profileID = SecureStore.load("profile_id") ?? "0"
    private let formatter: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; return f }()

    var currentSessionGeneration: Int { sessionGeneration }
    var currentStudentGeneration: Int { studentGeneration }
    var currentProfileID: String { profileID }
    var portfolioCacheDirectory: URL { FileManager.default.temporaryDirectory.appendingPathComponent("portfolio-attachments", isDirectory: true) }

    var studyPeriods: [StudyPeriodOption] {
        let mode = StudyPreferences.load().periodMode
        let resolved = StudyPeriodResolver.resolve(subjects: subjects, corePeriods: corePeriods)
        let core = StudyPeriodResolver.resolve(subjects: [], corePeriods: corePeriods)
        let candidate = mode.keyword == nil || resolved.contains(where: { $0.title.lowercased().contains(mode.keyword ?? "") }) ? resolved : core
        return StudyPeriodResolver.applyMode(mode, periods: candidate, today: SchoolWeek.key(Date()))
    }

    var selectedPeriod: StudyPeriodOption? {
        let periods = studyPeriods
        if let selectedPeriodID, let match = periods.first(where: { $0.id == selectedPeriodID }) { return match }
        return periods.first(where: \.isCurrent) ?? periods.first
    }

    var latestCompletedPeriodID: String? {
        let today = SchoolWeek.key(Date())
        return studyPeriods.last(where: { !$0.endDate.isEmpty && $0.endDate < today })?.id
    }

    var scopedSubjects: [ScopedSubjectSummary] {
        let period = selectedPeriod
        let completed = latestCompletedPeriodID
        let weighted = StudyPreferences.load().weightedGPA
        return subjects.map { StudyPeriodResolver.scopeSubject($0, period: period, allMarks: marks, latestCompletedPeriodID: completed).applyingAverageMode(weighted: weighted) }
    }

    func refreshAccessToken() async throws -> String {
        let activeRegion = region
        let task: Task<String, Error>
        if let existing = refreshTask { task = existing }
        else {
            task = Task {
                if activeRegion.isGosuslugiProvider {
                    return try await gosuslugiAuth.refreshSession()
                }
                return try await auth.refresh(region: activeRegion)
            }
            refreshTask = task
        }
        do {
            let newToken = try await task.value
            refreshTask = nil
            self.token = newToken
            return newToken
        } catch {
            refreshTask = nil
            throw error
        }
    }

    func selectRegion(_ newRegion: RegionConfig) {
        region = newRegion
        RegionRegistry.current = newRegion
    }

    func login() async {
        busy = true; error = nil; defer { busy = false }
        do {
            if region.isGosuslugiProvider {
                token = try await gosuslugiAuth.login()
            } else {
                token = try await auth.login(region: region)
            }
            profileID = SecureStore.load("profile_id") ?? "0"
            do { try await loadProfile() }
            catch {
                // Полупрофиль — не авторизация: убираем токен, иначе UI считает
                // пользователя вошедшим, хотя student == nil.
                self.token = nil
                SecureStore.delete("mesh_token")
                throw error
            }
        }
        catch { self.error = error.localizedDescription }
    }

    func loginWithManualToken(_ raw: String) async {
        busy = true; error = nil; defer { busy = false }
        do {
            token = try auth.saveManualToken(raw)
            profileID = SecureStore.load("profile_id") ?? "0"
            do { try await loadProfile() }
            catch { self.token = nil; SecureStore.delete("mesh_token"); throw error }
        }
        catch { self.error = error.localizedDescription }
    }
    func retrySession() async {
        do {
            token = try await auth.login(region: region)
            profileID = SecureStore.load("profile_id") ?? "0"
            try await loadProfile()
            sessionExpired = false
            error = nil
            await refresh()
        } catch {
            self.error = error.localizedDescription
        }
    }

    func logout() {
        WidgetStore.clear()
        studentGeneration += 1
        weekGeneration += 1
        loadedSchedule = nil
        loadedHomework = nil
        selectedDay = Date()
        sessionGeneration += 1
        refreshGeneration += 1
        refreshTask?.cancel(); refreshTask = nil
        for key in ["mesh_token", "profile_id", "mesh_refresh", "mos_refresh", "client_id", "client_secret", "client_stamp", "epgu_access_token", "epgu_refresh_token", "epgu_session_id", "epgu_user_id", "epgu_device_id", "epgu_client_secret", "epgu_time_marker", "mesh_skipped_release"] { SecureStore.delete(key) }
        let defaults = UserDefaults.standard
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("mesh.notify.") || key.hasPrefix("mesh.lastNotificationPoll") {
            defaults.removeObject(forKey: key)
        }
        try? FileManager.default.removeItem(at: cacheDirectory)
        try? FileManager.default.removeItem(at: portfolioCacheDirectory)
        token = nil; students = []; student = nil; lessons = []; homeworks = []; marks = []; subjects = []; corePeriods = []; selectedPeriodID = nil; vacations = []; vacationsLoading = false; vacationsError = nil; attendance = []; visits = []; rewards = []; events = []; mealBalance = nil; mealOrders = []; gameProfile = nil; servicesErrors = [:]; error = nil; scheduleError = nil; homeworkError = nil; homeworkListError = nil; offline = false; busy = false
    }

    func selectStudent(id: Int64) {
        guard student?.id != id, let next = students.first(where: { $0.id == id }) else { return }
        refreshGeneration += 1
        weekGeneration += 1
        studentGeneration += 1
        WidgetStore.clear()
        student = next
        loadedSchedule = nil; loadedHomework = nil; selectedPeriodID = nil
        lessons = []; homeworks = []; marks = []; subjects = []; corePeriods = []; vacations = []
        attendance = []; visits = []; rewards = []; events = []; mealBalance = nil; mealOrders = []; gameProfile = nil
        vacationsError = nil; scheduleError = nil; homeworkError = nil; homeworkListError = nil; servicesErrors = [:]
        Task { await refresh() }
    }
    private var cacheDirectory: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("diary-cache", isDirectory: true) }
    private func cacheURL(_ url: URL) -> URL {
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let sortedItems = components?.queryItems?.sorted { ($0.name, $0.value ?? "") < ($1.name, $1.value ?? "") }
        components?.queryItems = sortedItems
        let identity = "\(region.id)|\(profileID)|" + (url.path.hasSuffix("/profile") ? "profile|" : "") + (components?.string ?? url.absoluteString)
        let digest = SHA256.hash(data: Data(identity.utf8)).map { String(format: "%02x", $0) }.joined()
        return cacheDirectory.appendingPathComponent(digest)
    }
    private func cache(_ data: Data, for url: URL) {
        // Запись идёт в фоне: раньше ответ (расписание на неделю, оценки) писался
        // на диск синхронно в главном потоке и подвешивал интерфейс на прокрутке.
        let directory = cacheDirectory
        let file = cacheURL(url)
        let generation = sessionGeneration
        Task.detached(priority: .utility) { [weak self] in
            guard let self else { return }
            // Выход из аккаунта или смена профиля отменяют отложенную запись:
            // иначе кэш старого ученика воскресает после удаления каталога.
            let valid = await MainActor.run { self.sessionGeneration == generation && self.token != nil }
            guard valid else { return }
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
                try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            } catch { /* A cache failure must not affect a successful server request. */ }
        }
    }
    private func requiresAuthToken(for absolutePath: String) -> Bool {
        absolutePath.contains("/acl/")
            || absolutePath.hasPrefix("/api/family/web/")
            || absolutePath.hasPrefix("/api/family/materials/")
            || absolutePath.hasPrefix("/api/ej/")
            || absolutePath.hasPrefix("/api/profeducation/partners/")
            || absolutePath.hasPrefix("/api/avatarmanagement/")
    }

    private func configureHeaders(
        for req: inout URLRequest,
        absolutePath: String,
        region activeRegion: RegionConfig,
        token: String,
        studentIdQuery: String?,
        hasBody: Bool
    ) {
        let isFamilyMobilePath = absolutePath.hasPrefix("/api/family/mobile/")
            || absolutePath.hasPrefix("/api/profeducation/family/mobile/")
        let isMoscowRegion = activeRegion.isMoscowRegion

        req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        req.setValue(profileID, forHTTPHeaderField: "Profile-Id")
        req.setValue(activeRegion.mesSubsystem, forHTTPHeaderField: "x-mes-subsystem")
        req.setValue("diary-mobile", forHTTPHeaderField: "client-type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if hasBody || isFamilyMobilePath {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        req.setValue("ru", forHTTPHeaderField: "Accept-Language")

        if activeRegion.isCollege && !absolutePath.contains("/acl/") && !absolutePath.hasPrefix("/api/family/web/") {
            req.setValue(RegionRegistry.collegeRoleId, forHTTPHeaderField: "X-Mes-RoleId")
        } else if isMoscowRegion && !activeRegion.isCollege && isFamilyMobilePath {
            req.setValue("1", forHTTPHeaderField: "X-Mes-RoleId")
        } else if isMoscowRegion && !activeRegion.isCollege && absolutePath.hasPrefix("/api/ej/workbook/") {
            // workBook/periods без этого заголовка отвечает 401
            // «Отсутствует заголовок X-Mes-RoleId», хотя сессия жива.
            req.setValue("1", forHTTPHeaderField: "X-Mes-RoleId")
        }

        if requiresAuthToken(for: absolutePath) {
            req.setValue(token, forHTTPHeaderField: "Auth-Token")
            if absolutePath.contains("/acl/") || absolutePath.hasPrefix("/api/ej/") || absolutePath.hasPrefix("/api/profeducation/partners/") {
                req.setValue("MOBILE", forHTTPHeaderField: "Partner-Source-Id")
            }
        }
        if absolutePath.hasPrefix("/api/family/web/") {
            req.setValue("familyweb", forHTTPHeaderField: "x-mes-subsystem")
        }
        if absolutePath.hasPrefix("/api/eventcalendar/") || absolutePath.hasPrefix("/api/profeducation/eventcalendar/") {
            req.setValue("student", forHTTPHeaderField: "x-mes-role")
        }
        if absolutePath.hasPrefix("/api/portfolio/") {
            req.setValue("aupd_current_role=4:2", forHTTPHeaderField: "Cookie")
        }
        if isFamilyMobilePath {
            let rowDigits = profileID + (studentIdQuery ?? "")
            let rowLimit = rowDigits.compactMap { $0.wholeNumberValue }.reduce(0, +)
            req.setValue(profileID == "0" && (studentIdQuery ?? "").isEmpty ? "" : String(rowLimit), forHTTPHeaderField: "x-row-limit")
        }
    }

    /// Пишем ошибку в журнал: статус, пользовательское сообщение и скриншот.
    private func logHTTP(_ status: Int, method: String, path: String, body: Data = Data(), note: String? = nil) {
        guard status >= 400 else { return }
        let detail = String(data: body, encoding: .utf8) ?? ""
        let message = note ?? (AuthError.serverDetail(status, detail).errorDescription ?? "HTTP \(status)")
        HttpErrorLog.shared.record(status: status, method: method, path: path, detail: detail, message: message, capture: note == nil)
    }

    private func logNetwork(_ error: Error, method: String, path: String) {
        HttpErrorLog.shared.record(status: 0, method: method, path: path, message: NetworkErrorMessage.describe(error))
    }

    func get<T: Decodable>(_ path: String, query: [String: String] = [:]) async throws -> T {
        guard let token else { throw AuthError.missingToken }
        let session = sessionGeneration
        let activeRegion = region
        let absolutePath = RegionRegistry.rewritePath(path, for: activeRegion)
        let baseURL = activeRegion.apiSchoolUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard var components = URLComponents(string: baseURL + absolutePath) else { throw AuthError.invalidResponse }
        components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = components.url else { throw AuthError.invalidResponse }
        var req = URLRequest(url: url)
        configureHeaders(for: &req, absolutePath: absolutePath, region: activeRegion, token: token, studentIdQuery: query["student_id"], hasBody: false)
        var data: Data
        var response: URLResponse
        do { (data, response) = try await readSession.data(for: req) }
        catch {
            // Отмена запроса при уходе с экрана — нормальная навигация,
            // а не сетевая ошибка: не пишем в журнал и не пугаем баннером.
            if let network = error as? URLError, network.code == .cancelled { throw CancellationError() }
            if let network = error as? URLError, [.notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed].contains(network.code), let stored = try? Data(contentsOf: cacheURL(url)), let decoded = try? JSONDecoder().decode(T.self, from: stored) {
                guard session == sessionGeneration else { throw CancellationError() }
                offline = true
                return decoded
            }
            if error is URLError {
                logNetwork(error, method: "GET", path: absolutePath)
                throw AuthError.network(NetworkErrorMessage.describe(error))
            }
            throw error
        }
        if (response as? HTTPURLResponse)?.statusCode == 401 {
            logHTTP(401, method: "GET", path: absolutePath, note: "Токен устарел — выполняем обновление сессии")
            do {
                let newToken = try await refreshAccessToken()
                guard session == sessionGeneration else { throw CancellationError() }
                req.setValue("Bearer " + newToken, forHTTPHeaderField: "Authorization")
                if requiresAuthToken(for: absolutePath) {
                    req.setValue(newToken, forHTTPHeaderField: "Auth-Token")
                }
                (data, response) = try await readSession.data(for: req)
            } catch {
                if error is AuthError { sessionExpired = true }
                throw error
            }
        }
        guard let http = response as? HTTPURLResponse else { throw AuthError.invalidResponse }
        guard session == sessionGeneration else { throw CancellationError() }
        if http.statusCode == 401 { sessionExpired = true }
        logHTTP(http.statusCode, method: "GET", path: absolutePath, body: data)
        guard (200...299).contains(http.statusCode) else { throw AuthError.serverDetail(http.statusCode, String(data: data, encoding: .utf8) ?? "") }
        let decoded = try JSONDecoder().decode(T.self, from: data)
        offline = false
        cache(data, for: url)
        return decoded
    }

    func requestData(
        _ path: String,
        method: String = "GET",
        queryItems: [URLQueryItem] = [],
        headers: [String: String] = [:],
        body: Data? = nil
    ) async throws -> (Data, HTTPURLResponse) {
        guard let token else { throw AuthError.missingToken }
        let session = sessionGeneration
        let activeRegion = region
        let absolutePath = RegionRegistry.rewritePath(path, for: activeRegion)
        let baseURL = activeRegion.apiSchoolUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard var components = URLComponents(string: baseURL + absolutePath) else { throw AuthError.invalidResponse }
        if !queryItems.isEmpty { components.queryItems = queryItems }
        guard let url = components.url else { throw AuthError.invalidResponse }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.httpBody = body
        let studentQuery = queryItems.first(where: { $0.name == "student_id" })?.value
        configureHeaders(for: &req, absolutePath: absolutePath, region: activeRegion, token: token, studentIdQuery: studentQuery, hasBody: body != nil)
        headers.forEach { req.setValue($0.value, forHTTPHeaderField: $0.key) }

        var (data, response): (Data, URLResponse)
        do { (data, response) = try await readSession.data(for: req) }
        catch {
            if let network = error as? URLError, network.code == .cancelled { throw CancellationError() }
            if error is URLError {
                logNetwork(error, method: method, path: absolutePath)
                throw AuthError.network(NetworkErrorMessage.describe(error))
            }
            throw error
        }
        if (response as? HTTPURLResponse)?.statusCode == 401 {
            logHTTP(401, method: method, path: absolutePath, note: "Токен устарел — выполняем обновление сессии")
            do {
                let newToken = try await refreshAccessToken()
                guard session == sessionGeneration, !Task.isCancelled else { throw CancellationError() }
                req.setValue("Bearer " + newToken, forHTTPHeaderField: "Authorization")
                if requiresAuthToken(for: absolutePath) {
                    req.setValue(newToken, forHTTPHeaderField: "Auth-Token")
                }
                (data, response) = try await readSession.data(for: req)
            } catch {
                if error is AuthError { sessionExpired = true }
                if error is URLError { throw AuthError.network(NetworkErrorMessage.describe(error)) }
                throw error
            }
        }
        guard session == sessionGeneration, !Task.isCancelled else { throw CancellationError() }
        guard let http = response as? HTTPURLResponse else { throw AuthError.invalidResponse }
        if http.statusCode == 401 { sessionExpired = true }
        logHTTP(http.statusCode, method: method, path: absolutePath, body: data)
        guard (200...299).contains(http.statusCode) else { throw AuthError.serverDetail(http.statusCode, String(data: data, encoding: .utf8) ?? "") }
        return (data, http)
    }

    func fetchExternal(_ url: URL, authorized: Bool = false, globalRoleId: Int? = nil, noCache: Bool = false) async throws -> Data {
        let session = sessionGeneration
        var req = URLRequest(url: url)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("ru", forHTTPHeaderField: "Accept-Language")
        if noCache { req.setValue("no-cache", forHTTPHeaderField: "Cache-Control") }
        if authorized {
            guard let token else { throw AuthError.missingToken }
            req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
            req.setValue(region.mesSubsystem, forHTTPHeaderField: "x-mes-subsystem")
        }
        if let globalRoleId {
            req.setValue(String(globalRoleId), forHTTPHeaderField: "x-mes-globalRoleId")
        }
        var (data, response): (Data, URLResponse)
        do { (data, response) = try await readSession.data(for: req) }
        catch {
            if let network = error as? URLError, network.code == .cancelled { throw CancellationError() }
            if error is URLError {
                logNetwork(error, method: "GET", path: url.absoluteString)
                throw AuthError.network(NetworkErrorMessage.describe(error))
            }
            throw error
        }
        if authorized, (response as? HTTPURLResponse)?.statusCode == 401 {
            logHTTP(401, method: "GET", path: url.absoluteString, note: "Токен устарел — выполняем обновление сессии")
            do {
                // Регион и Госуслуги — через общий refreshAccessToken, а не auth.refresh().
                let newToken = try await refreshAccessToken()
                guard session == sessionGeneration else { throw CancellationError() }
                req.setValue("Bearer " + newToken, forHTTPHeaderField: "Authorization")
                (data, response) = try await readSession.data(for: req)
            } catch {
                if error is AuthError { sessionExpired = true }
                if error is URLError { throw AuthError.network(NetworkErrorMessage.describe(error)) }
                throw error
            }
        }
        guard session == sessionGeneration else { throw CancellationError() }
        guard let http = response as? HTTPURLResponse else { throw AuthError.invalidResponse }
        if http.statusCode == 401 { sessionExpired = true }
        logHTTP(http.statusCode, method: "GET", path: url.absoluteString, body: data)
        guard (200...299).contains(http.statusCode) else { throw AuthError.serverDetail(http.statusCode, String(data: data, encoding: .utf8) ?? "") }
        return data
    }
    func loadProfile() async throws {
        if region.isGosuslugiProvider {
            let epguStudents = try await fetchGosuslugiStudents()
            students = epguStudents
            student = epguStudents.first
            guard student != nil else { throw AuthError.invalidResponse }
            await refresh()
            return
        }
        if profileID == "0", let candidates: [ProfileCandidate] = try? await get("/api/ej/acl/v1/mod-acl/users/profile_info"), let first = candidates.sorted(by: { ($0.type == "StudentProfile" ? 0 : 1) < ($1.type == "StudentProfile" ? 0 : 1) }).first(where: { $0.id > 0 }) { profileID = String(first.id); try SecureStore.save(profileID, key: "profile_id") }
        let result: ProfileResponse
        do { result = try await get("profile") }
        catch {
            let candidates: [ProfileCandidate] = try await get("/api/ej/acl/v1/mod-acl/users/profile_info")
            var loaded: ProfileResponse?
            for candidate in candidates where candidate.id > 0 {
                profileID = String(candidate.id)
                if let possible: ProfileResponse = try? await get("profile"), possible.profile != nil || !(possible.children ?? []).isEmpty { loaded = possible; break }
            }
            guard let loaded else { throw error }
            result = loaded
        }
        if let profile = result.profile { profileID = String(profile.id); try SecureStore.save(profileID, key: "profile_id") }
        students = result.children ?? []
        student = students.first ?? result.profile
        guard student != nil else { throw AuthError.invalidResponse }
        await refresh()
    }
    func refresh() async {
        guard let student else { return }
        refreshGeneration += 1
        let generation = refreshGeneration
        defer { if refreshGeneration == generation && self.student?.id == student.id { publishWidgetSnapshot() } }
        busy = true; error = nil; offline = false; defer { if refreshGeneration == generation { busy = false } }
        let date = Date(), id = String(student.id)
        if region.isGosuslugiProvider {
            // ЕСИА отдаёт оценки по периодам: 60 дней теряют прошлую четверть.
            let calendar = Calendar.current
            let year = calendar.component(.year, from: date)
            let startDate = calendar.date(from: DateComponents(year: calendar.component(.month, from: date) >= 9 ? year : year - 1, month: 9, day: 1)) ?? date
            let intervals = GosuslugiIntervalHelper.intervalIDs(from: startDate, to: date)
            var requests = [
                EpguDatamartRequest(obj_type: "student_classes", student_id: id, interval_id: nil, hash: nil),
                EpguDatamartRequest(obj_type: "student_pmarks", student_id: id, interval_id: nil, hash: nil),
                EpguDatamartRequest(obj_type: "student_ymarks", student_id: id, interval_id: nil, hash: nil),
                EpguDatamartRequest(obj_type: "student_statsubject", student_id: id, interval_id: nil, hash: nil)
            ]
            for interval in intervals {
                requests.append(EpguDatamartRequest(obj_type: "student_marks", student_id: id, interval_id: interval, hash: nil))
                requests.append(EpguDatamartRequest(obj_type: "student_lessons", student_id: id, interval_id: interval, hash: nil))
            }
            do {
                let responses = try await fetchGosuslugiDatamart(requests: requests)
                guard generation == refreshGeneration else { return }
                let mappedMarks = GosuslugiMapper.mapMarks(from: responses)
                marks = mappedMarks
                subjects = GosuslugiMapper.mapSubjects(from: responses, marks: mappedMarks)
                attendance = GosuslugiMapper.mapAttendance(from: responses)
                vacations = GosuslugiMapper.mapVacations(from: responses)
                additionalError = nil
            } catch {
                guard generation == refreshGeneration else { return }
                // Ошибка datamart не означает «оценок нет»: оставляем предыдущие данные.
                self.error = error.localizedDescription
            }
            return
        }
        let bounds = VacationSchedule.academicYearBounds(for: date)
        let start = bounds.from
        let end = formatter.string(from: Calendar.current.date(byAdding: .day, value: 30, to: date) ?? date)
        var errors: [String] = []
        do { let result: Payload<Mark> = try await get("marks", query: ["student_id": id, "from": start, "to": end]); guard generation == refreshGeneration else { return }; marks = result.payload ?? [] }
        catch { errors.append("Оценки: \(error.localizedDescription)") }
        do { let result: Payload<SubjectAverage> = try await get("subject_marks/short", query: ["student_id": id]); guard generation == refreshGeneration else { return }; subjects = result.payload ?? [] }
        catch { errors.append("Средние оценки: \(error.localizedDescription)") }
        do {
            let core: [CorePeriodsWrapperDTO] = try await get("/api/ej/core/family/v1/periods_schedules", query: ["student_profile_id": id])
            guard generation == refreshGeneration else { return }
            corePeriods = core.flatMap { $0.periods ?? [] }
        } catch {
            guard generation == refreshGeneration else { return }
            errors.append("Периоды: \(error.localizedDescription)")
        }
        do { let result: AttendanceResponse = try await get("attendance", query: ["student_id": id, "from": formatter.string(from: Calendar.current.date(byAdding: .day, value: -30, to: date) ?? date), "to": end]); guard generation == refreshGeneration else { return }; attendance = result.attendance ?? []; additionalError = nil }
        catch { guard generation == refreshGeneration else { return }; additionalError = error.localizedDescription }
        guard generation == refreshGeneration else { return }
        self.error = errors.isEmpty ? nil : errors.joined(separator: "\n")
    }
    func refreshWeek() async {
        guard let student, let key = weekRequest else { return }
        weekGeneration += 1
        let generation = weekGeneration
        defer { if weekGeneration == generation && weekRequest == key { publishWidgetSnapshot() } }
        let week = SchoolWeek(containing: selectedDay)
        if region.isGosuslugiProvider {
            let intervals = GosuslugiIntervalHelper.intervalIDs(from: week.days[0], to: week.days[6])
            let id = String(student.id)
            var requests: [EpguDatamartRequest] = []
            for interval in intervals {
                requests.append(EpguDatamartRequest(obj_type: "student_lessons", student_id: id, interval_id: interval, hash: nil))
                requests.append(EpguDatamartRequest(obj_type: "student_homeworks_materials", student_id: id, interval_id: interval, hash: nil))
            }
            do {
                let responses = try await fetchGosuslugiDatamart(requests: requests)
                guard generation == weekGeneration, weekRequest == key, !Task.isCancelled else { return }
                lessons = GosuslugiMapper.mapLessons(from: responses)
                homeworks = GosuslugiMapper.mapHomeworks(from: responses)
                scheduleError = nil
                homeworkListError = nil
            } catch {
                guard generation == weekGeneration, weekRequest == key, !Task.isCancelled else { return }
                scheduleError = error.localizedDescription
                homeworkListError = error.localizedDescription
            }
            loadedSchedule = key
            loadedHomework = key
            return
        }
        async let calendar: Void = loadScheduleWeek(student, week, key, generation)
        async let assignments: Void = loadHomeworkWeek(student, week, key, generation)
        _ = await (calendar, assignments)
    }

    private func loadScheduleWeek(_ student: Student, _ week: SchoolWeek, _ key: WeekRequest, _ generation: Int) async {
        do {
            guard let guid = student.contingent_guid, !guid.isEmpty else { throw AuthError.invalidResponse }
            let result: CalendarEvents = try await get("/api/eventcalendar/v1/api/events", query: [
                "person_ids": guid, "begin_date": week.startKey, "end_date": week.endKey,
                "expand": "homework,materials,marks"
            ])
            guard generation == weekGeneration, weekRequest == key, !Task.isCancelled else { return }
            guard let events = result.response else { throw AuthError.invalidResponse }
            lessons = events.sorted { ($0.start_at ?? "") < ($1.start_at ?? "") }.map(Lesson.init(event:))
            scheduleError = nil
        } catch {
            guard generation == weekGeneration, weekRequest == key, !Task.isCancelled else { return }
            scheduleError = error.localizedDescription
            lessons = []
        }
        loadedSchedule = key
    }

    private func loadHomeworkWeek(_ student: Student, _ week: SchoolWeek, _ key: WeekRequest, _ generation: Int) async {
        do {
            // Android грузит ДЗ за две недели назад и две вперёд — этого хватает
            // вкладкам «Прошлые», «Активные» и «Все». Привязка к today, а не к
            // выбранной неделе, чтобы вкладки не зависели от листания расписания.
            let today = Date()
            let rangeStart = formatter.string(from: Calendar.current.date(byAdding: .day, value: -14, to: today) ?? today)
            let rangeEnd = formatter.string(from: Calendar.current.date(byAdding: .day, value: 14, to: today) ?? today)
            let result: Payload<Homework> = try await get("homeworks/short", query: [
                "student_id": String(student.id), "from": rangeStart, "to": rangeEnd,
                "sort_column": "date", "sort_direction": "asc"
            ])
            guard generation == weekGeneration, weekRequest == key, !Task.isCancelled else { return }
            guard let records = result.payload else { throw AuthError.invalidResponse }
            homeworks = records
            homeworkListError = nil
        } catch {
            guard generation == weekGeneration, weekRequest == key, !Task.isCancelled else { return }
            homeworkListError = error.localizedDescription
            homeworks = []
        }
        loadedHomework = key
    }
    /// Адреса для записи должны учитывать регион так же, как и чтение:
    /// у колледжа и в регионах.path отличается, а хост не всегда school.mos.ru.
    private func writeURL(_ path: String, query: [URLQueryItem] = []) -> URL? {
        let base = region.apiSchoolUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        var components = URLComponents(string: base + RegionRegistry.rewritePath(path, for: region))
        if !query.isEmpty { components?.queryItems = query }
        return components?.url
    }

    func setHomeworkDone(_ homework: Homework) async {
        guard token != nil else { return }
        homeworkError = nil

        if region.isGosuslugiProvider {
            guard let student else {
                homeworkError = "Не выбран ученик."
                return
            }
            let done = homework.is_done != true
            let rawDate = homework.dueDay ?? homework.date ?? ""
            let parser = DateFormatter()
            parser.locale = Locale(identifier: "en_US_POSIX")
            parser.dateFormat = "yyyy-MM-dd"
            let due = parser.date(from: String(rawDate.prefix(10))) ?? Date()
            var item: [String: Any] = [
                "homework_id": String(homework.homework_entry_student_id ?? homework.id),
                "interval_id": GosuslugiIntervalHelper.intervalID(for: due),
                "completed": done
            ]
            if done { item["complete_datetime"] = ISO8601DateFormatter().string(from: Date()) }
            let payload: [String: Any] = ["student_id": String(student.id), "homeworks": [item]]
            do {
                let body = try JSONSerialization.data(withJSONObject: payload)
                _ = try await gosuslugiRequest("api/myschool/v1/homework", method: "POST", body: body)
                await refreshWeek()
            } catch { homeworkError = error.localizedDescription }
            return
        }

        guard let id = homework.homework_entry_student_id else { return }
        do {
            // Через requestData: регион/колледж, общие заголовки, повтор после 401
            // и подробное сообщение сервера вместо голого кода ошибки.
            _ = try await requestData("/api/family/mobile/v1/homeworks/\(id)/done", method: homework.is_done == true ? "DELETE" : "POST")
            await refreshWeek()
        } catch { homeworkError = error.localizedDescription }
    }
    func loadLesson(_ lesson: Lesson) async throws -> LessonDetail {
        guard let student else { throw AuthError.invalidResponse }
        guard Int64(lesson.id) != nil else { throw AuthError.invalidResponse }
        if let source = lesson.eventSource {
            do {
                let event: CalendarEvent = try await get("/api/eventcalendar/v1/api/events/\(lesson.id)", query: source.isEmpty ? [:] : ["source": source])
                return LessonDetail(event: event)
            } catch {
                if case let .serverDetail(status, _) = (error as? AuthError) ?? .invalidResponse, status == 404 {
                    // Событие удалено/недоступно на сервере — рендерим из данных
                    // недельного расписания (expand=homework,materials,marks),
                    // а не пугаем пользователя красным экраном.
                    if let event = lesson.originEvent { return LessonDetail(event: event) }
                }
                throw error
            }
        }
        return try await get("lesson_schedule_items/\(lesson.id)", query: ["student_id": String(student.id), "person_id": student.contingent_guid ?? String(student.id), "type": "PLAN"])
    }
    func loadMarks(for subject: SubjectAverage, period: StudyPeriodOption? = nil) async throws -> [Mark] {
        guard let student else { throw AuthError.invalidResponse }
        let now = Date()
        let fallbackStart = Calendar.current.date(byAdding: .year, value: -1, to: now) ?? now
        let from = (period?.startDate.isEmpty == false ? period?.startDate : nil)
            ?? subject.start.map { String($0.prefix(10)) }
            ?? formatter.string(from: fallbackStart)
        let to = (period?.endDate.isEmpty == false ? period?.endDate : nil)
            ?? subject.end.map { String($0.prefix(10)) }
            ?? formatter.string(from: now)
        let result: Payload<Mark> = try await get("marks", query: ["student_id": String(student.id), "from": from, "to": to])
        return StudyPeriodResolver.scopeSubject(subject, period: period, allMarks: result.payload ?? [], latestCompletedPeriodID: latestCompletedPeriodID).marks
    }
    func uploadHomework(_ homework: Homework, file: URL) async throws {
        guard let id = homework.homework_entry_student_id, token != nil else { throw AuthError.invalidResponse }
        let scoped = file.startAccessingSecurityScopedResource()
        defer { if scoped { file.stopAccessingSecurityScopedResource() } }
        let bytes = try Data(contentsOf: file)
        let boundary = "Mesh-" + UUID().uuidString
        let filename = file.lastPathComponent.replacingOccurrences(of: "\"", with: "_").replacingOccurrences(of: "\r", with: "_").replacingOccurrences(of: "\n", with: "_")
        let mime = UTType(filenameExtension: file.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        var body = Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"multipartFile\"; filename=\"\(filename)\"\r\nContent-Type: \(mime)\r\n\r\n".utf8)
        body.append(bytes); body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        _ = try await requestData(
            "/api/family/mobile/v1/homeworks/\(id)/attachment",
            method: "POST",
            queryItems: [URLQueryItem(name: "type", value: "lesson")],
            headers: ["Content-Type": "multipart/form-data; boundary=\(boundary)"],
            body: body
        )
        await refreshWeek()
    }
    func deleteHomeworkAttachment(_ homework: Homework, attachment: HomeworkAttachment) async throws {
        guard let homeworkID = homework.homework_entry_student_id, let fileID = attachment.file_id ?? attachment.id, token != nil else { throw AuthError.invalidResponse }
        _ = try await requestData(
            "/api/family/mobile/v1/homeworks/\(homeworkID)/attachment",
            method: "DELETE",
            queryItems: [URLQueryItem(name: "attachment_ids", value: String(fileID)), URLQueryItem(name: "type", value: "lesson")]
        )
        await refreshWeek()
    }
    var gameID: Int64? {
        [gameProfile?.id, Int64(profileID)].compactMap { $0 }.first { $0 > 0 }
    }
    func schoolData(_ url: URL, method: String, body: [String: Any]? = nil) async throws -> Data {
        guard let token else { throw AuthError.missingToken }
        let session = sessionGeneration
        var request = URLRequest(url: url)
        if url.path.hasPrefix("/api/family/materials/") {
            request.setValue(region.isCollege ? RegionRegistry.collegeRoleId : "1", forHTTPHeaderField: "x-mes-globalroleid")
            request.setValue(token, forHTTPHeaderField: "Auth-Token")
        }
        request.httpMethod = method
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.setValue(profileID, forHTTPHeaderField: "Profile-Id")
        request.setValue(region.mesSubsystem, forHTTPHeaderField: "x-mes-subsystem")
        request.setValue("diary-mobile", forHTTPHeaderField: "client-type")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response): (Data, URLResponse)
        do { (data, response) = try await URLSession.shared.data(for: request) }
        catch {
            if error is URLError { throw AuthError.network(NetworkErrorMessage.describe(error)) }
            throw error
        }
        guard session == sessionGeneration else { throw CancellationError() }
        guard let http = response as? HTTPURLResponse else { throw AuthError.invalidResponse }
        logHTTP(http.statusCode, method: request.httpMethod ?? "GET", path: url.path, body: data)
        guard (200...299).contains(http.statusCode) else { throw AuthError.serverDetail(http.statusCode, String(data: data, encoding: .utf8) ?? "") }
        return data
    }
    func partnerLink(work: String, material: String, homework: Bool = false) async throws -> URL {
        guard let token else { throw AuthError.missingToken }
        let baseString = region.apiSchoolUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let launchPath = region.isCollege ? "/api/profeducation/partners/v1/homeworks/launch" : "/api/ej/partners/v1/homeworks/launch"
        guard let base = URL(string: baseString), var components = URLComponents(string: baseString + launchPath) else { throw AuthError.invalidResponse }
        components.queryItems = [URLQueryItem(name: "material_id", value: material), URLQueryItem(name: homework ? "homework_entry_id" : "work_id", value: work)]
        guard let url = components.url else { throw AuthError.invalidResponse }
        var request = URLRequest(url: url)
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.setValue(token, forHTTPHeaderField: "Auth-Token")
        request.setValue(profileID, forHTTPHeaderField: "Profile-Id")
        request.setValue("student", forHTTPHeaderField: "x-mes-role")
        if region.isCollege { request.setValue(RegionRegistry.collegeRoleId, forHTTPHeaderField: "X-Mes-RoleId") }
        request.setValue(region.mesSubsystem, forHTTPHeaderField: "x-mes-subsystem")
        request.setValue("diary-mobile", forHTTPHeaderField: "client-type")
        let (data, response): (Data, URLResponse)
        do { (data, response) = try await URLSession.shared.data(for: request, delegate: PartnerRedirect()) }
        catch {
            if error is URLError { throw AuthError.network(NetworkErrorMessage.describe(error)) }
            throw error
        }
        guard let http = response as? HTTPURLResponse else { throw AuthError.invalidResponse }
        if (300..<400).contains(http.statusCode), let link = webLink(http.value(forHTTPHeaderField: "Location"), relativeTo: url) { return link }
        logHTTP(http.statusCode, method: "GET", path: url.path, body: data)
        guard (200..<300).contains(http.statusCode) else { throw AuthError.serverDetail(http.statusCode, String(data: data, encoding: .utf8) ?? "") }
        let object = try? JSONDecoder().decode([String: String].self, from: data)
        let raw = object?["url"] ?? object?["link"] ?? String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let raw, raw.hasPrefix("/") || raw.lowercased().hasPrefix("https://") || raw.lowercased().hasPrefix("http://"),
              let link = webLink(raw, relativeTo: base) else { throw AuthError.invalidResponse }
        return link
    }

    func refreshServices(section: String) async {
        serviceLoading = true; defer { serviceLoading = false }
        guard let student else { return }
        let session = currentSessionGeneration
        let selection = studentGeneration
        func current() -> Bool { self.student?.id == student.id && currentSessionGeneration == session && studentGeneration == selection && !Task.isCancelled }
        defer { if current() { publishWidgetSnapshot() } }
        guard let guid = student.contingent_guid, !guid.isEmpty else { servicesErrors["identity"] = "Профиль не содержит идентификатор ученика."; return }
        servicesErrors = [:]
        let date = Date()
        let jsonObject = (try? JSONSerialization.data(withJSONObject: ["personId": guid])).flatMap { String(data: $0, encoding: .utf8) } ?? ""
        let jsonArray = (try? JSONSerialization.data(withJSONObject: [["personId": guid]])).flatMap { String(data: $0, encoding: .utf8) } ?? ""
        let start = formatter.string(from: Calendar.current.date(byAdding: .day, value: -30, to: date) ?? date)
        let end = formatter.string(from: date)
        if section == "visits" { do {
            var all: [VisitDay] = []
            for (from, to) in visitDateWindows(ending: date) {
                let result: VisitResponse = try await get("/api/pass/entrances/v1/visit_durations", query: ["personId": guid, "from": formatter.string(from: from), "to": formatter.string(from: to)])
                guard current() else { return }
                all.append(contentsOf: result.payload ?? [])
            }
            visits = all.sorted { $0.date > $1.date }
        }
        catch { guard current() else { return }; servicesErrors["visits"] = error.localizedDescription } }
        if section == "portfolio" { do { let result: PortfolioResponse = try await get("/api/portfolio/app/persons/\(guid)/rewards/list", query: ["size": "50"]); guard current() else { return }; rewards = result.data ?? [] }
        catch { guard current() else { return }; servicesErrors["rewards"] = error.localizedDescription }
        do { let result: PortfolioResponse = try await get("/api/portfolio/app/persons/\(guid)/events/list", query: ["size": "50"]); guard current() else { return }; events = result.data ?? [] }
        catch { guard current() else { return }; servicesErrors["events"] = error.localizedDescription } }
        if section == "meals" { do { let result: [MealBalance] = try await get("/api/food/meals/v3/clients/balance", query: ["clientIds": jsonArray]); guard current() else { return }; mealBalance = result.first }
        catch { guard current() else { return }; servicesErrors["meals"] = error.localizedDescription }
        do { let result: MealOrderResponse = try await get("/api/food/meals/v3/orders", query: ["clientId": jsonObject, "from": start, "to": end]); guard current() else { return }; mealOrders = result.orders ?? [] }
        catch { guard current() else { return }; servicesErrors["orders"] = error.localizedDescription } }
        if section == "game" { do { let result: GameProfile = try await get("/api/gamification/v1/profiles", query: ["personId": guid]); guard current() else { return }; gameProfile = result }
        catch { guard current() else { return }; servicesErrors["game"] = error.localizedDescription } }
    }
}

@main struct MeshExpressiveApp: App {
    init() {
        UNUserNotificationCenter.current().delegate = DiaryNotificationDelegate.shared
        // Нативную полоску вкладок прячем: вместо неё плавающий овал ExpressiveTabBar.
        UITabBar.appearance().isHidden = true
        AppTypography.registerBundledFonts()
    }

    @StateObject private var diary = Diary()
    @AppStorage("appearance") private var appearance = 0
    @AppStorage(AppTypography.fontKey) private var appFontID = "SYSTEM"
    @AppStorage(AppTypography.scaleKey) private var appFontScale = 1.0
    @AppStorage("liquid_glass_enabled") private var liquidGlass = false
    var body: some Scene {
        WindowGroup {
            let _ = (appFontID, appFontScale, liquidGlass)
            ContentView()
                .environmentObject(diary)
                .environment(\.locale, Locale(identifier: "ru_RU"))
                .environment(\.font, AppTypography.rootFont)
                .dynamicTypeSize(AppTypography.dynamicTypeSize)
                .preferredColorScheme(appearance == 1 ? .light : appearance == 2 ? .dark : nil)
        }.backgroundTask(.appRefresh(NotificationCenterHelper.refreshTaskID)) {
            let enabled = NotificationPreferences.load().enabled
            NotificationCenterHelper.scheduleBackgroundRefresh(enabled: enabled)
            guard enabled, await diary.token != nil else { return }
            if await diary.student == nil { try? await diary.loadProfile() }
            await diary.pollNotificationsAndChanges()
        }
    }
}
struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject var diary: Diary
    @AppStorage("appearance") private var appearance = 0
    @AppStorage("expressive_accent") private var accentRaw = ExpressiveAccent.indigo.rawValue
    @AppStorage("amoled_dark") private var amoledDark = false
    @AppStorage(DynamicPalette.key) private var dynamicPalette = false
    @AppStorage(NavigationSettings.key) private var navigationData = Data()
    @AppStorage(SnowSettings.key) private var snowData = Data()
    @State private var selectedTab = 0
    @State private var profileTab: MeshTab = .profile
    @State private var showManualToken = false
    @State private var showQrLogin = false
    @State private var captureToast: String?
    @State private var manualToken = ""
    @State private var customRegionURL = ""
    @State private var showCustomRegion = false
    @State private var pendingUpdate: AppRelease?
    @State private var updateMessage: String?
    @State private var showOnboarding = false
    @ObservedObject private var privacy = PrivacyModeStore.shared
    @ObservedObject private var errorLog = HttpErrorLog.shared
    @State private var showErrorLog = false
    var body: some View {
        Group {
            if diary.token == nil {
                loginView
            } else {
                mainTabView
            }
        }.tint(dynamicPalette ? HctPaletteCache.palette(accent: ExpressiveAccent(rawValue: accentRaw) ?? .indigo, scheme: colorScheme, amoled: amoledDark).primary : (ExpressiveAccent(rawValue: accentRaw) ?? .indigo).primaryColor)
        .fullScreenCover(isPresented: $showOnboarding) {
            OnboardingOverlay(
                onFinish: {
                    var state = OnboardingState.load()
                    state.markCompleted()
                    showOnboarding = false
                },
                onSkip: { showOnboarding = false }
            )
            .background(Color.clear)
        }
        .onAppear {
            if OnboardingState.shouldPresent(state: OnboardingState.load(), hasToken: diary.token != nil) {
                showOnboarding = true
            }
        }
        .onChange(of: diary.token) { newValue in
            // Тур показываем после первого успешного входа, а не на экране логина.
            if OnboardingState.shouldPresent(state: OnboardingState.load(), hasToken: newValue != nil) {
                showOnboarding = true
            }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .background {
                NotificationCenterHelper.scheduleBackgroundRefresh(enabled: NotificationPreferences.load().enabled)
            }
            if phase == .active {
                diary.followPhoneDay()
                if diary.token != nil && diary.student != nil {
                    Task { _ = await diary.pollNotificationsAndChanges() }
                }
            }
        }
        .task(id: diary.student?.id) {
            if diary.student != nil { await diary.pollNotificationsAndChanges() }
        }
        .task {
            let defaults = UserDefaults.standard
            // Диагностические флаги выставляются перед запуском через SSH.
            // Скриншот стартового экрана и разовый HTTP-проб при наличии флагов.
            if defaults.bool(forKey: "mesh_capture_launch") {
                defaults.set(false, forKey: "mesh_capture_launch")
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                ScreenCapture.capture(label: "launch")
            }
            if defaults.bool(forKey: "mesh_http_probe_once") {
                defaults.set(false, forKey: "mesh_http_probe_once")
                await APIProbe.run(diary)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in diary.followPhoneDay() }
        .sheet(isPresented: $privacy.showSheet) { PrivacyModeSheet() }
    }

    /// Баннер показываем 30 секунд после ошибки, чтобы не висел вечно.
    private func latestVisible(_ event: HttpErrorEvent) -> String? {
        let age = Date().timeIntervalSince(event.timestamp)
        guard age >= 0, age < 30 else { return nil }
        return event.message
    }

    private var loginPalette: ExpressivePalette {
        ExpressivePalette(accent: ExpressiveAccent(rawValue: accentRaw) ?? .indigo, scheme: colorScheme, amoledDark: amoledDark)
    }

    @ViewBuilder private var loginView: some View {
        let palette = loginPalette
        ScrollView {
            VStack(spacing: 18) {
                VStack(spacing: 10) {
                    Image(systemName: "book.closed.fill")
                        .font(.system(size: 40, weight: .semibold))
                        .foregroundStyle(palette.onPrimary)
                        .frame(width: 84, height: 84)
                        .background(palette.primary, in: Cookie7Shape())
                        .accessibilityHidden(true)
                    Text("Дневник Expressive").font(.largeTitle.bold())
                    Text("Выберите регион и войдите, чтобы открыть расписание, задания и оценки.")
                        .font(.subheadline)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 12)

                PromoBanner()

                VStack(alignment: .leading, spacing: 12) {
                    Text("Регион").font(.caption.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase)
                    Picker("Регион", selection: Binding(
                        get: { diary.region.id },
                        set: { id in
                            if let chosen = RegionRegistry.presets.first(where: { $0.id == id }) {
                                diary.selectRegion(chosen)
                            }
                        }
                    )) {
                        ForEach(RegionRegistry.presets) { item in
                            Text(item.name).tag(item.id)
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12).padding(.vertical, 4)
                    .background(palette.surfaceContainerHigh.opacity(0.7), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    Button(showCustomRegion ? "Скрыть свой сервер" : "Указать свой сервер…") {
                        withAnimation(.easeInOut(duration: 0.15)) { showCustomRegion.toggle() }
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(palette.primary)

                    if showCustomRegion {
                        HStack(spacing: 8) {
                            TextField("https://school.example.ru", text: $customRegionURL)
                                .textFieldStyle(.roundedBorder)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            Button("Выбрать") {
                                if let custom = RegionRegistry.custom(url: customRegionURL) {
                                    diary.selectRegion(custom)
                                    showCustomRegion = false
                                }
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.surfaceContainerLow, in: ExpressiveShapes.card)

                VStack(spacing: 10) {
                    Button {
                        Task { await diary.login() }
                    } label: {
                        HStack(spacing: 8) {
                            if diary.busy { ProgressView().tint(palette.onPrimary) }
                            Text(diary.busy ? "Входим…" : "Войти через \(diary.region.shortName)")
                                .font(.subheadline.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(palette.primary, in: Capsule())
                        .foregroundStyle(palette.onPrimary)
                    }
                    .buttonStyle(ExpressiveBounceButtonStyle())
                    .disabled(diary.busy)

                    if diary.region.supportsQrLogin {
                        Button {
                            withAnimation(.easeInOut(duration: 0.15)) { showQrLogin.toggle() }
                        } label: {
                            Label(showQrLogin ? "Скрыть QR-вход" : "Войти по QR-коду", systemImage: "qrcode")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(palette.surfaceContainerHigh.opacity(0.7), in: Capsule())
                                .foregroundStyle(palette.primary)
                        }
                        .buttonStyle(ExpressiveBounceButtonStyle())
                    }
                }

                if showQrLogin && diary.region.supportsQrLogin {
                    QrLoginView { token in
                        Task {
                            await diary.loginWithManualToken(token)
                            showQrLogin = false
                        }
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }

                if showManualToken {
                    VStack(spacing: 10) {
                        SecureField("Токен доступа МЭШ", text: $manualToken)
                            .textFieldStyle(.roundedBorder)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button("Войти по токену") {
                            Task { await diary.loginWithManualToken(manualToken) }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(diary.busy || manualToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    .padding(14)
                    .background(palette.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                } else {
                    Button("Ввести токен вручную") { showManualToken = true }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(palette.primary)
                }

                if let error = diary.error {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        Text(error).font(.footnote).foregroundStyle(.primary)
                        Spacer(minLength: 0)
                    }
                    .padding(12)
                    .background(palette.surfaceContainerHigh.opacity(0.8), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(20)
        }
        .background { ExpressiveWallpaperBackground() }
    }

    /// Снегопад: в шапке — тонкая полоса сверху, иначе — по всему экрану,
    /// с опцией «перекрывать карточки» (полупрозрачный слой поверх интерфейса).
    @ViewBuilder private var snowLayer: some View {
        let settings = SnowSettings.decode(snowData)
        if settings.enabled {
            if settings.mode == .header {
                VStack {
                    SnowfallOverlay(settings: settings).frame(height: 170)
                    Spacer(minLength: 0)
                }
                .ignoresSafeArea()
            } else if settings.overCards {
                SnowfallOverlay(settings: settings).ignoresSafeArea()
            }
        }
    }

    @ViewBuilder private var mainTabView: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $selectedTab) {
                    NavigationStack { DashboardView(selectedTab: $selectedTab) }
                        .tabItem { Label("Главная", systemImage: "house.fill") }.tag(0)
                    NavigationStack { WeeklyScheduleView() }
                        .tabItem { Label("Уроки", systemImage: "calendar") }.tag(1)
                    NavigationStack { HomeworkListView() }
                        .tabItem { Label("Задания", systemImage: "checklist") }.tag(2)
                    NavigationStack { MarksScreen() }.tabItem { Label("Оценки", systemImage: "star.fill") }.tag(3)
                    NavigationStack { selectedProfileView.id(profileTab) }
                        .tabItem { Label("Профиль", systemImage: "person.fill") }.tag(4)
            }
            .safeAreaInset(edge: .bottom) { Color.clear.frame(height: 88) }
            let navigation = NavigationSettings.decode(navigationData)
            let dock = navigation.resolvedDock(college: diary.region.isCollege)
            ExpressiveTabBar(selected: $selectedTab, profileTab: $profileTab, tabs: dock, style: navigation.style)
                .padding(.bottom, 12)
            if navigation.showSearchFab || !dock.contains(.profile) {
                SearchFab { tab in
                    if tab.mainIndex == 4 { profileTab = tab }
                    selectedTab = tab.mainIndex
                }
                    .environmentObject(diary)
            }
            Button {
                if let url = ScreenCapture.capture(label: "manual") {
                    captureToast = "Скриншот сохранён: \(url.lastPathComponent)"
                    Task {
                        try? await Task.sleep(nanoseconds: 2_200_000_000)
                        await MainActor.run { captureToast = nil }
                    }
                }
            } label: {
                Image(systemName: "camera.viewfinder")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 42, height: 42)
                    .background(.ultraThinMaterial, in: Circle())
                    .foregroundStyle(loginPalette.primary)
                    .shadow(color: .black.opacity(0.14), radius: 8, y: 3)
            }
            .buttonStyle(.plain)
            .frame(maxHeight: .infinity, alignment: .bottomLeading)
            .padding(.bottom, 100)
            .padding(.leading, 12)
            .accessibilityLabel("Сделать скриншот экрана")

            PrivacyQuickOffButton()
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(.top, 6)
            snowLayer
            if diary.sessionExpired {
                SessionExpiredOverlay()
                    .environmentObject(diary)
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .top) {
            if let captureToast {
                Text(captureToast)
                    .font(.footnote.weight(.medium))
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.top, 60)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .overlay(alignment: .top) {
            if let latest = errorLog.events.first, let shown = latestVisible(latest) {
                Button {
                    showErrorLog = true
                } label: {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: latest.isNetwork ? "wifi.exclamationmark" : "exclamationmark.triangle.fill")
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(latest.statusTitle) · \(shown)").font(.footnote.weight(.semibold))
                            Text(latest.shortPath).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.caption2)
                    }
                    .padding(10)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.orange.opacity(0.45), lineWidth: 1) }
                    .foregroundStyle(.primary)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
                .padding(.top, 58)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .sheet(isPresented: $showErrorLog) {
            NavigationStack { HttpErrorLogView() }
        }
        .animation(.easeInOut(duration: 0.2), value: captureToast)
        .animation(.easeInOut(duration: 0.2), value: diary.sessionExpired)
        .onAppear { selectedTab = StudyPreferences.load().startTab.tabIndex }
        .task(id: diary.weekRequest) { await diary.refreshWeek() }
                .task { if diary.student == nil { do { try await diary.loadProfile() } catch { diary.error = error.localizedDescription } } }
                .task { if pendingUpdate == nil { pendingUpdate = await UpdateChecker.check() } }
                .sheet(item: $pendingUpdate) { release in UpdateSheet(release: release) }
                .alert("Обновления", isPresented: Binding(
                    get: { updateMessage != nil },
                    set: { if !$0 { updateMessage = nil } }
                )) {
                    Button("Ок", role: .cancel) { updateMessage = nil }
                } message: {
                    Text(updateMessage ?? "")
                }
    }

    @ViewBuilder private var selectedProfileView: some View {
        switch profileTab {
        case .meals: MealsScreen()
        case .classmates: ClassmatesView()
        case .attendance: AttendanceScreen()
        case .portfolio: PortfolioView()
        case .gifts: GiftsView()
        case .rating: RankOverviewView()
        case .tournaments: TournamentsView()
        case .softSkills: SoftSkillsView(diary: diary)
        case .exams: ResultsView()
        case .gradebook: GradebookView(diary: diary)
        case .studentCard: StudentCardView()
        default: ProfileView(pendingUpdate: $pendingUpdate, updateMessage: $updateMessage)
        }
    }
}
struct HomeworkRow: View {
    let homework: Homework
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(homework.subject_name ?? "Задание").font(.headline)
            if let description = homework.description { Text(description).lineLimit(3) }
            if let count = homework.materials_amount?.count, count > 0 {
                Label("Материалы: \(count)", systemImage: "paperclip").font(.caption)
            }
            Text([homework.dueDay.map(readableDate), homework.is_done == true ? "Выполнено" : nil].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
        }
    }
}
struct LessonView: View {
    @EnvironmentObject var diary: Diary
    let lesson: Lesson
    @State private var detail: LessonDetail?
    @State private var error: String?
    var body: some View {
        List {
            LessonWorkSection(lesson: lesson)
            if let error { Text(error).foregroundStyle(.red) }
            if let detail {
                Section("Урок") {
                    if let topic = detail.details?.lesson_topic, !topic.isEmpty { LabeledContent("Тема", value: topic) }
                    if let teacher = detail.teacher { let name = [teacher.last_name, teacher.first_name, teacher.middle_name].compactMap { $0 }.joined(separator: " "); if !name.isEmpty { LabeledContent("Учитель", value: name) } }
                    if let room = detail.room_name ?? detail.room_number { LabeledContent("Кабинет", value: room) }
                    if let building = detail.building_name { LabeledContent("Здание", value: building) }
                }
                if let marks = detail.marks, !marks.isEmpty { Section("Оценки") { ForEach(Array(marks.enumerated()), id: \.offset) { _, mark in HStack { Text(mark.value ?? "—").font(.headline); Text(mark.control_form_name ?? ""); Spacer(); if let weight = mark.weight { Text("Вес \(weight, specifier: "%.1f")").foregroundStyle(.secondary) } } } } }
                if let homeworks = detail.lesson_homeworks, !homeworks.isEmpty { Section("Задания") { ForEach(Array(homeworks.enumerated()), id: \.offset) { _, item in VStack(alignment: .leading) { Text(item.homework ?? "Задание"); if item.is_done == true { Text("Выполнено").font(.caption).foregroundStyle(.secondary) }; materialLinks(item.additional_materials ?? []) } } } }
                if let materials = detail.details?.additional_materials, !materials.isEmpty { Section("Материалы") { materialLinks(materials) } }
            } else if error == nil { ProgressView() }
        }.expressiveListStyle().navigationTitle(lesson.subject_name ?? "Урок").task { do { detail = try await diary.loadLesson(lesson) } catch { self.error = error.localizedDescription } }
    }
    private func materialLinks(_ materials: [LessonMaterial]) -> some View {
        ForEach(Array(materials.enumerated()), id: \.offset) { _, material in
            ForEach(Array((material.urls ?? []).enumerated()), id: \.offset) { _, item in
                if let raw = item.url, let url = URL(string: raw), ["https", "http"].contains(url.scheme?.lowercased() ?? "") { Link(material.title ?? item.type ?? "Открыть материал", destination: url) }
            }
        }
    }
}
struct HomeworkView: View {
    @EnvironmentObject var diary: Diary
    let homework: Homework
    @State private var showFilePicker = false
    @State private var uploading = false
    @State private var resultMessage: String?
    private var current: Homework { diary.homeworks.first { $0.homework_entry_student_id == homework.homework_entry_student_id } ?? homework }
    var body: some View {
        List {
            Section("Задание") { Text(current.description ?? "Описание отсутствует"); if let date = current.dueDay { LabeledContent("Срок", value: readableDate(date)) } }
            if let summary = current.materials_amount, summary.count > 0 {
                Section("Материалы учителя") {
                    HomeworkMaterialsView(homework: current, summary: summary)
                }
            }
            if let attachments = current.attachments, !attachments.isEmpty {
                Section("Вложения") {
                    ForEach(Array(attachments.enumerated()), id: \.offset) { _, attachment in
                        HStack {
                            if let raw = attachment.url ?? attachment.link, let url = URL(string: raw), ["https", "http"].contains(url.scheme?.lowercased() ?? "") { Link(attachment.name ?? attachment.file_name ?? "Открыть вложение", destination: url) }
                            else { Text(attachment.name ?? attachment.file_name ?? "Вложение") }
                        }.swipeActions { if attachment.file_id != nil || attachment.id != nil { Button("Удалить", role: .destructive) { Task { do { try await diary.deleteHomeworkAttachment(current, attachment: attachment); resultMessage = "Вложение удалено." } catch { resultMessage = error.localizedDescription } } } } }
                    }
                }
            }
            Section {
                if current.homework_entry_student_id != nil {
                    Button(current.is_done == true ? "Отметить невыполненным" : "Отметить выполненным") { Task { await diary.setHomeworkDone(current) } }
                    Button("Прикрепить файл") { showFilePicker = true }.disabled(uploading)
                }
                if uploading { ProgressView("Загрузка файла") }
                if let resultMessage { Text(resultMessage).font(.footnote) }
                if let error = diary.homeworkError { Text(error).foregroundStyle(.red).font(.footnote) }
            }
        }.expressiveListStyle().navigationTitle(current.subject_name ?? "Задание")
        .fileImporter(isPresented: $showFilePicker, allowedContentTypes: [.item]) { result in
            switch result {
            case .failure(let error): resultMessage = error.localizedDescription
            case .success(let url):
                uploading = true; resultMessage = nil
                Task { do { try await diary.uploadHomework(current, file: url); resultMessage = "Файл прикреплён." } catch { resultMessage = error.localizedDescription }; uploading = false }
            }
        }
    }
}
struct AttendanceView: View {
    @EnvironmentObject var diary: Diary
    var body: some View {
        List {
            if let message = diary.additionalError {
                Text(message).foregroundStyle(.red)
            } else if diary.attendance.isEmpty {
                if diary.busy {
                    HStack(spacing: 10) { ProgressView(); Text("Загружаем посещаемость…").foregroundStyle(.secondary) }
                } else {
                    ExpressiveEmptyState(icon: "checkmark.circle", title: "Нет записей", subtitle: "За выбранный период пропусков и опозданий не найдено.")
                        .listRowBackground(Color.clear)
                }
            }
            ForEach(diary.attendance) { day in VStack(alignment: .leading, spacing: 4) { Text(readableDate(day.date)).font(.headline); if let summary = day.summary { Text(summary) }; if let detail = day.description { Text(detail).foregroundStyle(.secondary) } } }
        }.expressiveListStyle().navigationTitle("Посещаемость").refreshable { await diary.refresh() }
    }
}
struct VisitsView: View {
    @EnvironmentObject var diary: Diary
    var body: some View {
        List {
            if let error = diary.servicesErrors["identity"] ?? diary.servicesErrors["visits"] {
                Text(error).foregroundStyle(.red)
            } else if diary.visits.isEmpty {
                if diary.serviceLoading {
                    HStack(spacing: 10) { ProgressView(); Text("Загружаем проходы…").foregroundStyle(.secondary) }
                } else {
                    ExpressiveEmptyState(icon: "door.left.hand.open", title: "Проходов пока нет", subtitle: "Здесь появится время входа и выхода через турникеты.")
                        .listRowBackground(Color.clear)
                }
            }
            ForEach(diary.visits) { day in Section(readableDate(day.date)) { ForEach(Array((day.visits ?? []).enumerated()), id: \.offset) { _, visit in VStack(alignment: .leading) { if let entry = visit.in { Text("Вход: \(entry)") }; if let exit = visit.out { Text("Выход: \(exit)") }; if let duration = visit.duration { Text("Время в школе: \(duration)").foregroundStyle(.secondary) } } } } }
        }.expressiveListStyle().navigationTitle("Проходы").task { await diary.refreshServices(section: "visits") }.refreshable { await diary.refreshServices(section: "visits") }
    }
}
// Полноценный экран питания живёт в Meals.swift (MealsScreen); старый
// список оставлен как обёртка, чтобы не ломать существующие переходы.
struct MealsView: View {
    var body: some View { MealsScreen() }
}
struct PortfolioView: View {
    @EnvironmentObject var diary: Diary
    var body: some View {
        List {
            if let error = diary.servicesErrors["identity"] { Text(error).foregroundStyle(.red) }
            Section("Достижения") {
                if let error = diary.servicesErrors["rewards"] { Text(error).foregroundStyle(.red) }
                ForEach(diary.rewards) { item in
                    NavigationLink { PortfolioDetailView(item: item, kind: .reward) } label: { portfolioRow(item) }
                }
            }
            Section("Мероприятия") {
                if let error = diary.servicesErrors["events"] { Text(error).foregroundStyle(.red) }
                ForEach(diary.events) { item in
                    NavigationLink { PortfolioDetailView(item: item, kind: .event) } label: { portfolioRow(item) }
                }
            }
        }.expressiveListStyle().navigationTitle("Портфолио").task { await diary.refreshServices(section: "portfolio") }.refreshable { await diary.refreshServices(section: "portfolio") }
    }
    private func portfolioRow(_ item: PortfolioItem) -> some View {
        VStack(alignment: .leading, spacing: 4) { Text(item.name ?? "Без названия").font(.headline); if let text = item.description { Text(text) }; let context = [item.category?.value, item.levelReward?.value ?? item.levelEvent?.value, item.rewardType?.value].compactMap { $0 }.filter { !$0.isEmpty }; if !context.isEmpty { Text(context.joined(separator: " · ")).font(.subheadline) }; if let date = item.date ?? item.startDate { Text(readableDate(date)).font(.caption).foregroundStyle(.secondary) } }
    }
}
struct GameProfileView: View {
    @EnvironmentObject var diary: Diary
    var body: some View {
        List {
            if let error = diary.servicesErrors["identity"] ?? diary.servicesErrors["game"] { Text(error).foregroundStyle(.red) }
            if diary.serviceLoading && diary.gameProfile == nil { ProgressView("Загрузка профиля") }
            if let profile = diary.gameProfile {
                if let balance = profile.balance { LabeledContent("Звёзды", value: String(balance)) }
                if diary.infiniteStarsEnabled { LabeledContent("Режим", value: "Бесконечные звёзды") }
                if let spent = profile.spentPoints { LabeledContent("Потрачено", value: String(spent)) }
                if let level = profile.level { LabeledContent("Уровень", value: String(level)) }
                if let points = profile.points { LabeledContent("Опыт", value: String(points)) }
                if let next = profile.nextLevelXp { LabeledContent("Следующий уровень", value: String(next)) }
                NavigationLink("Задания за звёзды") { GameWorksView() }
                NavigationLink("Сдать всё и бесконечные звёзды") { GamificationTuningView() }
            }
        }.expressiveListStyle().navigationTitle("Звёзды").task { await diary.refreshServices(section: "game") }.refreshable { await diary.refreshServices(section: "game") }
    }
}
struct SubjectDetail: View {
    @EnvironmentObject var diary: Diary
    let subject: SubjectAverage
    var period: StudyPeriodOption? = nil
    @State private var target = StudyPreferences.load().gpaTargetScore
    @State private var fetchedMarks: [Mark]?
    @State private var loadError: String?
    private var scoped: ScopedSubjectSummary {
        StudyPeriodResolver.scopeSubject(subject, period: period, allMarks: fetchedMarks ?? diary.marks, latestCompletedPeriodID: diary.latestCompletedPeriodID).applyingAverageMode(weighted: StudyPreferences.load().weightedGPA)
    }
    private var relevantMarks: [Mark] { fetchedMarks ?? scoped.marks }
    private var projection: String {
        let values = relevantMarks.compactMap { mark -> (Double, Double)? in
            let journal = JournalMark(mark)
            let today = SchoolWeek.key(Date())
            guard !journal.hasPointMarker || journal.isPointExpired(today: today) else { return nil }
            let value = Double(journal.effectiveValue(today: today))
            guard (2...5).contains(value) else { return nil }
            let weight = StudyPreferences.load().weightedGPA ? (mark.weight ?? 1) : 1
            return weight > 0 ? (value, weight) : nil
        }
        guard !values.isEmpty else { return "Для расчёта нужны числовые оценки." }
        if scoped.count > relevantMarks.count { return "Нельзя точно рассчитать: загружены не все оценки текущего периода." }
        let weightedSum = values.reduce(0) { $0 + $1.0 * $1.1 }
        let totalWeight = values.reduce(0) { $0 + $1.1 }
        guard weightedSum / totalWeight < target else { return "Целевой средний балл уже достигнут." }
        guard target < 5 else { return "Для среднего 5,00 все числовые оценки должны быть пятёрками." }
        let n = Int(ceil((target * totalWeight - weightedSum) / (5 - target) - 1e-9))
        return "Потребуется пятёрок с весом 1: \(n)."
    }
    var body: some View {
        List {
            Section(period?.title ?? "Успеваемость") {
                LabeledContent("Средний балл", value: scoped.averageText)
                if let final = scoped.finalMark { LabeledContent("Итоговая оценка", value: final) }
                LabeledContent("Оценок", value: String(relevantMarks.count))
            }
            Section("Оценки") {
                if let loadError { Text(loadError).foregroundStyle(.red) }
                else if fetchedMarks == nil { ProgressView() }
                else if relevantMarks.isEmpty { Text("Оценки не найдены за выбранный период.").foregroundStyle(.secondary) }
                ForEach(relevantMarks) { mark in
                    NavigationLink {
                        MarkDetailView(markID: mark.id, fallback: mark)
                    } label: {
                        HStack(spacing: 10) {
                            Text(mark.value ?? "-").bold().foregroundStyle(mark.value == "5" ? .green : (mark.value == "4" ? .blue : .primary))
                            if let form = mark.control_form_name, !form.isEmpty {
                                Text(form).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            if let weight = mark.weight {
                                Text("вес \(String(format: "%.1f", weight))").font(.caption2).foregroundStyle(.secondary)
                            }
                            Text(mark.date.map(readableDate) ?? "").foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Section("Калькулятор") {
                if fetchedMarks != nil {
                    NavigationLink("Смоделировать оценки") { GradeSimulationView(marks: relevantMarks, subject: subject) }
                }
                Stepper("Цель: \(target, specifier: "%.2f")", value: $target, in: 2.0...5.0, step: 0.1)
                Text(projection).font(.subheadline).foregroundStyle(.secondary)
            }
        }.expressiveListStyle().navigationTitle(subject.subject_name ?? "Предмет").task(id: "\(subject.id)/\(period?.id ?? "")") {
            fetchedMarks = nil
            loadError = nil
            do { fetchedMarks = try await diary.loadMarks(for: subject, period: period) }
            catch is CancellationError { return }
            catch { loadError = error.localizedDescription; fetchedMarks = scoped.marks }
        }
    }
}

