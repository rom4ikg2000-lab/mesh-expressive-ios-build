import Foundation

// Порт parseLrsResultsMap из MeshRepository.kt: результаты ЦДЗ по материалу
// (GET /api/lrs/v2/results?context=…) — «выполнено», «на проверке», «балл».

struct LrsMaterialStatus: Equatable {
    let isDone: Bool
    let needsReview: Bool
    let scoreText: String?
    let bestScore: Double
}

enum LrsParser {
    /// Принимает массив, либо объект с `content` / `items`.
    static func parse(_ data: Data) -> [String: LrsMaterialStatus] {
        guard let root = try? JSONSerialization.jsonObject(with: data) else { return [:] }
        let items: [Any]
        if let array = root as? [Any] {
            items = array
        } else if let object = root as? [String: Any] {
            items = (object["content"] as? [Any]) ?? (object["items"] as? [Any]) ?? []
        } else {
            return [:]
        }

        var result: [String: LrsMaterialStatus] = [:]
        for element in items {
            guard let object = element as? [String: Any],
                  let context = object["context"] as? [String: Any] else { continue }
            let materialID: String
            if let value = context["material_id"] as? String, !value.isEmpty {
                materialID = value
            } else if let value = context["material_id"] as? Int {
                materialID = String(value)
            } else {
                continue
            }

            let statusValue = object["status"]
            let statusInt = statusValue as? Int
            let statusString = (statusValue as? String)?.lowercased()

            let needsReview = statusInt == 1 || statusInt == 3
                || statusString == "allhomeworkswithoutdetailedanswerchecked"
                || statusString == "finalresults"
            let isDone = statusInt == 2 || statusString == "allhomeworkschecked"

            let recMark = number(object["recommended_mark"])
            let recScale = number(object["recommended_mark_scale"])

            if !isDone && !needsReview && recMark == nil { continue }

            var scoreText: String?
            if let mark = recMark, let scale = recScale, scale > 0 {
                scoreText = "\(format(mark))/\(format(scale))"
            }

            let candidate = LrsMaterialStatus(
                isDone: isDone,
                needsReview: needsReview,
                scoreText: scoreText,
                bestScore: recMark ?? -1
            )
            if let previous = result[materialID] {
                if candidate.bestScore > previous.bestScore || (!previous.isDone && candidate.isDone) {
                    result[materialID] = candidate
                }
            } else {
                result[materialID] = candidate
            }
        }
        return result
    }

    /// Число без лишнего «.0»: 5 → «5», 4.5 → «4.5».
    static func format(_ value: Double) -> String {
        value.truncatingRemainder(dividingBy: 1) == 0
            ? String(Int(value))
            : String(format: "%.1f", value)
    }

    private static func number(_ raw: Any?) -> Double? {
        if let value = raw as? Double { return value }
        if let value = raw as? Int { return Double(value) }
        if let value = raw as? NSNumber { return value.doubleValue }
        if let value = raw as? String { return Double(value.replacingOccurrences(of: ",", with: ".")) }
        return nil
    }

    /// JSON тела запроса: {"person_id": "...", "work_id": "...", "work_type": 1}.
    static func context(personGUID: String, workID: String) -> String {
        let payload: [String: Any] = ["person_id": personGUID, "work_id": workID, "work_type": 1]
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]),
              let text = String(data: data, encoding: .utf8) else { return "{}" }
        return text
    }
}

extension Diary {
    /// Запрашивает статусы ЦДЗ по списку работ; ошибки отдельных работ не ломают выдачу.
    func lrsResults(workIDs: [Int64], personGUID: String) async -> [String: LrsMaterialStatus] {
        guard !workIDs.isEmpty, !personGUID.isEmpty else { return [:] }
        var merged: [String: LrsMaterialStatus] = [:]
        for workID in Array(Set(workIDs.filter { $0 > 0 })).sorted() {
            guard !Task.isCancelled else { return merged }
            let context = LrsParser.context(personGUID: personGUID, workID: String(workID))
            guard let encoded = context.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { continue }
            let path = "/api/lrs/v2/results?context=\(encoded)&size=20&page=0"
            guard let (data, _) = try? await requestData(path) else { continue }
            for (materialID, status) in LrsParser.parse(data) {
                if let previous = merged[materialID] {
                    if status.bestScore > previous.bestScore || (!previous.isDone && status.isDone) {
                        merged[materialID] = status
                    }
                } else {
                    merged[materialID] = status
                }
            }
        }
        return merged
    }
}

/// Подпись статуса ЦДЗ для списка материалов.
enum LrsStatusLabel {
    static func text(for status: LrsMaterialStatus) -> (label: String, icon: String, hex: UInt32) {
        if status.isDone {
            return (status.scoreText.map { "Выполнено · \($0)" } ?? "Выполнено", "checkmark.circle.fill", 0x1B8A5A)
        }
        if status.needsReview {
            return (status.scoreText.map { "На проверке · \($0)" } ?? "На проверке", "clock.badge.checkmark", 0xFB8C00)
        }
        if let score = status.scoreText {
            return ("Результат \(score)", "chart.bar.fill", 0x1E88E5)
        }
        return ("Не выполнено", "circle", 0x8E8E93)
    }
}
