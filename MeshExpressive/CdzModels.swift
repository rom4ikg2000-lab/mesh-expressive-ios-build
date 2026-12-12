import Foundation

// CDZ (ЦДЗ) protocol model layer.
// Mirrors the Android reference: CdzModel.kt / CdzAnswers.kt / CdzAiScriptRunner.kt.
// Values are parsed from JSONSerialization dictionaries because the API mixes
// arrays, dictionaries and strings inside the same fields.

typealias CdzJSON = [String: Any]

enum CdzValue {
    static func dict(_ any: Any?) -> CdzJSON? {
        if let value = any as? CdzJSON { return value }
        if let value = any as? NSDictionary {
            var out: CdzJSON = [:]
            for (key, item) in value { if let key = key as? String { out[key] = item } }
            return out
        }
        return nil
    }

    static func array(_ any: Any?) -> [Any]? {
        if let value = any as? [Any] { return value }
        if let value = any as? NSArray { return value as? [Any] }
        return nil
    }

    static func dicts(_ any: Any?) -> [CdzJSON] {
        (array(any) ?? []).compactMap { dict($0) }
    }

    static func string(_ any: Any?) -> String {
        if let value = any as? String { return value }
        if let value = any as? NSString { return value as String }
        if let value = any as? NSNumber { return value.stringValue }
        return ""
    }

    static func int(_ any: Any?) -> Int {
        if let value = any as? Int { return value }
        if let value = any as? Int64 { return Int(value) }
        if let value = any as? NSNumber { return value.intValue }
        if let value = any as? String { return Int(value) ?? 0 }
        return 0
    }

    static func int64(_ any: Any?) -> Int64 {
        if let value = any as? Int64 { return value }
        if let value = any as? Int { return Int64(value) }
        if let value = any as? NSNumber { return value.int64Value }
        if let value = any as? String { return Int64(value) ?? 0 }
        return 0
    }

    static func double(_ any: Any?) -> Double {
        if let value = any as? Double { return value }
        if let value = any as? NSNumber { return value.doubleValue }
        if let value = any as? String { return Double(value) ?? 0 }
        return 0
    }

    static func bool(_ any: Any?) -> Bool {
        if let value = any as? Bool { return value }
        if let value = any as? NSNumber { return value.boolValue }
        if let value = any as? String { return ["true", "1", "yes"].contains(value.lowercased()) }
        return false
    }
}

extension Dictionary where Key == String, Value == Any {
    func cdzString(_ key: String) -> String { CdzValue.string(self[key]).trimmingCharacters(in: .whitespacesAndNewlines) }
    func cdzInt(_ key: String) -> Int { CdzValue.int(self[key]) }
    func cdzInt64(_ key: String) -> Int64 { CdzValue.int64(self[key]) }
    func cdzDouble(_ key: String) -> Double { CdzValue.double(self[key]) }
    func cdzBool(_ key: String) -> Bool { CdzValue.bool(self[key]) }
    func cdzDict(_ key: String) -> CdzJSON? { CdzValue.dict(self[key]) }
    func cdzArray(_ key: String) -> [Any]? { CdzValue.array(self[key]) }
    func cdzDicts(_ key: String) -> [CdzJSON] { CdzValue.dicts(self[key]) }
    func cdzStrings(_ key: String) -> [String] {
        (cdzArray(key) ?? []).map { CdzValue.string($0) }.filter { !$0.isEmpty }
    }
}

// MARK: - Models

struct CdzOption: Identifiable, Hashable {
    let id: String
    let text: String
    let imageURL: String
    let description: String
    let videoURL: String
    let isSource: Bool
    let isGroup: Bool
    let groupID: String

    var label: String {
        if !text.isEmpty { return text }
        if !description.isEmpty { return description }
        if !imageURL.isEmpty || !videoURL.isEmpty { return "" }
        return "Вариант"
    }
}

enum CdzBlockKind: String {
    case text, math, image, video
}

struct CdzBlock: Identifiable {
    let id = UUID()
    let kind: CdzBlockKind
    let text: String
    let imageURL: String
    let videoURL: String
    let description: String
}

struct CdzTable {
    let rows: Int
    let columns: Int
    let columnHeaders: Bool
    let rowHeaders: Bool
    let cells: [CdzCellKey: String]
    let inputCells: Set<CdzCellKey>

    var headerRows: Int { columnHeaders ? 1 : 0 }
    var headerColumns: Int { rowHeaders ? 1 : 0 }

    func value(_ row: Int, _ column: Int) -> String { cells[CdzCellKey(row, column)] ?? "" }
    func isInput(_ row: Int, _ column: Int) -> Bool { inputCells.contains(CdzCellKey(row, column)) }
}

