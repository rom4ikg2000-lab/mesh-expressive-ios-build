import SwiftUI
import UserNotifications
import BackgroundTasks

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
    let id: Int64?
    let title: String?
    let text: String?
    let message: String?
    let datetime: String?
    let event_type: String?

    var effectiveID: String {
        if let id { return String(id) }
        return "\(datetime ?? "")-\(title ?? text ?? message ?? "")"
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
            try? BGTaskScheduler.shared.submit(request)
        } else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: refreshTaskID)
        }
    }

    static func deliverLocalNotification(id: String, title: String, body: String) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: id, content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }
}

extension Diary {
    func pollNotificationsAndChanges() async -> Int {
        let prefs = NotificationPreferences.load()
        guard prefs.enabled, let student else { return 0 }
        guard !NotificationCenterHelper.isQuietHour(prefs: prefs) else { return 0 }
        var delivered = 0

        if let items: [ServerNotificationItem] = try? await get("notifications/search", query: ["student_id": String(student.id)]) {
            var seen = NotificationCenterHelper.loadSeenIDs()
            let fresh = NotificationCenterHelper.filterUnseen(items, seenIDs: seen)
            for item in fresh.prefix(5) {
                await NotificationCenterHelper.deliverLocalNotification(
                    id: "mesh-\(item.effectiveID)",
                    title: item.effectiveTitle,
                    body: prefs.includeDetails ? item.effectiveBody : "Откройте дневник для просмотра."
                )
                seen.insert(item.effectiveID)
                delivered += 1
            }
            NotificationCenterHelper.saveSeenIDs(seen)
        }

        let oldSnap = NotificationCenterHelper.loadSnapshot()
        if !oldSnap.isEmpty && (prefs.marks || prefs.finalMarks) {
            let changes = NotificationCenterHelper.detectMarkChanges(oldSnapshot: oldSnap, newSubjects: subjects)
            for (idx, ch) in changes.prefix(5).enumerated() {
                await NotificationCenterHelper.deliverLocalNotification(
                    id: "mark-\(student.id)-\(idx)-\(ch.subject)",
                    title: ch.subject,
                    body: prefs.includeDetails ? ch.change : "Обновление успеваемости"
                )
                delivered += 1
            }
        }
        NotificationCenterHelper.saveSnapshot(NotificationCenterHelper.buildSnapshot(from: subjects))
        return delivered
    }
}

struct SettingsView: View {
    @EnvironmentObject var diary: Diary
    @AppStorage("appearance") private var appearance = 0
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
                    Toggle("Новые оценки", isOn: $prefs.marks)
                    Toggle("Итоговые оценки", isOn: $prefs.finalMarks)
                    Toggle("Подробности в тексте", isOn: $prefs.includeDetails)
                    Toggle("Тихие часы", isOn: $prefs.quietHoursEnabled)
                    if prefs.quietHoursEnabled {
                        Stepper("Начало: \(prefs.quietStartHour):00", value: $prefs.quietStartHour, in: 0...23)
                        Stepper("Конец: \(prefs.quietEndHour):00", value: $prefs.quietEndHour, in: 0...23)
                    }
                    Button("Проверить сейчас") {
                        checking = true
                        Task {
                            let count = await diary.pollNotificationsAndChanges()
                            statusMessage = count > 0 ? "Найдено новых уведомлений: \(count)." : "Новых событий пока нет."
                            checking = false
                        }
                    }.disabled(checking)

                    Button("Тестовое уведомление") {
                        Task {
                            let granted = await NotificationCenterHelper.requestPermission()
                            if granted {
                                await NotificationCenterHelper.deliverLocalNotification(
                                    id: "test-\(UUID().uuidString)",
                                    title: "МЭШ Expressive",
                                    body: "Проверка локальных уведомлений прошла успешно."
                                )
                                statusMessage = "Тестовое уведомление отправлено."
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
        .navigationTitle("Настройки")
        .task { authStatus = await NotificationCenterHelper.currentAuthorizationStatus() }
        .onChange(of: prefs) { newValue in
            newValue.save()
            NotificationCenterHelper.scheduleBackgroundRefresh(enabled: newValue.enabled)
        }
    }
}
