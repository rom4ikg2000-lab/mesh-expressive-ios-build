import SwiftUI

// Навигация и поиск: единый каталог разделов, три стиля нижней панели,
// поиск по приложению с исправлением раскладки и опечаток.
// Android-эталоны: DockSearchOverlay.kt (стили панели),
// MeshMainViewModel.searchApp/fuzzyScore/fixEnToRuLayout.

// MARK: - Разделы

enum MeshTab: String, CaseIterable, Identifiable, Codable {
    case dashboard, schedule, homework, marks, profile, meals, classmates, attendance
    case portfolio, gifts, rating, tournaments, softSkills, exams, gradebook, studentCard

    var id: String { rawValue }

    var mainIndex: Int {
        switch self {
        case .dashboard: return 0
        case .schedule: return 1
        case .homework: return 2
        case .marks: return 3
        default: return 4
        }
    }

    var title: String {
        switch self {
        case .dashboard: return "Главная"
        case .schedule: return "Уроки"
        case .homework: return "Задания"
        case .marks: return "Оценки"
        case .profile: return "Профиль"
        case .meals: return "Питание"
        case .classmates: return "Одноклассники"
        case .attendance: return "Посещаемость"
        case .portfolio: return "Портфолио"
        case .gifts: return "Подарки"
        case .rating: return "Рейтинг"
        case .tournaments: return "Турниры"
        case .softSkills: return "Навыки"
        case .exams: return "Экзамены"
        case .gradebook: return "Зачётка"
        case .studentCard: return "Студбилет"
        }
    }

    var icon: String {
        switch self {
        case .dashboard: return "house.fill"
        case .schedule: return "calendar"
        case .homework: return "checklist"
        case .marks: return "star.fill"
        case .profile: return "person.fill"
        case .meals: return "fork.knife"
        case .classmates: return "person.2.fill"
        case .attendance: return "clock.badge.checkmark"
        case .portfolio: return "rosette"
        case .gifts: return "gift.fill"
        case .rating: return "trophy.fill"
        case .tournaments: return "medal.fill"
        case .softSkills: return "brain.head.profile"
        case .exams: return "graduationcap.fill"
        case .gradebook: return "book.closed.fill"
        case .studentCard: return "person.text.rectangle"
        }
    }

    var keywords: String {
        switch self {
        case .dashboard: return "Дашборд, сводка, сегодня"
        case .schedule: return "Уроки, звонки, кабинет"
        case .homework: return "ДЗ, задания, тесты"
        case .marks: return "Успеваемость, средний балл, GPA"
        case .profile: return "Профиль, настройки, аккаунт"
        case .meals: return "Столовая, баланс, буфет"
        case .classmates: return "Класс, ученики, дни рождения"
        case .attendance: return "Пропуски, вход, школа"
        case .portfolio: return "Достижения, грамоты, олимпиады"
        case .gifts: return "Звезды, квесты, магазин, награды"
        case .rating: return "Класс, топ, лидеры"
        case .tournaments: return "Турниры, звёзды, соревнования, задания"
        case .softSkills: return "SoftSkills, самооценка, учитель, дисциплина"
        case .exams: return "ЕГЭ, ОГЭ, подготовка"
        case .gradebook: return "Зачётка, экзамены, зачеты, курсовые, практика"
        case .studentCard: return "Студенческий, QR-код, льготы, скидки"
        }
    }

    /// Вкладки панели по умолчанию (как DEFAULT_DOCK_TABS в Android).
    static let defaultDock: [MeshTab] = [.dashboard, .schedule, .homework, .marks, .profile]

    /// Панель поддерживает не больше пяти вкладок.
    static func sanitizeDock(_ raw: [MeshTab]) -> [MeshTab] {
        var seen = Set<MeshTab>()
        let cleaned = raw.filter { seen.insert($0).inserted }.prefix(5)
        return cleaned.count >= 2 ? Array(cleaned) : defaultDock
    }

    /// Колледж добавляет зачётку и студбилет.
    static func dockOptions(college: Bool) -> [MeshTab] {
        var list: [MeshTab] = [.dashboard, .schedule, .homework, .marks, .profile, .meals, .classmates,
                               .attendance, .portfolio, .gifts, .rating, .tournaments, .softSkills, .exams]
        if college { list += [.gradebook, .studentCard] }
        return list
    }
}

