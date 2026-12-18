import SwiftUI

private enum PlannerMode { case day, week }

private func capitalizedFirst(_ text: String) -> String {
    guard let first = text.first else { return text }
    return String(first).uppercased() + String(text.dropFirst())
}

private enum CaptionFormatters {
    static let short = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "d MMM"
        return f
    }()
    static let weekday = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "EEEE, d MMMM"
        return f
    }()
    static let full = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "EEEE, d MMMM yyyy"
        return f
    }()
}

private func dayCaption(_ date: Date, pattern: String) -> String {
    switch pattern {
    case "d MMM": return CaptionFormatters.short.string(from: date)
    case "EEEE, d MMMM": return CaptionFormatters.weekday.string(from: date)
    default: return CaptionFormatters.full.string(from: date)
    }
}

private struct WeekHeader: View {
    @Binding var day: Date
    @Binding var mode: PlannerMode
    var daysWithLessons: Set<String>? = nil
    @AppStorage("expressive_accent") private var accentRaw = ExpressiveAccent.indigo.rawValue
    @AppStorage(DynamicPalette.key) private var dynamicPalette = false
    @Environment(\.colorScheme) private var colorScheme
    @State private var showCalendar = false
    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }
    private var accent: Color { let _ = accentRaw; let _ = dynamicPalette; return palette.primary }
    private var week: SchoolWeek { SchoolWeek(containing: day) }
    private let weekdays = ["Пн","Вт","Ср","Чт","Пт","Сб","Вс"]

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                arrow("chevron.left", "Предыдущая неделя", -1)
                Spacer(minLength: 4)
                Button { showCalendar = true } label: {
                    HStack(spacing: 5) {
                        Text("\(dayCaption(week.days[0], pattern: "d MMM")) – \(dayCaption(week.days[6], pattern: "d MMM"))")
                            .font(.headline.monospacedDigit()).minimumScaleFactor(0.8)
                        Image(systemName: "calendar").font(.footnote)
                    }
                }.accessibilityLabel("Выбрать дату")
                Spacer(minLength: 4)
                arrow("chevron.right", "Следующая неделя", 1)
            }
            HStack(spacing: 3) {
                let visibleDays = StudyPreferences.visibleWeekdays(week.days, dayKeysWithLessons: daysWithLessons, selected: day, calendar: week.calendar)
                ForEach(Array(week.days.enumerated()).filter { visibleDays.contains($0.element) }, id: \.offset) { index, date in
                    let chosen = week.calendar.isDate(date, inSameDayAs: day)
                    let today = week.calendar.isDateInToday(date)
                    Button {
                        day = date
                        mode = .day
                    } label: {
                        VStack(spacing: 4) {
                            Text(weekdays[index]).font(.caption)
                            Text("\(week.calendar.component(.day, from: date))").font(.headline.monospacedDigit())
                        }
                        .frame(maxWidth: .infinity, minHeight: 47)
                        .foregroundStyle(chosen ? palette.onPrimary : index == 6 ? Color.red : Color.primary)
                        .background(chosen ? accent : Color.clear, in: RoundedRectangle(cornerRadius: 13))
                        .overlay { if today { RoundedRectangle(cornerRadius: 13).stroke(accent, lineWidth: 1.5) } }
                    }.buttonStyle(.plain)
                    .accessibilityLabel(dayCaption(date, pattern: "EEEE, d MMMM yyyy"))
                    .accessibilityAddTraits(chosen ? .isSelected : [])
                }
            }
            HStack(spacing: 16) {
                Picker("Вид", selection: $mode) {
                    Text("День").tag(PlannerMode.day)
                    Text("Неделя").tag(PlannerMode.week)
                }.pickerStyle(.segmented)
                Button("Сегодня") { day = Date(); mode = .day }.buttonStyle(.borderless)
            }
        }
        .padding(.vertical, 8)
        .sheet(isPresented: $showCalendar) {
            NavigationStack {
                DatePicker("Выбрать дату", selection: $day, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .padding()
                    .environment(\.locale, Locale(identifier: "ru_RU"))
                    .onChange(of: day) { _value in showCalendar = false }
                    .navigationTitle("Перейти к дате")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button("Готово") { showCalendar = false } }
            }.presentationDetents([.medium, .large])
        }
    }

    private func arrow(_ icon: String, _ label: String, _ offset: Int) -> some View {
        Button { day = week.move(day, weeks: offset) } label: {
            Image(systemName: icon).frame(width: 44, height: 44)
                .background(Color.accentColor.opacity(0.10), in: Circle())
        }.buttonStyle(.plain).accessibilityLabel(label)
    }
}