struct CdzCellKey: Hashable {
    let row: Int
    let column: Int
    init(_ row: Int, _ column: Int) { self.row = row; self.column = column }
}

struct CdzGridCell: Identifiable {
    var id: CdzCellKey { CdzCellKey(row, column) }
    let row: Int
    let column: Int
    let header: Bool
    let input: Bool
    let inputType: String
    let text: String
    let imageURL: String
    let imageDescription: String
    let options: [CdzOption]

    var manualInput: Bool { input && options.isEmpty }
    var multiple: Bool {
        let lower = inputType.lowercased()
        return lower.contains("multi")
    }
}

struct CdzGrid {
    let rows: [Int]
    let columns: [Int]
    let cells: [CdzCellKey: CdzGridCell]

    func cell(_ row: Int, _ column: Int) -> CdzGridCell? { cells[CdzCellKey(row, column)] }
}

struct CdzGridValue: Equatable {
    var optionIDs: [String] = []
    var manual: String = ""

    var isEmpty: Bool { optionIDs.isEmpty && manual.trimmingCharacters(in: .whitespaces).isEmpty }
}

struct CdzInlineChoice: Identifiable {
    var id: String { positionID }
    let positionID: String
    let textID: String
    let position: Int
    let options: [CdzOption]
}

struct CdzInlineSelection: Equatable {
    let textID: String
    let positionID: String
    let optionID: String
}

struct CdzGapInput: Identifiable {
    var id: String { positionID }
    let positionID: String
    let textID: String
    let position: Int
    let multiline: Bool
}

struct CdzOrderGroup: Identifiable {
    var id: String { groupID }
    let groupID: String
    let options: [CdzOption]
}

struct CdzTask: Identifiable {
    let id: Int64
    let group: Int
    let order: Int
    let type: String
    let blocks: [CdzBlock]
    let answer: CdzJSON
    let serverAnswer: CdzJSON?
    let options: [CdzOption]
    let table: CdzTable?
    let grid: CdzGrid?
    let inlineChoices: [CdzInlineChoice]
    let gapInputs: [CdzGapInput]
    let orderGroups: [CdzOrderGroup]

    var number: Int { order + 1 }
    var isInlineChoice: Bool {
        type == "answer/inline/choice/single"
            || type == "answer/gap/match/text"
            || type == "answer/text/line_highlighting/match"
    }
    var isGapTextInput: Bool { type == "answer/gap/text/input" }
    var isMultiple: Bool { type == "answer/multiple" }
    var isChoice: Bool { type == "answer/single" || type == "answer/multiple" }
    var isText: Bool {
        ["answer/string", "answer/string/multiple", "answer/number",
         "answer/number/interval", "answer/free"].contains(type)
    }
    var isOrder: Bool { type == "answer/order" }
    var isOrderMultiple: Bool { type == "answer/order/multiple" }
    var isMatch: Bool {
        type == "answer/match" || type == "answer/match/timeline" || type == "answer/match/rebus"
    }
    var isGroups: Bool { type == "answer/groups" }
    var isTable: Bool { type == "answer/table" }
    var isGrid: Bool { type == "answer/grid" }
}

struct CdzResultTask: Identifiable {
    let id: Int64
    let group: Int
    let order: Int
    let blocks: [CdzBlock]
    let answer: CdzJSON
    let userAnswer: CdzJSON?
    let feedback: CdzJSON?
    let score: Double
    let maxScore: Double
    let status: String
}

struct CdzAttemptInfo {
    let attemptID: Int64
    let startedAt: String
    let gotScore: Double
    let maxScore: Double
    let duration: Int
    let attemptNumber: Int
    let correct: Int
    let partial: Int
    let wrong: Int
    let missed: Int
    let waiting: Int
}

struct CdzHistoryAttempt: Identifiable {
    let id: Int64
    let number: Int
    let score: Double
    let maxScore: Double
    let startedAt: String
    let completed: Bool
}

// MARK: - Parsing

enum CdzParser {
    static func answerType(_ answer: CdzJSON) -> String {
        let literal = answer.cdzString("answer.type")
        return literal.isEmpty ? answer.cdzString("type") : literal
    }