// MARK: - Стиль панели

enum DockStyle: String, CaseIterable, Identifiable, Codable {
    case floating
    case compact
    case minimal

    var id: String { rawValue }

    var title: String {
        switch self {
        case .floating: return "Плавающая капсула"
        case .compact: return "Компактная"
        case .minimal: return "Только иконки"
        }
    }

    private static let key = "mesh_dock_style"

    static var current: DockStyle {
        get { DockStyle(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .floating }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: key) }
    }
}

// MARK: - Поиск

struct DockSearchResult: Identifiable, Equatable {
    enum Kind: String {
        case tab = "TAB"
        case subject = "SUBJECT"
        case homework = "HOMEWORK"
        case lesson = "SCHEDULE"
        case setting = "SETTINGS"
    }

    let id: String
    let title: String
    let subtitle: String
    let kind: Kind
    let tab: MeshTab
    var subjectKey: String?
    var homeworkID: Int64?
}

enum FuzzySearch {
    private static let en = Array("qwertyuiop[]asdfghjkl;'zxcvbnm,.")
    private static let ru = Array("йцукенгшщзхъфывапролджэячсмитьбю")

    /// «ghbdtn» → «привет»: раскладка, введённая в английской, читается как русская.
    static func fixLayout(_ input: String) -> String {
        let lower = input.lowercased()
        var out = ""
        out.reserveCapacity(lower.count)
        for ch in lower {
            if let index = en.firstIndex(of: ch) {
                out.append(ru[index])
            } else {
                out.append(ch)
            }
        }
        return out
    }

    static func damerauLevenshtein(_ a: String, _ b: String) -> Int {
        let lhs = Array(a)
        let rhs = Array(b)
        let n = lhs.count, m = rhs.count
        if n == 0 { return m }
        if m == 0 { return n }
        var dp = [[Int]](repeating: [Int](repeating: 0, count: m + 1), count: n + 1)
        for i in 0...n { dp[i][0] = i }
        for j in 0...m { dp[0][j] = j }
        for i in 1...n {
            for j in 1...m {
                let cost = lhs[i - 1] == rhs[j - 1] ? 0 : 1
                var value = min(dp[i - 1][j] + 1, dp[i][j - 1] + 1, dp[i - 1][j - 1] + cost)
                if i > 1, j > 1, lhs[i - 1] == rhs[j - 2], lhs[i - 2] == rhs[j - 1] {
                    value = min(value, dp[i - 2][j - 2] + cost)
                }
                dp[i][j] = value
            }
        }
        return dp[n][m]
    }

    /// Чем меньше — тем лучше, nil — не нашли.
    static func score(_ rawQuery: String, _ fields: String...) -> Int? {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return nil }
        let fixed = fixLayout(query)
        let variants = fixed == query ? [query] : [query, fixed]
        var best: Int?

        func bump(_ value: Int) {
            best = min(best ?? Int.max, value)
        }

        for field in fields {
            let normalized = field.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            guard !normalized.isEmpty else { continue }
            let words = normalized
                .split(whereSeparator: { " ,.;:()-—/".contains($0) })
                .map(String.init)
                .filter { !$0.isEmpty }

            for variant in variants {
                if normalized == variant { return 0 }
                if normalized.hasPrefix(variant) || words.contains(where: { $0.hasPrefix(variant) }) {
                    bump(1)
                    continue
                }
                if normalized.contains(variant) {
                    bump(2)
                    continue
                }
                guard variant.count >= 2 else { continue }
                let allowed = variant.count <= 3 ? 1 : (variant.count <= 5 ? 2 : 3)
                for word in words {
                    let slice = word.count > variant.count + 2 ? String(word.prefix(variant.count + 1)) : word
                    let distance = min(damerauLevenshtein(variant, word), damerauLevenshtein(variant, slice))
                    if distance <= allowed { bump(3 + distance) }
                }
                if normalized.count <= variant.count + 4 {
                    let whole = damerauLevenshtein(variant, normalized)
                    if whole <= allowed { bump(3 + whole) }
                }
            }
        }
        return best
    }
}

// MARK: - Индекс поиска

struct DockSearchIndex {
    struct SubjectEntry: Identifiable {
        let id: String
        let name: String
        let average: String
    }

    struct HomeworkEntry: Identifiable {
        let id: Int64
        let subject: String
        let text: String
    }

