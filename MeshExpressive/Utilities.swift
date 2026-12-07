import SwiftUI

// Порт утилит Android-версии: LinkUtils.kt (распознавание ссылок в тексте),
// DateUtils.kt (относительные даты, учебный год, сокращения периодов) и
// MeshFileDownloader.kt (разбор имени файла и MIME-типа из ответа сервера).

// MARK: - Ссылки

struct ExtractedLink: Equatable {
    let start: Int
    let end: Int
    let displayURL: String
    let targetURL: String
}

enum LinkUtils {
    /// Шаблон из LinkUtils.kt: явные схемы и «голые» домены с известной зоной.
    private static let pattern = #"(?:https?://|www\.)[^\s<>"'\u{00AB}\u{00BB}]+|(?:(?<=^)|(?<=[\s(\[\u{00AB}"']))(?:[a-zA-Z0-9-]+\.)+(?:[a-zA-Z]{2,10}/[^\s<>"'\u{00AB}\u{00BB}]*|(?:ru|com|org|net|edu|gov|su|io|me|be|cc|tv|by|kz|info|pro|site|online|app|dev|gle|ly|рф)(?=$|[\s.,;:!?)\]\u{00BB}"']))"#

    private static let regex: NSRegularExpression? = {
        try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }()

    static func extractLinks(_ text: String) -> [ExtractedLink] {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let regex else { return [] }
        let ns = text as NSString
        var links: [ExtractedLink] = []
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let start = match.range.location
            // Часть адреса почты не считается ссылкой.
            if start > 0, ns.character(at: start - 1) == 0x40 { continue }
            let trimmed = trimTrailingPunctuation(ns.substring(with: match.range))
            guard !trimmed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            let withoutScheme = trimmed
                .replacingOccurrences(of: "https://", with: "", options: .caseInsensitive)
                .replacingOccurrences(of: "http://", with: "", options: .caseInsensitive)
                .components(separatedBy: CharacterSet(charactersIn: "/?#"))
                .first ?? ""
            guard withoutScheme.contains("."),
                  !withoutScheme.hasPrefix("."),
                  !withoutScheme.hasSuffix(".") else { continue }
            links.append(
                ExtractedLink(
                    start: start,
                    end: start + trimmed.count,
                    displayURL: trimmed,
                    targetURL: normalizeUrl(trimmed)
                )
            )
        }
        return links
    }

    static func normalizeUrl(_ rawURL: String) -> String {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let lower = trimmed.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") { return trimmed }
        return "https://" + trimmed
    }

    /// Срезает хвостовую пунктуацию, но не трогает закрывающие скобки,
    /// у которых есть пара внутри ссылки (адреса в Википедии и т.п.).
    static func trimTrailingPunctuation(_ raw: String) -> String {
        var chars = Array(raw)
        let punctuation = Set(".,;:!?\"'«»<>`")
        while let last = chars.last {
            if punctuation.contains(last) {
                chars.removeLast()
                continue
            }
            if last == ")" {
                let text = String(chars)
                if text.filter({ $0 == ")" }).count > text.filter({ $0 == "(" }).count { chars.removeLast(); continue }
                break
            }
            if last == "]" {
                let text = String(chars)
                if text.filter({ $0 == "]" }).count > text.filter({ $0 == "[" }).count { chars.removeLast(); continue }
                break
            }
            if last == "}" {
                let text = String(chars)
                if text.filter({ $0 == "}" }).count > text.filter({ $0 == "{" }).count { chars.removeLast(); continue }
                break
            }
            break
        }
        return String(chars)
    }
}

/// Текст с активными ссылками — замена Linkify из Android-клиента.
struct LinkifiedText: View {
    @Environment(\.openURL) private var openURL
    let text: String
    var font: Font = .body
    var color: Color = .primary
    var linkColor: Color?

    var body: some View {
        Text(attributed)
            .font(font)
            .foregroundStyle(color)
            .tint(linkColor ?? color)
    }

    private var attributed: AttributedString {
        var result = AttributedString(text)
        for link in LinkUtils.extractLinks(text) {
            guard let range = Range(NSRange(location: link.start, length: link.end - link.start), in: text),
                  let target = URL(string: link.targetURL),
                  let attributedRange = Range(range, in: result) else { continue }
            result[attributedRange].link = target
            result[attributedRange].underlineStyle = .single
            if let linkColor { result[attributedRange].foregroundColor = linkColor }
        }
        return result
    }
}

