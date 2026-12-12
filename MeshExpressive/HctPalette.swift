import SwiftUI
import UIKit

// Мост между HCT-движком и SwiftUI: роль палитры → конкретный Color.
// Отдельный файл, потому что HctColorEngine намеренно не знает про SwiftUI.

extension RGBColor {
    var color: Color {
        Color(.sRGB,
              red: Double(red) / 255.0,
              green: Double(green) / 255.0,
              blue: Double(blue) / 255.0,
              opacity: 1)
    }

    init(_ color: Color) {
        let resolved = UIColor(color)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        if resolved.getRed(&r, green: &g, blue: &b, alpha: &a) {
            self.init(red: Int((r * 255).rounded()), green: Int((g * 255).rounded()), blue: Int((b * 255).rounded()))
        } else {
            self = .black
        }
    }
}

/// Тематические цвета, вычисленные из акцентного цвета, а не подобранные вручную.
/// Используется, когда включён «динамический цвет из акцента».
struct HctPalette {
    let scheme: HctColorEngine.Scheme
    let dark: Bool

    init(seed: RGBColor, dark: Bool, amoled: Bool) {
        let generated = HctColorEngine.generateScheme(seed: seed, dark: dark)
        self.scheme = dark && amoled ? HctColorEngine.applyingAMOLED(generated) : generated
        self.dark = dark
    }

    init(accent: ExpressiveAccent, scheme colorScheme: ColorScheme, amoled: Bool) {
        self.init(seed: RGBColor(accent.primaryColor), dark: colorScheme == .dark, amoled: amoled)
    }

    var primary: Color { scheme.primary.color }
    var onPrimary: Color { scheme.onPrimary.color }
    var primaryContainer: Color { scheme.primaryContainer.color }
    var onPrimaryContainer: Color { scheme.onPrimaryContainer.color }
    var secondary: Color { scheme.secondary.color }
    var secondaryContainer: Color { scheme.secondaryContainer.color }
    var onSecondaryContainer: Color { scheme.onSecondaryContainer.color }
    var tertiary: Color { scheme.tertiary.color }
    var tertiaryContainer: Color { scheme.tertiaryContainer.color }
    var background: Color { scheme.background.color }
    var surface: Color { scheme.surface.color }
    var onSurface: Color { scheme.onSurface.color }
    var surfaceVariant: Color { scheme.surfaceVariant.color }
    var onSurfaceVariant: Color { scheme.onSurfaceVariant.color }
    var surfaceContainerLowest: Color { scheme.surfaceContainerLowest.color }
    var surfaceContainerLow: Color { scheme.surfaceContainerLow.color }
    var surfaceContainer: Color { scheme.surfaceContainer.color }
    var surfaceContainerHigh: Color { scheme.surfaceContainerHigh.color }
    var surfaceContainerHighest: Color { scheme.surfaceContainerHighest.color }
    var outline: Color { scheme.outline.color }
    var outlineVariant: Color { scheme.outlineVariant.color }

    /// Цвет отметки: 5 и 4 — зелёный, 3 — синий, ниже — красный; в тёмной теме
    /// используются более светлые тона, чтобы текст оставался читаемым.
    static func markColors(for value: String?, scheme: ColorScheme) -> (fg: Color, bg: Color) {
        let cleaned = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let number = Double(cleaned.replacingOccurrences(of: ",", with: ".")) ?? 0
        let dark = scheme == .dark
        if number >= 4 || cleaned == "5" || cleaned.uppercased() == "З" {
            return dark
                ? (Color(hex: 0x81C784), Color(hex: 0x81C784).opacity(0.18))
                : (Color(hex: 0x1B5E20), Color(hex: 0xA5D6A7).opacity(0.35))
        }
        if number >= 3 || cleaned.uppercased() == "ЗЧ" {
            return dark
                ? (Color(hex: 0x64B5F6), Color(hex: 0x64B5F6).opacity(0.18))
                : (Color(hex: 0x0D47A1), Color(hex: 0x90CAF9).opacity(0.35))
        }
        return dark
            ? (Color(hex: 0xE57373), Color(hex: 0xE57373).opacity(0.18))
            : (Color(hex: 0xB71C1C), Color(hex: 0xEF9A9A).opacity(0.35))
    }
}

enum HctPaletteCache {
    private static let lock = NSLock()
    private static var values: [String: HctPalette] = [:]

    static func palette(accent: ExpressiveAccent, scheme: ColorScheme, amoled: Bool) -> HctPalette {
        let key = "\(accent.rawValue)-\(scheme == .dark)-\(amoled)"
        lock.lock()
        defer { lock.unlock() }
        if let value = values[key] { return value }
        let value = HctPalette(accent: accent, scheme: scheme, amoled: amoled)
        values[key] = value
        return value
    }
}

/// Предпросмотр палитры для настроек: несколько ролей и контраст.
struct HctPalettePreview: View {
    let palette: HctPalette

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                swatch("Primary", palette.primary, on: palette.onPrimary)
                swatch("Container", palette.primaryContainer, on: palette.onPrimaryContainer)
                swatch("Tertiary", palette.tertiary, on: palette.onSurface)
            }
            HStack(spacing: 8) {
                swatch("Surface", palette.surface, on: palette.onSurface)
                swatch("Low", palette.surfaceContainerLow, on: palette.onSurface)
                swatch("High", palette.surfaceContainerHigh, on: palette.onSurface)
            }
        }
        .padding(12)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func swatch(_ title: String, _ background: Color, on foreground: Color) -> some View {
        Text(title)
            .font(.caption2.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(background, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
