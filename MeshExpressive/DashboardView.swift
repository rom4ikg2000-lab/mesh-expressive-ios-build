import SwiftUI

struct DashboardView: View {
    @EnvironmentObject var diary: Diary
    @Environment(\.colorScheme) private var scheme
    @ObservedObject private var privacy = PrivacyModeStore.shared
    @AppStorage("expressive_accent") private var accentRaw = ExpressiveAccent.indigo.rawValue
    @AppStorage("amoled_dark") private var amoledDark = false
    @AppStorage(StudyPreferences.key) private var preferencesData = Data()
    @AppStorage(DashboardLayout.key) private var dashboardLayoutData = Data()

    @Binding var selectedTab: Int
    @State private var tomorrowMode = false
    @State private var showVacations = false

    private var palette: ExpressivePalette {
        ExpressivePalette(
            accent: ExpressiveAccent(rawValue: accentRaw) ?? .indigo,
            scheme: scheme,
            amoledDark: amoledDark
        )
    }

    private var initials: String { ProfileNameSettings.initials(for: diary.student) }

    private var overallAverageText: String {
        let nums = diary.scopedSubjects.compactMap {
            Double($0.averageText.replacingOccurrences(of: ",", with: "."))
        }.filter { $0 > 0 }
        guard !nums.isEmpty else { return "—" }
        let avg = nums.reduce(0, +) / Double(nums.count)
        return String(format: "%.2f", avg)
    }

    private var targetDay: Date {
        // Данные diary.lessons/.homeworks загружены на неделю diary.selectedDay,
        // поэтому «сегодня» должно считать от выбранного дня, а не от системных часов.
        tomorrowMode ? (Calendar.current.date(byAdding: .day, value: 1, to: diary.selectedDay) ?? diary.selectedDay) : diary.selectedDay
    }

    private var dayLessons: [Lesson] {
        let key = SchoolWeek.key(targetDay)
        let prefs = StudyPreferences.decode(preferencesData)
        return prefs.visibleLessons(diary.lessons).filter { $0.dayKey == key }
    }

