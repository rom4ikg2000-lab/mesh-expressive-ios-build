import SwiftUI
import UserNotifications
import BackgroundTasks
import OSLog

final class DiaryNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = DiaryNotificationDelegate()

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completion: @escaping (UNNotificationPresentationOptions) -> Void) {
        completion([.banner, .list, .sound])
    }
}

struct NotificationPreferences: Codable, Equatable {
    var enabled: Bool = false
    var marks: Bool = true
    var finalMarks: Bool = true
    var homeworks: Bool = true
    var birthdays: Bool = true
    var includeDetails: Bool = true
    var quietHoursEnabled: Bool = false
    var quietStartHour: Int = 22
    var quietEndHour: Int = 7

    private static let key = "mesh_notification_prefs"

    static func load() -> NotificationPreferences {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode(NotificationPreferences.self, from: data) else {
            return NotificationPreferences()
        }
        return decoded
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
}

struct ServerNotificationItem: Decodable, Identifiable {
    let id: String?
    let title: String?
    let text: String?
    let message: String?
    let datetime: String?
    let event_type: String?
    private enum Keys: String, CodingKey {
        case id, event_id, title, text, message, datetime, event_type, subject_name, new_mark_value, old_mark_value, new_mark_comment
    }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: Keys.self)
        func value(_ key: Keys) -> String? {
            if let string = try? fields.decode(String.self, forKey: key) { return string }
            return (try? fields.decode(Int64.self, forKey: key)).map(String.init)
        }
        id = value(.id) ?? value(.event_id)
        event_type = value(.event_type)
        datetime = value(.datetime)
        title = value(.title) ?? value(.subject_name)
        message = value(.message)
        let mark = value(.new_mark_value) ?? ""
        switch event_type {
        case "create_mark": text = "Новая оценка: \(mark)"
        case "update_mark": text = "Исправлена оценка: \([value(.old_mark_value), mark].compactMap { $0 }.joined(separator: " → "))"
        case "create_mark_comment", "update_mark_comment": text = value(.new_mark_comment) ?? "Комментарий учителя"
        default: text = value(.text)
        }
    }

    var effectiveID: String {
        if let id { return String(id) }
        return [event_type, datetime, title, text ?? message].compactMap { $0 }.joined(separator: "|")
    }

    var effectiveTitle: String {
        let t = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return t.isEmpty ? "МЭШ" : t
    }

    var effectiveBody: String {
        let b = (text ?? message)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return b
    }
}

struct NotificationFeed: Decodable {
    let items: [ServerNotificationItem]
    private enum Keys: String, CodingKey { case items, payload }
    init(from decoder: Decoder) throws {
        if let container = try? decoder.container(keyedBy: Keys.self) {
            items = try container.decode([ServerNotificationItem].self, forKey: container.contains(.payload) ? .payload : .items)
        } else {
            items = try decoder.singleValueContainer().decode([ServerNotificationItem].self)
        }
    }
}

enum NotificationCenterHelper {
    static let refreshTaskID = "ru.mesh.expressive.ios.refresh"
    private static let seenIDsKey = "mesh_seen_notification_ids"
    private static let markSnapshotKey = "mesh_last_marks_snapshot"

    static func isQuietHour(date: Date = Date(), prefs: NotificationPreferences, calendar: Calendar = .current) -> Bool {
        guard prefs.quietHoursEnabled else { return false }
        let hour = calendar.component(.hour, from: date)
        if prefs.quietStartHour == prefs.quietEndHour { return false }
        if prefs.quietStartHour < prefs.quietEndHour {
            return hour >= prefs.quietStartHour && hour < prefs.quietEndHour
        }
        return hour >= prefs.quietStartHour || hour < prefs.quietEndHour
    }

    static func filterUnseen(_ items: [ServerNotificationItem], seenIDs: Set<String>) -> [ServerNotificationItem] {
        items.filter { !seenIDs.contains($0.effectiveID) && (!$0.effectiveBody.isEmpty || $0.title != nil) }
    }

