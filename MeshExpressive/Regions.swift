import Foundation

enum ProviderType: String, Codable, Hashable {
    case mesh
    case gosuslugiMySchool
}

struct RegionConfig: Identifiable, Codable, Hashable {
    let rgn: Int
    let name: String
    let shortName: String
    let apiSchoolUrl: String
    let apiBaseUrl: String
    let authBaseUrl: String
    let usesMosRuOAuth: Bool
    let providerType: ProviderType
    let mesSubsystem: String
    let isCollege: Bool
    let deeplinkScheme: String

    var id: String { "\(rgn)-\(apiSchoolUrl)" }
    var isMoscowRegion: Bool { rgn == RegionRegistry.moscowID || rgn == RegionRegistry.moscowCollegeID }
    /// В Татарстане вместо «Москвёнка» — «Обркарта».
    var usesObrkarta: Bool { rgn == 16 }
    var supportsQrLogin: Bool { isMoscowRegion && !isCollege && !usesObrkarta }
    var isGosuslugiProvider: Bool { providerType == .gosuslugiMySchool }
    var ejApiPrefix: String { isCollege ? "api/profeducation" : "api/ej" }
    var eventCalendarPrefix: String { isCollege ? "api/profeducation/eventcalendar" : "api/eventcalendar" }
    var familyMobilePrefix: String { isCollege ? "/api/profeducation/family/mobile/v1/" : "/api/family/mobile/v1/" }
    var apiHost: String { URL(string: apiSchoolUrl)?.host ?? "school.mos.ru" }
}

enum RegionRegistry {
    static let moscowID = 77
    static let moscowCollegeID = 7701
    static let gosuslugiRfID = 99
    static let customID = 0

    static let moscow = RegionConfig(
        rgn: moscowID,
        name: "Москва (МЭШ)",
        shortName: "Москва",
        apiSchoolUrl: "https://school.mos.ru",
        apiBaseUrl: "https://dnevnik.mos.ru",
        authBaseUrl: "https://school.mos.ru",
        usesMosRuOAuth: true,
        providerType: .mesh,
        mesSubsystem: "familymp",
        isCollege: false,
        deeplinkScheme: "dnevnik-mes"
    )

    static let moscowCollege = RegionConfig(
        rgn: moscowCollegeID,
        name: "Москва (Колледж МЭШ / СПО)",
        shortName: "Колледж МЭШ",
        apiSchoolUrl: "https://school.mos.ru",
        apiBaseUrl: "https://school.mos.ru",
        authBaseUrl: "https://school.mos.ru",
        usesMosRuOAuth: true,
        providerType: .mesh,
        mesSubsystem: "familypom",
        isCollege: true,
        deeplinkScheme: "diary-po"
    )

