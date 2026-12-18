import SwiftUI

/// Профиль в стиле веб-МЭШ: шапка с учеником и плитки сервисов,
/// а не длинный серый Form.
struct ProfileView: View {
    @EnvironmentObject var diary: Diary
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var privacy = PrivacyModeStore.shared
    @Binding var pendingUpdate: AppRelease?
    @Binding var updateMessage: String?
    @State private var avatarURL: URL?

    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }
    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                profileHeader

                section("Учёба и экзамены") {
                    tile("ЦДЗ", subtitle: "Проверочные и тесты", icon: "checklist", tint: .green) {
                        CdzEntryView()
                    }
                    tile("Электронная тетрадь", subtitle: "Работы и файлы", icon: "book.closed", tint: .blue) {
                        WorkbookView()
                    }
                    if diary.region.isCollege {
                        tile("Зачётная книжка", subtitle: "СПО", icon: "book.closed", tint: palette.primary) {
                            GradebookView(diary: diary)
                        }
                    }
                    tile("Экзамены", subtitle: "ОГЭ, ЕГЭ, диагностики", icon: "graduationcap", tint: .orange) {
                        ResultsView()
                    }
                    tile("Подготовка", subtitle: "К ОГЭ и ЕГЭ", icon: "target", tint: .pink) {
                        ExamPrepScreen()
                    }
                    tile("Гибкие навыки", subtitle: "Диагностика", icon: "sparkles", tint: .purple) {
                        SoftSkillsView(diary: diary)
                    }
                    tile("Посещаемость", subtitle: "Пропуски и опоздания", icon: "checkmark.circle", tint: .green) {
                        AttendanceScreen()
                    }
                    tile("Проходы", subtitle: "Время входа и выхода", icon: "door.left.hand.open", tint: .teal) {
                        VisitsView()
                    }
                }

                section("Профиль и сервисы") {
                    tile(diary.region.isCollege ? "Студенческий" : "Карточка", subtitle: "Ученика и QR", icon: "person.text.rectangle", tint: palette.primary) {
                        StudentCardView()
                    }
                    tile("Лента событий", subtitle: "Оценки, задания, комментарии", icon: "bell", tint: .orange) { EventsFeedView() }
                    tile("Портфолио", subtitle: "Достижения и олимпиады", icon: "trophy", tint: .yellow) { PortfolioView() }
                    tile("Одноклассники", subtitle: "Список класса", icon: "person.3", tint: .blue) { ClassmatesView() }
                    tile("Рейтинг", subtitle: "Место в классе", icon: "chart.bar", tint: .indigo) { RankOverviewView() }
                    tile("Кружки", subtitle: "Мои и каталог", icon: "figure.gymnastics", tint: .mint) { CirclesScreen() }
                    tile("Подарки", subtitle: "И звёзды", icon: "gift", tint: .pink) { GiftsView() }
                    tile("Турниры", subtitle: "Задания за звёзды", icon: "medal", tint: .purple) { TournamentsView() }
                    tile("Уровень", subtitle: "Звёзды и награды", icon: "star.circle", tint: .orange) { GameProfileView() }
                    tile("Питание", subtitle: "Баланс и заказы", icon: "fork.knife", tint: .green) { MealsScreen() }
                }

                settingsCard
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background { ExpressiveWallpaperBackground() }
        .navigationTitle("Профиль")
        .onTapGesture(count: 2) { privacy.showSheet = true }
        .task(id: "\(diary.student?.id ?? 0)/\(diary.currentStudentGeneration)/\(diary.currentSessionGeneration)/\(diary.avatarRevision)") { await reloadAvatar() }
    }

    private var initials: String { ProfileNameSettings.initials(for: diary.student) }

    private var profileHeader: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 14) {
                NavigationLink { AvatarSettingsView() } label: {
                        Circle()
                            .fill(palette.primary)
                            .frame(width: 66, height: 66)
                            .overlay {
                                AsyncImage(url: avatarURL) { phase in
                                    if let image = phase.image {
                                        image.resizable().scaledToFill().frame(width: 66, height: 66).clipShape(Circle())
                                    } else {
                                        Text(initials).font(.title3.bold()).foregroundStyle(palette.onPrimary)
                                    }
                                }
                            }
                            .overlay { Circle().stroke(.white.opacity(0.5), lineWidth: 1) }
                            .privacyMask(privacy.masksName)
                            .overlay(alignment: .bottomTrailing) {
                                Image(systemName: "camera.fill")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(palette.onPrimary)
                                    .frame(width: 20, height: 20)
                                    .background(palette.primary, in: Circle())
                                    .overlay { Circle().stroke(.white, lineWidth: 1.5) }
                            }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Изменить аватар")

                    VStack(alignment: .leading, spacing: 3) {
                        Text(ProfileNameSettings.effective(for: diary.student))
                            .font(.title3.bold())
                            .foregroundStyle(.primary)
                            .privacyMask(privacy.masksName)
                        if let grade = diary.student?.class_name, !grade.isEmpty {
                            Text(grade).font(.subheadline).foregroundStyle(.secondary)
                                .privacyMask(privacy.masksSchool)
                        }
                        Text(diary.region.shortName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .privacyMask(privacy.masksSchool)
                    }
                Spacer(minLength: 0)
            }

            HStack(spacing: 8) {
                Label("Профиль", systemImage: "person.fill")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(palette.primary.opacity(0.14), in: Capsule())
                    .foregroundStyle(palette.primary)
                Text("Личные данные и настройки")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private func reloadAvatar() async {
        let owner = diary.student?.id
        let session = diary.currentSessionGeneration
        avatarURL = nil
        guard owner != nil else { return }
        let avatars = (try? await diary.loadAvatars()) ?? []
        guard diary.student?.id == owner, diary.currentSessionGeneration == session, !Task.isCancelled else { return }
        avatarURL = avatars.first(where: \.isDefault)?.resolvedURL
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title.uppercased())
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
                .padding(.leading, 4)
            LazyVGrid(columns: columns, spacing: 12, content: content)
        }
    }

    private func tile<Destination: View>(
        _ title: String, subtitle: String, icon: String, tint: Color,
        @ViewBuilder destination: () -> Destination
    ) -> some View {
        NavigationLink { destination() } label: {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: icon)
                    .font(.title3)
                    .foregroundStyle(tint)
                    .frame(width: 38, height: 38)
                    .background(tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 2)
            }
            .frame(maxWidth: .infinity, minHeight: 118, alignment: .leading)
            .padding(14)
            .background(palette.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var settingsLinksPrimary: some View {
        Group {
            NavigationLink("Приватность (скрытие данных)") { PrivacySettingsInlineView() }
                .font(.subheadline)
            NavigationLink("Настройки и уведомления") { SettingsView() }
                .font(.subheadline)
            NavigationLink("Внешний вид и обои") { AppearanceSettingsView() }
                .font(.subheadline)
            NavigationLink("Шрифт и масштаб текста") { TypographySettingsView() }
                .font(.subheadline)
            NavigationLink("Иконка приложения") { AppIconSettingsView() }
                .font(.subheadline)
            NavigationLink("Своё имя в профиле") { ProfileIdentitySettingsView() }
                .font(.subheadline)
        }
    }

    private var settingsLinksMore: some View {
        Group {
            NavigationLink("Учёба и стартовый экран") { StudySettingsView() }
                .font(.subheadline)
            NavigationLink("Главный экран и поиск") { NavigationSettingsView() }
                .font(.subheadline)
            NavigationLink("Обучение и тур по приложению") { OnboardingSettingsView() }
                .font(.subheadline)
            NavigationLink("Сборки и обновления") { ReleasesView() }
                .font(.subheadline)
            NavigationLink("Память и кеш") { StorageSettingsView() }
                .font(.subheadline)
            NavigationLink("HTTP-ошибки и скриншоты") { HttpErrorLogView() }
                .font(.subheadline)
            NavigationLink("Диагностика сети") { NetworkDiagnosticsView() }
                .font(.subheadline)
            NavigationLink("ИИ-помощник для ЦДЗ") { AiSettingsView() }
                .font(.subheadline)
        }
    }

    private var settingsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Настройки и аккаунт")
                .font(.headline)

            if diary.students.count > 1 {
                Picker("Ученик", selection: Binding(
                    get: { diary.student?.id ?? 0 },
                    set: { diary.selectStudent(id: $0) }
                )) {
                    ForEach(diary.students) { Text($0.title).tag($0.id) }
                }
                .pickerStyle(.menu)
            }

            settingsLinksPrimary
            settingsLinksMore

            if let error = diary.error { Text(error).font(.caption).foregroundStyle(.red) }
            if diary.offline {
                Label("Нет сети — показаны сохранённые данные", systemImage: "wifi.slash")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 10) {
                Button("Обновить") {
                    Task {
                        if diary.student == nil { try? await diary.loadProfile() } else { await diary.refresh() }
                    }
                }
                .buttonStyle(ExpressiveBounceButtonStyle())

                Button("Проверить обновления") {
                    Task {
                        switch await UpdateChecker.checkDetailed() {
                        case .success(let release):
                            if let release { pendingUpdate = release }
                            else { updateMessage = "Обновлений нет — у вас последняя сборка (\(UpdateChecker.currentVersion))." }
                        case .failure:
                            updateMessage = "Не удалось проверить обновления. Проверьте соединение и попробуйте ещё раз."
                        }
                    }
                }
                .buttonStyle(ExpressiveBounceButtonStyle())
            }

            Button("Выйти", role: .destructive) { diary.logout() }
                .buttonStyle(.borderless)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(palette.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
}