    struct LessonEntry: Identifiable {
        let id: String
        let subject: String
        let room: String
        let time: String
    }

    var college = false
    var gosuslugi = false
    var subjects: [SubjectEntry] = []
    var homeworks: [HomeworkEntry] = []
    var lessons: [LessonEntry] = []

    private static let settings: [(id: String, title: String, subtitle: String)] = [
        ("cfg_theme", "Тема и цвета", "Оформление, акцентная палитра"),
        ("cfg_wallpaper", "Обои и прозрачность", "Фон экрана, затемнение, размытие"),
        ("cfg_dock", "Нижняя панель", "Стиль панели, вкладки"),
        ("cfg_notify", "Уведомления об оценках", "Новые оценки, точки, дни рождения"),
        ("cfg_gpa", "Средний балл и округление", "Пороги оценок, цель GPA, взвешенный балл"),
        ("cfg_updates", "Обновления приложения", "Проверка новой версии на GitHub"),
    ]

    func search(_ query: String) -> [DockSearchResult] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        var scored: [(Int, DockSearchResult)] = []

        for tab in MeshTab.dockOptions(college: college) {
            if tab == .softSkills && gosuslugi { continue }
            guard let score = FuzzySearch.score(trimmed, tab.title, tab.keywords) else { continue }
            scored.append((score * 10, DockSearchResult(id: "tab_\(tab.rawValue)", title: tab.title,
                                                       subtitle: tab.keywords, kind: .tab, tab: tab)))
        }

        for subject in subjects {
            guard let score = FuzzySearch.score(trimmed, subject.name, "средний балл оценка \(subject.name)") else { continue }
            scored.append((score * 10 + 1, DockSearchResult(id: "subj_\(subject.id)", title: subject.name,
                                                           subtitle: subject.average, kind: .subject,
                                                           tab: .marks, subjectKey: subject.name)))
        }

        for homework in homeworks {
            guard let score = FuzzySearch.score(trimmed, homework.subject, homework.text, "домашнее задание дз") else { continue }
            let preview = homework.text.count > 72 ? String(homework.text.prefix(72)) + "…" : homework.text
            scored.append((score * 10 + 2, DockSearchResult(id: "hw_\(homework.id)",
                                                           title: homework.subject.isEmpty ? "Домашнее задание" : homework.subject,
                                                           subtitle: preview, kind: .homework,
                                                           tab: .homework, homeworkID: homework.id)))
        }

        for lesson in lessons {
            guard let score = FuzzySearch.score(trimmed, lesson.subject, lesson.room) else { continue }
            let room = lesson.room.isEmpty ? "" : " • каб. \(lesson.room)"
            scored.append((score * 10 + 3, DockSearchResult(id: "lesson_\(lesson.id)", title: "Урок: \(lesson.subject)",
                                                           subtitle: lesson.time + room, kind: .lesson,
                                                           tab: .schedule, subjectKey: lesson.subject)))
        }

        for entry in Self.settings {
            guard let score = FuzzySearch.score(trimmed, entry.title, entry.subtitle) else { continue }
            scored.append((score * 10 + 4, DockSearchResult(id: entry.id, title: entry.title,
                                                           subtitle: entry.subtitle, kind: .setting, tab: .profile)))
        }

        var seen = Set<String>()
        return scored.sorted { $0.0 < $1.0 }.map(\.1).filter { seen.insert($0.id).inserted }.prefix(16).map { $0 }
    }
}

extension Diary {
    /// Индекс собирается из уже загруженных данных — без сетевых запросов.
    func buildSearchIndex() -> DockSearchIndex {
        var index = DockSearchIndex()
        index.college = region.isCollege
        index.gosuslugi = region.isGosuslugiProvider
        let today = DateKeys.day(Date())
        index.subjects = subjects.map { subject in
            let average = Double(subject.average ?? "") ?? 0
            let text = average > 0 ? String(format: "Средний балл: %.2f", average) : "Нет оценок"
            return .init(id: "\(subject.subject_id ?? 0)-\(subject.subject_name ?? "")",
                         name: subject.subject_name ?? "Предмет", average: text)
        }
        index.homeworks = homeworks.compactMap { homework in
            let due = String((homework.date ?? homework.lesson_date_time ?? "").prefix(10))
            if !due.isEmpty, due < today { return nil }
            return .init(id: homework.id,
                         subject: homework.subject_name ?? "",
                         text: (homework.description ?? "").replacingOccurrences(of: "\n", with: " "))
        }
        var seenSubjects = Set<String>()
        index.lessons = lessons.compactMap { lesson in
            let subject = lesson.subject_name ?? ""
            guard !subject.isEmpty, seenSubjects.insert(subject).inserted else { return nil }
            let start = lesson.begin_time ?? ""
            let end = lesson.end_time ?? ""
            return .init(id: "\(lesson.id)-\(subject)",
                         subject: subject,
                         room: lesson.room_name ?? "",
                         time: start.isEmpty ? "" : "\(start)–\(end)")
        }
        return index
    }
}

