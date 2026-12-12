import XCTest
@testable import MeshExpressive

final class HctColorEngineTests: XCTestCase {
    func testCachedDarkAndLightPalettesKeepReadablePrimaryText() {
        for accent in ExpressiveAccent.allCases {
            let light = HctPaletteCache.palette(accent: accent, scheme: .light, amoled: false)
            let dark = HctPaletteCache.palette(accent: accent, scheme: .dark, amoled: true)
            XCTAssertGreaterThan(light.scheme.primary.contrastRatio(against: light.scheme.onPrimary), 4.5)
            XCTAssertGreaterThan(dark.scheme.primary.contrastRatio(against: dark.scheme.onPrimary), 4.5)
            XCTAssertEqual(dark.scheme, HctPaletteCache.palette(accent: accent, scheme: .dark, amoled: true).scheme)
        }
    }
    func testWhiteAndBlackTones() {
        let white = HctColorEngine.hct(from: .white)
        let black = HctColorEngine.hct(from: .black)
        XCTAssertEqual(white.tone, 100, accuracy: 0.5)
        XCTAssertEqual(black.tone, 0, accuracy: 0.5)
        // У белого CAM16 даёт остаточную хрому около 2.9 (это поведение
        // исходного движка), поэтому «монохромным» он не считается.
        XCTAssertLessThan(white.chroma, 4.0)
        XCTAssertLessThan(black.chroma, 0.5)
    }

    func testPrimariesLandInExpectedHueSectors() {
        let red = HctColorEngine.hct(from: RGBColor(red: 255, green: 0, blue: 0))
        let green = HctColorEngine.hct(from: RGBColor(red: 0, green: 255, blue: 0))
        let blue = HctColorEngine.hct(from: RGBColor(red: 0, green: 0, blue: 255))

        // Каму16: красный ~27°, зелёный ~142°, синий ~282°.
        XCTAssertEqual(red.hue, 27, accuracy: 6)
        XCTAssertEqual(green.hue, 142, accuracy: 8)
        XCTAssertEqual(blue.hue, 282, accuracy: 8)
        XCTAssertGreaterThan(red.chroma, green.chroma, "Чистый красный насыщеннее зелёного")
        XCTAssertGreaterThan(green.chroma, blue.chroma)
    }

    func testGrayIsMonochrome() {
        let gray = RGBColor(red: 128, green: 128, blue: 128)
        let hct = HctColorEngine.hct(from: gray)
        XCTAssertTrue(hct.isMonochrome)
        XCTAssertEqual(hct.tone, 53.6, accuracy: 1.5)
    }

    func testSolveRoundTripsToneAndHue() {
        for tone in stride(from: 10.0, through: 95.0, by: 10.0) {
            let color = HctColorEngine.solve(hueDegrees: 264, chroma: 40, tone: tone)
            let back = HctColorEngine.hct(from: color)
            XCTAssertEqual(back.tone, tone, accuracy: 1.0, "Тон должен сохраняться при tone=\(tone)")
            XCTAssertEqual(back.hue, 264, accuracy: 6, "Оттенок должен сохраняться при tone=\(tone)")
        }
    }

    func testSolveReducesChromaOutOfGamut() {
        // Хрома 150 не помещается в sRGB ни при каком тоне — движок должен
        // вернуть максимально возможную насыщенность, а не чёрный или белый.
        let color = HctColorEngine.solve(hueDegrees: 120, chroma: 150, tone: 50)
        let hct = HctColorEngine.hct(from: color)
        XCTAssertGreaterThan(hct.chroma, 10)
        XCTAssertLessThan(hct.chroma, 150)
        XCTAssertEqual(hct.tone, 50, accuracy: 2.0)
    }

    func testSolveExtremes() {
        XCTAssertEqual(HctColorEngine.solve(hueDegrees: 10, chroma: 20, tone: 0), .black)
        XCTAssertEqual(HctColorEngine.solve(hueDegrees: 10, chroma: 20, tone: 100), .white)
        let gray = HctColorEngine.solve(hueDegrees: 10, chroma: 0, tone: 50)
        XCTAssertEqual(gray.red, gray.green)
        XCTAssertEqual(gray.green, gray.blue)
    }

