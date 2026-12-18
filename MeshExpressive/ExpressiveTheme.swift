import SwiftUI

enum ExpressiveAccent: String, CaseIterable, Identifiable {
    case indigo, violet, cobalt, emerald, coral, plum
    var id: String { rawValue }

    var title: String {
        switch self {
        case .indigo: return "Индиго"
        case .violet: return "Фиалка"
        case .cobalt: return "Кобальт"
        case .emerald: return "Изумруд"
        case .coral: return "Коралл"
        case .plum: return "Слива"
        }
    }

    var primaryColor: Color {
        switch self {
        case .indigo: return Color(hex: 0x4F5BD5)
        case .violet: return Color(hex: 0x6750A4)
        case .cobalt: return Color(hex: 0x2B6CB0)
        case .emerald: return Color(hex: 0x1B8A5A)
        case .coral: return Color(hex: 0xD95B43)
        case .plum: return Color(hex: 0x8E24AA)
        }
    }

    func primaryContainer(scheme: ColorScheme) -> Color {
        scheme == .dark ? primaryColor.opacity(0.28) : primaryColor.opacity(0.14)
    }

    func onPrimaryContainer(scheme: ColorScheme) -> Color {
        scheme == .dark ? .white : primaryColor
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: alpha
        )
    }
}

struct ExpressivePalette {
    let accent: ExpressiveAccent
    let scheme: ColorScheme
    let amoledDark: Bool

    private var dynamic: HctPalette? { DynamicPalette.enabled ? HctPaletteCache.palette(accent: accent, scheme: scheme, amoled: amoledDark) : nil }
    var primary: Color { dynamic?.primary ?? accent.primaryColor }
    var onPrimary: Color { dynamic?.onPrimary ?? .white }
    var primaryContainer: Color { dynamic?.primaryContainer ?? accent.primaryContainer(scheme: scheme) }
    var onPrimaryContainer: Color { dynamic?.onPrimaryContainer ?? accent.onPrimaryContainer(scheme: scheme) }
    var secondaryContainer: Color {
        if let dynamic { return dynamic.secondaryContainer }
        return scheme == .dark ? Color(hex: 0x2B2930) : Color(hex: 0xE8DEF8).opacity(0.65)
    }
    var onSecondaryContainer: Color {
        if let dynamic { return dynamic.onSecondaryContainer }
        return scheme == .dark ? Color(hex: 0xE8DEF8) : Color(hex: 0x1D192B)
    }
    var surface: Color {
        if let dynamic { return dynamic.surface }
        if scheme == .dark { return amoledDark ? .black : Color(hex: 0x141218) }
        return Color(hex: 0xFEF7FF)
    }
    /// Liquid Glass: карточки становятся полупрозрачными и пропускают обои/градиент.
    private var liquidGlass: Bool { UserDefaults.standard.bool(forKey: "liquid_glass_enabled") }

    var surfaceContainerLow: Color {
        if liquidGlass {
            if let dynamic { return dynamic.surfaceContainerLow.opacity(scheme == .dark ? 0.74 : 0.80) }
            return scheme == .dark ? Color.white.opacity(amoledDark ? 0.09 : 0.12) : Color.white.opacity(0.58)
        }
        if let dynamic { return dynamic.surfaceContainerLow }
        if scheme == .dark { return amoledDark ? Color(hex: 0x0A0A0A) : Color(hex: 0x1D1B20) }
        return Color(hex: 0xF7F2FA)
    }
    var surfaceContainerHigh: Color {
        if liquidGlass {
            if let dynamic { return dynamic.surfaceContainerHigh.opacity(scheme == .dark ? 0.82 : 0.86) }
            return scheme == .dark ? Color.white.opacity(amoledDark ? 0.14 : 0.17) : Color.white.opacity(0.78)
        }
        if let dynamic { return dynamic.surfaceContainerHigh }
        if scheme == .dark { return amoledDark ? Color(hex: 0x1A1A1A) : Color(hex: 0x2B2930) }
        return Color(hex: 0xECE6F0)
    }
    var onSurfaceVariant: Color { dynamic?.onSurfaceVariant ?? .secondary }

    init(accent: ExpressiveAccent, scheme: ColorScheme, amoledDark: Bool) {
        self.accent = accent
        self.scheme = scheme
        self.amoledDark = amoledDark
    }

    init(colorScheme: ColorScheme) {
        let raw = UserDefaults.standard.string(forKey: "expressive_accent") ?? ExpressiveAccent.indigo.rawValue
        let amoled = UserDefaults.standard.bool(forKey: "amoled_dark")
        self.init(accent: ExpressiveAccent(rawValue: raw) ?? .indigo, scheme: colorScheme, amoledDark: amoled)
    }

