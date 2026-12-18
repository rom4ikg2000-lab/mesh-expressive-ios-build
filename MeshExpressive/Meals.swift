import SwiftUI

// Москвёнок и столовая: баланс карты, лимиты, предзаказы, история операций,
// меню комплексов и буфета на день.
// Android-эталон: ui/screens/MealsScreen.kt, MeshRepository.refreshMealsMenu,
// parseMealsMenuJson, getBalance/getOrders (meals v3).

// MARK: - Модели

struct MealBalanceV3: Decodable {
    let balance: Int?
    let contractId: Int64?
    let clientId: JSONValue?
    let expenseConstraints: MealLimit?
}

struct MealOrderV3: Decodable {
    let orderId: Int64?
    let orderType: Int?
    let status: Int?
    let onDate: String?
    let createdAt: String?
    let deliveredAt: String?
    let price: Int?
    let totalPrice: Int?
    let items: [MealOrderLine]?
}

struct MealOrderLine: Decodable {
    let complex: MealComplex?
    let dish: MealSimpleDish?
}

struct MealComplex: Decodable {
    let name: String?
    let price: Int?
    let complexItems: [MealComplexItem]?
}

struct MealComplexItem: Decodable {
    let name: String?
    let price: Int?
    let categoryName: String?
    let amount: Int?
}

struct MealSimpleDish: Decodable {
    let name: String?
    let price: Int?
}

struct MealOrdersResponse: Decodable { let orders: [MealOrderV3]? }

/// Строка истории питания — уже нормализованная для интерфейса.
struct MealTransaction: Identifiable, Hashable {
    let id: String
    let title: String
    let amountRub: Double
    let timestamp: String
    let isDebit: Bool
    let isPreferential: Bool
}

/// Заказанный обед (предзаказ) на конкретную дату.
struct MealPreorder: Identifiable, Hashable {
    let id: String
    let date: String
    let title: String
    let dishes: [String]
    let priceRub: Double
    let status: Int

    var statusTitle: String {
        switch status {
        case 1: return "Собран"
        case 2: return "Загружен"
        case 3: return "Выдан"
        default: return "Заказан"
        }
    }

    var shortDate: String {
        guard date.count >= 10 else { return date }
        let month = date.dropFirst(5).prefix(2)
        let day = date.dropFirst(8).prefix(2)
        return "\(day).\(month)"
    }
}

/// Пункт меню столовой: комплекс или категория буфета.
struct MealMenuItem: Identifiable, Hashable {
    let date: String
    let category: String
    let title: String
    let dishes: [String]
    let priceRub: Double?

    var id: String { "\(date)|\(category)|\(title)|\(dishes.joined(separator: ","))" }
}

/// Снимок состояния питания, который собирает `MealsStore`.
struct MealsSnapshot {
    var balanceRub: Double = 0
    var dailyLimitRub: Double?
    var balanceThresholdRub: Double?
    var cardId: String = ""
    var hotMealSubscribed: Bool = false
    var transactions: [MealTransaction] = []
    var preorders: [MealPreorder] = []
    var menu: [MealMenuItem] = []
}

// MARK: - Универсальное значение JSON

/// Минимальный `Any`-подобный декодер для полей, которые сервер отдаёт
/// то строкой, то числом (например `clientId`).
enum JSONValue: Decodable, Hashable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case null

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() { self = .null; return }
        if let value = try? container.decode(Bool.self) { self = .bool(value); return }
        if let value = try? container.decode(Double.self) { self = .number(value); return }
        if let value = try? container.decode(String.self) { self = .string(value); return }
        self = .null
    }

    var text: String? {
        switch self {
        case .string(let value): return value
        case .number(let value): return value == value.rounded() ? String(Int64(value)) : String(value)
        case .bool(let value): return value ? "true" : "false"
        case .null: return nil
        }
    }
}

// MARK: - Разбор меню

