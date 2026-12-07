"""Reference check of the HCT port: computes the same formulas in Python so
the Swift expectations can be validated without a Mac.

Run: python tools/hct_reference.py
"""
import math

SRGB_TO_XYZ = [
    [0.41233895, 0.35762064, 0.18051042],
    [0.2126, 0.7152, 0.0722],
    [0.01932141, 0.11916382, 0.95034478],
]
XYZ_TO_SRGB = [
    [3.2413774792388685, -1.5376652402851851, -0.49885366846268053],
    [-0.9691452513005321, 1.8758853451067872, 0.04156585616912061],
    [0.05562093689691305, -0.20395524564742123, 1.0571799111220335],
]

VC_N = 0.18418651851244416
VC_AW = 29.980997194447333
VC_NBB = 1.0169191804458755
VC_NCB = 1.0169191804458755
VC_C = 0.69
VC_NC = 1.0
VC_FL = 0.3884814537800353
VC_Z = 1.909169568483652
VC_RGB_D = [1.02117770275752, 0.9863077294280124, 0.9339605082802299]


def clamp(value, low, high):
    return max(low, min(high, value))


def linearized(component):
    normalized = clamp(component, 0, 255) / 255.0
    if normalized <= 0.040449936:
        return normalized / 12.92 * 100.0
    return ((normalized + 0.055) / 1.055) ** 2.4 * 100.0


def delinearized(component):
    normalized = component / 100.0
    if normalized <= 0.0031308:
        value = normalized * 12.92
    else:
        value = 1.055 * normalized ** (1.0 / 2.4) - 0.055
    return int(clamp(round(value * 255.0), 0, 255))


def lab_f(t):
    e = 216.0 / 24389.0
    kappa = 24389.0 / 27.0
    return t ** (1.0 / 3.0) if t > e else (kappa * t + 16.0) / 116.0


def lab_invf(ft):
    e = 216.0 / 24389.0
    kappa = 24389.0 / 27.0
    cubed = ft ** 3
    return cubed if cubed > e else (116.0 * ft - 16.0) / kappa


def y_from_lstar(lstar):
    return 100.0 * lab_invf((lstar + 16.0) / 116.0)


def lstar_from_y(y):
    return 116.0 * lab_f(y / 100.0) - 16.0


def rgb_from_linear(r, g, b):
    return (delinearized(r), delinearized(g), delinearized(b))


def sanitize(degrees):
    value = math.fmod(degrees, 360.0)
    if value < 0:
        value += 360.0
    return value


def hct(rgb):
    r, g, b = (linearized(c) for c in rgb)
    x = SRGB_TO_XYZ[0][0] * r + SRGB_TO_XYZ[0][1] * g + SRGB_TO_XYZ[0][2] * b
    y = SRGB_TO_XYZ[1][0] * r + SRGB_TO_XYZ[1][1] * g + SRGB_TO_XYZ[1][2] * b
    z = SRGB_TO_XYZ[2][0] * r + SRGB_TO_XYZ[2][1] * g + SRGB_TO_XYZ[2][2] * b

    r_t = 0.401288 * x + 0.650173 * y - 0.051461 * z
    g_t = -0.250268 * x + 1.204414 * y + 0.045854 * z
    b_t = -0.002079 * x + 0.048952 * y + 0.953127 * z

    r_d = VC_RGB_D[0] * r_t
    g_d = VC_RGB_D[1] * g_t
    b_d = VC_RGB_D[2] * b_t

    r_af = (VC_FL * abs(r_d) / 100.0) ** 0.42
    g_af = (VC_FL * abs(g_d) / 100.0) ** 0.42
    b_af = (VC_FL * abs(b_d) / 100.0) ** 0.42

    r_a = math.copysign(400.0 * r_af / (r_af + 27.13), r_d)
    g_a = math.copysign(400.0 * g_af / (g_af + 27.13), g_d)
    b_a = math.copysign(400.0 * b_af / (b_af + 27.13), b_d)

    a = (11.0 * r_a - 12.0 * g_a + b_a) / 11.0
    b_cam = (r_a + g_a - 2.0 * b_a) / 9.0
    u = (20.0 * r_a + 20.0 * g_a + 21.0 * b_a) / 20.0
    p2 = (40.0 * r_a + 20.0 * g_a + b_a) / 20.0

    hue = sanitize(math.degrees(math.atan2(b_cam, a)))
    ac = p2 * VC_NBB
    j = 100.0 * (ac / VC_AW) ** (VC_C * VC_Z)

    hue_prime = hue + 360.0 if hue < 20.14 else hue
    e_hue = 0.25 * (math.cos(math.radians(hue_prime) + 2.0) + 3.8)
    p1 = (50000.0 / 13.0) * e_hue * VC_NC * VC_NCB
    t = p1 * math.hypot(a, b_cam) / (u + 0.305)
    alpha = (1.64 - 0.29 ** VC_N) ** 0.73 * t ** 0.9
    chroma = alpha * math.sqrt(j / 100.0)
    return hue, chroma, lstar_from_y(y)


