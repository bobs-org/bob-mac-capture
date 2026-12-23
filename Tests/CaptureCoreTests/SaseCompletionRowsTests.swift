import Foundation
import XCTest

@testable import CaptureCore

final class SaseCompletionRowsTests: XCTestCase {
    private func value(_ label: String, _ start: Int, _ end: Int, sort: String? = nil) throws
        -> SaseLspCompletionItem
    {
        var object: [String: Any] = ["label": label, "textEdit": saseEdit(0, start, end, label)]
        object["sortText"] = sort
        return try saseItem(object)
    }

    private func labels(_ rows: [SaseCompletionRow]) -> [String] { rows.map(\.item.label) }

    func testValueRowsMapToTheirOwnUTF16RangeOnATailAndAFence() throws {
        for fence in [false, true] {
            let input = try SaseMarkedInput("🙂 %m:opal|", fence: fence)
            let item = try value("opal", 6, 10)
            let row = try XCTUnwrap(input.rows(from: input.reply([item])).first)
            XCTAssertEqual(row.typed, "opal")
            XCTAssertEqual(row.live, "opal")
            XCTAssertTrue(row.selection.isFinished)
            let edit = try XCTUnwrap(input.edit(item))
            XCTAssertEqual(edit.replacementRange.length, 4)
            XCTAssertEqual(
                (input.draft as NSString).substring(with: edit.replacementRange), "opal")
            XCTAssertEqual(edit.resultingDraft, input.draft)
        }
    }

    func testFreshRowsAreNotFilteredByTheWholeToken() throws {
        for (marked, start, names) in [
            ("%m:o|", 3, ["opal", "claude/opal", "@odd"]), ("%effort:|", 8, ["high", "low"]),
            ("#paint(b|", 7, ["blue", "bright"]),
        ] {
            let input = try SaseMarkedInput(marked)
            let items = try names.enumerated().map {
                try value($1, start, input.position.character, sort: "\($0)")
            }
            XCTAssertEqual(labels(input.rows(from: input.reply(items))), names, marked)
        }
    }

    func testOrderUsesSortTextThenLabelAndKeepsReplyOrderForTies() throws {
        let input = try SaseMarkedInput("%m:|")
        let items = try [
            value("zinc", 3, 3, sort: "2"), value("topaz", 3, 3, sort: "1"),
            value("agate", 3, 3, sort: "1"), value("1st", 3, 3),
        ]
        XCTAssertEqual(
            labels(input.rows(from: input.reply(items))), ["topaz", "agate", "1st", "zinc"])
    }

    func testHeldRowsNarrowFromTheirEditStartInsideOneToken() throws {
        let reply = try SaseMarkedInput("%m:|").reply(
            ["opal", "onyx", "@xlarge", "ruby"].map { try value($0, 3, 3) })
        XCTAssertEqual(reply.items.count, 4)
        func held(_ marked: String) throws -> [String] {
            labels(try SaseMarkedInput(marked).rows(from: reply))
        }
        XCTAssertEqual(try held("%m:O|"), ["onyx", "opal"])
        XCTAssertEqual(try held("%m:op|"), ["opal"])
        XCTAssertEqual(try held("%m:@x|"), ["@xlarge"])
        XCTAssertEqual(try held("%m:x|"), ["@xlarge"])
        XCTAssertEqual(try held("%m:zz|"), [])
        XCTAssertEqual(try held("%m|"), [], "the edit start is gone")
        XCTAssertEqual(try held("%m: |"), [], "whitespace ends the token")
        XCTAssertEqual(try held("%n:o|"), [], "another directive")
        XCTAssertEqual(try held("a %m:o|"), [], "the token moved")
        XCTAssertEqual(try held("%m:o| later"), [], "text after the caret changed")
        XCTAssertEqual(try held("%m:|"), ["@xlarge", "onyx", "opal", "ruby"])

        let fence = try SaseMarkedInput("#paint\n#p|", fence: true)
        let macro = try saseItem(["label": "#paint", "textEdit": saseEdit(1, 0, 2, "#paint")])
        let second = fence.reply([macro])
        XCTAssertEqual(
            labels(try SaseMarkedInput("#paint\n#pa|", fence: true).rows(from: second)), ["#paint"])
        XCTAssertEqual(
            labels(try SaseMarkedInput("#print\n#pa|", fence: true).rows(from: second)), [])
        XCTAssertEqual(
            labels(try SaseMarkedInput("#paint\n#pa|\n", fence: true).rows(from: second)), [])
    }

