import XCTest
@testable import MeshExpressive

final class MealsTests: XCTestCase {
    // v3: комплексы лежат в обёртке, цены в копейках.
    func testComplexMenuParsesNestedComplexes() throws {
        let json = #"""
        {"items":[{"onDate":"2026-12-07T00:00:00","complexes":[
          {"name":"Завтрак №1","price":15000,"complexItems":[{"name":"Каша"},{"name":"Чай"}]},
          {"name":"Обед №2","price":22000,"dishes":[{"dish":{"name":"Суп"}},"Компот"]}
        ]}]}
        """#
        let items = MealMenuParser.items(from: Data(json.utf8), defaultCategory: "Комплекс", fallbackDate: "2026-12-07")
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items[0].category, "Завтрак")
        XCTAssertEqual(items[0].dishes, ["Каша", "Чай"])
        XCTAssertEqual(items[0].priceRub ?? 0, 150, accuracy: 0.001)
        XCTAssertEqual(items[1].category, "Обед")
        XCTAssertEqual(items[1].dishes, ["Суп", "Компот"])
        XCTAssertEqual(items[1].date, "2026-12-07")
    }

    // v2: плоский массив без обёртки и без даты — берём fallback-дату.
    func testFlatMenuUsesFallbackDate() {
        let json = #"""
        [{"name":"Полдник","price":8000,"items":[{"name":"Булочка"}]}]
        """#
        let items = MealMenuParser.items(from: Data(json.utf8), defaultCategory: "Комплекс", fallbackDate: "2026-12-07")
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].category, "Полдник")
        XCTAssertEqual(items[0].date, "2026-12-07")
        XCTAssertEqual(items[0].dishes, ["Булочка"])
    }

    // Буфет приходит через addresses[0].items и группируется по категориям.
    func testBuffetGroupsByCategory() {
        let json = #"""
        {"items":[{"date":"2026-12-07","addresses":[{"items":[
          {"dish":{"name":"Сок","categoryName":"Напитки","price":5000}},
          {"dish":{"name":"Вода","categoryName":"Напитки","price":3000}},
          {"dish":{"name":"Пирожок","categoryName":"Выпечка","price":7000}}
        ]}]}]}
        """#
        let items = MealMenuParser.items(from: Data(json.utf8), defaultCategory: "Буфет", fallbackDate: "2026-12-07")
        XCTAssertEqual(items.count, 2)
        XCTAssertTrue(items.allSatisfy { $0.category == "Буфет" })
        let drinks = items.first { $0.title == "Напитки" }
        XCTAssertEqual(drinks?.dishes, ["Сок — 50 ₽", "Вода — 30 ₽"])
    }

    func testEmptyOrBrokenBodyGivesNoItems() {
        XCTAssertTrue(MealMenuParser.items(from: Data("{}".utf8), defaultCategory: "Комплекс", fallbackDate: "2026-12-07").isEmpty)
        XCTAssertTrue(MealMenuParser.items(from: Data("<html>".utf8), defaultCategory: "Комплекс", fallbackDate: "2026-12-07").isEmpty)
        XCTAssertTrue(MealMenuParser.items(from: Data("[]".utf8), defaultCategory: "Комплекс", fallbackDate: "2026-12-07").isEmpty)
    }

    func testOrdersSplitIntoHistoryAndPreorders() throws {
        let json = #"""
        {"orders":[
          {"orderId":1,"orderType":1,"price":15000,"createdAt":"2026-12-06T10:15:00","items":[{"complex":{"name":"Обед №1"}}]},
          {"orderId":2,"orderType":0,"price":0,"deliveredAt":"2026-12-05T12:00:00","items":[{"dish":{"name":"Каша"}}]},
          {"orderId":3,"orderType":3,"status":2,"onDate":"2026-12-09","price":22000,
           "items":[{"complex":{"name":"Обед №2","complexItems":[{"name":"Суп","amount":1},{"name":"Котлета","amount":2}]}}]},
          {"orderId":4,"orderType":3,"status":4,"onDate":"2026-12-10","price":22000,"items":[]}
        ]}
        """#
        let response = try JSONDecoder().decode(MealOrdersResponse.self, from: Data(json.utf8))
        let orders = response.orders ?? []

        let history = MealOrders.transactions(orders)
        XCTAssertEqual(history.count, 4)
        XCTAssertEqual(history[0].title, "Обед №1")
        XCTAssertEqual(history[0].amountRub, 150, accuracy: 0.001)
        XCTAssertEqual(history[0].timestamp, "12.06")
        XCTAssertFalse(history[0].isPreferential)
        XCTAssertTrue(history[1].isPreferential)
        XCTAssertEqual(history[1].amountRub, 0)

        // Отменённый (status 4) предзаказ не показываем.
        let preorders = MealOrders.preorders(orders)
        XCTAssertEqual(preorders.count, 1)
        XCTAssertEqual(preorders[0].title, "Обед №2")
        XCTAssertEqual(preorders[0].dishes, ["Суп", "Котлета x2"])
        XCTAssertEqual(preorders[0].statusTitle, "Загружен")
        XCTAssertEqual(preorders[0].shortDate, "09.12")
    }

    func testBalanceDecodesClientIdOfAnyType() throws {
        let json = #"""
        [{"balance":12345,"contractId":987654,"clientId":{"personId":"abc"},
          "expenseConstraints":{"expenseDayLimit":300.0,"balanceThreshold":50.0}}]
        """#
        let decoded = try JSONDecoder().decode([MealBalanceV3].self, from: Data(json.utf8))
        XCTAssertEqual(decoded.first?.balance, 12345)
        XCTAssertEqual(decoded.first?.contractId, 987654)
        XCTAssertEqual(decoded.first?.expenseConstraints?.expenseDayLimit, 300)
        XCTAssertEqual(decoded.first?.clientId?.text, nil)
    }
}
