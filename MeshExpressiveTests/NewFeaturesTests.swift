import XCTest
import Foundation
import SwiftUI
@testable import MeshExpressive

/// Проверки для новых портов: турниры, приватность, вкладки ДЗ и ошибки API.
final class NewFeaturesTests: XCTestCase {
    func testRussianPlural() {
        XCTAssertEqual(RussianPlural.plural(1, "балл", "балла", "баллов"), "балл")
        XCTAssertEqual(RussianPlural.plural(2, "балл", "балла", "баллов"), "балла")
        XCTAssertEqual(RussianPlural.plural(5, "балл", "балла", "баллов"), "баллов")
        XCTAssertEqual(RussianPlural.plural(11, "балл", "балла", "баллов"), "баллов")
        XCTAssertEqual(RussianPlural.plural(21, "балл", "балла", "баллов"), "балл")
    }

    func testPrivacyPresetsAndAutoEnable() {
        var config = PrivacyModeConfig()
        XCTAssertFalse(config.isEnabled)
        config.apply(.studyOnly)
        XCTAssertTrue(config.isEnabled)
        XCTAssertTrue(config.masks(.lessons))
        XCTAssertTrue(config.masks(.marks))
        XCTAssertFalse(config.masks(.name))
        config.setCategory(.lessons, hidden: false)
        config.setCategory(.homework, hidden: false)
        config.setCategory(.marks, hidden: false)
        XCTAssertFalse(config.isEnabled, "После снятия последней категории режим выключается")
        config.setEnabled(true)
        XCTAssertTrue(config.masks(.name), "При включении без категорий выбирается профиль")
    }

    func testOldStudyPreferencesKeepHomeworkTabs() throws {
        let oldJSON = #"{"compactSchedule":true,"weightedGPA":false,"startTab":"MARKS"}"#
        let prefs = try JSONDecoder().decode(StudyPreferences.self, from: Data(oldJSON.utf8))
        XCTAssertTrue(prefs.compactSchedule)
        XCTAssertFalse(prefs.weightedGPA)
        XCTAssertEqual(prefs.startTab, .marks)
        XCTAssertEqual(prefs.homeworkTabsOrder, HomeworkTab.allCases)
        XCTAssertEqual(prefs.homeworkDefaultTab, .tomorrow)
    }

    func testTournamentDateParsing() {
        XCTAssertNotNil(TournamentMapper.parseDate("2026-12-10T10:00:00+03:00"))
        XCTAssertNotNil(TournamentMapper.parseDate("2026-12-17"))
        XCTAssertNil(TournamentMapper.parseDate(""))
        let text = TournamentMapper.dateRange(start: "2026-12-10T10:00:00+03:00", end: "2026-12-17T10:00:00+03:00")
        XCTAssertFalse(text.isEmpty)
    }

    func testNonNumericMarksUseColorPalette() {
        let scheme = ColorScheme.light
        let pass = ExpressivePalette.markColors(for: "З", scheme: scheme)
        let excused = ExpressivePalette.markColors(for: "ОСВ", scheme: scheme)
        let absent = ExpressivePalette.markColors(for: "Н/А", scheme: scheme)
        XCTAssertNotEqual(pass.fg, absent.fg)
        XCTAssertNotEqual(excused.fg, absent.fg)
    }

    func testHTTPErrorMessagesAreHumanReadable() {
        let unauthorized = AuthError.serverDetail(401, "").errorDescription ?? ""
        let forbidden = AuthError.serverDetail(403, "").errorDescription ?? ""
        let notFound = AuthError.serverDetail(404, "").errorDescription ?? ""
        let tooMany = AuthError.serverDetail(429, "").errorDescription ?? ""
        let server = AuthError.serverDetail(503, "").errorDescription ?? ""
        XCTAssertTrue(unauthorized.contains("Сессия"))
        XCTAssertTrue(forbidden.contains("403"))
        XCTAssertTrue(notFound.contains("404"))
        XCTAssertTrue(tooMany.contains("429"))
        XCTAssertTrue(server.contains("503"))
        let jsonDetail = AuthError.serverDetail(422, #"{"message":"Некорректный формат"}"#).errorDescription ?? ""
        XCTAssertTrue(jsonDetail.contains("Некорректный формат"))
    }

    func testNetworkErrorMessages() {
        XCTAssertTrue(NetworkErrorMessage.describe(URLError(.notConnectedToInternet)).contains("интернету"))
        XCTAssertTrue(NetworkErrorMessage.describe(URLError(.timedOut)).contains("время"))
    }
}
