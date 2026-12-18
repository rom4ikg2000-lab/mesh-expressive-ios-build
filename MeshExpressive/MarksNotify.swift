import SwiftUI
import UserNotifications

// Хвосты уведомлений об оценках: точки, «2. → 5*», дельта среднего балла,
// напоминание об истекающих точках за 2 дня, итоговые оценки.
// Android-эталон: util/MarksNotificationManager.kt (processDiffAndNotify,
// pollNotificationsSearch, sendTestNotification) и SessionManager
// (marksNotify*), поэтому правила собраны в чистый движок MarksNotifyRules —
// его же проверяют юнит-тесты.

// MARK: - Настройки

struct MarksNotifySettings: Codable, Equatable {
    var enabled = false
    var newMarks = true
    var changed = true
    var points = true
    var pointExpiring = true
    var finalMarks = true
    var birthdays = true
    /// Какие оценки вообще озвучиваем (2…5).
    var allowedValues: Set<Int> = [2, 3, 4, 5]
    var showDetails = true
    var showGpaDelta = true
    var quietHours = true
    var weightedGpa = false

    private static let key = "mesh_marks_notify_settings_v1"

    static func load() -> MarksNotifySettings {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode(MarksNotifySettings.self, from: data) else {
            return MarksNotifySettings()
        }
        return decoded
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }

    /// Тихие часы Android-версии: 22:00–08:00. В iOS они настраиваются в
    /// NotificationPreferences, поэтому здесь только дефолт для тестов.
    static func isQuietHour(_ date: Date, calendar: Calendar = .current) -> Bool {
        let hour = calendar.component(.hour, from: date)
        return hour >= 22 || hour < 8
    }
}

// MARK: - Событие

struct MarksNotifyEvent: Identifiable, Equatable {
    /// Как в Android: оценки и исправления — «Оценки», точки/итоги — «Точки и итоги».
    enum Channel: String {
        case updates
        case alerts
    }

    let id: String
    let channel: Channel
    let title: String
    let body: String
}

// MARK: - Правила

enum MarksNotifyRules {
    static func dayString(_ date: Date) -> String { DateKeys.day(date) }

    static func numericValue(_ raw: String?) -> Int? {
        let cleaned = (raw ?? "")
            .replacingOccurrences(of: ",", with: ".")
            .replacingOccurrences(of: ".", with: "")
            .replacingOccurrences(of: "*", with: "")
            .trimmingCharacters(in: .whitespaces)
        guard let value = Int(cleaned), (2...5).contains(value) else { return nil }
        return value
    }

    static func isPoint(_ mark: Mark) -> Bool {
        JournalMark(mark).hasPointMarker
    }

    /// Ключ оценки: по id, а если id нет — по дате/форме/предмету.
    static func key(_ subject: String, _ mark: Mark) -> String {
        "id:\(mark.id)|\(subject)|\(mark.date ?? "")|\(mark.control_form_name ?? "")"
    }

    static func detailLine(_ mark: Mark, settings: MarksNotifySettings) -> String {
        guard settings.showDetails else { return "" }
        var parts: [String] = []
        if let form = mark.control_form_name?.trimmingCharacters(in: .whitespaces), !form.isEmpty {
            parts.append(form)
        }
        if let weight = mark.weight, weight > 1 {
            parts.append("вес ×\(formatted(weight))")
        }
        return parts.isEmpty ? "" : "\n" + parts.joined(separator: " • ")
    }

    private static func formatted(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(format: "%.1f", value)
    }

