import SwiftUI

// Порт режима скрытия личных данных из Android:
// data/model/PrivacyModeConfig.kt и ui/components/PrivacyModeComponents.kt.
// Двойной тап по имени в профиле открывает шторку, при включённом режиме
// категории (имя, школа, уроки, ДЗ, оценки) размываются, а сверху висит
// кнопка быстрого отключения.

enum PrivacyCategory: String, CaseIterable, Identifiable, Codable {
    case name, school, lessons, homework, marks
    var id: String { rawValue }

    var title: String {
        switch self {
        case .name: return "Имя и аватар"
        case .school: return "Школа и класс"
        case .lessons: return "Уроки и расписание"
        case .homework: return "Домашние задания"
        case .marks: return "Оценки и средний балл"
        }
    }

    var icon: String {
        switch self {
        case .name: return "person.crop.circle"
        case .school: return "building.columns"
        case .lessons: return "calendar"
        case .homework: return "checklist"
        case .marks: return "star.fill"
        }
    }
}

enum PrivacyPreset: String, CaseIterable, Identifiable, Codable {
    case profileOnly, studyOnly, hideAll
    var id: String { rawValue }

    var title: String {
        switch self {
        case .profileOnly: return "Только профиль"
        case .studyOnly: return "Только учёба"
        case .hideAll: return "Скрыть всё"
        }
    }

    var subtitle: String {
        switch self {
        case .profileOnly: return "Имя и школа"
        case .studyOnly: return "Уроки, ДЗ и оценки"
        case .hideAll: return "Все категории"
        }
    }
}

struct PrivacyModeConfig: Codable, Equatable {
    var isEnabled = false
    var hideName = true
    var hideSchool = true
    var hideLessons = false
    var hideHomework = false
    var hideMarks = false

    var selectedCategoryCount: Int {
        [hideName, hideSchool, hideLessons, hideHomework, hideMarks].filter { $0 }.count
    }

    var activePreset: PrivacyPreset? {
        if hideName && hideSchool && !hideLessons && !hideHomework && !hideMarks { return .profileOnly }
        if !hideName && !hideSchool && hideLessons && hideHomework && hideMarks { return .studyOnly }
        if hideName && hideSchool && hideLessons && hideHomework && hideMarks { return .hideAll }
        return nil
    }

    func isCategoryEnabled(_ category: PrivacyCategory) -> Bool {
        switch category {
        case .name: return hideName
        case .school: return hideSchool
        case .lessons: return hideLessons
        case .homework: return hideHomework
        case .marks: return hideMarks
        }
    }

    func masks(_ category: PrivacyCategory) -> Bool { isEnabled && isCategoryEnabled(category) }

    mutating func setCategory(_ category: PrivacyCategory, hidden: Bool) {
        switch category {
        case .name: hideName = hidden
        case .school: hideSchool = hidden
        case .lessons: hideLessons = hidden
        case .homework: hideHomework = hidden
        case .marks: hideMarks = hidden
        }
        if hidden { isEnabled = true }
        else if selectedCategoryCount == 0 { isEnabled = false }
    }

    mutating func setEnabled(_ enabled: Bool) {
        if !enabled { isEnabled = false; return }
        if selectedCategoryCount == 0 { hideName = true; hideSchool = true }
        isEnabled = true
    }

    mutating func apply(_ preset: PrivacyPreset) {
        switch preset {
        case .profileOnly:
            self = PrivacyModeConfig(isEnabled: true, hideName: true, hideSchool: true, hideLessons: false, hideHomework: false, hideMarks: false)
        case .studyOnly:
            self = PrivacyModeConfig(isEnabled: true, hideName: false, hideSchool: false, hideLessons: true, hideHomework: true, hideMarks: true)
        case .hideAll:
            self = PrivacyModeConfig(isEnabled: true, hideName: true, hideSchool: true, hideLessons: true, hideHomework: true, hideMarks: true)
        }
    }
}

final class PrivacyModeStore: ObservableObject {
    static let shared = PrivacyModeStore()
    private static let key = "mesh_privacy_mode_v1"

    @Published var config: PrivacyModeConfig {
        didSet {
            if let data = try? JSONEncoder().encode(config) { UserDefaults.standard.set(data, forKey: Self.key) }
        }
    }
    /// Открыть шторку настроек приватности из любого экрана.
    @Published var showSheet = false

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.key), let decoded = try? JSONDecoder().decode(PrivacyModeConfig.self, from: data) {
            config = decoded
        } else {
            config = PrivacyModeConfig()
        }
    }

    func setEnabled(_ enabled: Bool) { var next = config; next.setEnabled(enabled); config = next }
    func setCategory(_ category: PrivacyCategory, hidden: Bool) { var next = config; next.setCategory(category, hidden: hidden); config = next }
    func apply(_ preset: PrivacyPreset) { var next = config; next.apply(preset); config = next }
    func disable() { var next = config; next.isEnabled = false; config = next }

    var masksName: Bool { config.masks(.name) }
    var masksSchool: Bool { config.masks(.school) }
    var masksLessons: Bool { config.masks(.lessons) }
    var masksHomework: Bool { config.masks(.homework) }
    var masksMarks: Bool { config.masks(.marks) }
}