private struct PlannerProblem: View {
    let message: String
    let retry: () async -> Void
    @State private var retrying = false
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(message).foregroundStyle(.secondary)
            HStack(spacing: 10) {
                Button("Попробовать ещё раз") {
                    retrying = true
                    Task {
                        await retry()
                        retrying = false
                    }
                }.disabled(retrying)
                if retrying { ProgressView().controlSize(.small) }
            }
        }
    }
}

struct WeeklyScheduleView: View {
    @EnvironmentObject var diary: Diary
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var privacy = PrivacyModeStore.shared
    @State private var mode = PlannerMode.day
    @State private var showVacations = false
    @AppStorage(StudyPreferences.key) private var preferencesData = Data()

    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }
    private var preferences: StudyPreferences { StudyPreferences.decode(preferencesData) }
    private var visibleLessons: [Lesson] {
        preferences.visibleLessons(diary.lessons)
    }

    var body: some View {
        List {
            WeekHeader(day: $diary.selectedDay, mode: $mode,
                       daysWithLessons: preferences.hideEmptyScheduleDays && diary.weekRequest != nil && diary.loadedSchedule == diary.weekRequest ? Set(visibleLessons.compactMap(\.dayKey)) : nil)
                .padding(.vertical, 8)
                .listRowBackground(palette.surfaceContainerLow)
                VacationsBannerRow(showSheet: $showVacations)
                if diary.weekRequest == nil || diary.loadedSchedule != diary.weekRequest {
                    if let error = diary.error, diary.student == nil { Text(error).foregroundStyle(.red) }
                    else { ProgressView("Загрузка расписания") }
                } else if let error = diary.scheduleError {
                    PlannerProblem(message: "Расписание не загрузилось. \(error)", retry: diary.refreshWeek)
                } else {
                    let dates = mode == .day ? [diary.selectedDay] : SchoolWeek(containing: diary.selectedDay).days
                    if mode == .week && preferences.hideEmptyScheduleDays && !dates.contains(where: { date in visibleLessons.contains { $0.dayKey == SchoolWeek.key(date) } }) {
                        ExpressiveEmptyState(icon: "calendar.badge.clock", title: "Занятий нет", subtitle: "На этой неделе нет видимых уроков")
                            .listRowBackground(Color.clear)
                    }
                    ForEach(dates, id: \.self) { date in
                        let key = SchoolWeek.key(date)
                        let lessons = visibleLessons.filter { $0.dayKey == key }
                        if !preferences.hideEmptyScheduleDays || mode == .day || !lessons.isEmpty {
                        Section {
                            if lessons.isEmpty {
                                ExpressiveEmptyState(
                                    icon: "calendar.badge.clock",
                                    title: "Занятий нет",
                                    subtitle: "Свободный день без уроков"
                                )
                                .listRowBackground(Color.clear)
                            }
                            ForEach(Array(lessons.enumerated()), id: \.offset) { index, lesson in
                                NavigationLink { LessonView(lesson: lesson) } label: { ScheduleCard(lesson: lesson, number: index + 1, compact: preferences.compactSchedule).privacyMask(privacy.masksLessons) }
                                    .listRowBackground(palette.surfaceContainerLow)
                            }
                        } header: {
                            Text(capitalizedFirst(dayCaption(date, pattern: "EEEE, d MMMM"))).textCase(nil)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(palette.onSurfaceVariant)
                        }
                        }
                    }
                }
        }
        .expressiveListStyle()
        .background(palette.surface.ignoresSafeArea())
        .navigationTitle("Расписание")
        .refreshable { await diary.refreshWeek() }
        .task(id: diary.student?.id) { await diary.refreshVacations() }
        .sheet(isPresented: $showVacations) { VacationsSheetView() }
    }
}