    static func challenge(from url: String) -> String? {
        // Ссылка запуска содержит настоящий адрес в percent-encoded activity_url.
        // Сначала разбираем вложенный адрес, а прямую ссылку оставляем запасным вариантом.
        let activity = URLComponents(string: url)?.queryItems?.first(where: { $0.name == "activity_url" })?.value
        for candidate in [activity, url] {
            guard let candidate,
                  let range = candidate.range(of: #"/exam/challenge/([0-9]+)"#, options: .regularExpression) else { continue }
            return candidate[range].split(separator: "/").last.map(String.init)
        }
        return nil
    }

    static func pageURL(from startURL: String) -> String? {
        guard let components = URLComponents(string: startURL) else { return nil }
        let items = components.queryItems ?? []
        let activity = items.first(where: { $0.name == "activity_url" })?.value ?? ""
        guard activity.hasPrefix("http://") || activity.hasPrefix("https://") else { return nil }
        // Параметры запуска (registration, context и т.п.) должны остаться в
        // адресе страницы: без них ЦДЗ не узнаёт попытку и открывает пустую
        // страницу. Свои query-параметры activity_url сохраняем как есть.
        let rest = items.filter { $0.name != "activity_url" }
        guard !rest.isEmpty, var page = URLComponents(string: activity) else { return activity }
        page.queryItems = (page.queryItems ?? []) + rest
        return page.url?.absoluteString ?? activity
    }

    static func queryValue(_ url: String, _ name: String) -> String {
        URLComponents(string: url)?.queryItems?.first(where: { $0.name == name })?.value ?? ""
    }

    struct IndexedTask {
        let group: Int
        let groupIndex: Int
        let index: Int
        let order: Int
        let task: CdzJSON
    }

    static func indexedTasks(_ groups: [CdzJSON]) -> [IndexedTask] {
        var out: [IndexedTask] = []
        for (groupIndex, group) in groups.enumerated() {
            let groupOrder = group["test_group_num"] != nil ? group.cdzInt("test_group_num") : groupIndex
            for (taskIndex, task) in group.cdzDicts("challenge_tasks").enumerated() {
                guard task.cdzInt64("id") > 0 else { continue }
                let order = task["task_order"] != nil ? task.cdzInt("task_order") : taskIndex
                out.append(IndexedTask(group: groupOrder, groupIndex: groupIndex, index: taskIndex, order: order, task: task))
            }
        }
        return out.sorted {
            ($0.group, $0.groupIndex, $0.order, $0.index) < ($1.group, $1.groupIndex, $1.order, $1.index)
        }
    }

    static func tasks(from attempt: CdzJSON) -> [CdzTask] {
        indexedTasks(attempt.cdzDicts("challenge_test_groups")).map { indexed in
            let task = indexed.task
            let answer = task.cdzDict("answer") ?? [:]
            return CdzTask(
                id: task.cdzInt64("id"),
                group: indexed.group,
                order: indexed.order,
                type: answerType(answer),
                blocks: blocks(from: task.cdzArray("question_elements")),
                answer: answer,
                serverAnswer: task.cdzDict("user_answer"),
                options: options(answer),
                table: table(answer),
                grid: grid(answer),
                inlineChoices: inlineChoices(answer),
                gapInputs: gapInputs(answer),
                orderGroups: orderGroups(answer)
            )
        }
    }

    static func resultTasks(from result: CdzJSON) -> [CdzResultTask] {
        indexedTasks(result.cdzDicts("results")).map { indexed in
            let task = indexed.task
            let answer = task.cdzDict("answer") ?? [:]
            return CdzResultTask(
                id: task.cdzInt64("id"),
                group: indexed.group,
                order: indexed.order,
                blocks: blocks(from: task.cdzArray("question_elements")),
                answer: answer,
                userAnswer: task.cdzDict("user_answer"),
                feedback: task.cdzDict("answer_feedback"),
                score: task.cdzDouble("score"),
                maxScore: task.cdzDouble("max_score"),
                status: task.cdzString("status")
            )
        }
    }

    static func attemptInfo(from json: CdzJSON) -> CdzAttemptInfo? {
        guard let info = json.cdzDict("attempt_info") ?? json.cdzDict("attempt") ?? Optional(json), !info.isEmpty else { return nil }
        let attemptID = info.cdzInt64("challenge_attempt_id") != 0
            ? info.cdzInt64("challenge_attempt_id")
            : info.cdzInt64("attempt_id")
        return CdzAttemptInfo(
            attemptID: attemptID,
            startedAt: info.cdzString("challenge_attempt_started_at"),
            gotScore: info.cdzDouble("got_score"),
            maxScore: info.cdzDouble("max_score"),
            duration: info.cdzInt("time_duration"),
            attemptNumber: info.cdzInt("attempt_num"),
            correct: info.cdzInt("amount_correct_answer"),
            partial: info.cdzInt("amount_partially_correct_answer"),
            wrong: info.cdzInt("amount_wrong_answer"),
            missed: info.cdzInt("amount_missed_answer"),
            waiting: info.cdzInt("amount_waiting_review_answer")
        )
    }

    static func history(from mine: CdzJSON, context: CdzJSON?) -> [CdzHistoryAttempt] {
        guard let context else { return [] }
        var out: [CdzHistoryAttempt] = []
        for group in context.cdzDicts("user_results") {
            for attempt in group.cdzDicts("attempts") {
                let id = attempt.cdzInt64("attempt_id")
                guard id > 0 else { continue }
                out.append(CdzHistoryAttempt(
                    id: id,
                    number: attempt.cdzInt("attempt_num"),
                    score: attempt.cdzDouble("got_score"),
                    maxScore: attempt.cdzDouble("max_score"),
                    startedAt: attempt.cdzString("started_at"),
                    completed: !attempt.cdzString("completed_at").isEmpty
                ))
            }
        }
        _ = mine
        return out.sorted { $0.id > $1.id }
    }

    // MARK: blocks

    static func blocks(from raw: [Any]?) -> [CdzBlock] {
        var out: [CdzBlock] = []
        func walk(_ items: [Any]?) {
            for item in items ?? [] {
                guard let block = CdzValue.dict(item) else { continue }
                let type = block.cdzString("type")
                let atomic = block.cdzString("atomic_type")
                if type == "content/atomic" || !atomic.isEmpty {
                    switch atomic {
                    case "image":
                        out.append(CdzBlock(kind: .image,
                                            text: "",
                                            imageURL: absoluteURL(block.cdzString("relative_url").isEmpty ? block.cdzString("preview_url") : block.cdzString("relative_url")),
                                            videoURL: "",
                                            description: block.cdzString("description")))
                    case "video":
                        out.append(CdzBlock(kind: .video,
                                            text: "",
                                            imageURL: "",
                                            videoURL: absoluteURL(block.cdzString("file_url").isEmpty ? block.cdzString("url") : block.cdzString("file_url")),
                                            description: block.cdzString("description")))
                    case "math":
                        out.append(CdzBlock(kind: .math, text: mathText(block.cdzString("content").isEmpty ? block.cdzString("text") : block.cdzString("content")), imageURL: "", videoURL: "", description: ""))
                    default:
                        let text = block.cdzString("text")
                        if !text.isEmpty { out.append(CdzBlock(kind: .text, text: text, imageURL: "", videoURL: "", description: "")) }
                    }
                    continue
                }
                if type.hasPrefix("content/math") || atomic == "math" {
                    out.append(CdzBlock(kind: .math, text: mathText(block.cdzString("content").isEmpty ? block.cdzString("text") : block.cdzString("content")), imageURL: "", videoURL: "", description: ""))
                    continue
                }
                if let nested = block.cdzArray("content"), type.hasPrefix("content") {
                    let text = block.cdzString("text")
                    if !text.isEmpty { out.append(CdzBlock(kind: .text, text: text, imageURL: "", videoURL: "", description: "")) }
                    walk(nested)
                    continue
                }
                let text = block.cdzString("text")
                if !text.isEmpty {
                    out.append(CdzBlock(kind: .text, text: text, imageURL: "", videoURL: "", description: ""))
                }
            }
        }
        walk(raw)
        return out
    }

    static func absoluteURL(_ raw: String) -> String {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return "" }
        if value.hasPrefix("http://") || value.hasPrefix("https://") { return value }
        if value.hasPrefix("/") { return "https://uchebnik.mos.ru" + value }
        return "https://uchebnik.mos.ru/" + value
    }

