import SwiftUI

// Порт настроек учёбы из SettingsScreen.kt (вкладки «Учёба» и «Главный экран»):
// компактное расписание, скрытие пустых дней / кружков / сделанного ДЗ,
// режим оценочных периодов, целевой средний балл и стартовый экран.

enum StudyPeriodMode: String, CaseIterable, Identifiable, Codable {
    case auto = "AUTO"
    case semesters = "SEMESTERS"
    case quarters = "QUARTERS"
    case trimesters = "TRIMESTERS"
    case modules = "MODULES"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "Авто"
        case .semesters: return "Полугодия"
        case .quarters: return "Четверти"
        case .trimesters: return "Триместры"
        case .modules: return "Модули"
        }
    }

    /// Ключевое слово в названии периода — как в DateUtils.resolveStudyPeriods.
    var keyword: String? {
        switch self {
        case .auto: return nil
        case .semesters: return "полугод"
        case .quarters: return "четверт"
        case .trimesters: return "триместр"
        case .modules: return "модул"
        }
    }
}

enum StartTab: String, CaseIterable, Identifiable, Codable {
    case dashboard = "DASHBOARD"
    case schedule = "SCHEDULE"
    case homework = "HOMEWORK"
    case marks = "MARKS"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard: return "Главная"
        case .schedule: return "Расписание"
        case .homework: return "Задания"
        case .marks: return "Оценки"
        }
    }

    /// Индекс вкладки в TabView приложения.
    var tabIndex: Int {
        switch self {
        case .dashboard: return 0
        case .schedule: return 1
        case .homework: return 2
        case .marks: return 3
        }
    }
}

/// Вкладки списка домашних заданий — как DEFAULT_HOMEWORK_TABS в Android.
enum HomeworkTab: String, CaseIterable, Identifiable, Codable {
    case today = "На сегодня"
    case tomorrow = "На завтра"
    case all = "Все"
    case past = "Прошлые"
    case active = "Активные"
    case digital = "с ЦДЗ"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .today: return "sun.max"
        case .tomorrow: return "moon.stars"
        case .all: return "tray.full"
        case .past: return "clock.arrow.circlepath"
        case .active: return "checklist"
        case .digital: return "laptopcomputer"
        }
    }
}

struct StudyPreferences: Codable, Equatable {
    var compactSchedule = false
    var hideEmptyScheduleDays = false
    var hideExtraActivities = false
    var hideCompletedHomework = false
    var weightedGPA = true
    var periodMode: StudyPeriodMode = .auto
    var gpaTargetScore: Double = 4.60
    var hideCompletedQuests = false
    var startTab: StartTab = .dashboard
    var homeworkTabsOrder: [HomeworkTab] = HomeworkTab.allCases
    var homeworkDefaultTab: HomeworkTab = .tomorrow

    static let key = "mesh_study_preferences_v1"

    init() {}

    enum CodingKeys: String, CodingKey {
        case compactSchedule, hideEmptyScheduleDays, hideExtraActivities, hideCompletedHomework
        case weightedGPA, periodMode, gpaTargetScore, hideCompletedQuests, startTab
        case homeworkTabsOrder, homeworkDefaultTab
    }

    /// Старые сохранения без новых полей должны читаться, а не сбрасываться.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        compactSchedule = try c.decodeIfPresent(Bool.self, forKey: .compactSchedule) ?? false
        hideEmptyScheduleDays = try c.decodeIfPresent(Bool.self, forKey: .hideEmptyScheduleDays) ?? false
        hideExtraActivities = try c.decodeIfPresent(Bool.self, forKey: .hideExtraActivities) ?? false
        hideCompletedHomework = try c.decodeIfPresent(Bool.self, forKey: .hideCompletedHomework) ?? false
        weightedGPA = try c.decodeIfPresent(Bool.self, forKey: .weightedGPA) ?? true
        periodMode = try c.decodeIfPresent(StudyPeriodMode.self, forKey: .periodMode) ?? .auto
        gpaTargetScore = try c.decodeIfPresent(Double.self, forKey: .gpaTargetScore) ?? 4.60
        hideCompletedQuests = try c.decodeIfPresent(Bool.self, forKey: .hideCompletedQuests) ?? false
        startTab = try c.decodeIfPresent(StartTab.self, forKey: .startTab) ?? .dashboard
        let storedTabs = try c.decodeIfPresent([HomeworkTab].self, forKey: .homeworkTabsOrder) ?? HomeworkTab.allCases
        var ordered: [HomeworkTab] = []
        for tab in storedTabs where !ordered.contains(tab) { ordered.append(tab) }
        for tab in HomeworkTab.allCases where !ordered.contains(tab) { ordered.append(tab) }
        homeworkTabsOrder = ordered
        homeworkDefaultTab = try c.decodeIfPresent(HomeworkTab.self, forKey: .homeworkDefaultTab) ?? .tomorrow
    }

    static func decode(_ data: Data) -> StudyPreferences {
        (try? JSONDecoder().decode(Self.self, from: data)) ?? Self()
    }

    static func load() -> StudyPreferences {
        decode(UserDefaults.standard.data(forKey: key) ?? Data())
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        UserDefaults.standard.set(data, forKey: Self.key)
    }

    /// Допустимый диапазон целевого балла и округление до сотых.
    static func clampTarget(_ value: Double) -> Double {
        let rounded = (value * 100).rounded() / 100
        return min(max(rounded, 2.0), 5.0)
    }

    static func parseTarget(_ raw: String) -> Double? {
        let normalized = raw.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        guard let value = Double(normalized), value >= 2.0, value <= 5.0 else { return nil }
        return clampTarget(value)
    }
}