    static func detectMarkChanges(oldSnapshot: [String: String], newSubjects: [SubjectAverage]) -> [(subject: String, change: String)] {
        var changes: [(String, String)] = []
        for subj in newSubjects {
            let name = subj.subject_name ?? "Предмет"
            let final = subj.fixed_value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !final.isEmpty {
                let key = "\(subj.id)-final"
                if oldSnapshot[key] != nil && oldSnapshot[key] != final {
                    changes.append((name, "Итоговая оценка: \(final)"))
                }
            }
            let count = String(subj.count ?? (subj.marks?.count ?? 0))
            let avg = subj.average ?? ""
            let stateKey = "\(subj.id)-state"
            let current = "\(count)|\(avg)"
            if let prev = oldSnapshot[stateKey], prev != current {
                changes.append((name, avg.isEmpty ? "Обновились оценки" : "Новый средний балл: \(avg)"))
            }
        }
        return changes
    }

    static func buildSnapshot(from subjects: [SubjectAverage]) -> [String: String] {
        var map: [String: String] = [:]
        for subj in subjects {
            let final = subj.fixed_value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !final.isEmpty { map["\(subj.id)-final"] = final }
            let count = String(subj.count ?? (subj.marks?.count ?? 0))
            let avg = subj.average ?? ""
            map["\(subj.id)-state"] = "\(count)|\(avg)"
        }
        return map
    }

    static func loadSeenIDs() -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: seenIDsKey) ?? [])
    }

    static func saveSeenIDs(_ ids: Set<String>) {
        let trimmed = Array(ids.suffix(200))
        UserDefaults.standard.set(trimmed, forKey: seenIDsKey)
    }

    static func loadSnapshot() -> [String: String] {
        (UserDefaults.standard.dictionary(forKey: markSnapshotKey) as? [String: String]) ?? [:]
    }

    static func saveSnapshot(_ snapshot: [String: String]) {
        UserDefaults.standard.set(snapshot, forKey: markSnapshotKey)
    }

    private static let lastBirthdayKey = "mesh_last_birthday_notify_date"
    static func lastBirthdayNotificationDate() -> String? { UserDefaults.standard.string(forKey: lastBirthdayKey) }
    static func saveLastBirthdayNotificationDate(_ date: String) { UserDefaults.standard.set(date, forKey: lastBirthdayKey) }

    static func birthdayNames(from persons: [PersonSearchItemDTO], selfGamificationID: String?) -> [String] {
        var seen = Set<String>()
        return persons.compactMap { person in
            guard person.isBirthdayToday == true else { return nil }
            if let selfID = selfGamificationID, !selfID.isEmpty, person.gamificationId == selfID { return nil }
            let name = person.fullName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, seen.insert(name).inserted else { return nil }
            return name
        }
    }

    static func requestPermission() async -> Bool {
        do {
            return try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            return false
        }
    }

    static func currentAuthorizationStatus() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    static func scheduleBackgroundRefresh(enabled: Bool) {
        if enabled {
            let request = BGAppRefreshTaskRequest(identifier: refreshTaskID)
            request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
            do {
                try BGTaskScheduler.shared.submit(request)
            } catch {
                Logger(subsystem: "ru.mesh.expressive.ios", category: "notifications")
                    .error("Background refresh scheduling failed: \((error as NSError).code)")
            }
        } else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: refreshTaskID)
        }
    }

    @discardableResult
    static func deliverLocalNotification(id: String, title: String, body: String) async -> Bool {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: id, content: content, trigger: nil)
        do {
            try await UNUserNotificationCenter.current().add(request)
            return true
        } catch {
            Logger(subsystem: "ru.mesh.expressive.ios", category: "notifications")
                .error("Local notification failed: \((error as NSError).code)")
            return false
        }
    }
}