    static func markColors(for value: String?, scheme: ColorScheme) -> (fg: Color, bg: Color) {
        let cleaned = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let upper = cleaned.uppercased()
        let num = Double(cleaned.replacingOccurrences(of: ",", with: ".")) ?? 0
        // Нечисловые отметки (З, А, ОСВ, Н/А) — как в Android: цветовые бейджи.
        if ["З", "ЗЧ", "ЗАЧТЕНО", "А", "АТТЕСТОВАН"].contains(upper) {
            return scheme == .dark ? (Color(hex: 0x81C784), Color(hex: 0x1B3B1D)) : (Color(hex: 0x2E7D32), Color(hex: 0xE8F5E9))
        }
        if ["ОСВ", "ОСВ."].contains(upper) {
            return scheme == .dark ? (Color(hex: 0x64B5F6), Color(hex: 0x132F52)) : (Color(hex: 0x1565C0), Color(hex: 0xE3F2FD))
        }
        if ["Н/А", "НА", "Н/Д"].contains(upper) {
            return scheme == .dark ? (Color(hex: 0xE57373), Color(hex: 0x3E1E22)) : (Color(hex: 0xC62828), Color(hex: 0xFFEBEE))
        }
        if num >= 4.5 || cleaned == "5" || upper == "З" {
            return scheme == .dark ? (Color(hex: 0x81C784), Color(hex: 0x1B3B1D)) : (Color(hex: 0x2E7D32), Color(hex: 0xE8F5E9))
        }
        if num >= 3.5 || cleaned == "4" {
            return scheme == .dark ? (Color(hex: 0x64B5F6), Color(hex: 0x132F52)) : (Color(hex: 0x1565C0), Color(hex: 0xE3F2FD))
        }
        if num >= 2.5 || cleaned == "3" {
            return scheme == .dark ? (Color(hex: 0xFFB74D), Color(hex: 0x422812)) : (Color(hex: 0xE65100), Color(hex: 0xFFF3E0))
        }
        if num > 0 || cleaned == "2" || cleaned == "1" {
            return scheme == .dark ? (Color(hex: 0xE57373), Color(hex: 0x3E1E22)) : (Color(hex: 0xC62828), Color(hex: 0xFFEBEE))
        }
        return scheme == .dark ? (Color(hex: 0xB0B8C4), Color(hex: 0x33383F)) : (Color(hex: 0x5A606A), Color(hex: 0xE0E3E8))
    }
}

struct AsymmetricRoundedShape: Shape {
    var topLeading: CGFloat
    var topTrailing: CGFloat
    var bottomTrailing: CGFloat
    var bottomLeading: CGFloat

    func path(in rect: CGRect) -> Path {
        let tl = min(topLeading, min(rect.width, rect.height) / 2)
        let tr = min(topTrailing, min(rect.width, rect.height) / 2)
        let br = min(bottomTrailing, min(rect.width, rect.height) / 2)
        let bl = min(bottomLeading, min(rect.width, rect.height) / 2)

        var path = Path()
        path.move(to: CGPoint(x: rect.minX + tl, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - tr, y: rect.minY))
        path.addArc(center: CGPoint(x: rect.maxX - tr, y: rect.minY + tr), radius: tr, startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false)
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - br))
        path.addArc(center: CGPoint(x: rect.maxX - br, y: rect.maxY - br), radius: br, startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
        path.addLine(to: CGPoint(x: rect.minX + bl, y: rect.maxY))
        path.addArc(center: CGPoint(x: rect.minX + bl, y: rect.maxY - bl), radius: bl, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + tl))
        path.addArc(center: CGPoint(x: rect.minX + tl, y: rect.minY + tl), radius: tl, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
        path.closeSubpath()
        return path
    }
}

enum ExpressiveShapes {
    static let card = AsymmetricRoundedShape(topLeading: 26, topTrailing: 16, bottomTrailing: 26, bottomLeading: 16)
    static let hero = AsymmetricRoundedShape(topLeading: 30, topTrailing: 18, bottomTrailing: 30, bottomLeading: 18)

    static func segment(index: Int, count: Int) -> AsymmetricRoundedShape {
        if count <= 1 {
            return AsymmetricRoundedShape(topLeading: 20, topTrailing: 20, bottomTrailing: 20, bottomLeading: 20)
        }
        if index == 0 {
            return AsymmetricRoundedShape(topLeading: 20, topTrailing: 20, bottomTrailing: 6, bottomLeading: 6)
        }
        if index == count - 1 {
            return AsymmetricRoundedShape(topLeading: 6, topTrailing: 6, bottomTrailing: 20, bottomLeading: 20)
        }
        return AsymmetricRoundedShape(topLeading: 6, topTrailing: 6, bottomTrailing: 6, bottomLeading: 6)
    }
}

