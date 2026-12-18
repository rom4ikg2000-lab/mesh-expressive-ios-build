import SwiftUI

// Порт SnowfallOverlay.kt: снег/дождь в шапке, на фоне или «метель»,
// плюс режим с настраиваемым количеством, скоростью, ветром и размером.
// Физика вынесена в чистый Snowfield, чтобы её можно было проверять тестами.

enum SnowMode: String, CaseIterable, Identifiable, Codable {
    case header = "HEADER"
    case background = "BACKGROUND"
    case blizzard = "BLIZZARD"
    case custom = "CUSTOM"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .header: return "Лёгкий в шапке"
        case .background: return "Снегопад на фоне"
        case .blizzard: return "Метель на фоне"
        case .custom: return "Свой режим"
        }
    }

    var poolSize: Int {
        switch self {
        case .header: return 20
        case .background: return 42
        case .blizzard: return 88
        case .custom: return 150
        }
    }
}

enum SnowShape: String, CaseIterable, Identifiable, Codable {
    case circle = "CIRCLE"
    case snowflake = "SNOWFLAKE"
    case rain = "RAIN"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .circle: return "Кругляшок"
        case .snowflake: return "Снежинка"
        case .rain: return "Дождь"
        }
    }

    var icon: String {
        switch self {
        case .circle: return "circle.fill"
        case .snowflake: return "snowflake"
        case .rain: return "drop.fill"
        }
    }
}

struct SnowSettings: Codable, Equatable {
    var enabled = false
    var mode: SnowMode = .header
    var shape: SnowShape = .circle
    var overCards = false
    var count = 60
    var speed: Double = 65
    var wind: Double = 25
    var size: Double = 1.0

    static let key = "mesh_snow_settings_v1"

    static func decode(_ data: Data) -> SnowSettings {
        (try? JSONDecoder().decode(Self.self, from: data)) ?? Self()
    }

    static func load() -> SnowSettings {
        decode(UserDefaults.standard.data(forKey: key) ?? Data())
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        UserDefaults.standard.set(data, forKey: Self.key)
    }

    /// Нормализация значений слайдеров — как в SessionManager/ViewModel.
    mutating func normalize() {
        count = min(max(count, 10), 150)
        speed = min(max(speed, 15), 180)
        wind = min(max(wind, -100), 100)
        size = min(max((size * 10).rounded() / 10, 0.5), 2.0)
    }
}

// MARK: - Физика

struct SnowParticle {
    var x: Double
    var y: Double
    let radius: Double
    let speedFactor: Double
    let windFactor: Double
    let baseSpeed: Double
    let baseWind: Double
    let swayAmplitude: Double
    let swayFrequency: Double
    var phase: Double
    var angle: Double
    let spinSpeed: Double
    let alpha: Double
    var drawX: Double = 0
    var drawY: Double = 0
}

struct Snowfield {
    private(set) var particles: [SnowParticle]
    private(set) var activeCount: Int
    private var seed: UInt64

    init(mode: SnowMode, width: Double = 1, height: Double = 1, density: Double = 1) {
        var generator = Snowfield.makeGenerator(mode: mode)
        let pool = mode.poolSize
        particles = (0..<pool).map { _ in
            let radius: Double
            let baseSpeed: Double
            let baseWind: Double
            let sway: Double
            switch mode {
            case .header:
                radius = 1.4 + Double.random(in: 0...1, using: &generator) * 1.9
                baseSpeed = 16 + Double.random(in: 0...1, using: &generator) * 20
                baseWind = (Double.random(in: 0...1, using: &generator) - 0.5) * 8
                sway = 4 + Double.random(in: 0...1, using: &generator) * 6
            case .background:
                radius = 1.5 + Double.random(in: 0...1, using: &generator) * 2.3
                baseSpeed = 34 + Double.random(in: 0...1, using: &generator) * 36
                baseWind = 6 + Double.random(in: 0...1, using: &generator) * 12
                sway = 8 + Double.random(in: 0...1, using: &generator) * 10
            case .blizzard:
                radius = 1.3 + Double.random(in: 0...1, using: &generator) * 3.0
                baseSpeed = 82 + Double.random(in: 0...1, using: &generator) * 78
                baseWind = 46 + Double.random(in: 0...1, using: &generator) * 52
                sway = 10 + Double.random(in: 0...1, using: &generator) * 12
            case .custom:
                radius = 1.4 + Double.random(in: 0...1, using: &generator) * 2.4
                baseSpeed = 65
                baseWind = 25
                sway = 6 + Double.random(in: 0...1, using: &generator) * 10
            }
            return SnowParticle(
                x: Double.random(in: 0...1, using: &generator),
                y: Double.random(in: 0...1, using: &generator),
                radius: radius,
                speedFactor: 0.7 + Double.random(in: 0...1, using: &generator) * 0.6,
                windFactor: 0.75 + Double.random(in: 0...1, using: &generator) * 0.5,
                baseSpeed: baseSpeed,
                baseWind: baseWind,
                swayAmplitude: sway,
                swayFrequency: mode == .blizzard
                    ? 1.6 + Double.random(in: 0...1, using: &generator) * 1.8
                    : 1.0 + Double.random(in: 0...1, using: &generator) * 1.3,
                phase: Double.random(in: 0...1, using: &generator) * 2 * .pi,
                angle: Double.random(in: 0...1, using: &generator) * .pi,
                spinSpeed: (Double.random(in: 0...1, using: &generator) - 0.5) * 1.8,
                alpha: 0.35 + Double.random(in: 0...1, using: &generator) * 0.53
            )
        }
        activeCount = pool
        seed = 17
        resize(mode: mode, width: width, height: height, density: density)
    }

