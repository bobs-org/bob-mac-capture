import Foundation
import XCTest

@testable import CaptureCore

/// Rows whose edits reach beyond the caret land whole or not at all.
final class SaseCompletionEditTests: XCTestCase {
    private func item(_ primary: [String: Any], _ extras: [Any], snippet: Bool = false) throws
        -> SaseLspCompletionItem
    {
        try saseItem([
            "label": "+demo", "textEdit": primary, "insertTextFormat": snippet ? 2 : 1,
            "additionalTextEdits": extras,
        ])
    }

    func testARelocatedProjectTagIsOneSpliceOnATailAndAFence() throws {
        let row = try item(saseEdit(0, 9, 11, ""), [saseEdit(0, 0, 0, "+demo ")])
        for fence in [false, true] {
            let input = try SaseMarkedInput("🙂 Paint +d| now", fence: fence)
            XCTAssertEqual(input.reply([row]).items.count, 1)
            let edit = try XCTUnwrap(input.edit(row))
            let expected = try SaseMarkedInput("+demo 🙂 Paint | now", fence: fence)
            XCTAssertEqual(edit.resultingDraft, expected.draft)
            XCTAssertEqual(
                edit.resultingSelection, NSRange(location: expected.caretUTF16, length: 0))
            XCTAssertEqual(
                (input.draft as NSString).replacingCharacters(
                    in: edit.replacementRange, with: edit.replacementText), expected.draft)
        }
    }

    func testEditsOnOtherFenceLinesKeepTheStructureBetweenThem() throws {
        let input = try SaseMarkedInput("%m:old\n🙂 =o|\nend %m:x", fence: true)
        let row = try item(
            saseEdit(1, 3, 5, "ok"), [saseEdit(2, 3, 8, ""), saseEdit(0, 0, 6, "%m:opal")])
        let edit = try XCTUnwrap(input.edit(row))
        let expected = try SaseMarkedInput("%m:opal\n🙂 ok|\nend", fence: true)
        XCTAssertEqual(edit.resultingDraft, expected.draft)
        XCTAssertEqual(edit.resultingSelection.location, expected.caretUTF16)
    }

    func testStopsShiftPastEarlierEdits() throws {
        let input = try SaseMarkedInput("🙂 #p|")
        let row = try item(
            saseEdit(0, 3, 5, "#patch(${1:it})$0"), [saseEdit(0, 0, 0, "+demo ")], snippet: true)
        let edit = try XCTUnwrap(input.edit(row))
        let result = edit.resultingDraft as NSString
        XCTAssertTrue(edit.resultingDraft.hasSuffix("+demo 🙂 #patch(it)"))
        XCTAssertEqual(result.substring(with: edit.resultingSelection), "it")
        XCTAssertEqual(edit.stopsUTF16.map(\.index), [1, 0])
        XCTAssertEqual(edit.replacementRange.location + edit.exitUTF16, result.length)
    }

    func testOneBadEditRejectsTheWholeRow() throws {
        let input = try SaseMarkedInput("🙂 Paint +d|")
        let primary = saseEdit(0, 9, 11, "")
        for (reason, extra) in [
            ("past the line", saseEdit(0, 0, 40, "")),
            ("missing line", saseEdit(3, 0, 0, "+demo ")),
            ("inside a surrogate pair", saseEdit(0, 1, 1, "+demo ")),
            ("overlaps the primary", saseEdit(0, 8, 10, "")),
            ("multiline in a tail", saseEdit(0, 0, 0, "+demo\r\n")),
        ] {
            let row = try item(primary, [saseEdit(0, 0, 0, "ok "), extra])
            XCTAssertNil(input.edit(row), reason)
            XCTAssertTrue(input.reply([row]).items.isEmpty, reason)
        }
        let insertion = try item(saseEdit(0, 11, 11, "x"), [saseEdit(0, 11, 11, "y")])
        XCTAssertNil(input.edit(insertion), "one insert position twice")

        let unreadable: [Any] = [
            [["range": saseRange(0, 0, 0)]], ["text"], "text",
            [saseEdit(0, 0, 0, "x").merging(["annotationId": "1"]) { $1 }],
        ]
        for extras in unreadable {
            XCTAssertNil(
                SaseLspCompletionItem([
                    "label": "+demo", "textEdit": primary, "additionalTextEdits": extras,
                ]), "\(extras)")
        }
        XCTAssertNotNil(
            SaseLspCompletionItem(["label": "+demo", "additionalTextEdits": NSNull()]))
    }

    func testAMovedDraftIsNeverSpliced() throws {
        let input = try SaseMarkedInput("#p|")
        let row = try saseItem(["label": "#paint", "textEdit": saseEdit(0, 0, 2, "#paint")])
        XCTAssertNotNil(input.edit(row))
        for draft in ["Draft %sase: #x", "Draft %sase: #", "Drafts %sase: #p"] {
            XCTAssertNil(
                SaseCompletion.edit(
                    item: row, payload: input.payload, caretUTF16: input.caretUTF16, draft: draft),
                draft)
        }
    }
}