// MARK: - Панель

struct SearchableTabBar: View {
    @Binding var selected: Int
    @EnvironmentObject var diary: Diary
    @Environment(\.colorScheme) private var colorScheme
    @State private var showSearch = false

    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }
    private var tabs: [MeshTab] { MeshTab.defaultDock }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(tabs.enumerated()), id: \.offset) { index, tab in
                tabButton(tab, index: index)
            }
            Button {
                showSearch = true
                UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            } label: {
                VStack(spacing: 3) {
                    Image(systemName: "magnifyingglass").font(.system(size: 20, weight: .semibold))
                    Text("Поиск").font(.system(size: 10, weight: .medium))
                }
                .frame(width: 54, height: 46)
                .foregroundStyle(.secondary)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Поиск по приложению")
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 8)
        .background {
            ZStack {
                Capsule().fill(.regularMaterial)
                Capsule().fill(LinearGradient(colors: [Color.white.opacity(0.26), Color.white.opacity(0.04)],
                                              startPoint: .top, endPoint: .bottom))
                Capsule().strokeBorder(LinearGradient(colors: [Color.white.opacity(0.55), Color.white.opacity(0.10)],
                                                      startPoint: .top, endPoint: .bottom), lineWidth: 0.8)
            }
        }
        .shadow(color: .black.opacity(0.22), radius: 22, x: 0, y: 10)
        .padding(.horizontal, 14)
        .sheet(isPresented: $showSearch) {
            DockSearchSheet { result in
                showSearch = false
                if let target = tabIndex(result.tab) { selected = target }
            }
            .environmentObject(diary)
        }
    }

    private func tabIndex(_ tab: MeshTab) -> Int? {
        switch tab {
        case .dashboard: return 0
        case .schedule: return 1
        case .homework: return 2
        case .marks: return 3
        case .profile, .meals, .classmates, .attendance, .portfolio, .gifts, .rating, .tournaments, .softSkills, .exams,
             .gradebook, .studentCard: return 4
        }
    }

    private func tabButton(_ tab: MeshTab, index: Int) -> some View {
        Button {
            guard selected != index else { return }
            withAnimation(.spring(response: 0.35, dampingFraction: 0.76)) { selected = index }
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        } label: {
            VStack(spacing: 3) {
                Image(systemName: tab.icon).font(.system(size: 20, weight: .semibold))
                Text(tab.title).font(.system(size: 10, weight: .medium)).lineLimit(1)
            }
            .frame(width: 62, height: 46)
            .foregroundStyle(selected == index ? palette.primary : Color.secondary)
            .background(Capsule().fill(selected == index ? palette.primary.opacity(0.16) : Color.clear))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(selected == index ? [.isSelected] : [])
    }
}

// MARK: - Кнопка поиска