    func testLightSchemeHasReadableContrast() {
        let scheme = HctColorEngine.generateScheme(seed: RGBColor(hex: 0x4F5BD5), dark: false)
        XCTAssertGreaterThanOrEqual(scheme.primary.contrastRatio(against: scheme.onPrimary), 4.5)
        XCTAssertGreaterThanOrEqual(scheme.surface.contrastRatio(against: scheme.onSurface), 7.0)
        XCTAssertGreaterThanOrEqual(scheme.primaryContainer.contrastRatio(against: scheme.onPrimaryContainer), 7.0)
        XCTAssertGreaterThan(scheme.surface.luminance, scheme.onSurface.luminance, "Светлая тема: фон светлее текста")
        XCTAssertGreaterThan(scheme.surfaceContainerLow.luminance, scheme.surfaceContainerHigh.luminance)
        XCTAssertGreaterThan(scheme.surfaceContainerHigh.luminance, scheme.surfaceContainerHighest.luminance)
    }

    func testDarkSchemeHasReadableContrast() {
        let scheme = HctColorEngine.generateScheme(seed: RGBColor(hex: 0x4F5BD5), dark: true)
        XCTAssertGreaterThanOrEqual(scheme.primary.contrastRatio(against: scheme.onPrimary), 4.5)
        XCTAssertGreaterThanOrEqual(scheme.surface.contrastRatio(against: scheme.onSurface), 7.0)
        XCTAssertLessThan(scheme.surface.luminance, scheme.onSurface.luminance, "Тёмная тема: фон темнее текста")
        XCTAssertLessThan(scheme.surfaceContainerLow.luminance, scheme.surfaceContainerHigh.luminance)
    }

    func testSchemeFollowsSeedHue() {
        let warm = HctColorEngine.generateScheme(seed: RGBColor(hex: 0xD95B43), dark: false)
        let cool = HctColorEngine.generateScheme(seed: RGBColor(hex: 0x2B6CB0), dark: false)
        let warmHue = HctColorEngine.hct(from: warm.primary).hue
        let coolHue = HctColorEngine.hct(from: cool.primary).hue
        XCTAssertGreaterThan(abs(warmHue - coolHue), 30, "Разные семена дают разные оттенки")
        XCTAssertGreaterThan(warm.primary.red, warm.primary.blue)
        XCTAssertGreaterThan(cool.primary.blue, cool.primary.red)
    }

    func testMonochromeSeedProducesNeutralScheme() {
        let scheme = HctColorEngine.generateScheme(seed: RGBColor(red: 120, green: 120, blue: 120), dark: false)
        for color in [scheme.primary, scheme.secondary, scheme.tertiary] {
            XCTAssertLessThanOrEqual(abs(color.red - color.blue), 3, "Серое семя не должно давать цветной акцент")
        }
    }

    func testAMOLEDTurnsSurfacesBlack() {
        let dark = HctColorEngine.generateScheme(seed: RGBColor(hex: 0x1B8A5A), dark: true)
        let amoled = HctColorEngine.applyingAMOLED(dark)
        XCTAssertEqual(amoled.surface, .black)
        XCTAssertEqual(amoled.background, .black)
        XCTAssertLessThan(amoled.surfaceContainerLow.luminance, dark.surfaceContainerLow.luminance)
        XCTAssertEqual(amoled.onSurface, dark.onSurface, "Цвет текста не меняется")
    }

    func testHexAndLuminanceHelpers() {
        let color = RGBColor(hex: 0x4F5BD5)
        XCTAssertEqual(color.red, 0x4F)
        XCTAssertEqual(color.green, 0x5B)
        XCTAssertEqual(color.blue, 0xD5)
        XCTAssertEqual(color.hex, 0x4F5BD5)
        XCTAssertEqual(RGBColor.white.luminance, 1.0, accuracy: 0.001)
        XCTAssertEqual(RGBColor.black.luminance, 0.0, accuracy: 0.001)
        XCTAssertEqual(RGBColor.white.contrastRatio(against: .black), 21.0, accuracy: 0.1)
        XCTAssertEqual(RGBColor(red: 300, green: -20, blue: 128).red, 255)
        XCTAssertEqual(RGBColor(red: 300, green: -20, blue: 128).green, 0)
    }
}