    /// Средний балл как в Android getEffectiveAverage: точки не учитываются,
    /// пока не истекли; при взвешенном режиме — по весам.
    static func effectiveAverage(_ subject: SubjectAverage, weighted: Bool, today: String = dayString(Date())) -> Double {
        let marks = subject.marks ?? []
        let valid = marks.filter { mark in
            guard !isPoint(mark) || MarksGrouping.isExpired(mark, today: today) else { return false }
            return numericValue(mark.value) != nil
        }
        guard !valid.isEmpty else { return Double(subject.average ?? "") ?? 0 }
        let values = valid.compactMap { numericValue($0.value) }.map(Double.init)
        guard !values.isEmpty else { return Double(subject.average ?? "") ?? 0 }
        if weighted {
            let weights = valid.map { max($0.weight ?? 1, 0) }
            let total = weights.reduce(0, +)
            guard total > 0 else { return values.reduce(0, +) / Double(values.count) }
            return zip(values, weights).map(*).reduce(0, +) / total
        }
        return values.reduce(0, +) / Double(values.count)
    }

    static func gpaDelta(old: Double, new: Double, settings: MarksNotifySettings) -> String {
        guard settings.showGpaDelta, new > 0 else { return "" }
        guard old > 0, abs(new - old) >= 0.005 else { return " • Ср. балл: \(String(format: "%.2f", new))" }
        let arrow = new > old ? "↑" : "↓"
        return " • Ср. балл: \(String(format: "%.2f", old)) → \(String(format: "%.2f", new)) \(arrow)"
    }

    /// Полный проход по старым и новым срезам успеваемости.
    static func diff(
        old: [SubjectAverage],
        new: [SubjectAverage],
        settings: MarksNotifySettings,
        today: String = dayString(Date())
    ) -> [MarksNotifyEvent] {
        guard settings.enabled, !old.isEmpty, !new.isEmpty else { return [] }
        let oldBySubject = Dictionary(old.map { ($0.subject_name ?? "", $0) }, uniquingKeysWith: { first, _ in first })
        var events: [MarksNotifyEvent] = []

        for subject in new {
            let name = subject.subject_name ?? "Предмет"
            let previous = oldBySubject[name]
            let oldMarks = Dictionary((previous?.marks ?? []).map { (key(name, $0), $0) }, uniquingKeysWith: { first, _ in first })
            let delta = gpaDelta(
                old: previous.map { effectiveAverage($0, weighted: settings.weightedGpa, today: today) } ?? 0,
                new: effectiveAverage(subject, weighted: settings.weightedGpa, today: today),
                settings: settings
            )

            for mark in subject.marks ?? [] {
                let raw = (mark.value ?? "").trimmingCharacters(in: .whitespaces)
                let display = raw.isEmpty ? "?" : raw
                let point = isPoint(mark)
                let value = numericValue(raw)
                let allowed = value == nil || settings.allowedValues.contains(value!)
                let details = detailLine(mark, settings: settings)
                let existing = oldMarks[key(name, mark)]

                if existing == nil {
                    if point {
                        guard settings.points, allowed else { continue }
                        let deadline = JournalMark(mark).pointDeadline().map { " (до \(readableDate($0)))" } ?? ""
                        events.append(.init(
                            id: "point-\(name)-\(mark.id)",
                            channel: .alerts,
                            title: "\(name): точка \(display)\(deadline)",
                            body: "Выставлена точка" + delta + details
                        ))
                    } else {
                        guard settings.newMarks, allowed else { continue }
                        events.append(.init(
                            id: "new-\(name)-\(mark.id)",
                            channel: .updates,
                            title: "\(name): оценка \(display)",
                            body: "Новая оценка" + delta + details
                        ))
                    }
                } else {
                    let oldRaw = (existing?.value ?? "").trimmingCharacters(in: .whitespaces)
                    let changed = oldRaw != raw || isPoint(existing!) != point
                    guard changed, settings.changed, allowed else { continue }
                    events.append(.init(
                        id: "changed-\(name)-\(mark.id)",
                        channel: .updates,
                        title: "\(name): исправлено \(oldRaw.isEmpty ? "?" : oldRaw) → \(display)",
                        body: "Оценка изменена" + delta + details
                    ))
                }
            }

            let final = subject.fixed_value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let oldFinal = previous?.fixed_value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if settings.finalMarks, !final.isEmpty, final != oldFinal {
                events.append(.init(
                    id: "final-\(name)-\(final)",
                    channel: .alerts,
                    title: "\(name): итог \(final)",
                    body: "Выставлена итоговая оценка за период" + delta
                ))
            }
        }
        return events
    }