// MARK: - Модификатор размытия

private struct PrivacyMaskModifier: ViewModifier {
    let masked: Bool
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        if masked {
            content
                .blur(radius: 7)
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color(uiColor: .secondarySystemBackground).opacity(colorScheme == .dark ? 0.25 : 0.35))
                        .allowsHitTesting(false)
                }
                .clipped()
                .accessibilityHidden(true)
        } else {
            content
        }
    }
}

extension View {
    /// Размывает содержимое, если категория приватности включена.
    func privacyMask(_ masked: Bool) -> some View {
        modifier(PrivacyMaskModifier(masked: masked))
    }
}

/// Наблюдает за PrivacyModeStore в обычных вьюхах без EnvironmentObject:
/// так модификатор работает в любом месте дерева, включая тесты и превью.
struct PrivacyAware<Content: View>: View {
    @ObservedObject private var privacy = PrivacyModeStore.shared
    private let content: (PrivacyModeConfig) -> Content

    init(@ViewBuilder content: @escaping (PrivacyModeConfig) -> Content) {
        self.content = content
    }

    var body: some View { content(privacy.config) }
}

// MARK: - Быстрое отключение

struct PrivacyQuickOffButton: View {
    @ObservedObject private var privacy = PrivacyModeStore.shared
    @Environment(\.colorScheme) private var colorScheme
    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }

    var body: some View {
        if privacy.config.isEnabled {
            Button {
                privacy.disable()
            } label: {
                Label("Приватность включена · выключить", systemImage: "eye.slash.fill")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay { Capsule().strokeBorder(palette.primary.opacity(0.35), lineWidth: 0.8) }
                    .foregroundStyle(palette.primary)
                    .shadow(color: .black.opacity(0.15), radius: 8, y: 3)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Выключить режим приватности")
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}

// MARK: - Шторка настроек

struct PrivacyModeSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            PrivacySheetContent()
                .navigationTitle("Приватность")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) { Button("Готово") { dismiss() }.fontWeight(.semibold) }
                }
        }
    }
}

/// Встроенный вариант для настроек профиля (без собственного NavigationStack).
struct PrivacySettingsInlineView: View {
    var body: some View {
        PrivacySheetContent()
            .navigationTitle("Приватность")
            .navigationBarTitleDisplayMode(.inline)
    }
}

private struct PrivacySheetContent: View {
    @ObservedObject private var privacy = PrivacyModeStore.shared
    @Environment(\.colorScheme) private var colorScheme
    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }

    var body: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 12) {
                            Image(systemName: "eye.slash.fill")
                                .font(.title3)
                                .foregroundStyle(palette.primary)
                                .frame(width: 42, height: 42)
                                .background(palette.primary.opacity(0.14), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Режим скрытия данных").font(.headline)
                                Text("Для скриншотов и показа экрана: личное размывается, а данные остаются на месте.")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Toggle("Включить режим", isOn: Binding(
                            get: { privacy.config.isEnabled },
                            set: { privacy.setEnabled($0) }
                        ))
                        .tint(palette.primary)
                    }
                    .padding(16)
                    .background(palette.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 22, style: .continuous))

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Быстрые пресеты").font(.subheadline.weight(.semibold))
                        HStack(spacing: 8) {
                            ForEach(PrivacyPreset.allCases) { preset in
                                let active = privacy.config.activePreset == preset
                                Button {
                                    privacy.apply(preset)
                                } label: {
                                    VStack(spacing: 2) {
                                        Text(preset.title).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                                        Text(preset.subtitle).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10).padding(.horizontal, 6)
                                    .background(active ? palette.primary.opacity(0.16) : palette.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(active ? palette.primary : Color.clear, lineWidth: 1.2) }
                                    .foregroundStyle(active ? palette.primary : .primary)
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(active ? .isSelected : [])
                            }
                        }
                    }

                    VStack(spacing: 0) {
                        ForEach(Array(PrivacyCategory.allCases.enumerated()), id: \.element) { index, category in
                            HStack(spacing: 12) {
                                Image(systemName: category.icon)
                                    .foregroundStyle(palette.primary)
                                    .frame(width: 30)
                                Text(category.title).font(.subheadline)
                                Spacer()
                                Toggle("", isOn: Binding(
                                    get: { privacy.config.isCategoryEnabled(category) },
                                    set: { privacy.setCategory(category, hidden: $0) }
                                ))
                                .labelsHidden()
                                .tint(palette.primary)
                            }
                            .padding(.vertical, 12)
                            if index < PrivacyCategory.allCases.count - 1 { Divider() }
                        }
                    }
                    .padding(.horizontal, 16)
                    .background(palette.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 22, style: .continuous))

                    Text("Подсказка: двойной тап по имени в профиле открывает эту шторку. Пока режим включён, сверху экрана есть кнопка быстрого отключения.")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                .padding(16)
            }
            .background(palette.surface.ignoresSafeArea())
    }
}
