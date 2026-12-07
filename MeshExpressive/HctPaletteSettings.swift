import SwiftUI

// Экран палитры: показывает, что HCT-движок строит из выбранного акцента,
// в светлой и тёмной теме, и позволяет включить эти цвета для всего
// приложения (кнопки, ссылки, акценты) вместо ручных значений.
// Android-эталон: Theme.kt + HctColorEngine.generateScheme.

enum DynamicPalette {
    static let key = "mesh_dynamic_palette"

    static var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}

struct HctPaletteSettingsView: View {
    @AppStorage("expressive_accent") private var accentRaw = ExpressiveAccent.indigo.rawValue
    @AppStorage("amoled_dark") private var amoledDark = false
    @Environment(\.colorScheme) private var colorScheme
    @State private var dynamic = DynamicPalette.enabled

    private var accent: ExpressiveAccent { ExpressiveAccent(rawValue: accentRaw) ?? .indigo }

    private var light: HctPalette { HctPalette(accent: accent, scheme: .light, amoled: false) }
    private var dark: HctPalette { HctPalette(accent: accent, scheme: .dark, amoled: amoledDark) }
    private var current: HctPalette { HctPalette(accent: accent, scheme: colorScheme, amoled: amoledDark) }

    private var seedDescription: String {
        let hct = HctColorEngine.hct(from: RGBColor(accent.primaryColor))
        return String(format: "H %d° · C %.0f · T %.0f", Int(hct.hue.rounded()), hct.chroma, hct.tone)
    }

    var body: some View {
        Form {
            Section {
                Toggle("Строить цвета из акцента", isOn: $dynamic)
                    .onChange(of: dynamic) { value in
                        DynamicPalette.enabled = value
                    }
                LabeledContent("Семя", value: accent.title)
                LabeledContent("HCT", value: seedDescription)
            } header: {
                Text("Динамическая палитра")
            } footer: {
                Text("Цвета вычисляются из акцентного по алгоритму Material 3 (HCT): кнопки, ссылки и подсветка получают согласованные тона в светлой и тёмной теме. Ручные акценты остаются доступны.")
            }

            Section("Светлая тема") {
                HctPalettePreview(palette: light)
                    .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
            }

            Section("Тёмная тема") {
                HctPalettePreview(palette: dark)
                    .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
            }

            Section {
                HStack(spacing: 10) {
                    Circle().fill(current.primary).frame(width: 28, height: 28)
                    Text("Так сейчас выглядит акцент").font(.footnote).foregroundStyle(.secondary)
                }
            } footer: {
                Text("Контраст основной пары в текущей теме: \(contrastText).")
            }
        }
        .navigationTitle("Палитра HCT")
    }

    private var contrastText: String {
        let ratio = current.scheme.primary.contrastRatio(against: current.scheme.onPrimary)
        return String(format: "%.1f:1", ratio)
    }
}