    /// Точки, которые истекают в ближайшие `days` дней (по умолчанию 2).
    static func expiringPoints(
        _ subjects: [SubjectAverage],
        today: String = dayString(Date()),
        days: Int = 2
    ) -> [(subject: String, mark: Mark)] {
        let calendar = MarkSimulationCalendar.gregorian
        guard let todayDate = MarkSimulationCalendar.date(fromDay: today, calendar: calendar),
              let limitDate = calendar.date(byAdding: .day, value: days, to: todayDate) else { return [] }
        let limit = MarkSimulationCalendar.day(from: limitDate, calendar: calendar)
        var seen = Set<String>()
        var result: [(String, Mark)] = []
        for subject in subjects {
            for mark in subject.marks ?? [] {
                guard isPoint(mark), !MarksGrouping.isExpired(mark, today: today) else { continue }
                guard let date = JournalMark(mark).pointDeadline(calendar: calendar), date >= today, date <= limit else { continue }
                guard seen.insert("\(subject.subject_name ?? "")-\(mark.id)").inserted else { continue }
                result.append((subject.subject_name ?? "Предмет", mark))
            }
        }
        return result.sorted { (JournalMark($0.1).pointDeadline(calendar: calendar) ?? "") < (JournalMark($1.1).pointDeadline(calendar: calendar) ?? "") }
    }

    static func expiringEvent(_ points: [(subject: String, mark: Mark)]) -> MarksNotifyEvent? {
        guard !points.isEmpty else { return nil }
        var names: [String] = []
        for point in points where !names.contains(point.subject) { names.append(point.subject) }
        let list = names.prefix(3).joined(separator: ", ")
        return MarksNotifyEvent(
            id: "expiring-\(points.count)",
            channel: .alerts,
            title: "Скоро истекают точки (\(points.count))",
            body: "Предметы: \(list). Успейте сдать до дедлайна."
        )
    }

    /// Текст тестового уведомления — ровно как в Android sendTestNotification.
    static func testEvent(settings: MarksNotifySettings) -> MarksNotifyEvent {
        let details = settings.showDetails ? "\nКонтрольная работа • вес ×1.5" : ""
        let delta = settings.showGpaDelta ? " • Ср. балл: 4.33 → 4.50 ↑" : ""
        return MarksNotifyEvent(
            id: "test-\(UUID().uuidString)",
            channel: .updates,
            title: "Алгебра: исправлено 2. → 5*",
            body: "Оценка изменена" + delta + details
        )
    }
}

// MARK: - Доставка

extension Diary {
    /// Дополняет общий опрос уведомлений разбором оценок: точки, исправления,
    /// итоговые и напоминание об истекающих точках. Возвращает число
    /// отправленных уведомлений.
    @discardableResult
    func pollMarksNotifications(settings: MarksNotifySettings = .load()) async -> Int {
        guard settings.enabled, let student else { return 0 }
        let session = currentSessionGeneration
        func current() -> Bool { !Task.isCancelled && self.student?.id == student.id && currentSessionGeneration == session }

        guard let response: Payload<SubjectAverage> = try? await get("subject_marks/short", query: ["student_id": String(student.id)]),
              let subjects = response.payload, current() else { return 0 }

        let defaults = UserDefaults.standard
        let scope = "mesh.marksNotify.\(region.id).\(student.id)"
        let today = MarksNotifyRules.dayString(Date())
        var delivered = 0

        // 1. Дифф оценок.
        let stored = defaults.data(forKey: scope + ".subjects")
        let old = stored.flatMap { try? JSONDecoder().decode([SubjectAverage].self, from: $0) } ?? []
        if !old.isEmpty {
            let events = MarksNotifyRules.diff(old: old, new: subjects, settings: settings, today: today)
            for event in events.prefix(8) {
                guard current() else { return delivered }
                await deliverMarksEvent(event, settings: settings)
                delivered += 1
            }
        }

        guard current() else { return delivered }

        // 2. Напоминание об истекающих точках — не чаще раза в день.
        if settings.pointExpiring, defaults.string(forKey: scope + ".expiring") != today {
            if let event = MarksNotifyRules.expiringEvent(MarksNotifyRules.expiringPoints(subjects, today: today)) {
                await deliverMarksEvent(event, settings: settings)
                delivered += 1
                guard current() else { return delivered }
                defaults.set(today, forKey: scope + ".expiring")
            }
        }

        if let data = try? JSONEncoder().encode(subjects) {
            defaults.set(data, forKey: scope + ".subjects")
        }
        return delivered
    }

