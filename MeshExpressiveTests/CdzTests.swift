import XCTest
@testable import MeshExpressive

final class CdzTests: XCTestCase {
    private func json(_ raw: String) throws -> CdzJSON {
        let object = try JSONSerialization.jsonObject(with: Data(raw.utf8))
        return try XCTUnwrap(object as? CdzJSON)
    }

    func testChallengeAndPageURLFromLaunchLink() throws {
        let activity = "https://uchebnik.mos.ru/exam/challenge/987654?registration=reg-1&context=ctx"
        let encoded = activity.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? activity
        let launch = "https://uchebnik.mos.ru/exam?activity_url=\(encoded)"
        XCTAssertEqual(CdzParser.challenge(from: activity), "987654")
        XCTAssertEqual(CdzParser.challenge(from: launch), "987654")
        XCTAssertNil(CdzParser.challenge(from: "https://uchebnik.mos.ru/exam?activity_url=invalid"))
        XCTAssertEqual(CdzParser.queryValue(launch, "activity_url"), activity)
        XCTAssertEqual(CdzParser.pageURL(from: launch), activity)
        XCTAssertNil(CdzParser.challenge(from: "https://uchebnik.mos.ru/exam/"))
        // activity_url без своих параметров остаётся как есть.
        XCTAssertEqual(CdzParser.pageURL(from: "https://uchebnik.mos.ru/exam?activity_url=\(encoded)"), activity)
    }

    func testJWTParsesUserAndStudentProfile() throws {
        let payload: CdzJSON = [
            "usr": "123456",
            "sub": "654321",
            "prf": [["id": "777", "type": "student"], ["id": "888", "type": "parent"]]
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)
        var base64 = data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        base64 = base64.trimmingCharacters(in: CharacterSet(charactersIn: "="))
        let token = "header.\(base64).signature"
        let claims = try XCTUnwrap(CdzJWTClaims.parse(token))
        XCTAssertEqual(claims.userID, "123456")
        XCTAssertEqual(claims.subject, "654321")
        XCTAssertEqual(claims.preferredProfile?["id"] as? String, "777")
        XCTAssertNil(CdzJWTClaims.parse("not-a-jwt"))
    }

