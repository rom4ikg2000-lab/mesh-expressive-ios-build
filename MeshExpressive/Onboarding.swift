import SwiftUI

// Первый запуск: короткий тур по интерфейсу с подсветкой меню, профиля и
// нижней панели, плюс повторный показ из настроек.
// Android-эталон: ui/components/OnboardingGuide.kt (SpotlightGuideStep,
// OnboardingGuideOverlay) и SessionManager.onboarding_seen.

// MARK: - Шаги

enum OnboardingAnchor: String, CaseIterable, Codable {
    case menu, profile, dock, dashboard, search, privacy

    /// Направление, в которое смотрит «клюв» подсказки.
    var arrow: OnboardingArrow {
        switch self {
        case .menu: return .topLeft
        case .profile, .privacy: return .topRight
        case .dock, .search: return .bottomCenter
        case .dashboard: return .topLeft
        }
    }

    var icon: String {
        switch self {
        case .menu: return "line.3.horizontal"
        case .profile, .privacy: return "eye.slash"
        case .dock: return "rectangle.3.group"
        case .dashboard: return "house.fill"
        case .search: return "magnifyingglass"
        }
    }
}

enum OnboardingArrow: String, Codable {
    case topLeft, topRight, bottomCenter
}

struct OnboardingStep: Identifiable, Equatable {
    let id: String
    let title: String
    let description: String
    let icon: String
    let anchor: OnboardingAnchor
    let arrow: OnboardingArrow

    init(anchor: OnboardingAnchor, title: String, description: String) {
        self.id = anchor.rawValue
        self.title = title
        self.description = description
        self.icon = anchor.icon
        self.anchor = anchor
        self.arrow = anchor.arrow
    }
}

enum OnboardingContent {
    /// Те же три шага, что в Android, но с формулировками под iOS:
    /// вкладки внизу, профиль справа сверху, все разделы — из профиля.
    static let steps: [OnboardingStep] = [
        OnboardingStep(
            anchor: .menu,
            title: "Все разделы",
            description: "Расписание, задания, оценки, питание и остальные сервисы открываются из вкладок внизу и из профиля справа сверху."
        ),
        OnboardingStep(
            anchor: .profile,
            title: "Профиль и успеваемость",
            description: "В профиле — карточка учащегося, средний балл, гибкие навыки, портфолио и настройки внешнего вида."
        ),
        OnboardingStep(
            anchor: .dock,
            title: "Нижняя панель",
            description: "Панель переключает Главную, Уроки, Задания, Оценки и Профиль одним касанием. Состав вкладок меняется в настройках навигации."
        ),
        OnboardingStep(
            anchor: .dashboard,
            title: "Главная — всё важное сразу",
            description: "Средний балл, баланс питания, уроки на сегодня и ближайшие задания. Лишние блоки можно скрыть в редакторе главного экрана (кнопка с плитками справа сверху)."
        ),
        OnboardingStep(
            anchor: .search,
            title: "Поиск по всему дневнику",
            description: "Кнопка поиска над панелью ищет по предметам, заданиям, урокам и настройкам. Понимает раскладку: «ghbdtn» найдёт «привет»."
        ),
        OnboardingStep(
            anchor: .privacy,
            title: "Режим приватности",
            description: "Двойной тап по имени в профиле открывает шторку скрытия данных: имя, школа, уроки, ДЗ и оценки размываются для скриншотов и показа экрана."
        )
    ]
}

// MARK: - Состояние показа

struct OnboardingState: Codable, Equatable {
    var seen: Bool = false
    /// Сколько раз тур был показан полностью — пригодится в диагностике.
    var completions: Int = 0

    private static let key = "mesh_onboarding_v1"

    static func load() -> OnboardingState {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode(OnboardingState.self, from: data) else {
            return OnboardingState()
        }
        return decoded
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }

    mutating func markCompleted() {
        seen = true
        completions += 1
        save()
    }

    mutating func reset() {
        seen = false
        save()
    }

    /// Тур показываем только при первом входе в дневник.
    static func shouldPresent(state: OnboardingState, hasToken: Bool) -> Bool {
        hasToken && !state.seen
    }
}