    func deliverMarksEvent(_ event: MarksNotifyEvent, settings: MarksNotifySettings) async {
        guard !NotificationCenterHelper.isQuietHour(date: Date(), prefs: NotificationPreferences.load()) else { return }
        let content = UNMutableNotificationContent()
        content.title = settings.showDetails ? event.title : "МЭШ"
        content.body = settings.showDetails ? event.body : "Откройте дневник для просмотра."
        content.sound = event.channel == .updates ? .default : nil
        content.userInfo = ["open_tab": "MARKS"]
        let request = UNNotificationRequest(identifier: event.id, content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }
}

// MARK: - Экран настроек

struct MarksNotifySettingsView: View {
    @EnvironmentObject var diary: Diary
    @State private var settings = MarksNotifySettings.load()
    @State private var status: String?

    private let values = [2, 3, 4, 5]

    var body: some View {
        Form {
            Section {
                Toggle("Уведомлять об оценках", isOn: $settings.enabled)
            } footer: {
                Text("Проверка идёт при открытии дневника и в фоне по расписанию iOS. Точки, исправления и итоговые приходят с деталями.")
            }

            if settings.enabled {
                Section("Что присылать") {
                    Toggle("Новые оценки", isOn: $settings.newMarks)
                    Toggle("Исправления и комментарии", isOn: $settings.changed)
                    Toggle("Точки", isOn: $settings.points)
                    Toggle("Итоговые оценки", isOn: $settings.finalMarks)
                    Toggle("Напоминать об истекающих точках", isOn: $settings.pointExpiring)
                }

                Section("Какие оценки") {
                    ForEach(values, id: \.self) { value in
                        Toggle("\(value)", isOn: Binding(
                            get: { settings.allowedValues.contains(value) },
                            set: { on in
                                if on { settings.allowedValues.insert(value) } else { settings.allowedValues.remove(value) }
                            }
                        ))
                    }
                }

                Section("Текст") {
                    Toggle("Подробности (форма, вес)", isOn: $settings.showDetails)
                    Toggle("Дельта среднего балла", isOn: $settings.showGpaDelta)
                    Toggle("Средний балл по весам", isOn: $settings.weightedGpa)
                }

                Section {
                    Button("Тестовое уведомление") {
                        Task {
                            let granted = await NotificationCenterHelper.requestPermission()
                            guard granted else {
                                status = "Нет разрешения на отправку уведомлений."
                                return
                            }
                            await diary.deliverMarksEvent(MarksNotifyRules.testEvent(settings: settings), settings: settings)
                            status = "Тестовое уведомление отправлено."
                        }
                    }
                    Button("Проверить сейчас") {
                        Task {
                            let count = await diary.pollMarksNotifications(settings: settings)
                            status = count > 0 ? "Найдено событий: \(count)." : "Новых событий пока нет."
                        }
                    }
                }
            }

            if let status {
                Section { Text(status).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .expressiveListStyle()
        .navigationTitle("Уведомления об оценках")
        .onChange(of: settings) { newValue in newValue.save() }
    }
}
