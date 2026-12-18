import SwiftUI
import PhotosUI
import UIKit

// Полный набор настроек внешнего вида и навигации: тема, акцент, AMOLED,
// обои (градиенты с затемнением и размытием), стиль нижней панели и состав
// вкладок, редактор главного экрана.
// Android-эталоны: SettingsScreen.kt (вкладки APPEARANCE), WallpaperPrefs,
// DockSearchOverlay (стили панели), SessionManager.dockTabs.

// MARK: - Обои

enum WallpaperStyle: String, CaseIterable, Identifiable, Codable {
    case none, dawn, ocean, forest, sand, night, photo

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "Без обоев"
        case .dawn: return "Рассвет"
        case .ocean: return "Океан"
        case .forest: return "Лес"
        case .sand: return "Песок"
        case .night: return "Ночь"
        case .photo: return "Своё фото"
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
        case .photo: return [.clear, .clear]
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
    var photoID: String? = nil

    static let key = "mesh_wallpaper_v1"

    static func decode(_ data: Data) -> WallpaperSettings {
        (try? JSONDecoder().decode(Self.self, from: data)) ?? Self()
    }

    static func load() -> WallpaperSettings {
        decode(UserDefaults.standard.data(forKey: key) ?? Data())
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }

    var isActive: Bool { style != .none }
}

struct ExpressiveWallpaperBackground: View {
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("amoled_dark") private var amoledDark = false
    @AppStorage("expressive_accent") private var accentRaw = ExpressiveAccent.indigo.rawValue
    @AppStorage(WallpaperSettings.key) private var wallpaperData = Data()
    @AppStorage(SnowSettings.key) private var snowData = Data()

