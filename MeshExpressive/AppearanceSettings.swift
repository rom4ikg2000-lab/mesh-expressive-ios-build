import SwiftUI

// Полный набор настроек внешнего вида и навигации: тема, акцент, AMOLED,
// обои (градиенты с затемнением и размытием), стиль нижней панели и состав
// вкладок, редактор главного экрана.
// Android-эталоны: SettingsScreen.kt (вкладки APPEARANCE), WallpaperPrefs,
// DockSearchOverlay (стили панели), SessionManager.dockTabs.

// MARK: - Обои

enum WallpaperStyle: String, CaseIterable, Identifiable, Codable {
    case none, dawn, ocean, forest, sand, night

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "Без обоев"
        case .dawn: return "Рассвет"
        case .ocean: return "Океан"
        case .forest: return "Лес"
        case .sand: return "Песок"
        case .night: return "Ночь"
        }
    }

    var colors: [Color] {
        switch self {
        case .none: return [.clear, .clear]
        case .dawn: return [Color(hex: 0xFFB199), Color(hex: 0xFFD9A0)]
        case .ocean: return [Color(hex: 0x2193B0), Color(hex: 0x6DD5ED)]
        case .forest: return [Color(hex: 0x134E5E), Color(hex: 0x71B280)]
        case .sand: return [Color(hex: 0xD1916B), Color(hex: 0xF4E2C6)]
        case .night: return [Color(hex: 0x1A1A2E), Color(hex: 0x16213E)]
        }
    }

    var gradient: LinearGradient {
        LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

struct WallpaperSettings: Codable, Equatable {
    var style: WallpaperStyle = .none
    /// 0…0.7 — насколько затемнить фон, чтобы текст оставался читаемым.
    var dim: Double = 0.25
    /// 0…24 — размытие фона.
    var blur: Double = 0

    private static let key = "mesh_wallpaper_v1"

    static func load() -> WallpaperSettings {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode(WallpaperSettings.self, from: data) else {
            return WallpaperSettings()
        }
        return decoded
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }

    var isActive: Bool { style != .none }
}

/// Фон под содержимым: обои + затемнение + размытие.
struct WallpaperBackground: View {
    let settings: WallpaperSettings
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            if settings.isActive {
                settings.style.gradient
                Color.black.opacity(settings.dim)
            } else {
                Color.clear
            }
        }
        .blur(radius: settings.blur)
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

// MARK: - Настройки навигации

struct NavigationSettings: Codable, Equatable {
    var dock: [MeshTab] = MeshTab.defaultDock
    var style: DockStyle = .floating
    var showSearchFab = true

    private static let key = "mesh_navigation_v1"

    static func load() -> NavigationSettings {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode(NavigationSettings.self, from: data) else {
            return NavigationSettings()
        }
        var value = decoded
        value.dock = MeshTab.sanitizeDock(value.dock)
        return value
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
}

// MARK: - Экран внешнего вида

struct AppearanceSettingsView: View {
    @EnvironmentObject var diary: Diary
    @AppStorage("appearance") private var appearance = 0
    @AppStorage("expressive_accent") private var accentRaw = ExpressiveAccent.indigo.rawValue
    @AppStorage("amoled_dark") private var amoledDark = false
    @State private var wallpaper = WallpaperSettings.load()
    @Environment(\.colorScheme) private var colorScheme

    private var palette: ExpressivePalette {
        ExpressivePalette(accent: ExpressiveAccent(rawValue: accentRaw) ?? .indigo, scheme: colorScheme, amoledDark: amoledDark)
    }

    var body: some View {
        Form {
            Section("Тема") {
                Picker("Режим", selection: $appearance) {
                    Text("Как в системе").tag(0)
                    Text("Светлое").tag(1)
                    Text("Тёмное").tag(2)
                }
                Toggle("AMOLED-чёрный в тёмной теме", isOn: $amoledDark)
            }

            Section("Акцент") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), spacing: 10)], spacing: 10) {
                    ForEach(ExpressiveAccent.allCases) { accent in
                        Button {
                            accentRaw = accent.rawValue
                        } label: {
                            VStack(spacing: 6) {
                                Circle()
                                    .fill(accent.primaryColor)
                                    .frame(width: 34, height: 34)
                                    .overlay {
                                        if accentRaw == accent.rawValue {
                                            Image(systemName: "checkmark")
                                                .font(.caption.weight(.bold))
                                                .foregroundStyle(.white)
                                        }
                                    }
                                Text(accent.title).font(.caption2).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(accentRaw == accent.rawValue ? [.isSelected] : [])
                    }
                }
            }

            Section {
                Picker("Обои", selection: $wallpaper.style) {
                    ForEach(WallpaperStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }
                if wallpaper.isActive {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Затемнение: \(Int(wallpaper.dim * 100))%").font(.caption)
                        Slider(value: $wallpaper.dim, in: 0...0.7, step: 0.05)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Размытие: \(Int(wallpaper.blur))").font(.caption)
                        Slider(value: $wallpaper.blur, in: 0...24, step: 1)
                    }
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(wallpaper.style.gradient)
                        .overlay(Color.black.opacity(wallpaper.dim))
                        .blur(radius: min(wallpaper.blur, 12))
                        .frame(height: 90)
                        .overlay(alignment: .bottomLeading) {
                            Text("Предпросмотр").font(.caption.weight(.semibold)).foregroundStyle(.white).padding(10)
                        }
                }
            } header: {
                Text("Обои")
            } footer: {
                Text("Обои рисуются градиентом поверх фона и не мешают читать карточки: затемнение и размытие настраиваются.")
            }

            Section {
                NavigationLink("Снегопад и дождь") { SnowSettingsView() }
                NavigationLink("Палитра из акцента (HCT)") { HctPaletteSettingsView() }
            } header: {
                Text("Атмосфера")
            } footer: {
                Text("Лёгкий снег в шапке, снегопад или метель на фоне, а также свой режим с настройкой количества и скорости.")
            }
        }
        .expressiveListStyle()
        .navigationTitle("Внешний вид")
        .onChange(of: wallpaper) { newValue in newValue.save() }
    }
}