extension Lesson {
    var isExtraActivity: Bool {
        let source = eventSource?.uppercased()
        return source == "AE" || source == "EC"
    }

    func isOngoing(at now: Date, timeZone: TimeZone = .current) -> Bool {
        guard !cancelled, let dayKey, let begin_time, let end_time,
              dayKey.count == 10, begin_time.count == 5, end_time.count == 5 else { return false }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        formatter.calendar = calendar
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        formatter.isLenient = false
        let startText = "\(dayKey) \(begin_time)"
        let endText = "\(dayKey) \(end_time)"
        guard let start = formatter.date(from: startText), formatter.string(from: start) == startText,
              var end = formatter.date(from: endText), formatter.string(from: end) == endText else { return false }
        if end < start {
            guard let nextDay = calendar.date(byAdding: .day, value: 1, to: end) else { return false }
            end = nextDay
        }
        return start <= now && now < end
    }
}

extension StudyPreferences {
    func visibleLessons(_ lessons: [Lesson]) -> [Lesson] {
        lessons.filter { !hideExtraActivities || !$0.isExtraActivity }
    }

    func visibleHomeworks(_ homeworks: [Homework]) -> [Homework] {
        homeworks.filter { !hideCompletedHomework || $0.is_done != true }
    }

    static func visibleWeekdays(_ days: [Date], dayKeysWithLessons: Set<String>?, selected: Date, today: Date = Date(), calendar: Calendar = .current) -> [Date] {
        guard let dayKeysWithLessons else { return days }
        return days.filter { date in
            dayKeysWithLessons.contains(SchoolWeek.key(date)) || calendar.isDate(date, inSameDayAs: today) || calendar.isDate(date, inSameDayAs: selected)
        }
    }

    /// Полугодия для 10–11 классов, четверти для остальных — как в DateUtils.
    static func fallbackMode(className: String) -> StudyPeriodMode {
        let digits = className.prefix { $0.isNumber }
        let grade = Int(digits) ?? 0
        return grade >= 10 ? .semesters : .quarters
    }

    /// Фильтр периода по режиму: nil — показываем всё (AUTO).
    func matches(_ period: StudyPeriodOption) -> Bool {
        guard let keyword = periodMode.keyword else { return true }
        return period.title.lowercased().contains(keyword)
    }
}

struct StudySettingsView: View {
    @State private var prefs = StudyPreferences.load()
    @State private var targetField = ""
    @State private var showTargetDialog = false

