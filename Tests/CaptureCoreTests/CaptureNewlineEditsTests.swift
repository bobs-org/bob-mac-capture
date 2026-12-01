import Foundation
import XCTest

@testable import CaptureCore

final class CaptureNewlineEditsTests: XCTestCase {
    private func fixtureData(_ name: String) throws -> Data {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return try Data(contentsOf: root.appendingPathComponent("Fixtures/\(name)"))
    }

    private func parse(_ input: String, edits: [CaptureNewlineEdit]) -> CaptureParseResponse {
        CaptureParseResponse(
            ok: true,
            schemaVersion: 1,
            input: input,
            body: input,
            mode: "pomodoro_past",
            newlineEdits: edits
        )
    }

    func testDecodesRealBobNewlineEditFixture() throws {
        let response = try JSONDecoder().decode(
            CaptureParseResponse.self,
            from: fixtureData("capture-parse-close-log-newline-edit.json")
        )

        XCTAssertEqual(response.input, "x=build3 2 athena agent")
        XCTAssertEqual(response.newlineEdits.count, 1)
        XCTAssertEqual(
            response.newlineEdits[0],
            CaptureNewlineEdit(
                rule: "close_log_entry_bullet",
                caretMin: 23,
                caretMax: 23,
                range: CaptureRange(start: 8, end: 23),
                replacement: "\n- 2 athena agent\n- ",
                cursor: 28
            )
        )
    }

    func testOlderBobWithoutNewlineEditsDecodesToEmptyArray() throws {
        let response = try JSONDecoder().decode(
            CaptureParseResponse.self,
            from: Data(
                #"{"ok":true,"schema_version":1,"input":"x","body":"x","mode":"task"}"#.utf8
            )
        )

        XCTAssertEqual(response.newlineEdits, [])
    }

    func testMalformedNewlineEditElementsAreDroppedIndividually() throws {
        let response = try JSONDecoder().decode(
            CaptureParseResponse.self,
            from: Data(
                #"{"ok":true,"schema_version":1,"input":"x foo","body":"x foo","mode":"task","newline_edits":[{"rule":"close_log_entry_bullet","caret_min":5,"caret_max":5,"range":{"start":1,"end":5},"replacement":"\n- foo\n- ","cursor":10},{"rule":true},{"rule":"close_log_entry_bullet","caret_min":0,"caret_max":1,"range":{"start":"bad","end":1},"replacement":"x","cursor":0}]}"#.utf8
            )
        )

        XCTAssertEqual(response.newlineEdits.count, 1)
        XCTAssertEqual(response.newlineEdits[0].rule, "close_log_entry_bullet")
    }

    func testResolverAcceptsBothInclusiveWindowEndsAndOffsetsBetweenThem() {
        let draft = "x foo  "
        let edit = CaptureNewlineEdit(
            rule: "close_log_entry_bullet",
            caretMin: 5,
            caretMax: 7,
            range: CaptureRange(start: 1, end: 7),
            replacement: "\n- foo\n- ",
            cursor: 10
        )
        let response = parse(draft, edits: [edit])

        for caret in 5...7 {
            let resolved = CaptureNewlineEditResolver.resolve(
                parse: response,
                draft: draft,
                caretUTF8: caret
            )
            XCTAssertEqual(resolved?.replacementRange, NSRange(location: 1, length: 6))
            XCTAssertEqual(resolved?.replacementText, "\n- foo\n- ")
            XCTAssertEqual(resolved?.resultingSelection, NSRange(location: 10, length: 0))
        }
        XCTAssertNil(
            CaptureNewlineEditResolver.resolve(parse: response, draft: draft, caretUTF8: 4)
        )
    }

    func testResolverRejectsMismatchedDraftAndOutOfRangeCaret() {
        let draft = "x foo"
        let response = parse(
            draft,
            edits: [
                CaptureNewlineEdit(
                    rule: "close_log_entry_bullet",
                    caretMin: 5,
                    caretMax: 5,
                    range: CaptureRange(start: 1, end: 5),
                    replacement: "\n- foo\n- ",
                    cursor: 10
                )
            ]
        )

        XCTAssertNil(
            CaptureNewlineEditResolver.resolve(
                parse: response,
                draft: "x foods",
                caretUTF8: 5
            )
        )
        XCTAssertNil(
            CaptureNewlineEditResolver.resolve(parse: response, draft: draft, caretUTF8: 99)
        )
        XCTAssertNil(
            CaptureNewlineEditResolver.resolve(parse: response, draft: draft, caretUTF8: -1)
        )
    }