    var body: some View {
        let palette = ExpressivePalette(accent: ExpressiveAccent(rawValue: accentRaw) ?? .indigo, scheme: colorScheme, amoledDark: amoledDark)
        ZStack {
            palette.surface
            let wallpaper = WallpaperSettings.decode(wallpaperData)
            if UserDefaults.standard.bool(forKey: "liquid_glass_enabled") && !wallpaper.isActive {
                LiquidGlassBackdrop(palette: palette)
            }
            WallpaperBackground(settings: wallpaper)
            let snow = SnowSettings.decode(snowData)
            if snow.enabled && snow.mode != .header && !snow.overCards {
                SnowfallOverlay(settings: snow).opacity(0.85)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

/// Фон под содержимым: обои + затемнение + размытие.
struct WallpaperBackground: View {
    let settings: WallpaperSettings
    @Environment(\.colorScheme) private var colorScheme
    @State private var photo: UIImage?

    var body: some View {
        ZStack {
            if settings.isActive {
                if settings.style == .photo {
                    if let photo { Image(uiImage: photo).resizable().scaledToFill() }
                } else {
                    settings.style.gradient
                }
                Color.black.opacity(settings.dim)
            } else {
                Color.clear
            }
        }
        .blur(radius: settings.blur)
        .clipped()
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .task(id: settings.photoID) {
            photo = settings.photoID.flatMap { WallpaperPhoto.url(id: $0) }.flatMap { UIImage(contentsOfFile: $0.path) }
        }
    }
}

enum WallpaperPhoto {
    static func url(id: String) -> URL? {
        guard UUID(uuidString: id) != nil,
              let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        return base.appendingPathComponent("wallpaper-\(id).jpg")
    }

    static func save(_ data: Data) throws -> String {
        guard data.count <= 20 * 1024 * 1024, let image = UIImage(data: data),
              let jpeg = AvatarMultipart.jpegData(from: image, maxSide: 1600, quality: 0.82) else { throw AuthError.invalidResponse }
        let id = UUID().uuidString
        guard let url = url(id: id) else { throw AuthError.invalidResponse }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try jpeg.write(to: url, options: .atomic)
        return id
    }
}

// MARK: - Настройки навигации

struct NavigationSettings: Codable, Equatable {
    var dock: [MeshTab] = MeshTab.defaultDock
    var style: DockStyle = .floating
    var showSearchFab = true

    static let key = "mesh_navigation_v1"

    static func decode(_ data: Data) -> NavigationSettings {
        guard var value = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        value.dock = MeshTab.sanitizeDock(value.dock)
        return value
    }

    static func load() -> NavigationSettings {
        decode(UserDefaults.standard.data(forKey: key) ?? Data())
    }

    func resolvedDock(college: Bool) -> [MeshTab] {
        let allowed = Set(MeshTab.dockOptions(college: college))
        return MeshTab.sanitizeDock(dock.filter { allowed.contains($0) })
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
    @AppStorage("expressive_spring_physics") private var springPhysics = true
    @AppStorage("expressive_haptics") private var haptics = true
    @State private var wallpaper = WallpaperSettings.load()
    @State private var wallpaperPhoto: PhotosPickerItem?
    @State private var wallpaperError: String?
    @AppStorage("liquid_glass_enabled") private var liquidGlass = false
    @Environment(\.colorScheme) private var colorScheme

    private var palette: ExpressivePalette {
        ExpressivePalette(accent: ExpressiveAccent(rawValue: accentRaw) ?? .indigo, scheme: colorScheme, amoledDark: amoledDark)
    }

    var body: some View {
        Form {
            Section {
                Picker("Режим", selection: $appearance) {
                    Text("Как в системе").tag(0)
                    Text("Светлое").tag(1)
                    Text("Тёмное").tag(2)
                }
                Toggle("AMOLED-чёрный в тёмной теме", isOn: $amoledDark)
                Toggle("Liquid Glass — стеклянные карточки", isOn: $liquidGlass)
            } header: {
                Text("Тема")
            } footer: {
                Text("Liquid Glass делает карточки полупрозрачными и добавляет цветные блики на фон. Лучше всего смотрится с включёнными обоями.")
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

            Section("Движение и отклик") {
                Toggle("Пружинные анимации", isOn: $springPhysics)
                Toggle("Тактильный отклик", isOn: $haptics)
            }

            Section {
                Picker("Обои", selection: $wallpaper.style) {
                    ForEach(WallpaperStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }
                PhotosPicker(selection: $wallpaperPhoto, matching: .images) {
                    Label("Выбрать своё фото", systemImage: "photo")
                }
                if wallpaper.style == .photo && wallpaper.photoID == nil {
                    Text("Выбери фотографию, чтобы использовать её как фон.").font(.footnote).foregroundStyle(.secondary)
                }
                if let wallpaperError { Text(wallpaperError).font(.footnote).foregroundStyle(.red) }
                if wallpaper.isActive {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Затемнение: \(Int(wallpaper.dim * 100))%").font(.caption)
                        Slider(value: $wallpaper.dim, in: 0...0.7, step: 0.05)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Размытие: \(Int(wallpaper.blur))").font(.caption)
                        Slider(value: $wallpaper.blur, in: 0...24, step: 1)
                    }
                    if wallpaper.style != .photo {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(wallpaper.style.gradient)
                            .overlay(Color.black.opacity(wallpaper.dim))
                            .blur(radius: min(wallpaper.blur, 12))
                            .frame(height: 90)
                            .overlay(alignment: .bottomLeading) {
                                Text("Предпросмотр").font(.caption.weight(.semibold)).foregroundStyle(.white).padding(10)
                            }
                    }
                }
            } header: {
                Text("Обои")
            } footer: {
                Text("Выбери градиент или своё фото и настрой затемнение и размытие фона.")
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
        .onChange(of: wallpaperPhoto) { item in
            guard let item else { return }
            Task {
                do {
                    guard let data = try await item.loadTransferable(type: Data.self) else { throw AuthError.invalidResponse }
                    wallpaper.photoID = try WallpaperPhoto.save(data)
                    wallpaper.style = .photo
                    wallpaperError = nil
                } catch { wallpaperError = "Не удалось сохранить фото. Выбери изображение размером до 20 МБ." }
                wallpaperPhoto = nil
            }
        }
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
                Text("Порядок вкладок повторяет порядок выбора. Нужно минимум две. Если профиль скрыт, поиск останется доступен для перехода к настройкам.")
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