    // MARK: options

    static func options(_ answer: CdzJSON) -> [CdzOption] {
        var out: [CdzOption] = []
        for option in answer.cdzDicts("options") {
            let id = option.cdzString("id")
            guard !id.isEmpty else { continue }
            var textParts: [String] = []
            var image = ""
            var video = ""
            var description = ""
            for part in option.cdzDicts("content") {
                let type = part.cdzString("type")
                let atomic = part.cdzString("atomic_type")
                if atomic == "image" || type == "content/image" {
                    if image.isEmpty { image = absoluteURL(part.cdzString("relative_url").isEmpty ? part.cdzString("preview_url") : part.cdzString("relative_url")) }
                    if description.isEmpty { description = part.cdzString("description") }
                } else if atomic == "video" || type == "content/video" {
                    if video.isEmpty { video = absoluteURL(part.cdzString("file_url").isEmpty ? part.cdzString("url") : part.cdzString("file_url")) }
                    if description.isEmpty { description = part.cdzString("description") }
                } else if type.hasPrefix("content/math") || atomic == "math" {
                    let value = mathText(part.cdzString("content").isEmpty ? part.cdzString("text") : part.cdzString("content"))
                    if !value.isEmpty { textParts.append(value) }
                } else {
                    let value = part.cdzString("text")
                    if !value.isEmpty { textParts.append(value) }
                }
            }
            let styled = option.cdzString("text").isEmpty ? textParts.joined(separator: " ") : option.cdzString("text")
            out.append(CdzOption(
                id: id,
                text: styled,
                imageURL: image,
                description: description,
                videoURL: video,
                isSource: option.cdzString("type") == "option_type/match/source",
                isGroup: option.cdzString("type") == "option_type/group",
                groupID: option.cdzString("group_id")
            ))
        }
        return out
    }