// MARK: - Экран навигации

struct NavigationSettingsView: View {
    @EnvironmentObject var diary: Diary
    @State private var navigation = NavigationSettings.load()
    @State private var confirmReset = false

    private var options: [MeshTab] { MeshTab.dockOptions(college: diary.region.isCollege) }

    var body: some View {
        Form {
            Section("Нижняя панель") {
                ForEach(DockStyle.allCases) { style in
                    Button {
                        navigation.style = style
                        navigation.save()
                    } label: {
                        HStack {
                            Text(style.title).foregroundStyle(.primary)
                            Spacer()
                            if navigation.style == style {
                                Image(systemName: "checkmark").foregroundStyle(.tint)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
                Toggle("Кнопка поиска над панелью", isOn: $navigation.showSearchFab)
            }

            Section {
                ForEach(options) { tab in
                    let selected = navigation.dock.contains(tab)
                    Button {
                        toggle(tab)
                    } label: {
                        HStack {
                            Image(systemName: tab.icon).frame(width: 26).foregroundStyle(selected ? Color.accentColor : .secondary)
                            Text(tab.title).foregroundStyle(.primary)
                            Spacer()
                            if selected {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("Вкладки панели (\(navigation.dock.count) из 5)")
            } footer: {
                Text("Порядок вкладок повторяет порядок выбора. Нужно минимум две.")
            }

            Section {
                NavigationLink("Порядок блоков главной") { DashboardEditorView() }
                Button("Сбросить навигацию") { confirmReset = true }
                    .foregroundStyle(Color(hex: 0xC62828))
            }
        }
        .expressiveListStyle()
        .navigationTitle("Главный экран и поиск")
        .confirmationDialog("Вернуть стандартную панель?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Сбросить", role: .destructive) {
                navigation = NavigationSettings()
                navigation.save()
            }
            Button("Отмена", role: .cancel) {}
        }
        .onChange(of: navigation) { newValue in
            newValue.save()
            DockStyle.current = newValue.style
        }
    }

    private func toggle(_ tab: MeshTab) {
        var dock = navigation.dock
        if let index = dock.firstIndex(of: tab) {
            guard dock.count > 2 else { return }
            dock.remove(at: index)
        } else {
            guard dock.count < 5 else { return }
            dock.append(tab)
        }
        navigation.dock = MeshTab.sanitizeDock(dock)
        navigation.save()
    }
}
