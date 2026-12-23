import Foundation
import XCTest

@testable import CaptureCore

final class SaseCompletionTests: XCTestCase {
    func testSnippetAcceptMapsSameLineTextEditAndPlainFenceReindents() throws {
        let (payload, draft) = try saseTail("#p")
        let snippet = try saseItem([
            "label": "#plan",
            "insertTextFormat": 2,
            "textEdit": [
                "range": [
                    "start": ["line": 0, "character": 0],
                    "end": ["line": 0, "character": 2],
                ],
                "newText": "#plan($1)$0",
            ],
        ])
        let caret = payload.lines[0].draftRange.upperBound
        let edit = try XCTUnwrap(
            SaseCompletion.edit(item: snippet, payload: payload, caretUTF16: caret, draft: draft))
        XCTAssertEqual(edit.replacementText, "#plan()")
        XCTAssertEqual(edit.stopsUTF16.map(\.index), [1, 0])
        XCTAssertEqual(
            (draft as NSString).substring(with: edit.replacementRange), "#p")
        XCTAssertTrue(edit.resultingDraft.hasSuffix("#plan()"))
        XCTAssertEqual(
            edit.resultingSelection.location, edit.replacementRange.location + 6)

        let (fencePayload, fenceDraft) = try saseFence("+demo")
        let multiline = try saseItem([
            "label": "fence",
            "insertTextFormat": 1,
            "textEdit": [
                "range": [
                    "start": ["line": 0, "character": 5],
                    "end": ["line": 0, "character": 5],
                ],
                "newText": "one\ntwo",
            ],
        ])
        let fenceCaret = fencePayload.lines[0].draftRange.upperBound
        let inserted = try XCTUnwrap(
            SaseCompletion.edit(
                item: multiline, payload: fencePayload, caretUTF16: fenceCaret, draft: fenceDraft))
        XCTAssertEqual(inserted.replacementText, "one\n\ttwo")
        XCTAssertTrue(inserted.resultingDraft.contains("one\n\ttwo"))
        XCTAssertTrue(inserted.stopsUTF16.isEmpty)
    }
}