    func testAHeldRowProjectsItsRangeForTheReturnDecision() throws {
        let item = try saseItem([
            "label": "#paint", "insertTextFormat": 2, "textEdit": saseEdit(0, 0, 5, "#paint $0"),
        ])
        let reply = try SaseMarkedInput("#pain|").reply([item])
        let typed = try XCTUnwrap(try SaseMarkedInput("#paint|").rows(from: reply).first)
        XCTAssertEqual(typed.live, "#paint")
        for (key, expected) in [
            (SaseCompletionRules.Key.returnKey, SaseCompletionRules.KeyAction.host), (.tab, .wait),
        ] {
            XCTAssertEqual(
                SaseCompletionRules.action(for: key, selection: typed.selection, pending: true),
                expected)
        }
    }

    func testASuffixAfterTheCaretIsReplacedAndKeepsARowUnfinished() throws {
        let input = try SaseMarkedInput("🙂 %m:op|x now")
        let item = try value("opal", 6, 9)
        let row = try XCTUnwrap(input.rows(from: input.reply([item])).first)
        XCTAssertEqual(row.typed, "op")
        XCTAssertEqual(row.live, "opx")
        XCTAssertFalse(row.selection.isFinished)
        XCTAssertTrue(try XCTUnwrap(input.edit(item)).resultingDraft.hasSuffix("%m:opal now"))
        // The suffix stays part of the projected range after another key.
        let later = try SaseMarkedInput("🙂 %m:opa|x now")
        XCTAssertEqual(later.rows(from: input.reply([item])).map(\.live), ["opax"])
    }

    func testRowsThatCannotBeAppliedAreNeverOffered() throws {
        let input = try SaseMarkedInput("#p| x")
        func offered(_ edit: [String: Any], _ more: [String: Any] = [:]) throws -> Int {
            let object: [String: Any] = ["label": "#paint", "textEdit": edit]
            return input.reply([try saseItem(object.merging(more) { $1 })]).items.count
        }
        XCTAssertEqual(try offered(saseEdit(0, 0, 2, "#paint")), 1)
        XCTAssertEqual(try offered(saseEdit(0, 0, 9, "#paint")), 0, "past the line")
        XCTAssertEqual(try offered(saseEdit(1, 0, 0, "#paint")), 0, "another line")
        XCTAssertEqual(try offered(saseEdit(0, 3, 4, "#paint")), 0, "not at the caret")
        XCTAssertEqual(try offered(saseEdit(0, 0, 2, "a\r\nb")), 0, "multiline tail")
        XCTAssertEqual(
            try offered(saseEdit(0, 0, 2, "#paint"), ["insertTextFormat": 3]), 0, "unknown format")
    }

    func testSelectionPrefersTheUsersChoiceThenAnExactMatch() throws {
        let input = try SaseMarkedInput("%m:opal|")
        var items = try (0..<20).map {
            try value("opal-\($0)", 3, 7, sort: String(format: "%02d", $0))
        }
        items.append(try value("Opal", 3, 7, sort: "99"))
        let rows = input.rows(from: input.reply(items))
        XCTAssertEqual(SaseCompletion.selectedIndex(in: rows), 20, "exact, beyond the first page")
        let third = rows[3].identity
        XCTAssertEqual(SaseCompletion.selectedIndex(in: rows, previous: third), 20)
        XCTAssertEqual(
            SaseCompletion.selectedIndex(in: rows, previous: third, wasExplicit: true), 3)

        let partial = try SaseMarkedInput("%m:o|")
        let preselected = try saseItem([
            "label": "onyx", "sortText": "2", "preselect": true,
            "textEdit": saseEdit(0, 3, 4, "onyx"),
        ])
        let few = partial.rows(
            from: partial.reply([try value("opal", 3, 4, sort: "1"), preselected]))
        XCTAssertEqual(SaseCompletion.selectedIndex(in: few), 1)
        XCTAssertEqual(SaseCompletion.selectedIndex(in: few, previous: few[0].identity), 0)
        XCTAssertEqual(
            SaseCompletion.selectedIndex(in: few, previous: third, wasExplicit: true), 1)
        XCTAssertNil(SaseCompletion.selectedIndex(in: []))
    }

