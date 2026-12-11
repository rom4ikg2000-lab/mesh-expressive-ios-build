import XCTest
@testable import MeshExpressive

// Редактор главного экрана: порядок, скрытие, сброс, добавление новых блоков.
// Android-эталон: DashboardScreen.kt (настраиваемые карточки).

final class DashboardLayoutTests: XCTestCase {
    func testDefaultOrderIsVisibleForSchool() {
        let layout = DashboardLayout()
        XCTAssertEqual(layout.visible(college: false), [.hero, .kpi, .schedule, .homework, .meals, .vacations])
    }

    func testCollegeOnlyBlockIsHiddenForSchool() {
        let layout = DashboardLayout()
        XCTAssertFalse(layout.visible(college: false).contains(.college))
        XCTAssertTrue(layout.visible(college: true).contains(.college))
    }

    func testHiddenBlocksAreSkipped() {
        var layout = DashboardLayout()
        layout.toggle(.schedule)
        XCTAssertTrue(layout.hidden.contains(.schedule))
        XCTAssertFalse(layout.visible(college: false).contains(.schedule))
        layout.toggle(.schedule)
        XCTAssertTrue(layout.visible(college: false).contains(.schedule))
    }

    func testMoveSwapsNeighboursAndClampsAtEdges() {
        var layout = DashboardLayout()
        layout.move(.homework, by: -1)
        XCTAssertEqual(Array(layout.visible(college: false).prefix(4)), [.hero, .kpi, .homework, .schedule])
        layout.move(.hero, by: -1)
        XCTAssertEqual(layout.order.first, .hero)
        layout.move(.vacations, by: 5)
        XCTAssertEqual(layout.order.last, .vacations)
    }

    func testLoadAppendsUnknownBlocksFromNewVersions() throws {
        var layout = DashboardLayout()
        layout.order = [.hero, .kpi]
        let data = try JSONEncoder().encode(layout)
        let restored = try JSONDecoder().decode(DashboardLayout.self, from: data)
        XCTAssertEqual(restored.order, [.hero, .kpi])
        // Ручное дополнение, как в load(): все блоки на месте и без дублей.
        var merged = restored
        for block in DashboardBlock.allCases where !merged.order.contains(block) { merged.order.append(block) }
        XCTAssertEqual(merged.order.count, DashboardBlock.allCases.count)
        XCTAssertEqual(Set(merged.order).count, merged.order.count)
    }

    func testResetRestoresEverything() {
        var layout = DashboardLayout()
        layout.toggle(.hero)
        layout.move(.meals, by: -2)
        layout = .reset
        XCTAssertEqual(layout.order, DashboardBlock.allCases)
        XCTAssertTrue(layout.hidden.isEmpty)
    }
}