    func testResolverRejectsRangesThatSplitCharactersAndInvalidResultCursors() {
        let draft = "😀x"
        let splitCharacter = parse(
            draft,
            edits: [
                CaptureNewlineEdit(
                    rule: "close_log_entry_bullet",
                    caretMin: 5,
                    caretMax: 5,
                    range: CaptureRange(start: 1, end: 5),
                    replacement: "x",
                    cursor: 1
                )
            ]
        )
        XCTAssertNil(
            CaptureNewlineEditResolver.resolve(
                parse: splitCharacter,
                draft: draft,
                caretUTF8: 5
            )
        )

        let outOfRangeCursor = parse(
            draft,
            edits: [
                CaptureNewlineEdit(
                    rule: "close_log_entry_bullet",
                    caretMin: 5,
                    caretMax: 5,
                    range: CaptureRange(start: 4, end: 5),
                    replacement: "x",
                    cursor: 99
                )
            ]
        )
        XCTAssertNil(
            CaptureNewlineEditResolver.resolve(
                parse: outOfRangeCursor,
                draft: draft,
                caretUTF8: 5
            )
        )
    }

    func testResolverMapsUtf8OffsetsAfterMultibyteTextToUtf16() throws {
        let sample = try JSONDecoder().decode(
            CaptureParseResponse.self,
            from: fixtureData("capture-parse-close-log-newline-edit.json")
        )
        let prefix = "😀\n"
        let draft = prefix + sample.input
        let prefixBytes = prefix.utf8.count
        let original = try XCTUnwrap(sample.newlineEdits.first)
        let edit = CaptureNewlineEdit(
            rule: original.rule,
            caretMin: prefixBytes + original.caretMin,
            caretMax: prefixBytes + original.caretMax,
            range: CaptureRange(
                start: prefixBytes + original.range.start,
                end: prefixBytes + original.range.end
            ),
            replacement: original.replacement,
            cursor: prefixBytes + original.cursor
                + (replacement.utf8.count - original.replacement.utf8.count)
        )

        let resolved = try XCTUnwrap(
            CaptureNewlineEditResolver.resolve(
                parse: parse(draft, edits: [edit]),
                draft: draft,
                caretUTF8: prefixBytes + original.caretMin
            )
        )
        let expected = "😀\nx=build3\n- 2 athena agent\n- "

        XCTAssertEqual(
            resolved.replacementRange.location,
            ("😀\nx=build3" as NSString).length
        )
        XCTAssertEqual(resolved.resultingSelection.location, (expected as NSString).length)
    }

    func testResolverPreservesCRLFTerminatorAndMapsResultingCaret() throws {
        let sample = try JSONDecoder().decode(
            CaptureParseResponse.self,
            from: fixtureData("capture-parse-close-log-newline-edit.json")
        )
        let prefix = "😀\r\n"
        let draft = prefix + sample.input
        let prefixBytes = prefix.utf8.count
        let original = try XCTUnwrap(sample.newlineEdits.first)
        let replacement = "\r\n- 2 athena agent\r\n- "
        let edit = CaptureNewlineEdit(
            rule: original.rule,
            caretMin: draft.utf8.count,
            caretMax: draft.utf8.count,
            range: CaptureRange(
                start: prefixBytes + original.range.start,
                end: draft.utf8.count
            ),
            replacement: replacement,
            cursor: prefixBytes + original.cursor
        )

        let resolved = try XCTUnwrap(
            CaptureNewlineEditResolver.resolve(
                parse: parse(draft, edits: [edit]),
                draft: draft,
                caretUTF8: draft.utf8.count
            )
        )
        let expected = "😀\r\nx=build3\r\n- 2 athena agent\r\n- "

        XCTAssertEqual(resolved.replacementText, replacement)
        XCTAssertEqual(resolved.resultingSelection.location, (expected as NSString).length)
    }
}