private struct ScheduleCard: View {
    @Environment(\.colorScheme) private var colorScheme
    let lesson: Lesson
    let number: Int
    var compact = false
    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }
    var body: some View {
        HStack(spacing: 12) {
            Text("\(number)")
                .font(.caption.weight(.bold).monospacedDigit())
                .foregroundStyle(lesson.cancelled ? palette.onSurfaceVariant : palette.onPrimary)
                .frame(width: 28, height: 28)
                .background(lesson.cancelled ? palette.surfaceContainerHigh : palette.primary, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: compact ? 2 : 6) {
                if let begin = lesson.begin_time {
                    Text([begin, lesson.end_time].compactMap { $0 }.joined(separator: " – "))
                        .font(.caption.monospacedDigit().weight(.medium))
                        .foregroundStyle(palette.onSurfaceVariant)
                }
                Text(lesson.subject_name ?? "Занятие").font(.headline)
                    .strikethrough(lesson.cancelled).fixedSize(horizontal: false, vertical: true)
                TimelineView<PeriodicTimelineSchedule, AnyView>(.periodic(from: .now, by: 30)) { context in
                    AnyView(Group {
                        if lesson.isOngoing(at: context.date) {
                            Label("Идёт сейчас", systemImage: "clock.fill").font(.caption.weight(.semibold)).foregroundStyle(palette.primary)
                        }
                    })
                }
                if lesson.isControlWork {
                    Label(lesson.lessonFormName ?? "Контрольная работа", systemImage: "doc.text")
                        .font(.caption.weight(.semibold)).foregroundStyle(.orange)
                }
                if !compact, let topic = lesson.topic, !topic.isEmpty {
                    Text(topic).font(.caption).foregroundStyle(palette.onSurfaceVariant).lineLimit(2)
                }
                if !compact, let teacher = lesson.teacherName, !teacher.isEmpty {
                    Text(teacher).font(.subheadline).foregroundStyle(palette.onSurfaceVariant)
                }
                HStack(spacing: 12) {
                    if let room = lesson.room_name, !room.isEmpty { Label(room, systemImage: "door.left.hand.closed") }
                    if let count = lesson.homeworkCount, count > 0 { Label("ДЗ · \(count)", systemImage: "book") }
                    if lesson.cancelled { Text("Отменено").foregroundStyle(.red) }
                }.font(.caption).foregroundStyle(palette.onSurfaceVariant)
                if !compact, let preview = lesson.homeworkPreview, !preview.isEmpty {
                    Text("ДЗ: \(preview)").font(.caption).foregroundStyle(palette.onSurfaceVariant).lineLimit(3)
                }
            }.padding(.vertical, compact ? 0 : 5)
            Spacer(minLength: 0)
            if let mark = lesson.marks.first, let value = mark.value, !value.isEmpty {
                let colors = ExpressivePalette.markColors(for: value, scheme: colorScheme)
                VStack(spacing: 2) {
                    Text(value).font(.subheadline.bold()).foregroundStyle(colors.fg)
                    if let weight = mark.weight, weight > 1 { Text("×\(weight, specifier: "%.1f")").font(.caption2).foregroundStyle(colors.fg) }
                }
                .frame(minWidth: 32, minHeight: 32)
                .background(colors.bg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityLabel("Оценка \(value)")
            }
        }
    }
}