/// Повторяет `parseMealsMenuJson` из Android: структура ответа у v2 и v3
/// разная, а на разных площадках сервер вообще отдаёт массив без обёртки.
enum MealMenuParser {
    static func items(from data: Data, defaultCategory: String, fallbackDate: String) -> [MealMenuItem] {
        guard let root = try? JSONSerialization.jsonObject(with: data) else { return [] }
        return items(from: root, defaultCategory: defaultCategory, fallbackDate: fallbackDate)
    }

    static func items(from root: Any, defaultCategory: String, fallbackDate: String) -> [MealMenuItem] {
        guard let array = entries(from: root) else { return [] }
        var result: [MealMenuItem] = []
        for entry in array {
            guard let object = entry as? [String: Any] else { continue }
            let rawDate = string(object["onDate"]) ?? string(object["date"]) ?? string(object["day"])
            let date = String((rawDate ?? fallbackDate).prefix(10))

            if let complexes = object["complexes"] as? [Any], !complexes.isEmpty {
                result.append(contentsOf: complexes.compactMap { complexEntry in
                    guard let complex = complexEntry as? [String: Any] else { return nil }
                    return makeItem(complex, date: date, defaultCategory: defaultCategory)
                })
            } else if let addresses = object["addresses"] as? [Any], !addresses.isEmpty {
                let buffet = (addresses.first as? [String: Any])?["items"] as? [Any]
                if let buffet, !buffet.isEmpty {
                    result.append(contentsOf: buffetItems(buffet, date: date))
                }
            } else if let dayItems = object["items"] as? [Any], !dayItems.isEmpty,
                      object["name"] == nil, object["title"] == nil {
                result.append(contentsOf: dayItems.compactMap { nested in
                    guard let nestedObject = nested as? [String: Any] else { return nil }
                    return makeItem(nestedObject, date: date, defaultCategory: defaultCategory)
                })
            } else {
                if let item = makeItem(object, date: date, defaultCategory: defaultCategory) {
                    result.append(item)
                }
            }
        }
        return result
    }

    /// Тело ответа может быть массивом или объектом с одним из полей-списков.
    static func entries(from root: Any) -> [Any]? {
        if let array = root as? [Any] { return array }
        guard let object = root as? [String: Any] else { return nil }
        for key in ["items", "complexes", "menu", "payload", "dishes"] {
            if let array = object[key] as? [Any] { return array }
        }
        return nil
    }

    private static func makeItem(_ object: [String: Any], date: String, defaultCategory: String) -> MealMenuItem? {
        let title = (string(object["name"]) ?? string(object["title"]))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let dishes = dishes(from: object)
        guard !title.isEmpty || !dishes.isEmpty else { return nil }
        let category = resolveCategory(object, title: title, defaultCategory: defaultCategory)
        return MealMenuItem(
            date: date,
            category: category,
            title: title.isEmpty ? category : title,
            dishes: dishes,
            priceRub: priceRub(object["price"] ?? object["totalPrice"])
        )
    }

    /// Категорию берём из `mealType`/`kind`, а если сервер её не прислал —
    /// угадываем по названию комплекса.
    static func resolveCategory(_ object: [String: Any], title: String, defaultCategory: String) -> String {
        let kind = (string(object["mealType"]) ?? string(object["kind"]) ?? string(object["categoryName"]) ?? string(object["category"]))?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let loweredKind = kind.lowercased()
        let loweredTitle = title.lowercased()
        if kind == "0" || loweredKind.contains("breakfast") || loweredTitle.contains("завтрак") { return "Завтрак" }
        if kind == "1" || loweredKind.contains("lunch") || loweredKind.contains("dinner") || loweredTitle.contains("обед") { return "Обед" }
        if kind == "2" || loweredKind.contains("snack") || loweredTitle.contains("полдник") { return "Полдник" }
        return defaultCategory
    }

