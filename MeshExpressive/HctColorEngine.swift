import Foundation

// Порт HCT-движка Material 3 из Android: перевод sRGB ↔ CAM16 (hue, chroma,
// tone) и подбор точного цвета для заданной тройки. Нужен, чтобы палитра
// строилась из любого акцентного цвета, а не из заранее подобранных значений.
// Android-эталон: ui/theme/HctColorEngine.kt.
//
// Модуль намеренно не импортирует SwiftUI: цвет описывается компонентами
// sRGB, а обёртка над SwiftUI.Color живёт в AppearanceSettings.

struct RGBColor: Equatable {
    var red: Int
    var green: Int
    var blue: Int

    init(red: Int, green: Int, blue: Int) {
        self.red = red.clamped(0, 255)
        self.green = green.clamped(0, 255)
        self.blue = blue.clamped(0, 255)
    }

    init(hex: UInt32) {
        self.init(red: Int((hex >> 16) & 0xFF), green: Int((hex >> 8) & 0xFF), blue: Int(hex & 0xFF))
    }

    var hex: UInt32 { UInt32(red) << 16 | UInt32(green) << 8 | UInt32(blue) }

    /// Относительная яркость по WCAG — используется для выбора контрастного текста.
    var luminance: Double {
        func channel(_ value: Int) -> Double {
            let normalized = Double(value) / 255
            return normalized <= 0.04045 ? normalized / 12.92 : pow((normalized + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(red) + 0.7152 * channel(green) + 0.0722 * channel(blue)
    }

    func contrastRatio(against other: RGBColor) -> Double {
        let a = luminance
        let b = other.luminance
        let lighter = max(a, b)
        let darker = min(a, b)
        return (lighter + 0.05) / (darker + 0.05)
    }

    static let black = RGBColor(red: 0, green: 0, blue: 0)
    static let white = RGBColor(red: 255, green: 255, blue: 255)
}

extension Int {
    func clamped(_ low: Int, _ high: Int) -> Int { Swift.min(Swift.max(self, low), high) }
}

struct HctColor: Equatable {
    let hue: Double
    let chroma: Double
    let tone: Double

    var isMonochrome: Bool { chroma < 3.0 }
}

enum HctColorEngine {
    private static let srgbToXYZ: [[Double]] = [
        [0.41233895, 0.35762064, 0.18051042],
        [0.2126, 0.7152, 0.0722],
        [0.01932141, 0.11916382, 0.95034478]
    ]

    private static let xyzToSrgb: [[Double]] = [
        [3.2413774792388685, -1.5376652402851851, -0.49885366846268053],
        [-0.9691452513005321, 1.8758853451067872, 0.04156585616912061],
        [0.05562093689691305, -0.20395524564742123, 1.0571799111220335]
    ]

    private static let vcN = 0.18418651851244416
    private static let vcAW = 29.980997194447333
    private static let vcNBB = 1.0169191804458755
    private static let vcNCB = 1.0169191804458755
    private static let vcC = 0.69
    private static let vcNC = 1.0
    private static let vcFL = 0.3884814537800353
    private static let vcZ = 1.909169568483652
    private static let vcRgbD: [Double] = [1.02117770275752, 0.9863077294280124, 0.9339605082802299]

    // MARK: sRGB

    static func linearized(_ component: Int) -> Double {
        let normalized = Double(component.clamped(0, 255)) / 255.0
        return normalized <= 0.040449936 ? normalized / 12.92 * 100.0 : pow((normalized + 0.055) / 1.055, 2.4) * 100.0
    }

    static func delinearized(_ component: Double) -> Int {
        let normalized = component / 100.0
        let value = normalized <= 0.0031308 ? normalized * 12.92 : 1.055 * pow(normalized, 1.0 / 2.4) - 0.055
        return Int((value * 255.0).rounded()).clamped(0, 255)
    }

    static func labF(_ t: Double) -> Double {
        let e = 216.0 / 24389.0
        let kappa = 24389.0 / 27.0
        return t > e ? cbrt(t) : (kappa * t + 16.0) / 116.0
    }

    static func labInvf(_ ft: Double) -> Double {
        let e = 216.0 / 24389.0
        let kappa = 24389.0 / 27.0
        let cubed = ft * ft * ft
        return cubed > e ? cubed : (116.0 * ft - 16.0) / kappa
    }

    static func yFromLstar(_ lstar: Double) -> Double { 100.0 * labInvf((lstar + 16.0) / 116.0) }

    static func lstarFromY(_ y: Double) -> Double { 116.0 * labF(y / 100.0) - 16.0 }

    static func rgbFromLinear(_ r: Double, _ g: Double, _ b: Double) -> RGBColor {
        RGBColor(red: delinearized(r), green: delinearized(g), blue: delinearized(b))
    }

    static func sanitizeDegrees(_ degrees: Double) -> Double {
        var value = degrees.truncatingRemainder(dividingBy: 360.0)
        if value < 0 { value += 360.0 }
        return value
    }

    // MARK: sRGB → HCT

    static func hct(from color: RGBColor) -> HctColor {
        let r = linearized(color.red)
        let g = linearized(color.green)
        let b = linearized(color.blue)

        let x = srgbToXYZ[0][0] * r + srgbToXYZ[0][1] * g + srgbToXYZ[0][2] * b
        let y = srgbToXYZ[1][0] * r + srgbToXYZ[1][1] * g + srgbToXYZ[1][2] * b
        let z = srgbToXYZ[2][0] * r + srgbToXYZ[2][1] * g + srgbToXYZ[2][2] * b

        let rT = 0.401288 * x + 0.650173 * y - 0.051461 * z
        let gT = -0.250268 * x + 1.204414 * y + 0.045854 * z
        let bT = -0.002079 * x + 0.048952 * y + 0.953127 * z

        let rD = vcRgbD[0] * rT
        let gD = vcRgbD[1] * gT
        let bD = vcRgbD[2] * bT

        let rAF = pow(vcFL * abs(rD) / 100.0, 0.42)
        let gAF = pow(vcFL * abs(gD) / 100.0, 0.42)
        let bAF = pow(vcFL * abs(bD) / 100.0, 0.42)

        let rA = (rD < 0 ? -1.0 : 1.0) * 400.0 * rAF / (rAF + 27.13)
        let gA = (gD < 0 ? -1.0 : 1.0) * 400.0 * gAF / (gAF + 27.13)
        let bA = (bD < 0 ? -1.0 : 1.0) * 400.0 * bAF / (bAF + 27.13)

        let a = (11.0 * rA - 12.0 * gA + bA) / 11.0
        let bCam = (rA + gA - 2.0 * bA) / 9.0
        let u = (20.0 * rA + 20.0 * gA + 21.0 * bA) / 20.0
        let p2 = (40.0 * rA + 20.0 * gA + bA) / 20.0

        let hue = sanitizeDegrees(atan2(bCam, a) * 180.0 / .pi)
        let ac = p2 * vcNBB
        let j = 100.0 * pow(ac / vcAW, vcC * vcZ)

        let huePrime = hue < 20.14 ? hue + 360.0 : hue
        let eHue = 0.25 * (cos(huePrime * .pi / 180.0 + 2.0) + 3.8)
        let p1 = (50000.0 / 13.0) * eHue * vcNC * vcNCB
        let t = p1 * hypot(a, bCam) / (u + 0.305)
        let alpha = pow(1.64 - pow(0.29, vcN), 0.73) * pow(t, 0.9)
        let chroma = alpha * sqrt(j / 100.0)
        return HctColor(hue: hue, chroma: chroma, tone: lstarFromY(y))
    }

    // MARK: HCT → sRGB

    /// `nil`, если тройка не помещается в sRGB — как `-1` в Android-версии.
    static func rgb(j: Double, c: Double, h: Double) -> RGBColor? {
        if c <= 0.0001 || j <= 0.0001 {
            let y = 100.0 * pow(j / 100.0, 1.0 / (vcC * vcZ))
            let linear = yFromLstar(lstarFromY(y))
            return rgbFromLinear(linear, linear, linear)
        }
        let alpha = c / sqrt(j / 100.0)
        let t = pow(alpha / pow(1.64 - pow(0.29, vcN), 0.73), 1.0 / 0.9)
        let hRad = h * .pi / 180.0
        let eHue = 0.25 * (cos(hRad + 2.0) + 3.8)
        let ac = vcAW * pow(j / 100.0, 1.0 / vcC / vcZ)
        let p1 = eHue * (50000.0 / 13.0) * vcNC * vcNCB
        let p2 = ac / vcNBB
        let hSin = sin(hRad)
        let hCos = cos(hRad)
        let gamma = 23.0 * (p2 + 0.305) * t / (23.0 * p1 + 11.0 * t * hCos + 108.0 * t * hSin)
        let a = gamma * hCos
        let b = gamma * hSin
        let rA = (460.0 * p2 + 451.0 * a + 288.0 * b) / 1403.0
        let gA = (460.0 * p2 - 891.0 * a - 261.0 * b) / 1403.0
        let bA = (460.0 * p2 - 220.0 * a - 6300.0 * b) / 1403.0

        func inverseCompensate(_ xA: Double, _ d: Double) -> Double {
            let base = max(0.0, (27.13 * abs(xA)) / (400.0 - abs(xA)))
            return (xA < 0 ? -1.0 : 1.0) * (100.0 / vcFL) * pow(base, 1.0 / 0.42) / d
        }

        let rF = inverseCompensate(rA, vcRgbD[0])
        let gF = inverseCompensate(gA, vcRgbD[1])
        let bF = inverseCompensate(bA, vcRgbD[2])

        let x = 1.86206786 * rF - 1.01125463 * gF + 0.14918677 * bF
        let y = 0.38752654 * rF + 0.62144744 * gF - 0.00897398 * bF
        let z = -0.01584150 * rF - 0.03412294 * gF + 1.04996444 * bF

        let rL = xyzToSrgb[0][0] * x + xyzToSrgb[0][1] * y + xyzToSrgb[0][2] * z
        let gL = xyzToSrgb[1][0] * x + xyzToSrgb[1][1] * y + xyzToSrgb[1][2] * z
        let bL = xyzToSrgb[2][0] * x + xyzToSrgb[2][1] * y + xyzToSrgb[2][2] * z

        let components = [rL, gL, bL]
        if components.contains(where: { $0 < -0.01 || $0 > 100.01 }) { return nil }
        return rgbFromLinear(min(max(rL, 0), 100), min(max(gL, 0), 100), min(max(bL, 0), 100))
    }

    /// Точный цвет для HCT(hue, chroma, tone): бисекция по J и, если хрома
    /// не помещается в sRGB, поиск максимально близкой допустимой.
    static func solve(hueDegrees: Double, chroma: Double, tone: Double) -> RGBColor {
        if tone <= 0.0001 { return .black }
        if tone >= 99.9999 { return .white }
        if chroma <= 0.0001 {
            let y = yFromLstar(tone)
            return rgbFromLinear(y, y, y)
        }

        let hue = sanitizeDegrees(hueDegrees)
        let targetY = yFromLstar(tone)

        func findByJ(_ c: Double) -> RGBColor? {
            var lowJ = 0.0
            var highJ = 100.0
            var best: RGBColor?
            var bestDiff = Double.greatestFiniteMagnitude
            for _ in 0..<22 {
                let midJ = (lowJ + highJ) * 0.5
                if let candidate = rgb(j: midJ, c: c, h: hue) {
                    let r = linearized(candidate.red)
                    let g = linearized(candidate.green)
                    let b = linearized(candidate.blue)
                    let candY = srgbToXYZ[1][0] * r + srgbToXYZ[1][1] * g + srgbToXYZ[1][2] * b
                    let diff = abs(candY - targetY)
                    if diff < bestDiff {
                        bestDiff = diff
                        best = candidate
                    }
                    if candY < targetY { lowJ = midJ } else { highJ = midJ }
                } else if tone > 50.0 {
                    lowJ = midJ
                } else {
                    highJ = midJ
                }
            }
            return bestDiff < 0.8 ? best : nil
        }

        if let exact = findByJ(chroma) { return exact }

        var low = 0.0
        var high = chroma
        var fallback: RGBColor?
        for _ in 0..<14 {
            let mid = (low + high) * 0.5
            if let attempt = findByJ(mid) {
                fallback = attempt
                low = mid
            } else {
                high = mid
            }
        }
        if let fallback { return fallback }

        let y = yFromLstar(tone)
        return rgbFromLinear(y, y, y)
    }

    // MARK: Палитра

    /// Роли Material 3, которые нужны приложению. Значения тонов повторяют
    /// generateScheme из Android, чтобы палитра совпадала пиксель в пиксель.
    struct Scheme: Equatable {
        var primary: RGBColor
        var onPrimary: RGBColor
        var primaryContainer: RGBColor
        var onPrimaryContainer: RGBColor
        var secondary: RGBColor
        var secondaryContainer: RGBColor
        var onSecondaryContainer: RGBColor
        var tertiary: RGBColor
        var tertiaryContainer: RGBColor
        var background: RGBColor
        var onBackground: RGBColor
        var surface: RGBColor
        var onSurface: RGBColor
        var surfaceVariant: RGBColor
        var onSurfaceVariant: RGBColor
        var surfaceContainerLowest: RGBColor
        var surfaceContainerLow: RGBColor
        var surfaceContainer: RGBColor
        var surfaceContainerHigh: RGBColor
        var surfaceContainerHighest: RGBColor
        var outline: RGBColor
        var outlineVariant: RGBColor
    }

    static func generateScheme(seed: RGBColor, dark: Bool) -> Scheme {
        let base = hct(from: seed)
        let hue = base.hue
        let mono = base.isMonochrome
        let primaryChroma = mono ? 0.0 : min(max(base.chroma, 32.0), 44.0)
        let secondaryChroma = mono ? 0.0 : 16.0
        let tertiaryHue = sanitizeDegrees(hue + 60.0)
        let tertiaryChroma = mono ? 0.0 : 24.0
        let neutralChroma = mono ? 0.0 : 5.0
        let neutralVariantChroma = mono ? 0.0 : 8.0

        func color(_ chroma: Double, _ tone: Double) -> RGBColor {
            solve(hueDegrees: hue, chroma: chroma, tone: tone)
        }
        func tertiary(_ tone: Double) -> RGBColor {
            solve(hueDegrees: tertiaryHue, chroma: tertiaryChroma, tone: tone)
        }

        if dark {
            return Scheme(
                primary: color(primaryChroma, 80),
                onPrimary: color(primaryChroma, 20),
                primaryContainer: color(primaryChroma, 30),
                onPrimaryContainer: color(primaryChroma, 90),
                secondary: color(secondaryChroma, 80),
                secondaryContainer: color(secondaryChroma, 30),
                onSecondaryContainer: color(secondaryChroma, 90),
                tertiary: tertiary(80),
                tertiaryContainer: tertiary(30),
                background: color(neutralChroma, 6),
                onBackground: color(neutralChroma, 90),
                surface: color(neutralChroma, 6),
                onSurface: color(neutralChroma, 90),
                surfaceVariant: color(neutralVariantChroma, 30),
                onSurfaceVariant: color(neutralVariantChroma, 80),
                surfaceContainerLowest: color(neutralChroma, 4),
                surfaceContainerLow: color(neutralChroma, 10),
                surfaceContainer: color(neutralChroma, 12),
                surfaceContainerHigh: color(neutralChroma, 17),
                surfaceContainerHighest: color(neutralChroma, 22),
                outline: color(neutralVariantChroma, 60),
                outlineVariant: color(neutralVariantChroma, 30)
            )
        }
        return Scheme(
            primary: color(primaryChroma, 40),
            onPrimary: color(primaryChroma, 100),
            primaryContainer: color(primaryChroma, 90),
            onPrimaryContainer: color(primaryChroma, 10),
            secondary: color(secondaryChroma, 40),
            secondaryContainer: color(secondaryChroma, 90),
            onSecondaryContainer: color(secondaryChroma, 10),
            tertiary: tertiary(40),
            tertiaryContainer: tertiary(90),
            background: color(neutralChroma, 98),
            onBackground: color(neutralChroma, 10),
            surface: color(neutralChroma, 98),
            onSurface: color(neutralChroma, 10),
            surfaceVariant: color(neutralVariantChroma, 90),
            onSurfaceVariant: color(neutralVariantChroma, 30),
            surfaceContainerLowest: color(neutralChroma, 100),
            surfaceContainerLow: color(neutralChroma, 96),
            surfaceContainer: color(neutralChroma, 94),
            surfaceContainerHigh: color(neutralChroma, 92),
            surfaceContainerHighest: color(neutralChroma, 90),
            outline: color(neutralVariantChroma, 50),
            outlineVariant: color(neutralVariantChroma, 80)
        )
    }

    /// AMOLED: в тёмной теме фон становится чистым чёрным, остальные роли
    /// затемняются на ту же величину, чтобы контраст сохранился.
    static func applyingAMOLED(_ scheme: Scheme) -> Scheme {
        var value = scheme
        value.surface = .black
        value.background = .black
        value.surfaceContainerLowest = RGBColor(red: 10, green: 10, blue: 10)
        value.surfaceContainerLow = RGBColor(red: 18, green: 18, blue: 18)
        value.surfaceContainer = RGBColor(red: 24, green: 24, blue: 24)
        value.surfaceContainerHigh = RGBColor(red: 30, green: 30, blue: 30)
        value.surfaceContainerHighest = RGBColor(red: 38, green: 38, blue: 38)
        return value
    }
}