// MARK: - Подсветка

/// Прямоугольник подсветки в координатах экрана.
struct SpotlightFrame: Equatable {
    var rect: CGRect
    var cornerRadius: CGFloat

    static let none = SpotlightFrame(rect: .zero, cornerRadius: 0)
}

enum SpotlightGeometry {
    /// Область подсветки для выбранного якоря. Значения по умолчанию
    /// повторяют позиции интерфейса, если реальный прямоугольник ещё не
    /// измерен: меню и профиль в шапке, панель — над нижним краем.
    static func frame(for anchor: OnboardingAnchor, in size: CGSize, safeArea: EdgeInsets) -> SpotlightFrame {
        guard size.width > 0, size.height > 0 else { return .none }
        switch anchor {
        case .menu:
            let side = min(48, size.width * 0.14)
            return SpotlightFrame(
                rect: CGRect(x: 12, y: safeArea.top + 6, width: side, height: side),
                cornerRadius: side / 2
            )
        case .profile:
            let side = min(48, size.width * 0.14)
            return SpotlightFrame(
                rect: CGRect(x: size.width - side - 12, y: safeArea.top + 6, width: side, height: side),
                cornerRadius: side / 2
            )
        case .dock:
            let width = max(0, size.width - 40)
            let height: CGFloat = 64
            return SpotlightFrame(
                rect: CGRect(x: 20, y: size.height - safeArea.bottom - height - 12, width: width, height: height),
                cornerRadius: height / 2
            )
        case .dashboard:
            let width = max(0, size.width - 32)
            return SpotlightFrame(
                rect: CGRect(x: 16, y: safeArea.top + 64, width: width, height: min(150, size.height * 0.22)),
                cornerRadius: 26
            )
        case .search:
            let side: CGFloat = 52
            return SpotlightFrame(
                rect: CGRect(x: size.width - side - 20, y: size.height - safeArea.bottom - 64 - 12 - side - 6, width: side, height: side),
                cornerRadius: side / 2
            )
        case .privacy:
            let side = min(48, size.width * 0.14)
            return SpotlightFrame(
                rect: CGRect(x: size.width - side - 12, y: safeArea.top + 6, width: side, height: side),
                cornerRadius: side / 2
            )
        }
    }

    /// Куда поставить карточку подсказки, чтобы она не перекрывала подсветку.
    static func cardPlacement(for anchor: OnboardingAnchor, spotlight: SpotlightFrame, cardHeight: CGFloat, in size: CGSize, safeArea: EdgeInsets) -> CGPoint {
        let cardWidth = max(240, size.width - 40)
        let x = min(max(20, (size.width - cardWidth) / 2), size.width - cardWidth - 20)
        let below = spotlight.rect.maxY + 16
        let above = spotlight.rect.minY - cardHeight - 16
        let y: CGFloat
        switch anchor {
        case .menu, .profile, .privacy, .dashboard:
            y = below
        case .dock, .search:
            y = max(safeArea.top + 12, above)
        }
        return CGPoint(x: x, y: min(y, size.height - safeArea.bottom - cardHeight - 16))
    }
}

// MARK: - Оверлей

struct OnboardingOverlay: View {
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("expressive_accent") private var accentRaw = ExpressiveAccent.indigo.rawValue
    @AppStorage("amoled_dark") private var amoledDark = false
    @State private var index = 0
    @State private var appeared = false

    var onFinish: () -> Void
    var onSkip: () -> Void

    private var palette: ExpressivePalette {
        ExpressivePalette(accent: ExpressiveAccent(rawValue: accentRaw) ?? .indigo, scheme: colorScheme, amoledDark: amoledDark)
    }

    private var steps: [OnboardingStep] { OnboardingContent.steps }
    private var step: OnboardingStep { steps[min(index, steps.count - 1)] }
    private var isLast: Bool { index >= steps.count - 1 }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let safe = proxy.safeAreaInsets
            let spotlight = SpotlightGeometry.frame(for: step.anchor, in: size, safeArea: safe)
            let cardHeight: CGFloat = 210
            let origin = SpotlightGeometry.cardPlacement(for: step.anchor, spotlight: spotlight, cardHeight: cardHeight, in: size, safeArea: safe)