def rgb_from_jch(j, c, h):
    if c <= 0.0001 or j <= 0.0001:
        y = 100.0 * (j / 100.0) ** (1.0 / (VC_C * VC_Z))
        linear = y_from_lstar(lstar_from_y(y))
        return rgb_from_linear(linear, linear, linear)
    alpha = c / math.sqrt(j / 100.0)
    t = (alpha / (1.64 - 0.29 ** VC_N) ** 0.73) ** (1.0 / 0.9)
    h_rad = math.radians(h)
    e_hue = 0.25 * (math.cos(h_rad + 2.0) + 3.8)
    ac = VC_AW * (j / 100.0) ** (1.0 / VC_C / VC_Z)
    p1 = e_hue * (50000.0 / 13.0) * VC_NC * VC_NCB
    p2 = ac / VC_NBB
    h_sin, h_cos = math.sin(h_rad), math.cos(h_rad)
    gamma = 23.0 * (p2 + 0.305) * t / (23.0 * p1 + 11.0 * t * h_cos + 108.0 * t * h_sin)
    a = gamma * h_cos
    b = gamma * h_sin
    r_a = (460.0 * p2 + 451.0 * a + 288.0 * b) / 1403.0
    g_a = (460.0 * p2 - 891.0 * a - 261.0 * b) / 1403.0
    b_a = (460.0 * p2 - 220.0 * a - 6300.0 * b) / 1403.0

    def inv(x_a, d):
        base = max(0.0, (27.13 * abs(x_a)) / (400.0 - abs(x_a)))
        return math.copysign((100.0 / VC_FL) * base ** (1.0 / 0.42) / d, x_a)

    r_f = inv(r_a, VC_RGB_D[0])
    g_f = inv(g_a, VC_RGB_D[1])
    b_f = inv(b_a, VC_RGB_D[2])

    x = 1.86206786 * r_f - 1.01125463 * g_f + 0.14918677 * b_f
    y = 0.38752654 * r_f + 0.62144744 * g_f - 0.00897398 * b_f
    z = -0.01584150 * r_f - 0.03412294 * g_f + 1.04996444 * b_f

    r_l = XYZ_TO_SRGB[0][0] * x + XYZ_TO_SRGB[0][1] * y + XYZ_TO_SRGB[0][2] * z
    g_l = XYZ_TO_SRGB[1][0] * x + XYZ_TO_SRGB[1][1] * y + XYZ_TO_SRGB[1][2] * z
    b_l = XYZ_TO_SRGB[2][0] * x + XYZ_TO_SRGB[2][1] * y + XYZ_TO_SRGB[2][2] * z

    for value in (r_l, g_l, b_l):
        if value < -0.01 or value > 100.01:
            return None
    return rgb_from_linear(clamp(r_l, 0, 100), clamp(g_l, 0, 100), clamp(b_l, 0, 100))


def solve(hue_deg, chroma, tone):
    if tone <= 0.0001:
        return (0, 0, 0)
    if tone >= 99.9999:
        return (255, 255, 255)
    if chroma <= 0.0001:
        y = y_from_lstar(tone)
        return rgb_from_linear(y, y, y)

    hue = sanitize(hue_deg)
    target_y = y_from_lstar(tone)

    def find_by_j(c):
        low, high = 0.0, 100.0
        best, best_diff = None, float("inf")
        for _ in range(22):
            mid = (low + high) * 0.5
            candidate = rgb_from_jch(mid, c, hue)
            if candidate is not None:
                r, g, b = (linearized(v) for v in candidate)
                cand_y = SRGB_TO_XYZ[1][0] * r + SRGB_TO_XYZ[1][1] * g + SRGB_TO_XYZ[1][2] * b
                diff = abs(cand_y - target_y)
                if diff < best_diff:
                    best_diff, best = diff, candidate
                if cand_y < target_y:
                    low = mid
                else:
                    high = mid
            elif tone > 50.0:
                low = mid
            else:
                high = mid
        return best if best_diff < 0.8 else None

    exact = find_by_j(chroma)
    if exact:
        return exact

    low, high, fallback = 0.0, chroma, None
    for _ in range(14):
        mid = (low + high) * 0.5
        attempt = find_by_j(mid)
        if attempt:
            fallback = attempt
            low = mid
        else:
            high = mid
    if fallback:
        return fallback
    y = y_from_lstar(tone)
    return rgb_from_linear(y, y, y)