    private static func makeGenerator(mode: SnowMode) -> SeededGenerator {
        SeededGenerator(seed: UInt64(42 + SnowMode.allCases.firstIndex(of: mode)! * 1337))
    }

    /// Сколько частиц реально рисуем: на низком экране меньше, но не меньше 4.
    mutating func resize(mode: SnowMode, width: Double, height: Double, density: Double) {
        guard mode != .header else {
            activeCount = particles.count
            return
        }
        let heightPoints = height / max(density, 0.01)
        let scale = min(max(heightPoints / 760.0, 0.12), 1.0)
        activeCount = min(max(Int((Double(particles.count) * scale).rounded()), 4), particles.count)
    }

    /// Один кадр: dt ограничен 50 мс, чтобы после паузы снег не «прыгал».
    mutating func step(delta: Double, width: Double, height: Double, density: Double,
                       settings: SnowSettings) {
        guard width > 0, height > 0 else { return }
        let dt = min(max(delta, 0), 0.05)
        guard dt > 0 else { return }
        let isRain = settings.shape == .rain
        let isCustom = settings.mode == .custom
        let speedMultiplier = isRain ? 3.8 : 1.0

        for index in 0..<activeCount {
            var particle = particles[index]
            let speed = (isCustom ? settings.speed * particle.speedFactor : particle.baseSpeed) * speedMultiplier
            let wind = (isCustom ? settings.wind * particle.windFactor : particle.baseWind)

            particle.phase += particle.swayFrequency * dt
            particle.y += speed * dt / height
            particle.x += wind * dt / width

            if particle.y > 1.05 {
                particle.y = -0.05
                seed = seed &* 1103515245 &+ 12345
                particle.x = Double((seed % 10000)) / 10000.0
            }
            if particle.x > 1.05 { particle.x -= 1.1 }
            else if particle.x < -0.05 { particle.x += 1.1 }

            particle.drawX = particle.x * width + (isRain ? 0 : sin(particle.phase) * particle.swayAmplitude * density)
            particle.drawY = particle.y * height
            if settings.shape == .snowflake {
                particle.angle += particle.spinSpeed * dt
            }
            particles[index] = particle
        }
    }

    var visible: [SnowParticle] { Array(particles.prefix(activeCount)) }
}

/// Детерминированный ГПСЧ, чтобы снежинки не «прыгали» при перерисовке.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed &* 6364136223846793005 &+ 1442695040888963407 }

    mutating func next() -> UInt64 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state
    }
}

// MARK: - Слой отрисовки

struct SnowfallOverlay: View {
    @Environment(\.colorScheme) private var scheme
    let settings: SnowSettings

    @State private var field: Snowfield?
    @State private var lastTick = Date()
    @State private var scale: CGFloat = 2

    private var baseColor: Color {
        if settings.shape == .rain {
            return scheme == .dark ? Color(hex: 0x93C5FD) : Color(hex: 0x3B82F6)
        }
        return scheme == .dark ? Color.white.opacity(0.92) : Color(hex: 0x7EB6FF)
    }