/// Плавающая кнопка поиска над панелью вкладок. Открывает тот же экран, что
/// и вкладка «Поиск» в панели, но доступна с любого раздела.
struct SearchFab: View {
    @EnvironmentObject var diary: Diary
    @Environment(\.colorScheme) private var colorScheme
    @State private var open = false
    @AppStorage("expressive_haptics") private var haptics = true
    var onTab: (MeshTab) -> Void

    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }

    var body: some View {
        VStack {
            Spacer()
            HStack {
                Spacer()
                Button {
                    open = true
                    if haptics { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(palette.onPrimary)
                        .frame(width: 46, height: 46)
                        .background(palette.primary, in: Circle())
                        .shadow(color: .black.opacity(0.25), radius: 12, y: 6)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Поиск по приложению")
                .padding(.trailing, 22)
                .padding(.bottom, 76)
            }
        }
        .sheet(isPresented: $open) {
            DockSearchSheet { result in
                onTab(result.tab)
            }
            .environmentObject(diary)
        }
    }
}

// MARK: - Экран поиска

struct DockSearchSheet: View {
    @EnvironmentObject var diary: Diary
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var query = ""
    @State private var index = DockSearchIndex()
    var onSelect: (DockSearchResult) -> Void

    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }
    private var normalizedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var results: [DockSearchResult] { index.search(normalizedQuery) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Оценки, урок, ДЗ, настройка…", text: $query)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                    if !query.isEmpty {
                        Button { query = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.tertiary)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Очистить поиск")
                    }
                }
                .padding(12)
                .background(palette.surfaceContainerHigh, in: Capsule())
                .padding(.horizontal, 16)
                .padding(.top, 8)

                if normalizedQuery.isEmpty {
                    hints
                } else if results.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").font(.title2).foregroundStyle(.secondary)
                        Text("Ничего не нашлось").font(.subheadline.weight(.semibold))
                        Text("Проверьте опечатки — поиск понимает и ввод в английской раскладке.")
                            .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 40).padding(.horizontal, 24)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(results) { result in
                                if result.kind == .tab {
                                    Button { onSelect(result); dismiss() } label: { resultRow(result) }
                                        .buttonStyle(.plain)
                                } else {
                                    NavigationLink { destination(result) } label: { resultRow(result) }
                                        .buttonStyle(.plain)
                                }
                                Divider().padding(.leading, 54)
                            }
                        }
                        .padding(.top, 6)
                    }
                }
            }
            .background(palette.surface.ignoresSafeArea())
            .navigationTitle("Поиск")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Закрыть") { dismiss() } }
            }
            .task { index = diary.buildSearchIndex() }
        }
    }

    private func resultRow(_ result: DockSearchResult) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon(result)).frame(width: 26).foregroundStyle(palette.primary)
            VStack(alignment: .leading, spacing: 2) {
                Text(result.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                if !result.subtitle.isEmpty { Text(result.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer()
            Text(kindTitle(result.kind)).font(.caption2).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 16).padding(.vertical, 10).contentShape(Rectangle())
    }

    @ViewBuilder private func destination(_ result: DockSearchResult) -> some View {
        switch result.kind {
        case .subject:
            if let subject = diary.subjects.first(where: { "subj_\($0.id)" == result.id }) {
                SubjectDetail(subject: subject, period: diary.selectedPeriod)
            } else { Text("Предмет больше недоступен. Обнови данные и повтори поиск.") }
        case .homework:
            if let homework = diary.homeworks.first(where: { $0.id == result.homeworkID }) {
                HomeworkView(homework: homework)
            } else { Text("Задание больше недоступно. Обнови данные и повтори поиск.") }
        case .lesson:
            if let lesson = diary.lessons.first(where: { "lesson_\($0.id)-\($0.subject_name ?? "")" == result.id }) {
                LessonView(lesson: lesson)
            } else { Text("Урок больше недоступен. Обнови расписание и повтори поиск.") }
        case .setting:
            switch result.id {
            case "cfg_theme", "cfg_wallpaper": AppearanceSettingsView()
            case "cfg_dock": NavigationSettingsView()
            case "cfg_notify": SettingsView()
            case "cfg_gpa": StudySettingsView()
            case "cfg_updates": ReleasesView()
            default: SettingsView()
            }
        case .tab:
            EmptyView()
        }
    }

    private var hints: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Попробуйте").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            ForEach(["средний балл", "домашнее задание", "расписание", "уведомления", "обои"], id: \.self) { hint in
                Button {
                    query = hint
                } label: {
                    Text(hint)
                        .font(.footnote)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(palette.secondaryContainer, in: Capsule())
                        .foregroundStyle(palette.onPrimaryContainer)
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
    }

    private func icon(_ result: DockSearchResult) -> String {
        switch result.kind {
        case .tab: return result.tab.icon
        case .subject: return "star.fill"
        case .homework: return "checklist"
        case .lesson: return "calendar"
        case .setting: return "gearshape.fill"
        }
    }

    private func kindTitle(_ kind: DockSearchResult.Kind) -> String {
        switch kind {
        case .tab: return "Раздел"
        case .subject: return "Предмет"
        case .homework: return "ДЗ"
        case .lesson: return "Урок"
        case .setting: return "Настройка"
        }
    }
}
