import XCTest
@testable import MeshExpressive

final class UtilitiesTests: XCTestCase {
    // MARK: - Ссылки

    func testExtractLinksFindsSchemesBareDomainsAndSkipsEmails() {
        let text = "Смотри https://school.mos.ru/page?id=3 и mesh.ru, почта user@mesh.ru"
        let links = LinkUtils.extractLinks(text)
        XCTAssertEqual(links.map(\.displayURL), ["https://school.mos.ru/page?id=3", "mesh.ru"])
        XCTAssertEqual(links.dropFirst().first?.targetURL, "https://mesh.ru")
    }

    func testLinkRangeUsesUTF16AfterEmoji() {
        let text = "📚 https://mesh.ru/путь"
        guard let link = LinkUtils.extractLinks(text).first,
              let range = Range(NSRange(location: link.start, length: link.end - link.start), in: text) else {
            return XCTFail("Ссылка должна иметь корректный диапазон")
        }
        XCTAssertEqual(String(text[range]), "https://mesh.ru/путь")
    }

    func testTrailingPunctuationIsTrimmedButPairedBracketsAreKept() {
        XCTAssertEqual(LinkUtils.trimTrailingPunctuation("https://mesh.ru/page."), "https://mesh.ru/page")
        XCTAssertEqual(LinkUtils.trimTrailingPunctuation("https://mesh.ru/a_(b)"), "https://mesh.ru/a_(b)")
        XCTAssertEqual(LinkUtils.trimTrailingPunctuation("https://mesh.ru/a_(b))."), "https://mesh.ru/a_(b)")
        XCTAssertEqual(LinkUtils.trimTrailingPunctuation("https://mesh.ru/a,b;"), "https://mesh.ru/a,b")
    }

    func testNormalizeUrlKeepsSchemeAndAddsMissingOne() {
        XCTAssertEqual(LinkUtils.normalizeUrl("  http://mesh.ru  "), "http://mesh.ru")
        XCTAssertEqual(LinkUtils.normalizeUrl("HTTPS://mesh.ru"), "HTTPS://mesh.ru")
        XCTAssertEqual(LinkUtils.normalizeUrl("mesh.ru/page"), "https://mesh.ru/page")
        XCTAssertEqual(LinkUtils.normalizeUrl("   "), "")
    }

    func testBareHostWithoutDotIsNotALink() {
        XCTAssertTrue(LinkUtils.extractLinks("просто текст без ссылок").isEmpty)
        XCTAssertTrue(LinkUtils.extractLinks("https://").isEmpty)
    }

    // MARK: - Даты

    private func day(_ iso: String) -> Date {
        MeshDates.isoDay.date(from: iso)!
    }

    func testRelativeDateUsesRussianPrefixes() {
        let now = day("2026-09-03")
        XCTAssertEqual(MeshDates.relativeDate("2026-09-03T10:00:00", now: now), "Сегодня, 3 сентября")
        XCTAssertEqual(MeshDates.relativeDate("2026-09-02", now: now), "Вчера, 2 сентября")
        XCTAssertEqual(MeshDates.relativeDate("2026-09-01", now: now), "Позавчера, 1 сентября")
        XCTAssertEqual(MeshDates.relativeDate("2026-09-04", now: now), "Завтра, 4 сентября")
        XCTAssertEqual(MeshDates.relativeDate("2026-09-05", now: now), "Послезавтра, 5 сентября")
        XCTAssertEqual(MeshDates.relativeDate("2026-08-31", now: now), "31 августа 2026")
        XCTAssertEqual(MeshDates.relativeDate(nil, now: now), "")
        XCTAssertEqual(MeshDates.relativeDate("мусор", now: now), "мусор")
    }

    func testRelativeDateTimeAppendsHoursAndMinutes() {
        let now = day("2026-09-03")
        XCTAssertEqual(MeshDates.relativeDateTime("2026-09-01T10:19:44", now: now), "Позавчера, 1 сентября в 10:19")
        XCTAssertEqual(MeshDates.relativeDateTime("2026-09-03", now: now), "Сегодня, 3 сентября")
    }

    func testPointDateHidesYearOfCurrentYear() {
        let now = day("2026-09-28")
        XCTAssertEqual(MeshDates.pointDate("2026-09-28", now: now), "28 сентября")
        XCTAssertEqual(MeshDates.pointDate("2025-09-28", now: now), "28 сентября 2025")
    }

    func testAcademicYearBoundaries() {
        XCTAssertEqual(MeshDates.academicStartYear(now: day("2026-09-01")), 2026)
        XCTAssertEqual(MeshDates.academicStartYear(now: day("2026-07-15")), 2025)
        XCTAssertEqual(MeshDates.academicYearStart(now: day("2026-09-01")), "2026-08-01")
        XCTAssertEqual(MeshDates.academicYearEnd(now: day("2026-09-01")), "2027-06-30")
        XCTAssertEqual(MeshDates.academicYearLabel(now: day("2026-02-01")), "2025 / 2026")
    }

    func testShortenPeriodTitleMatchesAndroidLabels() {
        XCTAssertEqual(MeshDates.shortenPeriodTitle("Промежуточная аттестация"), "ПА")
        XCTAssertEqual(MeshDates.shortenPeriodTitle("1 четверть"), "1 четв.")
        XCTAssertEqual(MeshDates.shortenPeriodTitle("2 полугодие"), "2 полуг.")
        XCTAssertEqual(MeshDates.shortenPeriodTitle("3 триместр"), "3 трим.")
        XCTAssertEqual(MeshDates.shortenPeriodTitle("4 модуль"), "4 мод.")
        XCTAssertEqual(MeshDates.shortenPeriodTitle("Аттестационный период"), "АП")
    }