    func testRowContentShowsTheServersKindAndTheTypedLetters() throws {
        func content(_ marked: String, _ object: [String: Any], start: Int) throws
            -> CompletionRowContent
        {
            let input = try SaseMarkedInput(marked)
            let label = try XCTUnwrap(object["label"] as? String)
            let edit = saseEdit(0, start, input.position.character, label)
            let item = try saseItem(object.merging(["textEdit": edit]) { $1 })
            return try XCTUnwrap(input.rows(from: input.reply([item])).first).content
        }
        let model = try content(
            "%m:OP|",
            [
                "label": "opal", "kind": 12, "detail": "Demo",
                "labelDetails": ["description": "model"],
            ], start: 3)
        XCTAssertEqual(model.contextLabel, "model")
        XCTAssertEqual(model.primaryMatchRange, 0..<2)
        XCTAssertEqual(model.secondaryText, "Demo")
        XCTAssertEqual(model.accessibilityLabel, "opal, model, Demo")
        let macro = try content("#p|", ["label": "#paint", "kind": 15, "detail": ""], start: 0)
        XCTAssertEqual(macro.contextLabel, "snippet")
        XCTAssertEqual(macro.symbolName, "curlybraces")
        XCTAssertEqual(macro.primaryMatchRange, 0..<2)
        XCTAssertNil(macro.secondaryText)
        let role = try content("%m:xl|", ["label": "@xlarge", "kind": 99], start: 3)
        XCTAssertEqual(role.contextLabel, "")
        XCTAssertEqual(role.primaryMatchRange, 1..<3)
        let path = try content("notes|", ["label": "~/demo/notes.md"], start: 0)
        XCTAssertNil(path.primaryMatchRange, "a fuzzy server match has no prefix to mark")
    }

    func testOnlySelectableRowsMakeAMenu() throws {
        let input = try SaseMarkedInput("#p|")
        let rows = input.rows(
            from: input.reply([
                try saseItem([
                    "label": "#paint", "documentation": "Pick a palette.",
                    "textEdit": saseEdit(0, 0, 2, "#paint"),
                ])
            ]))
        let menu = try XCTUnwrap(SaseCompletion.presentation(rows: rows, selectedIndex: 0))
        XCTAssertTrue(menu.isOpen)
        XCTAssertEqual(menu.documentation, "Pick a palette.")
        XCTAssertNil(SaseCompletion.presentation(rows: [], selectedIndex: 0))
        XCTAssertNil(SaseCompletion.presentation(rows: rows, selectedIndex: 1))
    }

    func testTokenPlaceStaysPutInsideOneToken() throws {
        func place(_ marked: String) throws -> SaseCompletionTokenPlace? {
            let input = try SaseMarkedInput(marked)
            return SaseCompletionTokenPlace(in: input.payload, at: input.position)
        }
        let start = try place("🙂 #p|")
        XCTAssertEqual(start?.start, 3)
        XCTAssertEqual(try place("🙂 #|paint"), start)
        XCTAssertEqual(try place("🙂 #paint|"), start)
        XCTAssertNotEqual(try place("🙂| #p"), start)
        XCTAssertNil(try place("🙂 #p |"))
    }

    /// The first agent-name list holds about this many rows.
    func testALongHeldListNarrowsWithinAFrame() throws {
        let items = try (0..<1_700).map {
            try value(String(format: "agent-%04d", $0), 3, 3, sort: String(format: "%04d", $0))
        }
        let reply = try SaseMarkedInput("%w:|").reply(items)
        let live = try SaseMarkedInput("%w:a|")
        let start = ContinuousClock.now
        let rows = live.rows(from: reply)
        let menu = SaseCompletion.presentation(
            rows: rows, selectedIndex: SaseCompletion.selectedIndex(in: rows) ?? 0)
        let elapsed = start.duration(to: .now)
        XCTAssertEqual(menu?.rows.count, 1_700)
        XCTAssertLessThanOrEqual(elapsed, .milliseconds(50))
        print("held list of \(rows.count) rows: \(elapsed)")
    }
}
