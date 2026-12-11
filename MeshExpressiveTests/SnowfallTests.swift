import XCTest
@testable import MeshExpressive

final class SnowfallTests: XCTestCase {
    func testPoolSizesMatchAndroidModes() {
        XCTAssertEqual(SnowMode.header.poolSize, 20)
        XCTAssertEqual(SnowMode.background.poolSize, 42)
        XCTAssertEqual(SnowMode.blizzard.poolSize, 88)
        XCTAssertEqual(SnowMode.custom.poolSize, 150)
    }

    func testSettingsNormalizeClampsSliders() {
        var settings = SnowSettings()
        settings.count = 999
        settings.speed = 5
        settings.wind = -500
        settings.size = 9
        settings.normalize()
        XCTAssertEqual(settings.count, 150)
        XCTAssertEqual(settings.speed, 15)
        XCTAssertEqual(settings.wind, -100)
        XCTAssertEqual(settings.size, 2.0)

        settings.count = 1
        settings.size = 0.51
        settings.normalize()
        XCTAssertEqual(settings.count, 10)
        XCTAssertEqual(settings.size, 0.5)
    }

    func testParticlesFallAndRecycleAtBottom() {
        var field = Snowfield(mode: .custom, width: 400, height: 800, density: 2)
        var settings = SnowSettings()
        settings.mode = .custom
        settings.speed = 180
        let startY = field.visible.map(\.y)
        for _ in 0..<60 { field.step(delta: 1.0 / 60.0, width: 400, height: 800, density: 2, settings: settings) }
        let endY = field.visible.map(\.y)
        XCTAssertTrue(zip(startY, endY).contains { $1 != $0 }, "частицы должны двигаться")
        XCTAssertTrue(endY.allSatisfy { $0 >= -0.06 && $0 <= 1.06 }, "частицы остаются в кадре")
    }

    func testRainFallsFasterThanSnow() {
        var snow = Snowfield(mode: .background, width: 400, height: 800, density: 2)
        var rain = Snowfield(mode: .background, width: 400, height: 800, density: 2)
        var settings = SnowSettings()
        settings.mode = .background
        settings.shape = .circle
        for _ in 0..<10 { snow.step(delta: 1.0 / 60.0, width: 400, height: 800, density: 2, settings: settings) }
        settings.shape = .rain
        for _ in 0..<10 { rain.step(delta: 1.0 / 60.0, width: 400, height: 800, density: 2, settings: settings) }
        let snowDistance = snow.visible.map(\.y).reduce(0, +)
        let rainDistance = rain.visible.map(\.y).reduce(0, +)
        XCTAssertGreaterThan(rainDistance, snowDistance)
    }

    func testDeltaIsClampedSoSnowDoesNotJump() {
        var field = Snowfield(mode: .custom, width: 400, height: 800, density: 2)
        var settings = SnowSettings()
        settings.mode = .custom
        settings.speed = 100
        let before = field.visible.map(\.y)
        field.step(delta: 5.0, width: 400, height: 800, density: 2, settings: settings)
        let after = field.visible.map(\.y)
        // За один «шаг» частица не может пролететь больше 5% высоты при скорости 100.
        for (old, new) in zip(before, after) {
            let delta = new >= old ? new - old : new + 1.1 - old
            XCTAssertLessThanOrEqual(delta, 0.06)
        }
    }

    func testActiveCountScalesWithHeightButKeepsMinimum() {
        var field = Snowfield(mode: .blizzard, width: 400, height: 300, density: 2)
        XCTAssertGreaterThanOrEqual(field.activeCount, 4)
        XCTAssertLessThan(field.activeCount, SnowMode.blizzard.poolSize)
        field.resize(mode: .blizzard, width: 400, height: 1600, density: 2)
        XCTAssertEqual(field.activeCount, SnowMode.blizzard.poolSize)
        let header = Snowfield(mode: .header, width: 400, height: 100, density: 2)
        XCTAssertEqual(header.activeCount, SnowMode.header.poolSize)
    }

    func testSeededGeneratorIsDeterministic() {
        var first = SeededGenerator(seed: 7)
        var second = SeededGenerator(seed: 7)
        let initial = first.next()
        XCTAssertEqual(initial, second.next())
        let next = first.next()
        XCTAssertNotEqual(initial, next)
        XCTAssertEqual(next, second.next())
    }

    func testSettingsRoundTrip() {
        var settings = SnowSettings()
        settings.enabled = true
        settings.mode = .blizzard
        settings.shape = .snowflake
        settings.overCards = true
        settings.count = 120
        let data = try? JSONEncoder().encode(settings)
        XCTAssertEqual(data.flatMap { try? JSONDecoder().decode(SnowSettings.self, from: $0) }, settings)
    }
}
