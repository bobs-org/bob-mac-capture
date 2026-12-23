import Foundation
import XCTest

@testable import CaptureCore

final class SaseCompletionTests: XCTestCase {
    func testQueryIsTheTrailingNonWhitespaceRunAndTriggerIsTheCharacterBefore() throws {
        let (payload, _) = try saseTail("#plan")
        let end = try XCTUnwrap(
            payload.position(atDraftUTF16: payload.lines[0].draftRange.upperBound))
        XCTAssertEqual(SaseCompletion.query(in: payload, at: end), "#plan")
        XCTAssertEqual(SaseCompletion.characterBefore(in: payload, at: end), "n")
        let hash = try XCTUnwrap(
            payload.position(atDraftUTF16: payload.lines[0].draftRange.location + 1))
        XCTAssertEqual(SaseCompletion.query(in: payload, at: hash), "#")
        XCTAssertEqual(SaseCompletion.characterBefore(in: payload, at: hash), "#")
        XCTAssertNil(
            SaseCompletion.characterBefore(
                in: payload, at: .init(line: 0, character: 0)))
    }

    func testShouldRequestOpensOnATriggerInsideTheCurrentToken() {
        let triggers = ["#", "%"]
        XCTAssertTrue(
            SaseCompletion.shouldRequest(
                query: "#p", characterBefore: "p", triggerCharacters: triggers,
                sessionOpen: false, explicit: false))
        XCTAssertTrue(
            SaseCompletion.shouldRequest(
                query: "#", characterBefore: "#", triggerCharacters: triggers,
                sessionOpen: false, explicit: false))
        XCTAssertTrue(
            SaseCompletion.shouldRequest(
                query: "%m", characterBefore: "m", triggerCharacters: triggers,
                sessionOpen: false, explicit: false))
        XCTAssertTrue(
            SaseCompletion.shouldRequest(
                query: "plan", characterBefore: "n", triggerCharacters: triggers,
                sessionOpen: false, explicit: true))
        XCTAssertTrue(
            SaseCompletion.shouldRequest(
                query: "plan", characterBefore: "n", triggerCharacters: triggers,
                sessionOpen: true, explicit: false))
        XCTAssertFalse(
            SaseCompletion.shouldRequest(
                query: "plan", characterBefore: "n", triggerCharacters: triggers,
                sessionOpen: false, explicit: false))
        XCTAssertFalse(
            SaseCompletion.shouldRequest(
                query: "#p", characterBefore: "p", triggerCharacters: [],
                sessionOpen: false, explicit: false))
    }

    func testRankUsesSortTextAndKeepsHashQueryMatchingFilterTextPlan() throws {
        let items = try [
            saseItem([
                "label": "zebra", "filterText": "z", "sortText": "02",
            ]),
            saseItem([
                "label": "#plan", "filterText": "plan", "sortText": "01",
            ]),
            saseItem([
                "label": "%m:@xlarge", "filterText": "xlarge", "sortText": "03",
            ]),
        ]
        XCTAssertEqual(
            SaseCompletion.ranked(items, query: "#", isTail: false).map(\.label),
            ["#plan"])
        XCTAssertEqual(
            SaseCompletion.ranked(items, query: "pl", isTail: false).map(\.label),
            ["#plan"])
        XCTAssertEqual(
            SaseCompletion.ranked(items, query: "", isTail: false).map(\.label),
            ["#plan", "zebra", "%m:@xlarge"])
    }

    func testTailDropsMultilineItemsAndFenceKeepsThem() throws {
        let fenceItem = try saseItem([
            "label": "fence",
            "textEdit": [
                "range": [
                    "start": ["line": 0, "character": 0],
                    "end": ["line": 0, "character": 0],
                ],
                "newText": "one\ntwo",
            ],
            "sortText": "03",
        ])
        let single = try saseItem(["label": "%m:@xlarge", "sortText": "02"])
        XCTAssertEqual(
            SaseCompletion.ranked([fenceItem, single], query: "", isTail: true).map(\.label),
            ["%m:@xlarge"])
        XCTAssertEqual(
            SaseCompletion.ranked([fenceItem, single], query: "", isTail: false).map(\.label),
            ["%m:@xlarge", "fence"])
    }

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

    func testLocalFilterStaysUnderSixteenMilliseconds() throws {
        let items = (0..<800).compactMap { index in
            SaseLspCompletionItem([
                "label": "item\(index)", "filterText": "item\(index)",
                "sortText": String(format: "%04d", index),
            ])
        }
        XCTAssertEqual(items.count, 800)
        let start = ContinuousClock.now
        let ranked = SaseCompletion.ranked(items, query: "item39", isTail: false)
        let elapsed = start.duration(to: .now)
        let milliseconds =
            Double(elapsed.components.seconds) * 1_000
            + Double(elapsed.components.attoseconds) / 1e15
        XCTAssertFalse(ranked.isEmpty)
        XCTAssertLessThanOrEqual(milliseconds, 16)
    }
}