extension Diary {
    func pollNotificationsAndChanges(manual: Bool = false) async -> Int {
        let prefs = NotificationPreferences.load()
        guard prefs.enabled, let student, !notificationPollActive else { return 0 }
        // Возврат из фона не должен дёргать API каждый раз: минимум 15 минут.
        let lastPollKey = "mesh.lastNotificationPoll"
        let now = Date().timeIntervalSince1970
        guard !NotificationCenterHelper.isQuietHour(prefs: prefs) else { return 0 }
        if !manual && now - UserDefaults.standard.double(forKey: lastPollKey) < 15 * 60 { return 0 }
        notificationPollActive = true
        defer { notificationPollActive = false }
        let session = currentSessionGeneration
        func current() -> Bool { !Task.isCancelled && self.student?.id == student.id && currentSessionGeneration == session }
        let scope = "mesh.notify.\(region.id).\(student.id)"
        let defaults = UserDefaults.standard
        var delivered = 0

        if let feed: NotificationFeed = try? await get("notifications/search", query: ["student_id": String(student.id)]), current() {
            defaults.set(now, forKey: lastPollKey)
            let previous = defaults.stringArray(forKey: scope + ".feed")
            let fresh = NotificationCenterHelper.filterUnseen(feed.items, seenIDs: Set(previous ?? []))
            var seen = Set(previous ?? [])
            if previous == nil { seen.formUnion(feed.items.map(\.effectiveID)) }
            for item in fresh where previous != nil {
                guard current() else { return delivered }
                if item.event_type?.contains("mark") == true && !prefs.marks ||
                    item.event_type?.contains("homework") == true && !prefs.homeworks {
                    seen.insert(item.effectiveID)
                    continue
                }
                if delivered >= 5 { break }
                if await NotificationCenterHelper.deliverLocalNotification(
                    id: "\(scope).\(item.effectiveID)",
                    title: prefs.includeDetails ? item.effectiveTitle : "МЭШ",
                    body: prefs.includeDetails ? item.effectiveBody : "Откройте дневник для просмотра."
                ) {
                    seen.insert(item.effectiveID)
                    delivered += 1
                }
            }
            guard current() else { return delivered }
            let currentIDs = feed.items.map(\.effectiveID).filter { seen.contains($0) }
            let recent = Array(NSOrderedSet(array: currentIDs + (previous ?? [])).array.compactMap { $0 as? String }.prefix(500))
            defaults.set(recent, forKey: scope + ".feed")
        }

        if prefs.birthdays, let uid = (student.class_uid?.isEmpty == false ? student.class_uid : student.class_unit_id.map(String.init)), !uid.isEmpty,
           let classmates = try? await fetchClassmates(classUid: uid), current() {
            let key = scope + ".birthdays"
            let today = SchoolWeek.key(Date())
            var seen = Set((defaults.stringArray(forKey: key) ?? []).filter { $0.hasPrefix(today + "/") })
            for person in classmates where person.isBirthdayToday == true {
                guard current() else { return delivered }
                let id = today + "/" + (person.id.map(String.init) ?? person.gamificationId ?? person.fullName)
                guard seen.insert(id).inserted else { continue }
                await NotificationCenterHelper.deliverLocalNotification(id: scope + id, title: "День рождения", body: prefs.includeDetails ? person.fullName : "Сегодня день рождения у одноклассника")
                delivered += 1
            }
            defaults.set(Array(seen), forKey: key)
        }
        guard current(), prefs.marks || prefs.finalMarks,
              let response: Payload<SubjectAverage> = try? await get("subject_marks/short", query: ["student_id": String(student.id)]),
              let grades = response.payload, current() else { return delivered }
        let oldSnap = defaults.dictionary(forKey: scope + ".grades") as? [String:String] ?? [:]
        if !oldSnap.isEmpty && (prefs.marks || prefs.finalMarks) {
            let changes = NotificationCenterHelper.detectMarkChanges(oldSnapshot: oldSnap, newSubjects: grades).filter {
                $0.change.hasPrefix("Итоговая") ? prefs.finalMarks : prefs.marks
            }
            for (idx, ch) in changes.prefix(5).enumerated() {
                await NotificationCenterHelper.deliverLocalNotification(
                    id: "mark-\(student.id)-\(idx)-\(ch.subject)",
                    title: prefs.includeDetails ? ch.subject : "МЭШ",
                    body: prefs.includeDetails ? ch.change : "Обновление успеваемости"
                )
                delivered += 1
            }
        }
        defaults.set(NotificationCenterHelper.buildSnapshot(from: grades), forKey: scope + ".grades")
        // Разбор оценок по правилам Android-версии (точки, «2. → 5*», дельта
        // среднего, итоговые, истекающие точки) — отдельным движком.
        delivered += await pollMarksNotifications()
        return delivered
    }
}

struct SettingsView: View {
    @EnvironmentObject var diary: Diary
    @AppStorage("appearance") private var appearance = 0
    @AppStorage("expressive_accent") private var accentRaw = ExpressiveAccent.indigo.rawValue
    @AppStorage("amoled_dark") private var amoledDark = false
    @State private var prefs = NotificationPreferences.load()
    @State private var authStatus: UNAuthorizationStatus = .notDetermined
    @State private var statusMessage: String?
    @State private var checking = false