    // MARK: table

    static func table(_ answer: CdzJSON) -> CdzTable? {
        guard let raw = findTable(answer) else { return nil }
        let rawCells = raw.cdzDict("cells") ?? [:]
        var rows = raw.cdzInt("rows")
        var columns = raw.cdzInt("columns")
        for (rowKey, rowValue) in rawCells {
            guard let row = Int(rowKey), let rowDict = CdzValue.dict(rowValue) else { continue }
            rows = max(rows, row + 1)
            for columnKey in rowDict.keys { if let column = Int(columnKey) { columns = max(columns, column + 1) } }
        }
        guard rows > 0, columns > 0 else { return nil }
        var cells: [CdzCellKey: String] = [:]
        for row in 0..<rows {
            guard let rowDict = CdzValue.dict(rawCells[String(row)]) else { continue }
            for column in 0..<columns {
                cells[CdzCellKey(row, column)] = cellText(rowDict[String(column)])
            }
        }
        let columnHeaders = raw.cdzBool("columnHeaders")
        let rowHeaders = raw.cdzBool("rowHeaders")
        let headerRows = columnHeaders ? 1 : 0
        let headerColumns = rowHeaders ? 1 : 0
        let cellTypes = answer.cdzDict("cell_types")
        var input: Set<CdzCellKey> = []
        for row in headerRows..<rows {
            for column in headerColumns..<columns {
                let rowTypes = cellTypes?[String(row)] as? CdzJSON
                let rawType = rowTypes?[String(column)]
                let type = (rawType.map { CdzValue.string($0) } ?? "").uppercased()
                if cellTypes == nil || type.isEmpty || type.contains("INPUT") || type.contains("MANUAL") {
                    input.insert(CdzCellKey(row, column))
                }
            }
        }
        return CdzTable(rows: rows, columns: columns, columnHeaders: columnHeaders, rowHeaders: rowHeaders, cells: cells, inputCells: input)
    }

    static func findTable(_ answer: CdzJSON) -> CdzJSON? {
        if let table = answer.cdzDict("table") { return table }
        for option in answer.cdzDicts("options") {
            for part in option.cdzDicts("content") {
                if let table = part.cdzDict("table") { return table }
            }
        }
        return nil
    }

