import XCTest
import SwiftUI
@testable import MeshExpressive

final class OnboardingTests: XCTestCase {
    func testStepsFollowAndroidOrderAndAnchors() {
        let steps = OnboardingContent.steps
        XCTAssertEqual(steps.map(\.anchor), [.menu, .profile, .dock, .dashboard, .search, .privacy])
        XCTAssertEqual(steps.map(\.arrow), [.topLeft, .topRight, .bottomCenter, .topLeft, .bottomCenter, .topRight])
        XCTAssertEqual(Set(steps.map(\.id)).count, steps.count, "Идентификаторы шагов должны быть уникальны")
        XCTAssertTrue(steps.allSatisfy { !$0.title.isEmpty && !$0.description.isEmpty })
    }

    func testPresentOnlyForFirstLogin() {
        var state = OnboardingState()
        XCTAssertFalse(OnboardingState.shouldPresent(state: state, hasToken: false), "Без входа тур не показываем")
        XCTAssertTrue(OnboardingState.shouldPresent(state: state, hasToken: true))
        state.markCompleted()
        XCTAssertFalse(OnboardingState.shouldPresent(state: state, hasToken: true))
        XCTAssertEqual(state.completions, 1)
        state.reset()
        XCTAssertTrue(OnboardingState.shouldPresent(state: state, hasToken: true))
        XCTAssertEqual(state.completions, 1, "Сброс не обнуляет счётчик показов")
    }

    func testStateRoundTrip() throws {
        let state = OnboardingState(seen: true, completions: 3)
        let data = try JSONEncoder().encode(state)
        let decoded = try JSONDecoder().decode(OnboardingState.self, from: data)
        XCTAssertEqual(decoded, state)
    }

    func testSpotlightFramesStayInsideScreen() {
        let size = CGSize(width: 375, height: 812)
        let safe = EdgeInsets(top: 44, leading: 0, bottom: 34, trailing: 0)
        let menu = SpotlightGeometry.frame(for: .menu, in: size, safeArea: safe)
        let profile = SpotlightGeometry.frame(for: .profile, in: size, safeArea: safe)
        let dock = SpotlightGeometry.frame(for: .dock, in: size, safeArea: safe)

        XCTAssertEqual(menu.rect.minX, 12)
        XCTAssertEqual(profile.rect.maxX, size.width - 12)
        XCTAssertGreaterThanOrEqual(menu.rect.minY, safe.top)
        XCTAssertGreaterThan(dock.rect.minY, size.height / 2)
        for frame in [menu, profile, dock] {
            XCTAssertGreaterThanOrEqual(frame.rect.minX, 0)
            XCTAssertLessThanOrEqual(frame.rect.maxX, size.width)
            XCTAssertLessThanOrEqual(frame.rect.maxY, size.height)
            XCTAssertGreaterThan(frame.cornerRadius, 0)
        }
    }

    func testCardPlacementAvoidsSpotlight() {
        let size = CGSize(width: 375, height: 812)
        let safe = EdgeInsets(top: 44, leading: 0, bottom: 34, trailing: 0)
        let cardHeight: CGFloat = 210

        let menuFrame = SpotlightGeometry.frame(for: .menu, in: size, safeArea: safe)
        let menuOrigin = SpotlightGeometry.cardPlacement(for: .menu, spotlight: menuFrame, cardHeight: cardHeight, in: size, safeArea: safe)
        XCTAssertGreaterThan(menuOrigin.y, menuFrame.rect.maxY, "Карточка ниже подсветки в шапке")

        let dockFrame = SpotlightGeometry.frame(for: .dock, in: size, safeArea: safe)
        let dockOrigin = SpotlightGeometry.cardPlacement(for: .dock, spotlight: dockFrame, cardHeight: cardHeight, in: size, safeArea: safe)
        XCTAssertLessThan(dockOrigin.y + cardHeight, dockFrame.rect.minY, "Карточка выше подсветки панели")

        for origin in [menuOrigin, dockOrigin] {
            XCTAssertGreaterThanOrEqual(origin.x, 0)
            XCTAssertLessThanOrEqual(origin.x + 335, size.width)
            XCTAssertGreaterThanOrEqual(origin.y, safe.top)
        }
    }

    func testGeometryIsSafeOnZeroSize() {
        let frame = SpotlightGeometry.frame(for: .menu, in: .zero, safeArea: EdgeInsets())
        XCTAssertEqual(frame, SpotlightFrame.none)
    }
}
