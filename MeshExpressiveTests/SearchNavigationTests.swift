import XCTest
@testable import MeshExpressive

// Поиск по приложению и панель вкладок.
// Android-эталон: MeshMainViewModel.fuzzyScore / fixEnToRuLayout / searchApp.

final class SearchNavigationTests: XCTestCase {
    func testLayoutCorrectionMapsEnglishKeysToRussian() {
        XCTAssertEqual(FuzzySearch.fixLayout("ghbdtn"), "привет")
        XCTAssertEqual(FuzzySearch.fixLayout("ytpyf."), "незнаю")
        XCTAssertEqual(FuzzySearch.fixLayout("абв"), "абв")
    }

    func testDamerauLevenshteinCountsTranspositionAsOneEdit() {
        XCTAssertEqual(FuzzySearch.damerauLevenshtein("оценка", "оцнека"), 1)
        XCTAssertEqual(FuzzySearch.damerauLevenshtein("", "абв"), 3)
        XCTAssertEqual(FuzzySearch.damerauLevenshtein("дом", "дом"), 0)
    }

    func testScoreRanksExactPrefixSubstringAndTypos() {
        XCTAssertEqual(FuzzySearch.score("оценки", "Оценки", "Успеваемость"), 0)
        XCTAssertEqual(FuzzySearch.score("оцен", "Оценки", "Успеваемость"), 1)
        XCTAssertEqual(FuzzySearch.score("ценк", "Оценки", "Успеваемость"), 2)
        let typo = FuzzySearch.score("оценкс", "Оценки", "Успеваемость")
        XCTAssertNotNil(typo)
        XCTAssertGreaterThanOrEqual(typo ?? 0, 3)
        XCTAssertNil(FuzzySearch.score("абракадабра", "Оценки"))
    }

    func testScoreAcceptsEnglishLayoutTyping() {
        // «jwtyrb» в английской раскладке — это «оценки».
        XCTAssertEqual(FuzzySearch.score("jwtyrb", "Оценки", "Успеваемость"), 0)
    }

    func testDockSanitizeKeepsFiveUniqueTabsAndFallback() {
        XCTAssertEqual(MeshTab.sanitizeDock([.marks, .marks, .meals]), [.marks, .meals])
        XCTAssertEqual(MeshTab.sanitizeDock([.dashboard]), MeshTab.defaultDock)
        let long = MeshTab.sanitizeDock([.dashboard, .schedule, .homework, .marks, .profile, .meals, .gifts])
        XCTAssertEqual(long.count, 5)
        XCTAssertEqual(long.last, .profile)
    }

    func testCollegeAddsGradebookAndStudentCard() {
        let school = MeshTab.dockOptions(college: false)
        XCTAssertFalse(school.contains(.gradebook))
        let college = MeshTab.dockOptions(college: true)
        XCTAssertTrue(college.contains(.gradebook))
        XCTAssertTrue(college.contains(.studentCard))
    }

    func testSearchReturnsTabSubjectHomeworkAndSetting() {
        var index = DockSearchIndex()
        index.subjects = [.init(id: "1-Алгебра", name: "Алгебра", average: "Средний балл: 4.50")]
        index.homeworks = [.init(id: 77, subject: "Физика", text: "Параграф 12, задачи 3-5")]
        index.lessons = [.init(id: "L1", subject: "История", room: "205", time: "09:00–09:45")]
        index.gosuslugi = true

        let tabs = index.search("оценки")
        XCTAssertEqual(tabs.first?.kind, .tab)
        XCTAssertEqual(tabs.first?.tab, .marks)

        let subject = index.search("алгебр")
        XCTAssertTrue(subject.contains { $0.kind == .subject && $0.subjectKey == "Алгебра" })

        let homework = index.search("параграф")
        XCTAssertTrue(homework.contains { $0.kind == .homework && $0.homeworkID == 77 })

        let lesson = index.search("история")
        XCTAssertTrue(lesson.contains { $0.kind == .lesson && $0.subtitle.contains("205") })

        let setting = index.search("уведомления")
        XCTAssertTrue(setting.contains { $0.kind == .setting })

        // SoftSkills скрыт для провайдера Госуслуг.
        XCTAssertFalse(index.search("навыки").contains { $0.title == "Навыки" })
    }

    func testSearchIsEmptyForBlankQueryAndDeduplicated() {
        let index = DockSearchIndex()
        XCTAssertTrue(index.search("   ").isEmpty)
        let results = index.search("настройки")
        XCTAssertEqual(Set(results.map(\.id)).count, results.count)
        XCTAssertLessThanOrEqual(results.count, 16)
    }
}