    static func dishes(from object: [String: Any]) -> [String] {
        var names: [String] = []
        for key in ["dishes", "items"] {
            guard let array = object[key] as? [Any] else { continue }
            for element in array {
                if let nested = element as? [String: Any] {
                    let dish = nested["dish"] as? [String: Any]
                    if let name = string(dish?["name"]) ?? string(nested["name"]) ?? string(nested["title"]) {
                        names.append(name.trimmingCharacters(in: .whitespacesAndNewlines))
                    }
                } else if let text = element as? String {
                    names.append(text.trimmingCharacters(in: .whitespacesAndNewlines))
                }
            }
        }
        if let complexItems = object["complexItems"] as? [Any] {
            for element in complexItems {
                guard let nested = element as? [String: Any] else { continue }
                let dish = nested["dish"] as? [String: Any]
                if let name = string(dish?["name"]) ?? string(nested["name"]) ?? string(nested["title"]) {
                    names.append(name.trimmingCharacters(in: .whitespacesAndNewlines))
                }
            }
        }
        var seen = Set<String>()
        return names.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// Буфет приходит как плоский список блюд с категориями — группируем
    /// по категории и показываем цену прямо в строке блюда.
    private static func buffetItems(_ items: [Any], date: String) -> [MealMenuItem] {
        var grouped: [(String, [String])] = []
        for element in items {
            guard let nested = element as? [String: Any] else { continue }
            let dish = (nested["dish"] as? [String: Any]) ?? nested
            guard let name = (string(dish["name"]) ?? string(dish["title"]))?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !name.isEmpty else { continue }
            let category = (string(dish["categoryName"])?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? "Буфет"
            let price = priceRub(dish["price"])
            let line = price.map { "\(name) — \(Int($0.rounded())) ₽" } ?? name
            if let index = grouped.firstIndex(where: { $0.0 == category }) {
                grouped[index].1.append(line)
            } else {
                grouped.append((category, [line]))
            }
        }
        return grouped.map { category, lines in
            MealMenuItem(date: date, category: "Буфет", title: category, dishes: lines, priceRub: nil)
        }
    }

    /// Цены приходят в копейках.
    static func priceRub(_ raw: Any?) -> Double? {
        guard let value = number(raw), value > 0 else { return nil }
        return value / 100
    }

    static func string(_ raw: Any?) -> String? {
        switch raw {
        case let text as String: return text
        case let value as NSNumber: return value.stringValue
        default: return nil
        }
    }

    static func number(_ raw: Any?) -> Double? {
        switch raw {
        case let value as NSNumber: return value.doubleValue
        case let text as String: return Double(text.replacingOccurrences(of: ",", with: "."))
        default: return nil
        }
    }
}

// MARK: - Нормализация заказов

enum MealOrders {
    /// История: `orderType == 0` или нулевая цена — льготное питание.
    static func transactions(_ orders: [MealOrderV3]) -> [MealTransaction] {
        orders.map { order in
            let firstItemName = order.items?.first.flatMap { line -> String? in
                if let name = line.complex?.name, !name.isEmpty { return name }
                if let name = line.dish?.name, !name.isEmpty { return name }
                return nil
            } ?? "Буфет / Комплекс"
            let priceRub = Double(order.price ?? order.totalPrice ?? 0) / 100
            let preferential = order.orderType == 0 || priceRub <= 0
            let rawDate = order.deliveredAt ?? order.createdAt ?? ""
            let formatted: String
            if rawDate.count >= 10 {
                let start = rawDate.index(rawDate.startIndex, offsetBy: 5)
                let end = rawDate.index(rawDate.startIndex, offsetBy: 10)
                formatted = rawDate[start..<end].replacingOccurrences(of: "-", with: ".")
            } else {
                formatted = rawDate
            }
            return MealTransaction(
                id: order.orderId.map(String.init) ?? "\(order.orderId ?? 0)-\(formatted)-\(firstItemName)",
                title: firstItemName,
                amountRub: preferential ? 0 : max(priceRub, 0),
                timestamp: formatted,
                isDebit: true,
                isPreferential: preferential
            )
        }
    }

    /// Предзаказы: `orderType == 3`, статус 4 — отменён, такие не показываем.
    static func preorders(_ orders: [MealOrderV3]) -> [MealPreorder] {
        orders
            .filter { ($0.orderType == nil || $0.orderType == 3) && ($0.status ?? 0) != 4 }
            .map { order in
                let complexNames = (order.items ?? []).compactMap { line -> String? in
                    guard let name = line.complex?.name, !name.isEmpty else { return nil }
                    return name
                }
                var dishNames: [String] = []
                for line in order.items ?? [] {
                    for item in line.complex?.complexItems ?? [] {
                        guard let name = item.name, !name.isEmpty else { continue }
                        let amount = item.amount ?? 1
                        dishNames.append(amount > 1 ? "\(name) x\(amount)" : name)
                    }
                    if let name = line.dish?.name, !name.isEmpty { dishNames.append(name) }
                }
                var seen = Set<String>()
                let uniqueDishes = dishNames.filter { seen.insert($0).inserted }
                let title = complexNames.joined(separator: ", ").isEmpty
                    ? (uniqueDishes.first ?? "Заказанный обед")
                    : complexNames.joined(separator: ", ")
                let rawDate = order.onDate ?? order.deliveredAt ?? order.createdAt ?? ""
                let priceRub = Double(order.price ?? order.totalPrice ?? 0) / 100
                return MealPreorder(
                    id: order.orderId.map(String.init) ?? "\(rawDate)-\(title)",
                    date: String(rawDate.prefix(10)),
                    title: title,
                    dishes: uniqueDishes,
                    priceRub: max(priceRub, 0),
                    status: order.status ?? 0
                )
            }
            .sorted { $0.date < $1.date }
    }
}

// MARK: - Загрузка

/// Загрузка состояния питания. Отдельный объект, а не методы `Diary`, чтобы
/// экран мог переживать повторные открытия и не тянуть всё при старте.
@MainActor
final class MealsStore: ObservableObject {
    @Published var snapshot = MealsSnapshot()
    @Published var isLoading = false
    @Published var error: String?
    @Published var menuError: String?
    @Published var loadedOnce = false

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    func load(_ diary: Diary, force: Bool = false) async {
        guard let student = diary.student, let guid = student.contingent_guid, !guid.isEmpty else {
            error = "Профиль не содержит идентификатор ученика."
            return
        }
        if isLoading { return }
        if loadedOnce && !force { return }
        isLoading = true
        error = nil
        menuError = nil
        defer { isLoading = false; loadedOnce = true }

        let today = Self.dayFormatter.string(from: Date())
        let clientArray = Self.json([["personId": guid]])
        let clientObject = Self.json(["personId": guid])
        var next = snapshot

        do {
            let balance: [MealBalanceV3] = try await diary.get(
                "/api/food/meals/v3/clients/balance",
                query: ["clientIds": clientArray]
            )
            if let first = balance.first {
                if let raw = first.balance { next.balanceRub = Double(raw) / 100 }
                if let limit = first.expenseConstraints?.expenseDayLimit { next.dailyLimitRub = limit }
                if let threshold = first.expenseConstraints?.balanceThreshold { next.balanceThresholdRub = threshold }
                if let contract = first.contractId { next.cardId = String(contract) }
            }
        } catch is CancellationError {
            return
        } catch {
            self.error = Self.describe(error)
        }

        // История за 30 дней — как в Android: from = сегодня − 30.
        let from = Self.dayFormatter.string(from: Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date())
        do {
            let response: MealOrdersResponse = try await diary.get(
                "/api/food/meals/v3/orders",
                query: ["clientId": clientObject, "from": from, "to": today, "limit": "30"]
            )
            next.transactions = MealOrders.transactions(response.orders ?? [])
        } catch is CancellationError {
            return
        } catch {
            if self.error == nil { self.error = Self.describe(error) }
        }

        // Предзаказы на две недели вперёд.
        let until = Self.dayFormatter.string(from: Calendar.current.date(byAdding: .day, value: 14, to: Date()) ?? Date())
        do {
            let response: MealOrdersResponse = try await diary.get(
                "/api/food/meals/v3/orders",
                query: [
                    "clientId": clientObject, "from": today, "to": until, "limit": "50",
                    "orderType": "3", "status": "0,1,2,3"
                ]
            )
            next.preorders = MealOrders.preorders(response.orders ?? [])
            if !next.preorders.isEmpty { next.hotMealSubscribed = true }
        } catch is CancellationError {
            return
        } catch {
            // Предзаказы — необязательная часть: молча оставляем прошлые данные.
        }

        snapshot = next
        await loadMenu(diary, guid: guid, today: today, clientObject: clientObject)
    }

    /// Меню: сначала v3, при ошибке — v2. Комплексы и буфет грузим отдельно,
    /// чтобы падение одного не прятало второй.
    func loadMenu(_ diary: Diary, guid: String, today: String, clientObject: String) async {
        var menu: [MealMenuItem] = []
        var failures: [String] = []

        do {
            menu += try await menuItems(
                diary,
                path: "/api/food/meals/v3/menu/complexes",
                query: ["clientId": clientObject, "from": today, "to": today, "withPreorder": "in"],
                fallback: ("/api/food/meals/v2/menu/complexes", ["onDate": today, "personId": guid]),
                category: "Комплекс",
                today: today
            )
        } catch is CancellationError {
            return
        } catch {
            failures.append(Self.describe(error))
        }

        do {
            menu += try await menuItems(
                diary,
                path: "/api/food/meals/v3/menu/buffet",
                query: ["clientId": clientObject, "from": today, "to": today, "withFoodbox": "in"],
                fallback: ("/api/food/meals/v2/menu/buffet", ["onDate": today, "personId": guid]),
                category: "Буфет",
                today: today
            )
        } catch is CancellationError {
            return
        } catch {
            failures.append(Self.describe(error))
        }

        snapshot.menu = menu
        menuError = menu.isEmpty && !failures.isEmpty ? failures.joined(separator: "\n") : nil
    }

    private func menuItems(
        _ diary: Diary,
        path: String,
        query: [String: String],
        fallback: (String, [String: String]),
        category: String,
        today: String
    ) async throws -> [MealMenuItem] {
        do {
            let (data, _) = try await diary.requestData(path, queryItems: query.map { URLQueryItem(name: $0.key, value: $0.value) })
            let items = MealMenuParser.items(from: data, defaultCategory: category, fallbackDate: today)
            if !items.isEmpty { return items }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // Пробуем v2 ниже.
        }
        let (data, _) = try await diary.requestData(
            fallback.0,
            queryItems: fallback.1.map { URLQueryItem(name: $0.key, value: $0.value) }
        )
        return MealMenuParser.items(from: data, defaultCategory: category, fallbackDate: today)
    }

    private static func json(_ object: Any) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: object) else { return "{}" }
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    private static func describe(_ error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
}

// MARK: - Экран

struct MealsScreen: View {
    @EnvironmentObject var diary: Diary
    @StateObject private var store = MealsStore()
    @Environment(\.openURL) private var openURL
    @Environment(\.colorScheme) private var colorScheme
    @State private var showMenu = false
    @State private var copied = false

    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }

    private var todayMenu: [MealMenuItem] {
        let today = MealsStoreFormatter.today
        let todayItems = store.snapshot.menu.filter { $0.date.isEmpty || $0.date == today }
        return todayItems.isEmpty ? store.snapshot.menu : todayItems
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if diary.region.usesObrkarta {
                    ObrkartaSection()
                }
                if let error = store.error {
                    errorCard(error)
                }
                if !diary.region.usesObrkarta {
                    cardHero
                } else if store.snapshot.balanceRub > 0 || !store.snapshot.cardId.isEmpty {
                    cardHero
                }
                subscriptionCard
                if !store.snapshot.preorders.isEmpty { preordersSection }
                menuButton
                transactionsSection
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 28)
        }
        .background(palette.surface.ignoresSafeArea())
        .navigationTitle("Питание")
        .task(id: diary.student?.id) { await store.load(diary) }
        .refreshable { await store.load(diary, force: true) }
        .sheet(isPresented: $showMenu) {
            MealMenuSheet(items: todayMenu, loading: store.isLoading, error: store.menuError)
                .presentationDetents([.medium, .large])
        }
    }

    private var cardHero: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Карта «Москвёнок»")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color(hex: 0x0288D1))
                    Text(String(format: "%.2f ₽", store.snapshot.balanceRub))
                        .font(.system(size: 34, weight: .bold).monospacedDigit())
                        .foregroundStyle(Color(hex: 0x01579B))
                }
                Spacer()
                Image(systemName: "creditcard")
                    .font(.title)
                    .foregroundStyle(Color(hex: 0x0288D1))
            }

            HStack(alignment: .center, spacing: 8) {
                if !store.snapshot.cardId.isEmpty {
                    Button {
                        UIPasteboard.general.string = store.snapshot.cardId
                        copied = true
                        Task { try? await Task.sleep(nanoseconds: 1_800_000_000); copied = false }
                    } label: {
                        HStack(spacing: 5) {
                            Text(copied ? "Скопировано" : "Лицевой счёт: \(store.snapshot.cardId)")
                                .font(.caption)
                            Image(systemName: copied ? "checkmark" : "doc.on.doc").font(.caption2)
                        }
                        .foregroundStyle(Color(hex: 0x0277BD))
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 8)
                Text(limitText)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color(hex: 0x0277BD))
            }

            Button {
                if let url = URL(string: "https://moskvenok.mos.ru/payment/") { openURL(url) }
            } label: {
                Label("Пополнить через MosPay (СБП)", systemImage: "plus")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Color(hex: 0x0288D1), in: Capsule())
                    .foregroundStyle(.white)
            }
            .buttonStyle(ExpressiveBounceButtonStyle())
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(hex: 0xE1F3FD), in: ExpressiveShapes.hero)
    }

    private var limitText: String {
        if let limit = store.snapshot.dailyLimitRub, limit > 0 {
            return "Лимит: \(Int(limit)) ₽/день"
        }
        return "Лимит: не установлен"
    }

    private var subscriptionCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "fork.knife.circle")
                .font(.title2)
                .foregroundStyle(store.snapshot.hotMealSubscribed ? palette.primary : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text("Горячее школьное питание").font(.subheadline.weight(.bold))
                Text(store.snapshot.hotMealSubscribed ? "Комплексный обед подключён" : "Комплексный обед не подключён")
                    .font(.caption)
                    .foregroundStyle(store.snapshot.hotMealSubscribed ? Color(hex: 0x2E7D32) : .secondary)
            }
            Spacer()
            Text(store.snapshot.hotMealSubscribed ? "Активно" : "Не активно")
                .font(.caption2.weight(.bold))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    (store.snapshot.hotMealSubscribed ? Color(hex: 0x2E7D32) : Color.secondary).opacity(0.14),
                    in: Capsule()
                )
                .foregroundStyle(store.snapshot.hotMealSubscribed ? Color(hex: 0x2E7D32) : .secondary)
        }
        .padding(14)
        .background(palette.surfaceContainerLow, in: ExpressiveShapes.card)
    }

    private var preordersSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Заказанные обеды").font(.headline).frame(maxWidth: .infinity, alignment: .leading)
            ForEach(store.snapshot.preorders) { order in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(order.shortDate.isEmpty ? order.title : "\(order.shortDate) • \(order.title)")
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(2)
                        Spacer(minLength: 8)
                        Text(order.priceRub > 0 ? "\(order.statusTitle) • \(Int(order.priceRub.rounded())) ₽" : order.statusTitle)
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(palette.primaryContainer, in: Capsule())
                            .foregroundStyle(palette.onPrimaryContainer)
                    }
                    if !order.dishes.isEmpty {
                        Text(order.dishes.joined(separator: ", "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.surfaceContainerLow, in: ExpressiveShapes.card)
            }
        }
    }

    private var menuButton: some View {
        Button { showMenu = true } label: {
            HStack(spacing: 10) {
                Image(systemName: "list.bullet.rectangle")
                Text(todayMenu.isEmpty ? "Меню столовой на сегодня" : "Меню столовой на сегодня (\(todayMenu.count))")
                    .font(.subheadline.weight(.bold))
                Spacer()
                Image(systemName: "chevron.right").font(.caption)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity)
            .background(palette.secondaryContainer, in: Capsule())
            .foregroundStyle(palette.onSecondaryContainer)
        }
        .buttonStyle(ExpressiveBounceButtonStyle())
    }

    private var transactionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("История питания и покупок").font(.title3.bold()).frame(maxWidth: .infinity, alignment: .leading)
            if store.isLoading && store.snapshot.transactions.isEmpty {
                ProgressView("Загружаем операции").frame(maxWidth: .infinity).padding(.vertical, 24)
            } else if store.snapshot.transactions.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "fork.knife").font(.title2).foregroundStyle(.secondary)
                    Text("Здесь ничего нет").font(.subheadline.weight(.semibold))
                    Text("История покупок и операций пуста").font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 26)
                .background(palette.surfaceContainerLow, in: ExpressiveShapes.card)
            } else {
                ForEach(store.snapshot.transactions) { transaction in
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(transaction.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                            Text(transaction.timestamp).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        Text(amountText(transaction))
                            .font(.subheadline.weight(.bold).monospacedDigit())
                            .foregroundStyle(amountColor(transaction))
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.surfaceContainerLow, in: ExpressiveShapes.card)
                }
            }
        }
    }

    private func amountText(_ transaction: MealTransaction) -> String {
        if transaction.isPreferential || transaction.amountRub <= 0 { return "Льгота" }
        let sign = transaction.isDebit ? "-" : "+"
        return String(format: "%@%.2f ₽", sign, transaction.amountRub)
    }

    private func amountColor(_ transaction: MealTransaction) -> Color {
        if transaction.isPreferential || transaction.amountRub <= 0 || !transaction.isDebit { return Color(hex: 0x2E7D32) }
        return .primary
    }

    private func errorCard(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Не удалось загрузить питание", systemImage: "exclamationmark.triangle").font(.subheadline.weight(.semibold))
            Text(message).font(.caption).foregroundStyle(.secondary)
            Button("Повторить") { Task { await store.load(diary, force: true) } }
                .font(.caption.weight(.semibold))
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.red.opacity(0.08), in: ExpressiveShapes.card)
    }
}