    private var upcomingHomeworks: [Homework] {
        let todayKey = SchoolWeek.key(diary.selectedDay)
        let active = diary.homeworks.filter { $0.is_done != true && ($0.dueDay ?? "9999-99-99") >= todayKey }
        return Array((active.isEmpty ? diary.homeworks.filter { $0.is_done != true } : active).prefix(3))
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                ForEach(dashboardBlocks) { block in
                    blockView(block)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 28)
        }
        .background { ExpressiveWallpaperBackground() }
        .navigationTitle("Главная")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink { DashboardEditorView() } label: {
                    Image(systemName: "rectangle.3.group")
                }
                .accessibilityLabel("Настроить главный экран")
            }
        }
        .refreshable {
            await diary.refresh()
            await diary.refreshWeek()
            await diary.refreshVacations()
            await diary.refreshServices(section: "meals")
        }
        .task(id: diary.student?.id) {
            await diary.refreshVacations()
            if diary.mealBalance == nil {
                await diary.refreshServices(section: "meals")
            }
        }
        .sheet(isPresented: $showVacations) {
            VacationsSheetView()
        }
    }

    // MARK: - Блоки

    private var layout: DashboardLayout { DashboardLayout.decode(dashboardLayoutData) }

    private var dashboardBlocks: [DashboardBlock] {
        layout.visible(college: diary.region.isCollege)
    }

    @ViewBuilder private func blockView(_ block: DashboardBlock) -> some View {
        switch block {
        case .hero: heroCard
        case .kpi: kpiRow
        case .college: collegeRow
        case .schedule: scheduleSection
        case .homework: homeworkSection
        case .meals: mealsBlock
        case .vacations:
            VacationsBannerRow(showSheet: $showVacations)
                .padding(14)
                .background(palette.secondaryContainer, in: ExpressiveShapes.card)
        }
    }

    /// Отдельный блок питания для тех, кто скрыл KPI-строку.
    private var mealsBlock: some View {
        NavigationLink { MealsScreen() } label: {
            HStack(spacing: 12) {
                Image(systemName: "fork.knife")
                    .font(.title3)
                    .foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .background(Color(hex: 0x0288D1), in: Circle())
                VStack(alignment: .leading, spacing: 3) {
                    Text("Питание").font(.headline).foregroundStyle(.primary)
                    if let balance = diary.mealBalance?.balance {
                        Text("Баланс: " + String(format: "%.2f ₽", Double(balance) / 100))
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text("Баланс и заказы").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
            }
            .padding(14)
            .background(palette.surfaceContainerLow, in: ExpressiveShapes.card)
        }
        .buttonStyle(ExpressiveBounceButtonStyle())
    }

    private var heroCard: some View {        HStack(spacing: 16) {
            Text(initials)
                .font(.title2.bold())
                .foregroundStyle(palette.onPrimary)
                .frame(width: 62, height: 62)
                .background(palette.primary, in: Cookie7Shape())
                .privacyMask(privacy.masksName)
            VStack(alignment: .leading, spacing: 6) {
                Text(ProfileNameSettings.greeting(for: diary.student))
                    .font(.title2.bold())
                    .foregroundStyle(.primary)
                    .privacyMask(privacy.masksName)
                let badgeText = [diary.student?.class_name, diary.student?.school?.short_name ?? diary.student?.school?.name]
                    .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                    .joined(separator: " · ")
                if !badgeText.isEmpty {
                    Text(badgeText)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.onPrimaryContainer)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(palette.primary.opacity(0.14), in: Capsule())
                        .lineLimit(1)
                        .privacyMask(privacy.masksSchool)
                }
            }
            Spacer()
        }
        .padding(18)
        .background(palette.primaryContainer, in: ExpressiveShapes.hero)
    }

    private var kpiRow: some View {
        HStack(spacing: 12) {
            Button { selectedTab = 3 } label: {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Ср. балл").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                        Spacer()
                        Image(systemName: "chart.line.uptrend.xyaxis").foregroundStyle(Color(hex: 0x2E7D32))
                    }
                    Text(overallAverageText)
                        .font(.title.bold().monospacedDigit())
                        .foregroundStyle(overallAverageText == "—" ? .primary : Color(hex: 0x2E7D32))
                        .privacyMask(privacy.masksMarks)
                    Text(diary.selectedPeriod?.shortTitle ?? "Текущий период")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(palette.surfaceContainerHigh, in: ExpressiveShapes.card)
            }
            .buttonStyle(ExpressiveBounceButtonStyle())

            NavigationLink { MealsScreen() } label: {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Москвёнок").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                        Spacer()
                        Image(systemName: "fork.knife").foregroundStyle(Color(hex: 0x0288D1))
                    }
                    if let balance = diary.mealBalance?.balance {
                        Text(String(format: "%.2f ₽", Double(balance) / 100))
                            .font(.title2.bold().monospacedDigit())
                            .foregroundStyle(.primary)
                    } else {
                        Text("—")
                            .font(.title.bold())
                            .foregroundStyle(.secondary)
                    }
                    Text("Баланс питания").font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(palette.surfaceContainerHigh, in: ExpressiveShapes.card)
            }
            .buttonStyle(ExpressiveBounceButtonStyle())
        }
    }

    private var collegeRow: some View {
        HStack(spacing: 12) {
            NavigationLink { StudentCardView() } label: {
                HStack(spacing: 10) {
                    Image(systemName: "person.text.rectangle").foregroundStyle(palette.primary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Студенческий").font(.subheadline.bold()).foregroundStyle(.primary)
                        Text("QR и билет").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(14)
                .background(palette.secondaryContainer, in: ExpressiveShapes.card)
            }
            .buttonStyle(ExpressiveBounceButtonStyle())

            NavigationLink { GradebookView(diary: diary) } label: {
                HStack(spacing: 10) {
                    Image(systemName: "book.closed").foregroundStyle(palette.primary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Зачётка").font(.subheadline.bold()).foregroundStyle(.primary)
                        Text(diary.student?.grade_book_number.map { "№ \($0)" } ?? "Аттестация")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(14)
                .background(palette.primaryContainer, in: ExpressiveShapes.card)
            }
            .buttonStyle(ExpressiveBounceButtonStyle())
        }
    }

    private var scheduleSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Расписание").font(.title3.bold())
                Spacer()
                Picker("День", selection: $tomorrowMode) {
                    Text("Сегодня").tag(false)
                    Text("Завтра").tag(true)
                }
                .pickerStyle(.segmented)
                .frame(width: 170)
            }

            if dayLessons.isEmpty {
                ExpressiveEmptyState(
                    icon: "calendar.badge.exclamationmark",
                    title: "Здесь ничего нет",
                    subtitle: tomorrowMode ? "На завтра уроков в расписании нет." : "На сегодня уроков в расписании нет."
                )
            } else {
                VStack(spacing: 2) {
                    ForEach(Array(dayLessons.enumerated()), id: \.offset) { idx, lesson in
                        NavigationLink { LessonView(lesson: lesson) } label: {
                            HStack(spacing: 12) {
                                Text("\(idx + 1)")
                                    .font(.subheadline.bold())
                                    .foregroundStyle(palette.onPrimaryContainer)
                                    .frame(width: 30, height: 30)
                                    .background(palette.primaryContainer, in: Circle())
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(lesson.subject_name ?? "Занятие")
                                        .font(.headline)
                                        .foregroundStyle(.primary)
                                        .strikethrough(lesson.cancelled)
                                    let meta = [
                                        [lesson.begin_time, lesson.end_time].compactMap { $0 }.joined(separator: " – "),
                                        lesson.room_name
                                    ].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
                                    if !meta.isEmpty {
                                        Text(meta).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                if let hw = lesson.homeworkCount, hw > 0 {
                                    Text("ДЗ · \(hw)")
                                        .font(.caption2.bold())
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(palette.primary.opacity(0.14), in: Capsule())
                                        .foregroundStyle(palette.onPrimaryContainer)
                                }
                            }
                            .padding(14)
                            .background(palette.surfaceContainerLow, in: ExpressiveShapes.segment(index: idx, count: dayLessons.count))
                        }
                        .buttonStyle(ExpressiveBounceButtonStyle())
                    }
                }
                .privacyMask(privacy.masksLessons)
            }
        }
    }

    private var homeworkSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Ближайшие задания").font(.title3.bold())
                Spacer()
                Button {
                    selectedTab = 2
                } label: {
                    Text("Все · \(diary.homeworks.count)")
                        .font(.caption.bold())
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(palette.secondaryContainer, in: Capsule())
                        .foregroundStyle(.primary)
                }
            }

            if upcomingHomeworks.isEmpty {
                HStack(spacing: 12) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.title2)
                        .foregroundStyle(palette.onPrimary)
                        .frame(width: 42, height: 42)
                        .background(palette.primary, in: Circle())
                    Text("Активных заданий нет — всё сделано!")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                }
                .padding(16)
                .background(palette.primaryContainer, in: ExpressiveShapes.card)
            } else {
                VStack(spacing: 2) {
                    ForEach(Array(upcomingHomeworks.enumerated()), id: \.offset) { idx, hw in
                        NavigationLink { HomeworkView(homework: hw) } label: {
                            HStack(spacing: 12) {
                                Button {
                                    Task { await diary.setHomeworkDone(hw) }
                                } label: {
                                    Image(systemName: hw.is_done == true ? "checkmark.circle.fill" : "circle")
                                        .font(.title3)
                                        .foregroundStyle(hw.is_done == true ? palette.primary : .secondary)
                                }
                                .buttonStyle(.plain)

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(hw.subject_name ?? "Задание").font(.headline).foregroundStyle(.primary)
                                    if let desc = hw.description {
                                        Text(desc).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                                    }
                                    if let due = hw.dueDay {
                                        Text(readableDate(due)).font(.caption).foregroundStyle(palette.onSurfaceVariant)
                                    }
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                            }
                            .padding(14)
                            .background(palette.surfaceContainerLow, in: ExpressiveShapes.segment(index: idx, count: upcomingHomeworks.count))
                        }
                        .buttonStyle(ExpressiveBounceButtonStyle())
                    }
                }
                .privacyMask(privacy.masksHomework)
            }
        }
    }
}