struct HomeworkListView: View {
    @EnvironmentObject var diary: Diary
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var privacy = PrivacyModeStore.shared
    @AppStorage(StudyPreferences.key) private var preferencesData = Data()
    @State private var selectedTab: HomeworkTab = .tomorrow
    @State private var didLoadInitialTab = false

    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }
    private var preferences: StudyPreferences { StudyPreferences.decode(preferencesData) }
    private var todayKey: String { SchoolWeek.key(Date()) }
    private var tomorrowKey: String { SchoolWeek.key(Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()) }

    var body: some View {
        List {
            tabsRow
                .padding(.vertical, 4)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            if diary.weekRequest == nil || diary.loadedHomework != diary.weekRequest {
                if let error = diary.error, diary.student == nil { Text(error).foregroundStyle(.red) }
                else { HStack(spacing: 10) { ProgressView(); Text("Загрузка заданий").foregroundStyle(.secondary) } }
            } else if let error = diary.homeworkListError {
                PlannerProblem(message: "Задания не загрузились. \(error)", retry: diary.refreshWeek)
            } else {
                homeworkSections
            }
        }
        .expressiveListStyle()
        .background(palette.surface.ignoresSafeArea())
        .navigationTitle("Задания")
        .refreshable { await diary.refreshWeek() }
        .onAppear {
            if !didLoadInitialTab {
                selectedTab = preferences.homeworkDefaultTab
                didLoadInitialTab = true
            }
        }
    }

    private var tabsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(preferences.homeworkTabsOrder) { tab in
                    let active = selectedTab == tab
                    Button {
                        withAnimation(.easeInOut(duration: 0.15)) { selectedTab = tab }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: tab.icon).font(.caption2)
                            Text(tab.rawValue).font(.caption.weight(.semibold))
                        }
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(active ? palette.primary : palette.surfaceContainerLow, in: Capsule())
                        .foregroundStyle(active ? palette.onPrimary : palette.onSurfaceVariant)
                        .overlay { Capsule().strokeBorder(palette.primary.opacity(active ? 0 : 0.25), lineWidth: 1) }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(active ? .isSelected : [])
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 2)
        }
        .listRowInsets(EdgeInsets())
    }

    @ViewBuilder private var homeworkSections: some View {
        let items = filtered(diary.homeworks)
        let grouped = Dictionary(grouping: items, by: { $0.dueDay ?? "" })
        let keys = grouped.keys.sorted { lhs, rhs in
            if lhs.isEmpty { return false }
            if rhs.isEmpty { return true }
            return selectedTab == .past ? lhs > rhs : lhs < rhs
        }
        if items.isEmpty {
            emptyState
                .listRowBackground(Color.clear)
        } else {
            ForEach(keys, id: \.self) { key in
                Section(sectionTitle(key)) {
                    links(grouped[key] ?? [])
                }.textCase(nil)
            }
        }
    }

    private var emptyState: some View {
        let title: String
        let subtitle: String
        switch selectedTab {
        case .today: title = "На сегодня заданий нет"; subtitle = "Можно отдохнуть или заглянуть в «На завтра»."
        case .tomorrow: title = "На завтра заданий нет"; subtitle = "Новые задания появятся, когда учителя их зададут."
        case .all: title = "Домашние задания отсутствуют"; subtitle = "За ближайшие недели заданий не нашлось."
        case .past: title = "Заданий за прошлые дни не найдено"; subtitle = "Здесь появятся задания с истёкшим сроком."
        case .active: title = "Активных заданий нет"; subtitle = "Всё выполнено — так держать!"
        case .digital: title = "Заданий с ЦДЗ не найдено"; subtitle = "Цифровые задания появятся здесь."
        }
        return ExpressiveEmptyState(icon: selectedTab.icon, title: title, subtitle: subtitle)
    }

    private func sectionTitle(_ key: String) -> String {
        if key.isEmpty { return "Срок не указан" }
        if key == todayKey { return "Сегодня" }
        if key == tomorrowKey { return "Завтра" }
        if let date = SchoolWeek.date(fromKey: key) {
            return capitalizedFirst(dayCaption(date, pattern: "EEEE, d MMMM"))
        }
        return key
    }

    private func filtered(_ source: [Homework]) -> [Homework] {
        let visible = preferences.visibleHomeworks(source)
        switch selectedTab {
        case .today: return visible.filter { $0.dueDay == todayKey }
        case .tomorrow: return visible.filter { $0.dueDay == tomorrowKey }
        case .all: return visible
        case .past: return visible.filter { item in
            guard let due = item.dueDay, !due.isEmpty else { return false }
            return due < todayKey
        }
        case .active: return visible.filter { $0.is_done != true }
        case .digital: return visible.filter { $0.materials_amount?.hasDigital == true }
        }
    }

    private func links(_ items: [Homework]) -> some View {
        ForEach(Array(items.enumerated()), id: \.offset) { _, item in
            NavigationLink { HomeworkView(homework: item) } label: { HomeworkRow(homework: item).privacyMask(privacy.masksHomework) }
        }
    }
}