struct Cookie7Shape: Shape {
    var lobes: Int = 7

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let maxR = min(rect.width, rect.height) / 2
        let amp = maxR * 0.085
        let baseR = maxR - amp
        var path = Path()
        let steps = 120
        for step in 0...steps {
            let theta = (Double(step) / Double(steps)) * 2 * .pi
            let r = Double(baseR) + Double(amp) * cos(Double(lobes) * (theta - (-.pi / 2)))
            let pt = CGPoint(x: center.x + CGFloat(r * cos(theta)), y: center.y + CGFloat(r * sin(theta)))
            if step == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        path.closeSubpath()
        return path
    }
}

struct ExpressiveBounceButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("expressive_spring_physics") private var springPhysics = true
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion && springPhysics ? 0.96 : 1.0)
            .animation(reduceMotion || !springPhysics ? nil : .spring(response: 0.28, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

struct ExpressiveMarkPlaque: View {
    @Environment(\.colorScheme) private var scheme
    let value: String?
    let weight: Double?

    var body: some View {
        let colors = ExpressivePalette.markColors(for: value, scheme: scheme)
        ZStack(alignment: .topTrailing) {
            Text(value ?? "—")
                .font((value ?? "").count > 2 ? .system(size: 11, weight: .bold) : .headline.bold())
                .minimumScaleFactor(0.55)
                .lineLimit(1)
                .foregroundStyle(colors.fg)
                .frame(width: 40, height: 40)
                .background(colors.bg, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Оценка \(value ?? "—")\(weight.map { $0 > 1 ? ", вес \($0)" : "" } ?? "")")
            if let weight, weight > 1.0 {
                Text(weight == floor(weight) ? "\(Int(weight))" : String(format: "%.1f", weight))
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(colors.fg)
                    .padding(3)
            }
        }
    }
}

struct ExpressiveEmptyState: View {
    @Environment(\.colorScheme) private var scheme
    @AppStorage("expressive_accent") private var accentRaw = ExpressiveAccent.indigo.rawValue
    @AppStorage("amoled_dark") private var amoledDark = false
    let icon: String
    let title: String
    let subtitle: String

    var body: some View {
        let palette = ExpressivePalette(accent: ExpressiveAccent(rawValue: accentRaw) ?? .indigo, scheme: scheme, amoledDark: amoledDark)
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 28))
                .foregroundStyle(.secondary)
                .frame(width: 60, height: 60)
                .background(palette.surfaceContainerHigh, in: Circle())
            Text(title).font(.headline).multilineTextAlignment(.center)
            Text(subtitle).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(24)
        .background(palette.surfaceContainerLow, in: ExpressiveShapes.card)
    }
}

struct ExpressiveListModifier: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @AppStorage("expressive_accent") private var accentRaw = ExpressiveAccent.indigo.rawValue
    @AppStorage("amoled_dark") private var amoledDark = false

    func body(content: Content) -> some View {
        let palette = ExpressivePalette(accent: ExpressiveAccent(rawValue: accentRaw) ?? .indigo, scheme: scheme, amoledDark: amoledDark)
        content
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background { ExpressiveWallpaperBackground() }
            .tint(palette.primary)
    }
}

extension View {
    func expressiveListStyle() -> some View {
        modifier(ExpressiveListModifier())
    }
}


/// Цветные блики для режима Liquid Glass: видны, когда обои не выбраны,
/// и просвечивают через полупрозрачные карточки.
struct LiquidGlassBackdrop: View {
    let palette: ExpressivePalette

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Circle()
                    .fill(palette.primary.opacity(palette.scheme == .dark ? 0.42 : 0.30))
                    .frame(width: geo.size.width * 0.95)
                    .blur(radius: 90)
                    .offset(x: -geo.size.width * 0.28, y: -geo.size.height * 0.30)
                Circle()
                    .fill(Color(hex: 0x22D3EE).opacity(palette.scheme == .dark ? 0.22 : 0.22))
                    .frame(width: geo.size.width * 0.85)
                    .blur(radius: 100)
                    .offset(x: geo.size.width * 0.35, y: -geo.size.height * 0.05)
                Circle()
                    .fill(Color(hex: 0xF472B6).opacity(palette.scheme == .dark ? 0.18 : 0.20))
                    .frame(width: geo.size.width * 0.9)
                    .blur(radius: 110)
                    .offset(x: -geo.size.width * 0.10, y: geo.size.height * 0.34)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}