def luminance(rgb):
    def channel(value):
        normalized = value / 255.0
        return normalized / 12.92 if normalized <= 0.04045 else ((normalized + 0.055) / 1.055) ** 2.4
    return 0.2126 * channel(rgb[0]) + 0.7152 * channel(rgb[1]) + 0.0722 * channel(rgb[2])


def contrast(a, b):
    la, lb = luminance(a), luminance(b)
    return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)


def scheme(seed, dark):
    base_hue, base_chroma, _ = hct(seed)
    mono = base_chroma < 3.0
    primary_chroma = 0.0 if mono else clamp(base_chroma, 32.0, 44.0)
    secondary_chroma = 0.0 if mono else 16.0
    tertiary_hue = sanitize(base_hue + 60.0)
    tertiary_chroma = 0.0 if mono else 24.0
    neutral = 0.0 if mono else 5.0
    neutral_variant = 0.0 if mono else 8.0

    def c(chroma, tone):
        return solve(base_hue, chroma, tone)

    def t(tone):
        return solve(tertiary_hue, tertiary_chroma, tone)

    if dark:
        return {
            "primary": c(primary_chroma, 80), "onPrimary": c(primary_chroma, 20),
            "primaryContainer": c(primary_chroma, 30), "onPrimaryContainer": c(primary_chroma, 90),
            "surface": c(neutral, 6), "onSurface": c(neutral, 90),
            "surfaceContainerLow": c(neutral, 10), "surfaceContainerHigh": c(neutral, 17),
            "surfaceContainerHighest": c(neutral, 22),
            "tertiary": t(80), "tertiaryContainer": t(30),
        }
    return {
        "primary": c(primary_chroma, 40), "onPrimary": c(primary_chroma, 100),
        "primaryContainer": c(primary_chroma, 90), "onPrimaryContainer": c(primary_chroma, 10),
        "surface": c(neutral, 98), "onSurface": c(neutral, 10),
        "surfaceContainerLow": c(neutral, 96), "surfaceContainerHigh": c(neutral, 92),
        "surfaceContainerHighest": c(neutral, 90),
        "tertiary": t(40), "tertiaryContainer": t(90),
    }


def report():
    print("white HCT:", [round(v, 2) for v in hct((255, 255, 255))])
    print("black HCT:", [round(v, 2) for v in hct((0, 0, 0))])
    print("red   HCT:", [round(v, 2) for v in hct((255, 0, 0))])
    print("green HCT:", [round(v, 2) for v in hct((0, 255, 0))])
    print("blue  HCT:", [round(v, 2) for v in hct((0, 0, 255))])
    print("gray  HCT:", [round(v, 2) for v in hct((128, 128, 128))])
    print()
    for tone in range(10, 100, 10):
        color = solve(264, 40, tone)
        back = hct(color)
        print("tone", tone, "->", color, "back hue/tone:", round(back[0], 1), round(back[2], 2))
    print()
    print("chroma150:", solve(120, 150, 50), "->", [round(v, 2) for v in hct(solve(120, 150, 50))])
    print()
    for dark in (False, True):
        s = scheme((0x4F, 0x5B, 0xD5), dark)
        label = "dark" if dark else "light"
        print(label, {k: v for k, v in s.items() if k in ("primary", "onPrimary", "surface", "onSurface", "primaryContainer", "onPrimaryContainer")})
        print(label, "contrast primary/onPrimary", round(contrast(s["primary"], s["onPrimary"]), 2),
              "surface/onSurface", round(contrast(s["surface"], s["onSurface"]), 2),
              "container", round(contrast(s["primaryContainer"], s["onPrimaryContainer"]), 2))
        print(label, "surfaces L:", [round(luminance(s[k]), 4) for k in ("surfaceContainerLow", "surfaceContainerHigh", "surfaceContainerHighest")])
    print()
    warm = scheme((0xD9, 0x5B, 0x43), False)
    cool = scheme((0x2B, 0x6C, 0xB0), False)
    print("warm primary hue:", round(hct(warm["primary"])[0], 1), warm["primary"])
    print("cool primary hue:", round(hct(cool["primary"])[0], 1), cool["primary"])
    mono = scheme((120, 120, 120), False)
    print("mono primary:", mono["primary"], "delta rb:", abs(mono["primary"][0] - mono["primary"][2]))


if __name__ == "__main__":
    report()
