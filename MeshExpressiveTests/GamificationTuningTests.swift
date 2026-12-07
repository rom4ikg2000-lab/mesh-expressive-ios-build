import XCTest
@testable import MeshExpressive

// Хвосты геймификации: ручное открытие наград, «бесконечные звёзды»,
// счётчик звёзд за сданные задания.
// Android-эталон: MeshRepository.unlockReward / setInfiniteStars.

final class GamificationTuningTests: XCTestCase {
    private func reward(id: Int64, points: Int, unlocked: Bool? = false) -> RewardItemDTO {
        let json = """
        {"id": \(id), "name": "Стикер \(id)", "points": \(points), "isUnlocked": \(unlocked.map(String.init) ?? "null")}
        """
        return try! JSONDecoder().decode(RewardItemDTO.self, from: Data(json.utf8))
    }

    func testUnlockSpendsStarsAndPersists() {
        var state = GamificationOverrides()
        state.spentStars = 0
        let item = reward(id: 7, points: 30)
        // Хватает 40 звёзд.
        let balance = 40
        XCTAssertTrue(state.infiniteStars || balance - state.spentStars >= (item.points ?? 0))
        state.spentStars += item.points ?? 0
        state.unlockedRewardIDs.insert("7")
        XCTAssertEqual(balance - state.spentStars, 10)
        XCTAssertTrue(state.unlockedRewardIDs.contains("7"))
    }

    func testInfiniteStarsSkipSpending() {
        var state = GamificationOverrides()
        state.infiniteStars = true
        let item = reward(id: 3, points: 999)
        let balance = 0
        XCTAssertTrue(state.infiniteStars || balance - state.spentStars >= (item.points ?? 0))
        if !state.infiniteStars { state.spentStars += item.points ?? 0 }
        XCTAssertEqual(state.spentStars, 0)
    }

    func testAutoCompleteMessage() {
        XCTAssertEqual(
            AutoCompleteResult(completedCount: 3, starsEarned: 45).message,
            "Успешно отправлено 3 заданий! Зачислено +45 звезд."
        )
        XCTAssertEqual(
            AutoCompleteResult(completedCount: 0, starsEarned: 0).message,
            "Нет готовых к сдаче заданий. Сначала выполните доступные задания."
        )
    }

    func testOverridesRoundTripThroughJSON() throws {
        var state = GamificationOverrides()
        state.infiniteStars = true
        state.spentStars = 15
        state.claimedWorkIDs = ["w1", "w2"]
        state.unlockedRewardIDs = ["5"]
        let data = try JSONEncoder().encode(state)
        let restored = try JSONDecoder().decode(GamificationOverrides.self, from: data)
        XCTAssertEqual(restored, state)
    }

    func testRewardDecodingWithoutUnlockFlag() throws {
        let json = #"{"id": 9, "name": "Набор", "points": 12}"#
        let item = try JSONDecoder().decode(RewardItemDTO.self, from: Data(json.utf8))
        XCTAssertNil(item.isUnlocked)
        XCTAssertEqual(item.points, 12)
        XCTAssertEqual(item.stableId, "9")
    }
}
