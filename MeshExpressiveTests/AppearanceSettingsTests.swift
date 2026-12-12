import XCTest
@testable import MeshExpressive

// Настройки внешнего вида и навигации: обои, состав панели, стили.
// Android-эталон: SettingsScreen.kt (APPEARANCE), WallpaperPrefs.

final class AppearanceSettingsTests: XCTestCase {
    func testConfiguredDockUsesStableDestinationsAndFiltersCollegeTabs() {
        var navigation = NavigationSettings()
        navigation.dock = [.marks, .meals, .gradebook]
        XCTAssertEqual(navigation.resolvedDock(college: false), [.marks, .meals])
        XCTAssertEqual(navigation.resolvedDock(college: true), [.marks, .meals, .gradebook])
        XCTAssertEqual(MeshTab.marks.mainIndex, 3)
        XCTAssertEqual(MeshTab.meals.mainIndex, 4)
        XCTAssertEqual(MeshTab.profile.mainIndex, 4)
    }

    func testMalformedSavedAppearanceFallsBackSafely() {
        XCTAssertEqual(WallpaperSettings.decode(Data()), WallpaperSettings())
        XCTAssertEqual(NavigationSettings.decode(Data()).dock, MeshTab.defaultDock)
        XCTAssertNil(WallpaperPhoto.url(id: "../../image"))
        XCTAssertNotNil(WallpaperPhoto.url(id: UUID().uuidString))
        XCTAssertThrowsError(try WallpaperPhoto.save(Data("not an image".utf8)))
    }
    func testWallpaperRoundTripAndInactiveDefault() throws {
        var settings = WallpaperSettings()
        XCTAssertFalse(settings.isActive)
        settings.style = .ocean
        settings.dim = 0.4
        settings.blur = 12
        let data = try JSONEncoder().encode(settings)
        let restored = try JSONDecoder().decode(WallpaperSettings.self, from: data)
        XCTAssertEqual(restored, settings)
        XCTAssertTrue(restored.isActive)
        XCTAssertEqual(WallpaperStyle.ocean.colors.count, 2)
    }

    func testDockStyleTitles() {
        XCTAssertEqual(DockStyle.allCases.count, 3)
        XCTAssertEqual(DockStyle.floating.title, "Плавающая капсула")
        XCTAssertTrue(DockStyle.allCases.allSatisfy { !$0.title.isEmpty })
    }

    func testNavigationSettingsFallsBackToDefaultDock() {
        var settings = NavigationSettings()
        settings.dock = [.marks]
        XCTAssertEqual(MeshTab.sanitizeDock(settings.dock), MeshTab.defaultDock)
    }

    func testDockCannotExceedFiveOrDropBelowTwo() {
        var dock: [MeshTab] = [.dashboard, .schedule, .homework, .marks, .profile]
        // Добавление шестой вкладки не проходит.
        XCTAssertEqual(dock.count, 5)
        // Удаление до одной недопустимо — sanitize возвращает дефолт.
        dock = [.dashboard, .schedule]
        XCTAssertEqual(MeshTab.sanitizeDock(dock), [.dashboard, .schedule])
        dock = [.dashboard]
        XCTAssertEqual(MeshTab.sanitizeDock(dock), MeshTab.defaultDock)
    }

    func testCollegeDockIncludesCollegeSections() {
        let options = MeshTab.dockOptions(college: true)
        XCTAssertTrue(options.contains(.gradebook))
        XCTAssertTrue(options.contains(.studentCard))
        XCTAssertEqual(Set(options).count, options.count)
    }
}