            ZStack(alignment: .topLeading) {
                dimmer(spotlight: spotlight)
                ring(for: spotlight)
                card(spotlight: spotlight)
                    .frame(width: max(240, size.width - 40), height: cardHeight)
                    .offset(x: origin.x, y: origin.y)
            }
            .frame(width: size.width, height: size.height)
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .onTapGesture { advance() }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Подсказка \(index + 1) из \(steps.count): \(step.title)")
        }
        .ignoresSafeArea()
        .opacity(appeared ? 1 : 0)
        .onAppear {
            withAnimation(.easeOut(duration: 0.25)) { appeared = true }
        }
    }

    private func dimmer(spotlight: SpotlightFrame) -> some View {
        // Затемнение с «дыркой»: используем even-odd fill, чтобы вырез был
        // прозрачным и подсвеченный элемент оставался видимым.
        Path { path in
            path.addRect(CGRect(x: -2000, y: -2000, width: 8000, height: 8000))
            path.addRoundedRect(
                in: spotlight.rect,
                cornerSize: CGSize(width: spotlight.cornerRadius, height: spotlight.cornerRadius)
            )
        }
        .fill(Color.black.opacity(0.62), style: FillStyle(eoFill: true))
        .allowsHitTesting(false)
    }

    private func ring(for spotlight: SpotlightFrame) -> some View {
        RoundedRectangle(cornerRadius: spotlight.cornerRadius, style: .continuous)
            .strokeBorder(palette.primary.opacity(0.9), lineWidth: 2)
            .frame(width: spotlight.rect.width, height: spotlight.rect.height)
            .offset(x: spotlight.rect.minX, y: spotlight.rect.minY)
            .allowsHitTesting(false)
    }

    private func card(spotlight: SpotlightFrame) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: step.icon)
                    .font(.headline)
                    .foregroundStyle(palette.onPrimary)
                    .frame(width: 36, height: 36)
                    .background(palette.primary, in: Circle())
                Text(step.title).font(.headline)
                Spacer()
                Text("\(index + 1)/\(steps.count)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Text(step.description)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                Button("Пропустить") { onSkip() }
                    .font(.footnote)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                Spacer()
                if index > 0 {
                    Button("Назад") { withAnimation(.easeInOut(duration: 0.2)) { index -= 1 } }
                        .font(.subheadline)
                        .buttonStyle(.plain)
                }
                Button(isLast ? "Готово" : "Далее") { advance() }
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(palette.primary, in: Capsule())
                    .foregroundStyle(palette.onPrimary)
                    .buttonStyle(.plain)
            }
        }
        .padding(16)
        .background(palette.surfaceContainerHigh, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(palette.primary.opacity(0.18), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.22), radius: 18, y: 8)
        .accessibilityElement(children: .contain)
    }

    private func advance() {
        if isLast { onFinish() }
        else { withAnimation(.easeInOut(duration: 0.2)) { index += 1 } }
    }
}

// MARK: - Настройки

struct OnboardingSettingsView: View {
    @State private var state = OnboardingState.load()
    @State private var preview = false

    var body: some View {
        Form {
            Section {
                LabeledContent("Тур пройден", value: state.seen ? "Да" : "Нет")
                LabeledContent("Показов до конца", value: String(state.completions))
            } header: {
                Text("Обучение")
            } footer: {
                Text("Тур показывается один раз после первого входа: подсвечивает меню, профиль, нижнюю панель, главный экран, поиск и режим приватности. Его можно пройти заново в любой момент.")
            }

            Section {
                Button("Показать тур") { preview = true }
                Button("Сбросить отметку о прохождении", role: .destructive) {
                    state.reset()
                }
            }
        }
        .navigationTitle("Обучение")
        .fullScreenCover(isPresented: $preview) {
            OnboardingOverlay(
                onFinish: {
                    state.markCompleted()
                    preview = false
                },
                onSkip: { preview = false }
            )
            .background(Color.clear)
        }
    }
}