// MARK: - Даты

enum MeshDates {
    static let isoDay: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static func russianFormatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = format
        return f
    }

    /// «Сегодня, 3 сентября», «Вчера, …», «Позавчера, …», «Завтра, …»,
    /// «Послезавтра, …», иначе «31 августа 2026».
    static func relativeDate(_ raw: String?, now: Date = Date(), calendar: Calendar = .current) -> String {
        guard let raw, !raw.isEmpty else { return "" }
        let datePart = String(raw.prefix(10))
        guard let date = isoDay.date(from: datePart) else { return raw }
        let today = calendar.startOfDay(for: now)
        let target = calendar.startOfDay(for: date)
        let days = calendar.dateComponents([.day], from: target, to: today).day ?? 0
        let short = russianFormatter("d MMMM").string(from: date)
        let full = russianFormatter("d MMMM yyyy").string(from: date)
        switch days {
        case 0: return "Сегодня, \(short)"
        case 1: return "Вчера, \(short)"
        case 2: return "Позавчера, \(short)"
        case -1: return "Завтра, \(short)"
        case -2: return "Послезавтра, \(short)"
        default: return full
        }
    }

    /// «Позавчера, 1 сентября в 10:19» — дата со временем без секунд.
    static func relativeDateTime(_ raw: String?, now: Date = Date(), calendar: Calendar = .current) -> String {
        guard let raw, !raw.isEmpty else { return "" }
        let datePart = String(raw.prefix(10))
        let relative = relativeDate(datePart, now: now, calendar: calendar)
        guard relative != raw || isoDay.date(from: datePart) != nil else { return raw }
        var timePart = ""
        if raw.count >= 16, raw.dropFirst(10).first == "T" || raw.dropFirst(10).first == " " {
            let start = raw.index(raw.startIndex, offsetBy: 11)
            timePart = String(raw[start...].prefix(5))
        }
        return timePart.isEmpty ? relative : "\(relative) в \(timePart)"
    }

    /// Дата фиксации точки: «28 сентября», а для прошлых лет — «28 сентября 2026».
    static func pointDate(_ raw: String?, now: Date = Date(), calendar: Calendar = .current) -> String {
        guard let raw, !raw.isEmpty else { return "" }
        let datePart = String(raw.prefix(10))
        guard let date = isoDay.date(from: datePart) else { return datePart }
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        return russianFormatter(sameYear ? "d MMMM" : "d MMMM yyyy").string(from: date)
    }

    /// Год начала учебного года: август и позже — текущий, иначе предыдущий.
    static func academicStartYear(now: Date = Date(), calendar: Calendar = .current) -> Int {
        let year = calendar.component(.year, from: now)
        let month = calendar.component(.month, from: now)
        return month >= 8 ? year : year - 1
    }

    static func academicYearStart(now: Date = Date(), calendar: Calendar = .current) -> String {
        "\(academicStartYear(now: now, calendar: calendar))-08-01"
    }

    static func academicYearEnd(now: Date = Date(), calendar: Calendar = .current) -> String {
        let start = academicStartYear(now: now, calendar: calendar)
        let month = calendar.component(.month, from: now)
        return month >= 8 ? "\(start + 1)-06-30" : "\(start)-06-30"
    }

    static func academicYearLabel(now: Date = Date(), calendar: Calendar = .current) -> String {
        let start = academicStartYear(now: now, calendar: calendar)
        return "\(start) / \(start + 1)"
    }

    /// Сокращения из DateUtils.shortenPeriodTitle: «ПА», «1 четв.», «2 полуг.».
    static func shortenPeriodTitle(_ title: String) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        if lower == "промежуточная аттестация" || lower == "промежуточная аттестация (па)" || lower == "па" {
            return "ПА"
        }
        var result = trimmed
        let replacements: [(String, String)] = [
            (" промежуточная аттестация", " ПА"),
            ("Промежуточная аттестация", "ПА"),
            (" аттестационный период", " АП"),
            ("Аттестационный период", "АП"),
            (" четверть", " четв."),
            (" полугодие", " полуг."),
            (" семестр", " сем."),
            (" триместр", " трим."),
            (" модуль", " мод."),
            (" период", " пер.")
        ]
        for (from, to) in replacements {
            result = result.replacingOccurrences(of: from, with: to, options: .caseInsensitive)
        }
        return result
    }

    private static let isoDateRegex = try? NSRegularExpression(pattern: #"^\d{4}-\d{2}-\d{2}$"#)
    private static let ruFullDateRegex = try? NSRegularExpression(pattern: #"^\d{2}\.\d{2}\.\d{4}$"#)
    private static let ruShortDateRegex = try? NSRegularExpression(pattern: #"^\d{1,2}\.\d{1,2}$"#)

    private static func matches(_ regex: NSRegularExpression?, _ value: String) -> Bool {
        guard let regex else { return false }
        return regex.firstMatch(in: value, range: NSRange(location: 0, length: (value as NSString).length)) != nil
    }

    /// Приводит даты бэкенда («2026-09-01», «01.09.2026», «28.10») к ISO.
    /// Числовая сериализация превращает «28.10» в «28.1» — такой месяц считается октябрём.
    static func normalizePeriodDate(_ raw: String?, academicStartYear: Int) -> String {
        let clean = String((raw ?? "").prefix(10)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return "" }
        if matches(isoDateRegex, clean) { return clean }
        if matches(ruFullDateRegex, clean) {
            let parts = clean.components(separatedBy: ".")
            guard parts.count == 3 else { return "" }
            return "\(parts[2])-\(parts[1])-\(parts[0])"
        }
        if matches(ruShortDateRegex, clean) {
            let parts = clean.components(separatedBy: ".")
            guard parts.count == 2 else { return "" }
            let day = parts[0].count == 1 ? "0" + parts[0] : parts[0]
            let rawMonth = parts[1]
            let month = rawMonth == "1" ? "10" : (rawMonth.count == 1 ? "0" + rawMonth : rawMonth)
            let monthValue = Int(month) ?? 9
            let year = monthValue >= 8 ? academicStartYear : academicStartYear + 1
            return "\(year)-\(month)-\(day)"
        }
        return ""
    }

    /// Период с минимальной |end_date − today| — логика getClosestLearningPeriod
    /// официального клиента: на каникулах показываем ближайшую четверть.
    static func closestPeriodIndex(endDates: [String], today: String) -> Int? {
        guard !endDates.isEmpty else { return nil }
        guard let todayDate = isoDay.date(from: today) else { return nil }
        var best: (index: Int, distance: TimeInterval)?
        for (index, end) in endDates.enumerated() {
            guard let date = isoDay.date(from: end) else { continue }
            let distance = abs(date.timeIntervalSince(todayDate))
            if best == nil || distance < best!.distance { best = (index, distance) }
        }
        return best?.index
    }
}

// MARK: - Файлы

enum AttachmentFiles {
    /// MIME-тип по расширению — таблица из MeshFileDownloader.getMimeType.
    static func mimeType(for fileName: String) -> String {
        let ext = (fileName.components(separatedBy: ".").last ?? "").lowercased()
        switch ext {
        case "odt": return "application/vnd.oasis.opendocument.text"
        case "pdf": return "application/pdf"
        case "docx": return "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
        case "doc": return "application/msword"
        case "xlsx": return "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
        case "xls": return "application/vnd.ms-excel"
        case "pptx": return "application/vnd.openxmlformats-officedocument.presentationml.presentation"
        case "ppt": return "application/vnd.ms-powerpoint"
        case "zip": return "application/zip"
        case "rar": return "application/x-rar-compressed"
        case "7z": return "application/x-7z-compressed"
        case "txt": return "text/plain"
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "webp": return "image/webp"
        case "heic": return "image/heic"
        case "mp4": return "video/mp4"
        case "mov": return "video/quicktime"
        case "mp3": return "audio/mpeg"
        case "m4a": return "audio/mp4"
        default: return "application/octet-stream"
        }
    }

    static func isImage(fileName: String) -> Bool {
        mimeType(for: fileName).hasPrefix("image/")
    }

    /// Убирает символы, недопустимые в имени файла на iOS/Android.
    static func sanitizedFileName(_ raw: String, fallback: String = "Файл") -> String {
        let invalid = CharacterSet(charactersIn: "/\\:?*\"<>|")
        let cleaned = raw
            .components(separatedBy: invalid)
            .joined(separator: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? fallback : cleaned
    }

    /// Имя из Content-Disposition (RFC 5987 и обычное), иначе подсказка;
    /// если расширения нет — выводим его из Content-Type.
    static func resolvedFileName(contentDisposition: String?, contentType: String? = nil, suggested: String, fallback: String) -> String {
        var candidate = ""
        if let cd = contentDisposition {
            if let range = cd.range(of: #"filename\*=UTF-8''([^;]+)"#, options: [.regularExpression, .caseInsensitive]) {
                let raw = String(cd[range]).replacingOccurrences(of: "filename*=UTF-8''", with: "")
                candidate = raw.removingPercentEncoding ?? raw
            } else if let range = cd.range(of: #"filename="?([^";]+)"?"#, options: [.regularExpression, .caseInsensitive]) {
                candidate = String(cd[range])
                    .replacingOccurrences(of: "filename=", with: "", options: .caseInsensitive)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
            }
        }
        let suggestedTrimmed = suggested.trimmingCharacters(in: .whitespacesAndNewlines)
        if candidate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           !suggestedTrimmed.isEmpty, suggestedTrimmed != "Файл" {
            candidate = suggestedTrimmed
        }
        if candidate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            candidate = fallback
        }
        var name = sanitizedFileName(candidate, fallback: fallback)
        if !name.contains("."), let ext = extensionForContentType(contentType) {
            name += ".\(ext)"
        }
        return name
    }

    static func extensionForContentType(_ contentType: String?) -> String? {
        guard let contentType else { return nil }
        switch contentType.components(separatedBy: ";").first?.trimmingCharacters(in: .whitespaces).lowercased() {
        case "application/pdf": return "pdf"
        case "image/jpeg", "image/jpg": return "jpg"
        case "image/png": return "png"
        case "image/webp": return "webp"
        case "application/msword": return "doc"
        case "application/vnd.openxmlformats-officedocument.wordprocessingml.document": return "docx"
        case "application/vnd.ms-excel": return "xls"
        case "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet": return "xlsx"
        case "application/vnd.ms-powerpoint": return "ppt"
        case "application/vnd.openxmlformats-officedocument.presentationml.presentation": return "pptx"
        case "application/zip": return "zip"
        case "text/plain": return "txt"
        default: return nil
        }
    }

    /// Полный адрес файла: абсолютный, от корня API или относительный.
    static func resolveURL(_ raw: String, base: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let root = base.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") {
            return URL(string: trimmed)
        }
        if trimmed.hasPrefix("/") { return URL(string: root + trimmed) }
        return URL(string: root + "/" + trimmed)
    }

    /// Размер в человекочитаемом виде для списка вложений.
    static func readableSize(_ bytes: Int?) -> String? {
        guard let bytes, bytes > 0 else { return nil }
        let units = ["Б", "КБ", "МБ", "ГБ"]
        var value = Double(bytes)
        var unit = 0
        while value >= 1024, unit < units.count - 1 {
            value /= 1024
            unit += 1
        }
        return unit == 0 ? "\(Int(value)) \(units[unit])" : String(format: "%.1f %@", value, units[unit])
    }
}

// MARK: - Имена

enum ProfileNameFormatter {
    /// «Иванов Иван» → «Иван Иванов»; порядок сохраняется, если отчество уже есть.
    static func displayName(first: String?, last: String?, middle: String? = nil) -> String {
        let parts = [first, middle, last]
            .map { $0?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
            .filter { !$0.isEmpty }
        return parts.joined(separator: " ")
    }

    /// Фамилия и инициалы: «Иванов И. И.»
    static func shortName(first: String?, last: String?, middle: String? = nil) -> String {
        let lastName = last?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let initials = [first, middle].compactMap { value -> String? in
            guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), let first = trimmed.first else { return nil }
            return String(first).uppercased() + "."
        }
        return ([lastName] + initials).filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// Инициалы для аватара: до двух букв.
    static func initials(first: String?, last: String?) -> String {
        let letters = [first, last].compactMap { value -> Character? in
            value?.trimmingCharacters(in: .whitespacesAndNewlines).first
        }
        return String(letters.prefix(2)).uppercased()
    }

    /// Фамилия с корректным склонением не требуется — только капитализация.
    static func capitalized(_ raw: String?) -> String {
        (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines).capitalized(with: Locale(identifier: "ru_RU"))
    }
}