    var body: some View {
        Form {
            Section("Регион и профиль") {
                LabeledContent("Регион", value: diary.region.name)
                LabeledContent("Режим", value: diary.region.isCollege ? "Колледж (СПО)" : "Школа")
                if diary.region.isCollege {
                    Picker("Роль СПО", selection: Binding(
                        get: { RegionRegistry.collegeRoleId },
                        set: { RegionRegistry.collegeRoleId = $0 }
                    )) {
                        Text("Студент (32)").tag("32")
                        Text("Роль 2").tag("2")
                        Text("Роль 1").tag("1")
                    }
                }
            }

            Section("Оформление") {
                Picker("Тема", selection: $appearance) {
                    Text("Как в системе").tag(0)
                    Text("Светлое").tag(1)
                    Text("Тёмное").tag(2)
                }
                Picker("Акцент Expressive", selection: $accentRaw) {
                    ForEach(ExpressiveAccent.allCases) { accent in
                        Text(accent.title).tag(accent.rawValue)
                    }
                }
                Toggle("AMOLED-чёрный в тёмной теме", isOn: $amoledDark)
            }

            Section("Уведомления") {
                Toggle("Уведомления о событиях", isOn: $prefs.enabled)
                    .onChange(of: prefs.enabled) { enabled in
                        Task {
                            if enabled {
                                let granted = await NotificationCenterHelper.requestPermission()
                                authStatus = await NotificationCenterHelper.currentAuthorizationStatus()
                                if !granted {
                                    prefs.enabled = false
                                    statusMessage = "Разрешение на уведомления отключено в настройках iOS."
                                } else {
                                    statusMessage = "Уведомления включены (проверка при открытии и в фоне по расписанию iOS)."
                                }
                            } else {
                                statusMessage = nil
                            }
                            prefs.save()
                            NotificationCenterHelper.scheduleBackgroundRefresh(enabled: prefs.enabled)
                        }
                    }

                if prefs.enabled {
                    NavigationLink {
                        MarksNotifySettingsView()
                    } label: {
                        Text("Точки, исправления, средний балл")
                    }
                    Toggle("Новые оценки", isOn: $prefs.marks)
                    Toggle("Итоговые оценки", isOn: $prefs.finalMarks)
                    Toggle("Дни рождения одноклассников", isOn: $prefs.birthdays)
                    Toggle("Подробности в тексте", isOn: $prefs.includeDetails)
                    Toggle("Тихие часы", isOn: $prefs.quietHoursEnabled)
                    if prefs.quietHoursEnabled {
                        Stepper("Начало: \(prefs.quietStartHour):00", value: $prefs.quietStartHour, in: 0...23)
                        Stepper("Конец: \(prefs.quietEndHour):00", value: $prefs.quietEndHour, in: 0...23)
                    }
                    Button("Проверить сейчас") {
                        checking = true
                        Task {
                            let count = await diary.pollNotificationsAndChanges(manual: true)
                            statusMessage = count > 0 ? "Найдено новых уведомлений: \(count)." : "Новых событий пока нет."
                            checking = false
                        }
                    }.disabled(checking)

                    Button("Тестовое уведомление") {
                        Task {
                            let granted = await NotificationCenterHelper.requestPermission()
                            if granted {
                                let sent = await NotificationCenterHelper.deliverLocalNotification(
                                    id: "test-\(UUID().uuidString)",
                                    title: "МЭШ Expressive",
                                    body: "Проверка локальных уведомлений прошла успешно."
                                )
                                statusMessage = sent ? "Тестовое уведомление отправлено." : "iOS не приняла тестовое уведомление."
                            } else {
                                statusMessage = "Нет разрешения на отправку уведомлений."
                            }
                        }
                    }
                }

                if authStatus == .denied {
                    Text("Уведомления запрещены в настройках системы.").font(.caption).foregroundStyle(.red)
                }
                if let statusMessage {
                    Text(statusMessage).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .expressiveListStyle()
        .navigationTitle("Настройки")
        .task { authStatus = await NotificationCenterHelper.currentAuthorizationStatus() }
        .onChange(of: prefs) { newValue in
            newValue.save()
            NotificationCenterHelper.scheduleBackgroundRefresh(enabled: newValue.enabled)
        }
    }
}