    var body: some View {
        List {
            Section {
                toggle("Компактный вид расписания", subtitle: "Уменьшенные карточки уроков для плотного отображения", icon: "list.bullet.rectangle", keyPath: \.compactSchedule)
                toggle("Скрывать пустые дни", subtitle: "Не показывать в полоске дни без запланированных уроков", icon: "calendar.badge.minus", keyPath: \.hideEmptyScheduleDays)
                toggle("Скрывать кружки и внеурочку", subtitle: "Скрыть доп. образование (AE) и внеурочную деятельность (EC)", icon: "person.2.slash", keyPath: \.hideExtraActivities)
                toggle("Скрывать сделанную домашку", subtitle: "Не показывать уже выполненные домашние задания в списке", icon: "checkmark.circle", keyPath: \.hideCompletedHomework)
            } header: {
                Text("Расписание и задания")
            }

            Section {
                toggle("Средневзвешенный балл", subtitle: "Учитывать коэффициенты веса контрольных и экзаменов", icon: "function", keyPath: \.weightedGPA)
                NavigationLink {
                    StudyPeriodModeView(mode: $prefs.periodMode)
                } label: {
                    LabeledContent("Оценочные периоды", value: prefs.periodMode.title)
                }
                Button {
                    targetField = String(format: "%.2f", prefs.gpaTargetScore)
                    showTargetDialog = true
                } label: {
                    HStack {
                        Label("Целевой средний балл", systemImage: "graduationcap")
                            .foregroundStyle(.primary)
                        Spacer()
                        Text(String(format: "%.2f", prefs.gpaTargetScore))
                            .font(.subheadline.weight(.bold).monospacedDigit())
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .background(Capsule().fill(Color.accentColor.opacity(0.15)))
                            .foregroundStyle(Color.accentColor)
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Slider(value: Binding(
                        get: { prefs.gpaTargetScore },
                        set: { prefs.gpaTargetScore = StudyPreferences.clampTarget(($0 * 100).rounded() / 100); save() }
                    ), in: 4.0...5.0, step: 0.1)
                    Text("Слайдер идёт с шагом 0.10, в диалоге — любая точность")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            } header: {
                Text("Оценки и цели успеваемости")
            }

            Section {
                ForEach(prefs.homeworkTabsOrder) { tab in
                    Label(tab.rawValue, systemImage: tab.icon).font(.subheadline)
                }
                .onMove { source, destination in
                    prefs.homeworkTabsOrder.move(fromOffsets: source, toOffset: destination)
                    save()
                }
                Picker("Вкладка по умолчанию", selection: Binding(
                    get: { prefs.homeworkDefaultTab },
                    set: { prefs.homeworkDefaultTab = $0; save() }
                )) {
                    ForEach(prefs.homeworkTabsOrder) { tab in Text(tab.rawValue).tag(tab) }
                }
            } header: {
                Text("Вкладки домашних заданий")
            } footer: {
                Text("Порядок вкладок меняется перетаскиванием (кнопка «Изменить» сверху). Вкладка по умолчанию открывается при входе в раздел.")
            }

            Section {
                Toggle(isOn: Binding(
                    get: { prefs.hideCompletedQuests },
                    set: { prefs.hideCompletedQuests = $0; save() }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Label("Скрывать сданные задания", systemImage: "checkmark.circle")
                            .font(.subheadline.weight(.medium))
                        Text("Оставлять в списке только активные задания за звёзды")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
                NavigationLink("Звёзды и автозадания") { GamificationTuningView() }
            } header: {
                Text("Звёзды и автоматизация")
            }

            Section {
                Picker("Стартовый экран", selection: Binding(
                    get: { prefs.startTab },
                    set: { prefs.startTab = $0; save() }
                )) {
                    ForEach(StartTab.allCases) { tab in
                        Text(tab.title).tag(tab)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } header: {
                Text("Стартовый экран")
            } footer: {
                Text("Раздел, который открывается первым при входе в приложение.")
            }
        }
        .navigationTitle("Учёба")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { EditButton() }
        .alert("Целевой средний балл", isPresented: $showTargetDialog) {
            TextField("4.65", text: $targetField)
                .keyboardType(.decimalPad)
            Button("Отмена", role: .cancel) {}
            Button("Сохранить") {
                if let value = StudyPreferences.parseTarget(targetField) {
                    prefs.gpaTargetScore = value
                    save()
                }
            }
        } message: {
            Text("Укажите значение от 2.00 до 5.00.")
        }
    }

    private func toggle(_ title: String, subtitle: String, icon: String, keyPath: WritableKeyPath<StudyPreferences, Bool>) -> some View {
        Toggle(isOn: Binding(
            get: { prefs[keyPath: keyPath] },
            set: { prefs[keyPath: keyPath] = $0; save() }
        )) {
            VStack(alignment: .leading, spacing: 2) {
                Label(title, systemImage: icon).font(.subheadline.weight(.medium))
                Text(subtitle).font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    private func save() { prefs.save() }
}

private struct StudyPeriodModeView: View {
    @Binding var mode: StudyPeriodMode

    var body: some View {
        List {
            ForEach(StudyPeriodMode.allCases) { option in
                Button {
                    mode = option
                    var updated = StudyPreferences.load()
                    updated.periodMode = option
                    updated.save()
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(option.title).foregroundStyle(.primary)
                            if option == .auto {
                                Text("Определяется по данным МЭШ, иначе по классу")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if mode == option {
                            Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                        }
                    }
                }
            }
        }
        .navigationTitle("Оценочные периоды")
        .navigationBarTitleDisplayMode(.inline)
    }
}