    func testNormalizePeriodDateHandlesAllBackendFormats() {
        XCTAssertEqual(MeshDates.normalizePeriodDate("2026-09-01T00:00:00", academicStartYear: 2026), "2026-09-01")
        XCTAssertEqual(MeshDates.normalizePeriodDate("01.09.2026", academicStartYear: 2026), "2026-09-01")
        XCTAssertEqual(MeshDates.normalizePeriodDate("28.10", academicStartYear: 2026), "2026-10-28")
        XCTAssertEqual(MeshDates.normalizePeriodDate("28.1", academicStartYear: 2026), "2026-10-28")
        XCTAssertEqual(MeshDates.normalizePeriodDate("05.3", academicStartYear: 2026), "2027-03-05")
        XCTAssertEqual(MeshDates.normalizePeriodDate("", academicStartYear: 2026), "")
        XCTAssertEqual(MeshDates.normalizePeriodDate("не дата", academicStartYear: 2026), "")
    }

    func testClosestPeriodPicksNearestEndDate() {
        let ends = ["2026-10-23", "2026-12-30", "2027-03-12", "2027-05-31"]
        XCTAssertEqual(MeshDates.closestPeriodIndex(endDates: ends, today: "2026-10-30"), 0)
        XCTAssertEqual(MeshDates.closestPeriodIndex(endDates: ends, today: "2027-01-03"), 1)
        XCTAssertNil(MeshDates.closestPeriodIndex(endDates: [], today: "2027-01-03"))
    }

    // MARK: - Файлы

    func testMimeTypesCoverOfficeAndImages() {
        XCTAssertEqual(AttachmentFiles.mimeType(for: "Отчёт.PDF"), "application/pdf")
        XCTAssertEqual(AttachmentFiles.mimeType(for: "лист.xlsx"), "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet")
        XCTAssertEqual(AttachmentFiles.mimeType(for: "фото.jpeg"), "image/jpeg")
        XCTAssertEqual(AttachmentFiles.mimeType(for: "архив.unknown"), "application/octet-stream")
        XCTAssertTrue(AttachmentFiles.isImage(fileName: "скан.png"))
        XCTAssertFalse(AttachmentFiles.isImage(fileName: "скан.pdf"))
    }

    func testSanitizedFileNameReplacesIllegalCharacters() {
        XCTAssertEqual(AttachmentFiles.sanitizedFileName("a/b:c?.pdf"), "a_b_c_.pdf")
        XCTAssertEqual(AttachmentFiles.sanitizedFileName("   "), "Файл")
        XCTAssertEqual(AttachmentFiles.sanitizedFileName("  ", fallback: "file"), "file")
    }

    func testResolvedFileNamePrefersContentDispositionAndAddsExtension() {
        XCTAssertEqual(
            AttachmentFiles.resolvedFileName(
                contentDisposition: "attachment; filename*=UTF-8''%D0%BE%D1%82%D1%87%D1%91%D1%82.pdf",
                suggested: "Файл",
                fallback: "file"
            ),
            "отчёт.pdf"
        )
        XCTAssertEqual(
            AttachmentFiles.resolvedFileName(contentDisposition: "attachment; filename=\"report.docx\"", suggested: "Файл", fallback: "file"),
            "report.docx"
        )
        XCTAssertEqual(
            AttachmentFiles.resolvedFileName(contentDisposition: nil, contentType: "application/pdf", suggested: "Скан", fallback: "file"),
            "Скан.pdf"
        )
        XCTAssertEqual(
            AttachmentFiles.resolvedFileName(contentDisposition: nil, suggested: "Файл", fallback: "attachment-7"),
            "attachment-7"
        )
    }

    func testResolveUrlHandlesAbsoluteRootRelativeAndRelativePaths() {
        let base = "https://school.mos.ru/"
        XCTAssertEqual(AttachmentFiles.resolveURL("https://cdn.mos.ru/a.pdf", base: base)?.absoluteString, "https://cdn.mos.ru/a.pdf")
        XCTAssertEqual(AttachmentFiles.resolveURL("/api/file/1", base: base)?.absoluteString, "https://school.mos.ru/api/file/1")
        XCTAssertEqual(AttachmentFiles.resolveURL("api/file/1", base: base)?.absoluteString, "https://school.mos.ru/api/file/1")
        XCTAssertNil(AttachmentFiles.resolveURL("   ", base: base))
    }

    func testReadableSize() {
        XCTAssertEqual(AttachmentFiles.readableSize(512), "512 Б")
        XCTAssertEqual(AttachmentFiles.readableSize(2048), "2.0 КБ")
        XCTAssertNil(AttachmentFiles.readableSize(0))
        XCTAssertNil(AttachmentFiles.readableSize(nil))
    }

    // MARK: - Имена

    func testDisplayNameAndInitials() {
        XCTAssertEqual(ProfileNameFormatter.displayName(first: "Иван", last: "Иванов"), "Иван Иванов")
        XCTAssertEqual(ProfileNameFormatter.displayName(first: " Иван ", last: " ", middle: "Иванович"), "Иван Иванович")
        XCTAssertEqual(ProfileNameFormatter.shortName(first: "иван", last: "Иванов", middle: "иванович"), "Иванов И. И.")
        XCTAssertEqual(ProfileNameFormatter.initials(first: "иван", last: "иванов"), "ИИ")
        XCTAssertEqual(ProfileNameFormatter.shortName(first: nil, last: "Иванов"), "Иванов")
    }
}