enum MealsStoreFormatter {
    static var today: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }
}

// MARK: - Меню на день

struct MealMenuSheet: View {
    let items: [MealMenuItem]
    let loading: Bool
    let error: String?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    private var palette: ExpressivePalette { ExpressivePalette(colorScheme: colorScheme) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    HStack(spacing: 12) {
                        Image(systemName: "list.bullet.rectangle")
                            .font(.title3)
                            .frame(width: 42, height: 42)
                            .background(palette.primaryContainer, in: Circle())
                            .foregroundStyle(palette.onPrimaryContainer)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Меню столовой на сегодня").font(.headline)
                            Text("Комплексные обеды и буфет").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    if loading && items.isEmpty {
                        ProgressView().padding(.vertical, 30)
                    } else if items.isEmpty {
                        VStack(spacing: 6) {
                            Image(systemName: "fork.knife").font(.title2).foregroundStyle(.secondary)
                            Text("Меню не найдено").font(.subheadline.weight(.semibold))
                            Text(error ?? "На сегодня столовая ещё не опубликовала меню")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 28)
                    } else {
                        ForEach(items) { item in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(alignment: .center) {
                                    Text(item.category)
                                        .font(.caption.weight(.bold))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 4)
                                        .background(palette.secondaryContainer, in: Capsule())
                                        .foregroundStyle(palette.onSecondaryContainer)
                                    Spacer()
                                    if let price = item.priceRub {
                                        Text("\(Int(price.rounded())) ₽")
                                            .font(.subheadline.weight(.bold))
                                            .foregroundStyle(palette.primary)
                                    }
                                }
                                if !item.title.isEmpty, item.title.lowercased() != item.category.lowercased() {
                                    Text(item.title).font(.subheadline.weight(.semibold))
                                }
                                if !item.dishes.isEmpty {
                                    VStack(alignment: .leading, spacing: 4) {
                                        ForEach(item.dishes, id: \.self) { dish in
                                            Text("• \(dish)").font(.caption).foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(palette.surfaceContainerHigh, in: ExpressiveShapes.card)
                        }
                    }
                }
                .padding(16)
            }
            .background(palette.surface.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Закрыть") { dismiss() }
                }
            }
        }
    }
}