    func testAttemptParsesAllBasicAnswerTypes() throws {
        let attempt = try json(#"""
        {
          "challenge_attempt_id": 55,
          "challenge_test_groups": [
            {"test_group_num": 1, "challenge_tasks": [
              {"id": 101, "task_order": 0,
               "question_elements": [{"type": "content/text", "text": "Выберите верное"}],
               "answer": {"answer.type": "answer/single", "options": [
                 {"id": "a", "text": "Первый"},
                 {"id": "b", "content": [{"type": "content/text", "text": "Второй"}]}
               ]}},
              {"id": 102, "task_order": 1,
               "question_elements": [{"type": "content/math", "content": "x^{2}"}],
               "answer": {"answer.type": "answer/multiple", "options": [{"id": "c", "text": "C"}]}}
            ]},
            {"test_group_num": 2, "challenge_tasks": [
              {"id": 103, "task_order": 0,
               "question_elements": [{"type": "content/text", "text": "Заполните таблицу"}],
               "answer": {"answer.type": "answer/table",
                 "table": {"rows": 2, "columns": 2, "columnHeaders": true, "rowHeaders": false,
                   "cells": {"0": {"0": "A", "1": "B"}, "1": {"0": "1", "1": ""}}}},
               "user_answer": {"cells": {"1": {"0": ["2"], "1": ["3"]}}}},
              {"id": 104, "task_order": 1,
               "question_elements": [{"type": "content/text", "text": "Вставьте слово"}],
               "answer": {"answer.type": "answer/inline/choice/single",
                 "text_position": [{"position_id": "p1", "text_id": "t1", "position": 5,
                   "options": [{"id": "o1", "text": "раз"}, {"id": "o2", "text": "два"}]}]}}
            ]}
          ]
        }
        """#)

        let tasks = CdzParser.tasks(from: attempt)
        XCTAssertEqual(tasks.count, 4)
        XCTAssertEqual(tasks.map(\.id), [101, 102, 103, 104])
        XCTAssertEqual(tasks[0].type, "answer/single")
        XCTAssertEqual(tasks[0].options.count, 2)
        XCTAssertEqual(tasks[0].options[1].label, "Второй")
        XCTAssertEqual(tasks[1].type, "answer/multiple")
        XCTAssertEqual(tasks[2].table?.rows, 2)
        XCTAssertEqual(tasks[2].table?.value(0, 0), "A")
        XCTAssertTrue(tasks[2].table?.isInput(1, 1) == true)
        XCTAssertEqual(tasks[3].inlineChoices.first?.positionID, "p1")
        XCTAssertEqual(tasks[3].inlineChoices.first?.options.count, 2)
        XCTAssertEqual(CdzParser.tableValues(tasks[2].serverAnswer).count, 2)
    }

    func testAnswerBuildersMatchServerShapes() throws {
        let single = CdzAnswerBuilder.single(type: "answer/single", id: "a")
        XCTAssertEqual(single["@answer_type"] as? String, "answer/single")
        XCTAssertEqual(single["id"] as? String, "a")

        let multiple = CdzAnswerBuilder.multiple(type: "answer/multiple", ids: ["a", "b"])
        XCTAssertEqual(multiple["ids"] as? [String], ["a", "b"])

        let string = CdzAnswerBuilder.text(type: "answer/string", value: "  ответ  ")
        XCTAssertEqual(string["string"] as? [String], ["ответ"])
        XCTAssertEqual(string["caseSensitive"] as? Bool, false)

        let number = CdzAnswerBuilder.text(type: "answer/number", value: "42")
        XCTAssertEqual((number["number"] as? [Int64])?.first, 42)

        let order = CdzAnswerBuilder.order(type: "answer/order", ids: ["b", "a"])
        XCTAssertEqual(order["ids_order"] as? [String], ["b", "a"])

        let match = CdzAnswerBuilder.match(type: "answer/match", pairs: ["1": "2"])
        XCTAssertEqual((match["match"] as? CdzJSON)?["1"] as? [String], ["2"])

        let table = CdzAnswerBuilder.table(type: "answer/table", values: [CdzCellKey(0, 1): "x"])
        let cells = try XCTUnwrap(table["cells"] as? CdzJSON)
        XCTAssertEqual((cells["0"] as? CdzJSON)?["1"] as? [String], ["x"])

        let grid = CdzAnswerBuilder.grid(type: "answer/grid", values: [
            CdzCellKey(1, 2): CdzGridValue(optionIDs: ["o"], manual: "")
        ])
        XCTAssertEqual((grid["cells"] as? [CdzJSON])?.first?["option_ids"] as? [String], ["o"])

        let inline = CdzAnswerBuilder.inline(type: "answer/inline/choice/single",
                                             selections: [CdzInlineSelection(textID: "t", positionID: "p", optionID: "o")])
        XCTAssertEqual((inline["text_position_answer"] as? [CdzJSON])?.first?["position_id"] as? String, "p")

        let gap = CdzAnswerBuilder.gap(type: "answer/gap/text/input", values: ["p": ["  слово "]])
        XCTAssertEqual((gap["text_input_answer"] as? [CdzJSON])?.first?["input_strings"] as? [String], ["слово"])
    }

    func testHasAnswerRejectsEmptyPayloads() throws {
        XCTAssertFalse(CdzAnswerBuilder.hasAnswer([:]))
        XCTAssertFalse(CdzAnswerBuilder.hasAnswer(["@answer_type": "answer/string"]))
        XCTAssertFalse(CdzAnswerBuilder.hasAnswer(["@answer_type": "answer/string", "string": ""]))
        XCTAssertTrue(CdzAnswerBuilder.hasAnswer(["@answer_type": "answer/string", "string": "слово"]))
        XCTAssertTrue(CdzAnswerBuilder.hasAnswer(["@answer_type": "answer/single", "id": "a"]))
        XCTAssertTrue(CdzAnswerBuilder.hasAnswer(["@answer_type": "answer/table", "cells": ["0": ["1": ["x"]]]]))
        XCTAssertFalse(CdzAnswerBuilder.hasAnswer(["@answer_type": "answer/table", "cells": ["0": ["1": [""]]]]))
        XCTAssertTrue(CdzAnswerBuilder.hasAnswer(["@answer_type": "answer/string", "string": ["ответ"]]))
    }

    func testOrderMultipleKeepsServerOrderAndAppendsNewIDs() throws {
        let groups = [
            CdzOrderGroup(groupID: "g1", options: [
                CdzOption(id: "a", text: "A", imageURL: "", description: "", videoURL: "", isSource: false, isGroup: false, groupID: ""),
                CdzOption(id: "b", text: "B", imageURL: "", description: "", videoURL: "", isSource: false, isGroup: false, groupID: "")
            ])
        ]
        let saved: CdzJSON = ["grouped_options": [["order_group_id": "g1", "ids_order": ["b"]]]]
        let selections = CdzParser.orderMultipleSelections(saved, groups: groups)
        XCTAssertEqual(selections["g1"], ["b", "a"])
    }

    func testMathTextIsReadable() {
        XCTAssertEqual(CdzParser.mathText("\\frac{1}{2}"), "1/2")
        XCTAssertEqual(CdzParser.mathText("x^{2}"), "x²")
        XCTAssertTrue(CdzParser.mathText("\\alpha + \\beta").contains("α"))
    }
}