    var body: some View {
        GeometryReader { proxy in
            TimelineView<AnimationTimelineSchedule, AnyView>(.animation(minimumInterval: 1.0 / 60.0, paused: false)) { timeline in
                AnyView(Canvas { context, size in
                    var current = field ?? Snowfield(mode: settings.mode, width: size.width, height: size.height)
                    let now = timeline.date
                    let delta = now.timeIntervalSince(lastTick)
                    current.step(delta: delta, width: size.width, height: size.height,
                                 density: scale, settings: settings)
                    draw(field: current, in: &context, size: size)
                    DispatchQueue.main.async {
                        field = current
                        lastTick = now
                    }
                })
            }
            .onAppear {
                scale = UIScreen.main.scale
                lastTick = Date()
                field = Snowfield(mode: settings.mode, width: proxy.size.width, height: proxy.size.height, density: scale)
            }
            .onChange(of: settings.mode) { _value in
                field = Snowfield(mode: settings.mode, width: proxy.size.width, height: proxy.size.height, density: scale)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func draw(field: Snowfield, in context: inout GraphicsContext, size: CGSize) {
        let sizeScale = settings.mode == .custom ? settings.size : 1.0

        for particle in field.visible {
            let color = baseColor.opacity(min(max(particle.alpha, 0), 1))
            let center = CGPoint(x: particle.drawX, y: particle.drawY)
            switch settings.shape {
            case .circle:
                let radius = particle.radius * sizeScale
                context.fill(
                    Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)),
                    with: .color(color)
                )
            case .snowflake:
                let arm = particle.radius * sizeScale * 1.45
                let stroke = StrokeStyle(lineWidth: max(particle.radius * sizeScale * 0.42, 1.1), lineCap: .round)
                for offset in [0.0, .pi / 3, 2 * .pi / 3] {
                    let angle = particle.angle + offset
                    var path = Path()
                    path.move(to: CGPoint(x: center.x - cos(angle) * arm, y: center.y - sin(angle) * arm))
                    path.addLine(to: CGPoint(x: center.x + cos(angle) * arm, y: center.y + sin(angle) * arm))
                    context.stroke(path, with: .color(color), style: stroke)
                }
            case .rain:
                let length = (11 + particle.radius * 4.5) * sizeScale
                let speed = max((settings.mode == .custom ? settings.speed * particle.speedFactor : particle.baseSpeed) * 3.8, 1)
                let wind = settings.mode == .custom ? settings.wind * particle.windFactor : particle.baseWind
                let dx = wind / speed * length
                var path = Path()
                path.move(to: center)
                path.addLine(to: CGPoint(x: center.x + dx, y: center.y + length))
                context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: max(1.15 * sizeScale, 1.0), lineCap: .round))
            }
        }
    }
}

// MARK: - Настройки

struct SnowSettingsView: View {
    @State private var settings = SnowSettings.load()

    var body: some View {
        List {
            Section {
                Toggle(isOn: Binding(
                    get: { settings.enabled },
                    set: { settings.enabled = $0; settings.save() }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Label("Снегопад и дождь", systemImage: settings.shape == .rain ? "drop.fill" : "snowflake")
                            .font(.subheadline.weight(.medium))
                        Text("Атмосферный снег или дождь в оформлении интерфейса")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }

            if settings.enabled {
                Section("Режим") {
                    ForEach(SnowMode.allCases) { mode in
                        Button {
                            settings.mode = mode
                            settings.save()
                        } label: {
                            HStack {
                                Text(mode.title).foregroundStyle(.primary)
                                Spacer()
                                if settings.mode == mode { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) }
                            }
                        }
                    }
                }

                Section("Частицы") {
                    Picker("Форма", selection: Binding(
                        get: { settings.shape },
                        set: { settings.shape = $0; settings.save() }
                    )) {
                        ForEach(SnowShape.allCases) { shape in
                            Label(shape.title, systemImage: shape.icon).tag(shape)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                if settings.mode == .custom {
                    Section("Свой режим") {
                        slider("Количество", value: Binding(
                            get: { Double(settings.count) },
                            set: { settings.count = Int($0); settings.normalize(); settings.save() }
                        ), range: 10...150, label: "\(settings.count)")
                        slider("Скорость падения", value: Binding(
                            get: { settings.speed },
                            set: { settings.speed = $0; settings.save() }
                        ), range: 15...180, label: "\(Int(settings.speed))")
                        slider("Ветер", value: Binding(
                            get: { settings.wind },
                            set: { settings.wind = $0; settings.save() }
                        ), range: -100...100, label: "\(Int(settings.wind))")
                        slider("Размер частиц", value: Binding(
                            get: { settings.size },
                            set: { settings.size = $0; settings.normalize(); settings.save() }
                        ), range: 0.5...2.0, label: String(format: "%.1fx", settings.size))
                    }
                }

                if settings.mode != .header {
                    Section {
                        Toggle(isOn: Binding(
                            get: { settings.overCards },
                            set: { settings.overCards = $0; settings.save() }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Label("Перекрывать карточки", systemImage: "square.3.layers.3d")
                                    .font(.subheadline.weight(.medium))
                                Text("Деликатный полупрозрачный слой поверх интерфейса")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Section {
                    SnowPreview(settings: settings)
                        .frame(height: 160)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .listRowInsets(EdgeInsets())
                } header: {
                    Text("Предпросмотр")
                }
            }
        }
        .navigationTitle("Снегопад")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, label: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.subheadline)
                Spacer()
                Text(label).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            Slider(value: value, in: range)
        }
    }
}

private struct SnowPreview: View {
    let settings: SnowSettings

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x1D1B20), Color(hex: 0x3A3550)], startPoint: .top, endPoint: .bottom)
            SnowfallOverlay(settings: settings)
        }
    }
}
