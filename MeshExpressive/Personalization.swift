import SwiftUI
import UIKit
import CoreText

// Порт кастомизации из Android: шрифты приложения (ui/theme/AppFonts.kt,
// FontPickerDialog.kt), кастомное отображаемое имя (customDisplayName) и
// смена иконки приложения (util/AppIconManager.kt).

// MARK: - Шрифты

struct AppFontOption: Identifiable, Equatable {
    let id: String
    let title: String
    let subtitle: String
    let postScriptName: String?

    var isSystem: Bool { postScriptName == nil }
}

enum AppTypography {
    static let fontKey = "app_font_id"
    static let scaleKey = "app_font_scale"

    static let options: [AppFontOption] = [
        AppFontOption(id: "SYSTEM", title: "Системный", subtitle: "Стандартный шрифт устройства", postScriptName: nil),
        AppFontOption(id: "NUNITO", title: "Nunito", subtitle: "Мягкий округлый гротеск", postScriptName: "Nunito-ExtraLight"),
        AppFontOption(id: "NOTHING_NDOT", title: "Nothing Ndot", subtitle: "Точечный матричный с кириллицей", postScriptName: "Ndot77JPExtended"),
        AppFontOption(id: "JETBRAINS_MONO", title: "JetBrains Mono", subtitle: "Моноширинный терминальный", postScriptName: "JetBrainsMono-Regular"),
        AppFontOption(id: "INTER", title: "Inter", subtitle: "Чистый экранный гротеск", postScriptName: "Inter-Regular"),
        AppFontOption(id: "MANROPE", title: "Manrope", subtitle: "Современный геометрический", postScriptName: "Manrope-ExtraLight"),
        AppFontOption(id: "MONTSERRAT", title: "Montserrat", subtitle: "Выразительный геометрический", postScriptName: "Montserrat-Thin"),
        AppFontOption(id: "RUBIK", title: "Rubik", subtitle: "Дружелюбный полуокруглый", postScriptName: "Rubik-Light"),
        AppFontOption(id: "COMFORTAA", title: "Comfortaa", subtitle: "Плавный округлый", postScriptName: "Comfortaa-Regular"),
        AppFontOption(id: "OSWALD", title: "Oswald", subtitle: "Узкий акцентный", postScriptName: "Oswald-Regular"),
        AppFontOption(id: "PLAYFAIR_DISPLAY", title: "Playfair Display", subtitle: "Классическая антиква с засечками", postScriptName: "PlayfairDisplay-Regular"),
        AppFontOption(id: "CAVEAT", title: "Caveat", subtitle: "Рукописный стиль", postScriptName: "Caveat-Regular"),
        AppFontOption(id: "UNBOUNDED", title: "Unbounded", subtitle: "Широкий современный гротеск", postScriptName: "Unbounded-Regular"),
        AppFontOption(id: "JOST", title: "Jost", subtitle: "Геометрический в духе Futura", postScriptName: "Jost-Regular"),
        AppFontOption(id: "FIRA_SANS", title: "Fira Sans", subtitle: "Гуманистический гротеск", postScriptName: "FiraSans-Regular"),
        AppFontOption(id: "TEKTUR", title: "Tektur", subtitle: "Техничный акцентный", postScriptName: "Tektur-Regular")
    ]

    static var selectedID: String {
        get { UserDefaults.standard.string(forKey: fontKey) ?? "SYSTEM" }
        set { UserDefaults.standard.set(newValue, forKey: fontKey) }
    }

    static var selected: AppFontOption {
        options.first { $0.id == selectedID } ?? options[0]
    }

    /// Масштаб текста 0.85…1.30, шаг 0.05.
    static var scale: Double {
        get {
            let raw = UserDefaults.standard.double(forKey: scaleKey)
            return raw > 0 ? min(max(raw, 0.85), 1.30) : 1.0
        }
        set { UserDefaults.standard.set(min(max(newValue, 0.85), 1.30), forKey: scaleKey) }
    }

    static var dynamicTypeSize: DynamicTypeSize {
        switch scale {
        case ..<0.87: return .small
        case ..<0.93: return .medium
        case ..<1.03: return .large
        case ..<1.11: return .xLarge
        case ..<1.21: return .xxLarge
        default: return .xxxLarge
        }
    }

    static func baseSize(_ style: Font.TextStyle) -> CGFloat {
        switch style {
        case .largeTitle: return 34
        case .title: return 28
        case .title2: return 22
        case .title3: return 20
        case .headline, .body: return 17
        case .subheadline: return 15
        case .callout: return 16
        case .footnote: return 13
        case .caption: return 12
        case .caption2: return 11
        @unknown default: return 17
        }
    }