    static func cellText(_ any: Any?) -> String {
        if let array = CdzValue.array(any) {
            return array.map { CdzValue.string($0) }.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let dict = CdzValue.dict(any) {
            let text = dict.cdzString("text")
            if !text.isEmpty { return text }
            return dict.cdzString("content")
        }
        return CdzValue.string(any).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func tableValues(_ json: CdzJSON?) -> [CdzCellKey: String] {
        guard let cells = json?.cdzDict("cells") else { return [:] }
        var out: [CdzCellKey: String] = [:]
        for (rowKey, value) in cells {
            guard let row = Int(rowKey), let rowDict = CdzValue.dict(value) else { continue }
            for (columnKey, cell) in rowDict {
                guard let column = Int(columnKey) else { continue }
                let text = cellText(cell)
                if !text.isEmpty { out[CdzCellKey(row, column)] = text }
            }
        }
        return out
    }

    // MARK: grid

    static func grid(_ answer: CdzJSON) -> CdzGrid? {
        guard let rawCells = answer.cdzArray("cells") else { return nil }
        var cells: [CdzCellKey: CdzGridCell] = [:]
        var rows: Set<Int> = []
        var columns: Set<Int> = []
        for raw in rawCells {
            guard let cell = CdzValue.dict(raw) else { continue }
            let row = cell.cdzInt("row")
            let column = cell.cdzInt("column")
            guard row >= 0, column >= 0 else { continue }
            rows.insert(row); columns.insert(column)
            let type = cell.cdzString("type")
            let input = type.hasPrefix("cell/input")
            let text = cell.cdzString("text")
            cells[CdzCellKey(row, column)] = CdzGridCell(
                row: row,
                column: column,
                header: cell.cdzBool("is_header"),
                input: input,
                inputType: cell.cdzString("input_type"),
                text: text,
                imageURL: "",
                imageDescription: "",
                options: options(cell)
            )
        }
        guard !cells.isEmpty else { return nil }
        return CdzGrid(rows: rows.sorted(), columns: columns.sorted(), cells: cells)
    }

    static func gridValues(_ json: CdzJSON?) -> [CdzCellKey: CdzGridValue] {
        guard let cells = json?.cdzArray("cells") else { return [:] }
        var out: [CdzCellKey: CdzGridValue] = [:]
        for raw in cells {
            guard let cell = CdzValue.dict(raw) else { continue }
            let row = cell.cdzInt("row"); let column = cell.cdzInt("column")
            guard row >= 0, column >= 0 else { continue }
            let ids = cell.cdzStrings("option_ids").isEmpty
                ? cell.cdzStrings("ids")
                : cell.cdzStrings("option_ids")
            let manual = cell.cdzString("string").isEmpty
                ? cell.cdzString("number")
                : cell.cdzString("string")
            if !ids.isEmpty || !manual.isEmpty {
                out[CdzCellKey(row, column)] = CdzGridValue(optionIDs: ids, manual: manual)
            }
        }
        return out
    }

    // MARK: inline

    static func inlineChoices(_ answer: CdzJSON) -> [CdzInlineChoice] {
        guard let positions = answer.cdzArray("text_position") else { return [] }
        let type = answerType(answer)
        let shared = (type == "answer/gap/match/text" || type == "answer/text/line_highlighting/match") ? options(answer) : []
        var out: [CdzInlineChoice] = []
        for raw in positions {
            guard let position = CdzValue.dict(raw) else { continue }
            let positionID = position.cdzString("position_id")
            let textID = position.cdzString("text_id")
            let charPosition = position.cdzInt("position")
            let choices = options(position).isEmpty ? shared : options(position)
            guard !positionID.isEmpty, !textID.isEmpty, charPosition >= 0, !choices.isEmpty else { continue }
            out.append(CdzInlineChoice(positionID: positionID, textID: textID, position: charPosition, options: choices))
        }
        return out
    }

    static func gapInputs(_ answer: CdzJSON) -> [CdzGapInput] {
        guard let positions = answer.cdzArray("text_position") else { return [] }
        var out: [CdzGapInput] = []
        for raw in positions {
            guard let position = CdzValue.dict(raw) else { continue }
            let positionID = position.cdzString("position_id")
            let textID = position.cdzString("text_id")
            let charPosition = position.cdzInt("position")
            guard !positionID.isEmpty, !textID.isEmpty, charPosition >= 0 else { continue }
            out.append(CdzGapInput(positionID: positionID, textID: textID, position: charPosition, multiline: charPosition < 0))
        }
        return out
    }

    static func inlineSelections(_ answer: CdzJSON?) -> [String: String] {
        var out: [String: String] = [:]
        for item in answer?.cdzDicts("text_position_answer") ?? [] {
            let position = item.cdzString("position_id")
            let id = item.cdzString("id")
            if !position.isEmpty, !id.isEmpty { out[position] = id }
        }
        return out
    }

    static func gapAnswers(_ answer: CdzJSON?) -> [String: [String]] {
        var out: [String: [String]] = [:]
        for item in answer?.cdzDicts("text_input_answer") ?? [] {
            let position = item.cdzString("position_id")
            let strings = item.cdzStrings("input_strings")
            if !position.isEmpty, !strings.isEmpty { out[position] = strings }
        }
        return out
    }

    // MARK: order multiple / match

    static func orderGroups(_ answer: CdzJSON) -> [CdzOrderGroup] {
        answer.cdzDicts("group_options").compactMap { group in
            let id = group.cdzString("order_group_id")
            let opts = options(group)
            guard !id.isEmpty, !opts.isEmpty else { return nil }
            return CdzOrderGroup(groupID: id, options: opts)
        }
    }

    static func orderMultipleSelections(_ answer: CdzJSON?, groups: [CdzOrderGroup]) -> [String: [String]] {
        var saved: [String: [String]] = [:]
        for group in answer?.cdzDicts("grouped_options") ?? [] {
            let id = group.cdzString("order_group_id")
            let ids = group.cdzStrings("ids_order")
            if !id.isEmpty, !ids.isEmpty { saved[id] = ids }
        }
        var out: [String: [String]] = [:]
        for group in groups {
            let valid = group.options.map(\.id)
            let kept = (saved[group.groupID] ?? []).filter { valid.contains($0) }
            out[group.groupID] = kept + valid.filter { !kept.contains($0) }
        }
        return out
    }

    static func matchSelections(_ answer: CdzJSON?) -> [String: String] {
        var out: [String: String] = [:]
        guard let match = answer?.cdzDict("match") else { return out }
        for (source, value) in match {
            let target = CdzValue.array(value)?.first.map(CdzValue.string) ?? CdzValue.string(value)
            if !source.isEmpty, !target.isEmpty { out[source] = target }
        }
        return out
    }

    // MARK: math

    static func mathText(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return "" }
        for _ in 0..<3 {
            text = text.replacingOccurrences(
                of: #"\\[dt]?frac\s*\{([^{}]*)\}\s*\{([^{}]*)\}"#,
                with: "$1/$2",
                options: .regularExpression
            )
        }
        text = text.replacingOccurrences(of: #"\\sqrt\s*\{([^{}]*)\}"#, with: "√($1)", options: .regularExpression)
        for name in ["text", "textrm", "textbf", "textit", "mathrm", "mathbf", "mathit", "mathsf", "mathcal", "operatorname", "ce", "pu", "overline", "underline", "vec", "hat", "bar", "widetilde"] {
            text = text.replacingOccurrences(of: "\\\\\(name)\\s*\\{([^{}]*)\\}", with: "$1", options: .regularExpression)
        }
        let symbols: [String: String] = [
            "\\alpha": "α", "\\beta": "β", "\\gamma": "γ", "\\delta": "δ", "\\pi": "π",
            "\\cdot": "·", "\\times": "×", "\\div": "÷", "\\le": "≤", "\\ge": "≥",
            "\\ne": "≠", "\\pm": "±", "\\infty": "∞", "\\rightarrow": "→", "\\to": "→",
            "\\degree": "°", "\\%": "%", "\\angle": "∠", "\\triangle": "△"
        ]
        for (command, symbol) in symbols { text = text.replacingOccurrences(of: command, with: symbol) }
        text = text.replacingOccurrences(of: "\\left", with: "").replacingOccurrences(of: "\\right", with: "")
        text = text.replacingOccurrences(of: "\\,", with: " ").replacingOccurrences(of: "\\;", with: " ")
        text = scripts(text)
        text = text.replacingOccurrences(of: "{", with: "").replacingOccurrences(of: "}", with: "")
        return text
    }

    private static func scripts(_ input: String) -> String {
        let superscripts: [Character: Character] = [
            "0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴", "5": "⁵", "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹",
            "+": "⁺", "-": "⁻", "=": "⁼", "(": "⁽", ")": "⁾", "n": "ⁿ", "i": "ⁱ"
        ]
        let subscripts: [Character: Character] = [
            "0": "₀", "1": "₁", "2": "₂", "3": "₃", "4": "₄", "5": "₅", "6": "₆", "7": "₇", "8": "₈", "9": "₉",
            "+": "₊", "-": "₋", "=": "₌", "(": "₍", ")": "₎", "a": "ₐ", "e": "ₑ", "o": "ₒ", "x": "ₓ"
        ]
        var out = ""
        var index = input.startIndex
        while index < input.endIndex {
            let char = input[index]
            guard char == "_" || char == "^" else {
                out.append(char)
                index = input.index(after: index)
                continue
            }
            let next = input.index(after: index)
            guard next < input.endIndex else { index = next; continue }
            var body = ""
            var end = input.index(after: next)
            if input[next] == "{" {
                var depth = 1
                var cursor = input.index(after: next)
                while cursor < input.endIndex, depth > 0 {
                    let current = input[cursor]
                    if current == "{" { depth += 1 }
                    if current == "}" {
                        depth -= 1
                        if depth == 0 { end = input.index(after: cursor); break }
                    }
                    if depth > 0 { body.append(current) }
                    cursor = input.index(after: cursor)
                }
            } else {
                body = String(input[next])
            }
            let map = char == "^" ? superscripts : subscripts
            out.append(contentsOf: body.map { map[$0] ?? $0 })
            index = end
        }
        return out
    }
}

// MARK: - Answer builders

enum CdzAnswerBuilder {
    static func hasAnswer(_ answer: CdzJSON?) -> Bool {
        guard let answer, !answer.isEmpty else { return false }
        // Сравнения ниже не зависят от типа ответа: страница сама решает,
        // что считать заполненным, а мы не теряем ответы «пограничных» типов.
        if answer.cdzString("@answer_type").isEmpty { return true }
        if !answer.cdzStrings("ids").isEmpty { return true }
        if !answer.cdzString("id").isEmpty { return true }
        if !answer.cdzString("string").isEmpty { return true }
        if !answer.cdzStrings("string").isEmpty { return true }
        if !(answer.cdzArray("number") ?? []).isEmpty { return true }
        if !answer.cdzString("number").isEmpty { return true }
        if !answer.cdzStrings("ids_order").isEmpty { return true }
        if !(answer.cdzArray("grouped_options") ?? []).isEmpty { return true }
        if !answer.cdzStrings("option_ids").isEmpty { return true }
        if !(answer.cdzArray("groups") ?? []).isEmpty { return true }
        if !(answer.cdzArray("cells") ?? []).isEmpty { return true }
        if let cells = answer.cdzDict("cells"), cells.values.contains(where: { value in
            guard let row = CdzValue.dict(value) else { return false }
            return row.values.contains { cell in
                if let values = CdzValue.array(cell) {
                    return values.contains { !CdzValue.string($0).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                }
                return !CdzValue.string(cell).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
        }) { return true }
        if !(answer.cdzArray("text_position_answer") ?? []).isEmpty { return true }
        if !(answer.cdzArray("text_input_answer") ?? []).isEmpty { return true }
        if let match = answer.cdzDict("match"), !match.isEmpty { return true }
        return false
    }

    static func single(type: String, id: String) -> CdzJSON {
        ["@answer_type": type, "id": id]
    }

    static func multiple(type: String, ids: [String]) -> CdzJSON {
        ids.isEmpty ? [:] : ["@answer_type": type, "ids": ids]
    }

    static func text(type: String, value: String) -> CdzJSON {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [:] }
        if type == "answer/free" {
            return ["@answer_type": type, "string": trimmed, "files": []]
        }
        if type == "answer/number" {
            if let number = Double(trimmed.replacingOccurrences(of: ",", with: ".")) {
                let value: Any = number.rounded() == number ? Int64(number) : number
                return ["@answer_type": type, "number": [value]]
            }
            return ["@answer_type": type, "number": [trimmed]]
        }
        if type == "answer/number/interval" {
            return ["@answer_type": type, "number": trimmed]
        }
        return ["@answer_type": type, "string": [trimmed], "caseSensitive": false]
    }

    static func order(type: String, ids: [String]) -> CdzJSON {
        ids.isEmpty ? [:] : ["@answer_type": type, "ids_order": ids]
    }

    static func orderMultiple(_ grouped: [String: [String]]) -> CdzJSON {
        let groups = grouped.compactMap { key, ids -> CdzJSON? in
            ids.isEmpty ? nil : ["order_group_id": key, "ids_order": ids]
        }
        return groups.isEmpty ? [:] : ["@answer_type": "answer/order/multiple", "grouped_options": groups]
    }

    static func match(type: String, pairs: [String: String]) -> CdzJSON {
        var match: CdzJSON = [:]
        for (source, target) in pairs { match[source] = [target] }
        return match.isEmpty ? [:] : ["@answer_type": type, "match": match]
    }

    static func groups(type: String, selections: [String: [String]]) -> CdzJSON {
        let out = selections.compactMap { key, ids -> CdzJSON? in
            ids.isEmpty ? nil : ["group_id": key, "options_ids": ids]
        }
        return out.isEmpty ? [:] : ["@answer_type": type, "groups": out]
    }

    static func table(type: String, values: [CdzCellKey: String]) -> CdzJSON {
        var cells: CdzJSON = [:]
        for key in values.keys.sorted(by: { ($0.row, $0.column) < ($1.row, $1.column) }) {
            let text = (values[key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            var row = cells[String(key.row)] as? CdzJSON ?? [:]
            row[String(key.column)] = [text]
            cells[String(key.row)] = row
        }
        return cells.isEmpty ? [:] : ["@answer_type": type, "cells": cells]
    }

    static func grid(type: String, values: [CdzCellKey: CdzGridValue]) -> CdzJSON {
        let cells: [CdzJSON] = values.keys.sorted(by: { ($0.row, $0.column) < ($1.row, $1.column) }).compactMap { key in
            guard let value = values[key], !value.isEmpty else { return nil }
            var cell: CdzJSON = ["row": key.row, "column": key.column]
            if !value.optionIDs.isEmpty { cell["option_ids"] = value.optionIDs }
            if !value.manual.isEmpty { cell["string"] = value.manual }
            return cell
        }
        return cells.isEmpty ? [:] : ["@answer_type": type, "cells": cells]
    }

    static func inline(type: String, selections: [CdzInlineSelection]) -> CdzJSON {
        let positions = selections.map { ["text_id": $0.textID, "position_id": $0.positionID, "id": $0.optionID] }
        return positions.isEmpty ? [:] : ["@answer_type": type, "text_position_answer": positions]
    }

    static func gap(type: String, values: [String: [String]]) -> CdzJSON {
        let positions = values.compactMap { key, strings -> CdzJSON? in
            let clean = strings.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            return clean.isEmpty ? nil : ["position_id": key, "input_strings": clean]
        }
        return positions.isEmpty ? [:] : ["@answer_type": type, "text_input_answer": positions]
    }
}