    static let presets: [RegionConfig] = [
        moscow,
        moscowCollege,
        RegionConfig(
            rgn: 50, name: "Московская область", shortName: "Подмосковье",
            apiSchoolUrl: "https://authedu.mosreg.ru", apiBaseUrl: "https://myschool.mosreg.ru",
            authBaseUrl: "https://authedu.mosreg.ru", usesMosRuOAuth: false,
            providerType: .mesh, mesSubsystem: "familymp", isCollege: false, deeplinkScheme: "dnevnik-mes"
        ),
        RegionConfig(
            rgn: 16, name: "Республика Татарстан", shortName: "Татарстан",
            apiSchoolUrl: "https://ms-edu.tatar.ru", apiBaseUrl: "https://school-edu.tatar.ru",
            authBaseUrl: "https://ms-edu.tatar.ru", usesMosRuOAuth: false,
            providerType: .mesh, mesSubsystem: "familymp", isCollege: false, deeplinkScheme: "dnevnik-mes"
        ),
        RegionConfig(
            rgn: 2, name: "Республика Башкортостан", shortName: "Башкортостан",
            apiSchoolUrl: "https://dnevnik.edurb.ru", apiBaseUrl: "https://dnevnik.edurb.ru",
            authBaseUrl: "https://dnevnik.edurb.ru", usesMosRuOAuth: false,
            providerType: .mesh, mesSubsystem: "familymp", isCollege: false, deeplinkScheme: "dnevnik-mes"
        ),
        RegionConfig(
            rgn: 72, name: "Тюменская область", shortName: "Тюмень",
            apiSchoolUrl: "https://myschool.72to.ru", apiBaseUrl: "https://education.72to.ru",
            authBaseUrl: "https://myschool.72to.ru", usesMosRuOAuth: false,
            providerType: .mesh, mesSubsystem: "familymp", isCollege: false, deeplinkScheme: "dnevnik-mes"
        ),
        RegionConfig(
            rgn: 40, name: "Калужская область", shortName: "Калуга",
            apiSchoolUrl: "https://education.admoblkaluga.ru", apiBaseUrl: "https://dnevnik.admoblkaluga.ru",
            authBaseUrl: "https://education.admoblkaluga.ru", usesMosRuOAuth: false,
            providerType: .mesh, mesSubsystem: "familymp", isCollege: false, deeplinkScheme: "dnevnik-mes"
        ),
        RegionConfig(
            rgn: gosuslugiRfID, name: "Госуслуги Моя школа (РФ)", shortName: "Госуслуги",
            apiSchoolUrl: "https://www.gosuslugi.ru", apiBaseUrl: "https://lk.gosuslugi.ru",
            authBaseUrl: "https://esia.gosuslugi.ru", usesMosRuOAuth: false,
            providerType: .gosuslugiMySchool, mesSubsystem: "familymp", isCollege: false, deeplinkScheme: "dnevnik-mes"
        )
    ]

    private static let storageKey = "selected_region_config"
    private static let collegeRoleKey = "college_role_id"

    static var current: RegionConfig {
        get {
            guard let data = UserDefaults.standard.data(forKey: storageKey),
                  let decoded = try? JSONDecoder().decode(RegionConfig.self, from: data) else {
                return moscow
            }
            return decoded
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(data, forKey: storageKey)
            }
        }
    }

    static var collegeRoleId: String {
        get {
            let stored = UserDefaults.standard.string(forKey: collegeRoleKey) ?? "32"
            return (stored == "1" || stored == "2" || stored == "32") ? stored : "32"
        }
        set {
            let valid = (newValue == "1" || newValue == "2" || newValue == "32") ? newValue : "32"
            UserDefaults.standard.set(valid, forKey: collegeRoleKey)
        }
    }

    static func custom(url rawURL: String) -> RegionConfig? {
        var trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if !trimmed.lowercased().hasPrefix("http://") && !trimmed.lowercased().hasPrefix("https://") {
            trimmed = "https://" + trimmed
        }
        guard var components = URLComponents(string: trimmed), let host = components.host, !host.isEmpty else { return nil }
        components.path = components.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let path = components.path.isEmpty ? "" : "/" + components.path
        // Раньше scheme/port/path терялись: работал только https://host:443 в корне.
        let scheme = components.scheme ?? "https"
        let port = components.port.map { ":\($0)" } ?? ""
        let base = "\(scheme)://\(host)\(port)\(path)"
        return RegionConfig(
            rgn: customID,
            name: "Свой сервер (\(host))",
            shortName: host,
            apiSchoolUrl: base,
            apiBaseUrl: base,
            authBaseUrl: base,
            usesMosRuOAuth: false,
            providerType: .mesh,
            mesSubsystem: "familymp",
            isCollege: false,
            deeplinkScheme: "dnevnik-mes"
        )
    }

    static func rewritePath(_ path: String, for region: RegionConfig) -> String {
        var result = path.hasPrefix("/") ? path : region.familyMobilePrefix + path
        if region.isCollege {
            if result.hasPrefix("/api/family/mobile/") {
                result = result.replacingOccurrences(of: "/api/family/mobile/", with: "/api/profeducation/family/mobile/")
            } else if result.hasPrefix("/api/ej/") && !result.contains("/acl/") {
                result = result.replacingOccurrences(of: "/api/ej/", with: "/api/profeducation/")
            } else if result.hasPrefix("/api/eventcalendar/") {
                result = result.replacingOccurrences(of: "/api/eventcalendar/", with: "/api/profeducation/eventcalendar/")
            }
        }
        return result
    }
}