    /// Шрифт с учётом выбранного семейства. Для системного — обычный Dynamic Type.
    static func font(_ style: Font.TextStyle, weight: Font.Weight? = nil) -> Font {
        guard let ps = selected.postScriptName else {
            return .system(style, weight: weight ?? (style == .headline ? .semibold : .regular))
        }
        let size = baseSize(style) * CGFloat(scale)
        let base = Font.custom(ps, size: size)
        return weight.map { base.weight($0) } ?? base
    }

    /// Шрифт по умолчанию для всего дерева вьюх (там, где не задан явный .font).
    static var rootFont: Font? {
        guard let ps = selected.postScriptName else { return nil }
        return .custom(ps, size: 17 * CGFloat(scale))
    }

    static func registerBundledFonts() {
        // UIAppFonts из Info.plist регистрирует шрифты при запуске; дополнительная
        // регистрация нужна только для сборок без Info.plist-ключей.
        for option in options {
            guard let ps = option.postScriptName, UIFont(name: ps, size: 12) == nil,
                  let url = Bundle.main.url(forResource: ps, withExtension: nil) ?? Bundle.main.url(forResource: option.id.lowercased(), withExtension: "ttf") else { continue }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }
}

struct TypographySettingsView: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var selectedID = AppTypography.selectedID
    @State private var scale = AppTypography.scale

    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Привет, это пример текста").font(AppTypography.font(.title3, weight: .bold))
                    Text("Так будут выглядеть заголовки, задания и сообщения в приложении.").font(AppTypography.font(.subheadline))
                    Text("Масштаб: \(Int((scale * 100).rounded()))%").font(AppTypography.font(.caption)).foregroundStyle(.secondary)
                }
                .padding(.vertical, 6)
            } header: { Text("Предпросмотр") }

            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Slider(value: $scale, in: 0.85...1.30, step: 0.05) { Text("Масштаб текста") }
                        .onChange(of: scale) { value in AppTypography.scale = value }
                    HStack {
                        Text("Мелкий").font(.caption2).foregroundStyle(.secondary)
                        Spacer()
                        Text("Обычный").font(.caption2).foregroundStyle(.secondary)
                        Spacer()
                        Text("Крупный").font(.caption2).foregroundStyle(.secondary)
                    }
                }
            } header: { Text("Размер текста") } footer: {
                Text("Масштаб действует на весь интерфейс через Dynamic Type. Для некоторых шрифтов размеры подобраны вручную.")
            }

            Section {
                ForEach(AppTypography.options) { option in
                    Button {
                        selectedID = option.id
                        AppTypography.selectedID = option.id
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(option.title)
                                    .font(option.postScriptName.map { .custom($0, size: 17) } ?? .body)
                                    .foregroundStyle(.primary)
                                Text(option.subtitle).font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if selectedID == option.id {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(palette.primary)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } header: { Text("Шрифт приложения") } footer: {
                Text("Шрифты встроены в приложение и работают без сети.")
            }
        }
        .navigationTitle("Шрифт и масштаб")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Кастомное отображаемое имя

enum ProfileNameSettings {
    static let key = "custom_display_name"

    static var custom: String {
        get { UserDefaults.standard.string(forKey: key) ?? "" }
        set {
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { UserDefaults.standard.removeObject(forKey: key) }
            else { UserDefaults.standard.set(trimmed, forKey: key) }
        }
    }

    /// Имя профиля: своё, если задано, иначе из МЭШ.
    static func effective(for student: Student?) -> String {
        let custom = custom
        if !custom.isEmpty { return custom }
        let title = student?.title.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return title.isEmpty ? "Ученик" : title
    }

    /// Имя для приветствия на главной (первое слово своего имени или имя из МЭШ).
    static func greeting(for student: Student?) -> String {
        let custom = custom
        if !custom.isEmpty { return custom.split(separator: " ").first.map(String.init) ?? custom }
        let first = student?.first_name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return first.isEmpty ? "Дневник МЭШ" : "Привет, \(first)!"
    }

    static func initials(for student: Student?) -> String {
        let source = custom.isEmpty ? (student?.title ?? "") : custom
        let parts = source.split(separator: " ").map(String.init)
        let letters = parts.prefix(2).compactMap { $0.first }.map { String($0).uppercased() }.joined()
        return letters.isEmpty ? "М" : letters
    }
}

struct ProfileIdentitySettingsView: View {
    @State private var name = ProfileNameSettings.custom
    @Environment(\.colorScheme) private var colorScheme
    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }

    var body: some View {
        Form {
            Section {
                TextField("Например, Рома", text: $name)
                    .textInputAutocapitalization(.words)
                    .disableAutocorrection(true)
                    .onChange(of: name) { value in ProfileNameSettings.custom = value }
            } header: { Text("Отображаемое имя") } footer: {
                Text("Имя показывается в профиле и приветствии на главной. Оставьте поле пустым, чтобы вернуть имя из МЭШ. Настоящие данные в дневнике не меняются.")
            }
            if !ProfileNameSettings.custom.isEmpty {
                Section {
                    Button("Сбросить имя", role: .destructive) {
                        name = ""
                        ProfileNameSettings.custom = ""
                    }
                }
            }
        }
        .navigationTitle("Своё имя")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Иконка приложения

enum AppIconOption: String, CaseIterable, Identifiable {
    case primary, mono, mesh, college
    var id: String { rawValue }

    var title: String {
        switch self {
        case .primary: return "Expressive"
        case .mono: return "Чёрно-белая"
        case .mesh: return "Обычный МЭШ"
        case .college: return "МЭШ Колледж"
        }
    }

    var subtitle: String {
        switch self {
        case .primary: return "По умолчанию"
        case .mono: return "Минимализм"
        case .mesh: return "Классическая"
        case .college: return "Синяя"
        }
    }

    /// Имя набора в Assets.xcassets; nil — основная иконка.
    var alternateName: String? {
        switch self {
        case .primary: return nil
        case .mono: return "AppIconMono"
        case .mesh: return "AppIconMesh"
        case .college: return "AppIconCollege"
        }
    }

    var colors: [Color] {
        switch self {
        case .primary: return [Color(hex: 0x4F5BD5), Color(hex: 0x6750A4)]
        case .mono: return [Color(hex: 0x2B2B2B), Color(hex: 0x6B6B6B)]
        case .mesh: return [Color(hex: 0x1E5BC6), Color(hex: 0x2B7BE4)]
        case .college: return [Color(hex: 0x0E4C8A), Color(hex: 0x1B8A9C)]
        }
    }
}

enum AppIconManager {
    static var current: AppIconOption {
        guard let name = UIApplication.shared.alternateIconName else { return .primary }
        return AppIconOption.allCases.first { $0.alternateName == name } ?? .primary
    }

    static var isSupported: Bool { UIApplication.shared.supportsAlternateIcons }

    @MainActor static func set(_ option: AppIconOption) async throws {
        guard isSupported else { throw AuthError.unsupported }
        guard UIApplication.shared.alternateIconName != option.alternateName else { return }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            UIApplication.shared.setAlternateIconName(option.alternateName) { error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume(returning: ()) }
            }
        }
    }
}

struct AppIconSettingsView: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var selected = AppIconManager.current
    @State private var message: String?
    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(AppIconOption.allCases) { option in
                        Button {
                            Task { await choose(option) }
                        } label: {
                            VStack(spacing: 10) {
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .fill(LinearGradient(colors: option.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                                    .frame(width: 84, height: 84)
                                    .overlay {
                                        Image(systemName: "book.closed.fill")
                                            .font(.system(size: 34, weight: .semibold))
                                            .foregroundStyle(option == .mono ? Color.white : Color(hex: 0xEDE9FE))
                                    }
                                    .overlay(alignment: .bottomTrailing) {
                                        if selected == option {
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(.title3)
                                                .foregroundStyle(.white, palette.primary)
                                                .padding(4)
                                        }
                                    }
                                VStack(spacing: 2) {
                                    Text(option.title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                                    Text(option.subtitle).font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(palette.surfaceContainerLow, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                            .overlay { RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(selected == option ? palette.primary : Color.clear, lineWidth: 1.5) }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected == option ? .isSelected : [])
                    }
                }
                if let message {
                    Text(message).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                if !AppIconManager.isSupported {
                    Text("На этом устройстве iOS не поддерживает смену иконки (например, из-за ограничений установки).")
                        .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
            }
            .padding(16)
        }
        .background(palette.surface.ignoresSafeArea())
        .navigationTitle("Иконка приложения")
        .navigationBarTitleDisplayMode(.inline)
    }

    @MainActor private func choose(_ option: AppIconOption) async {
        do {
            try await AppIconManager.set(option)
            selected = AppIconManager.current
            message = "Иконка изменена на «\(option.title)»."
        } catch {
            message = "Не удалось сменить иконку: \(error.localizedDescription)"
        }
    }
}
