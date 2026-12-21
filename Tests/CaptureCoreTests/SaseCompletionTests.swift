import Foundation
import XCTest

@testable import CaptureCore

final class SaseCompletionTests: XCTestCase {
    private func tail(_ text: String, prefix: String = "") throws -> (SasePayload, String) {
        let header = "Draft %sase: "
        let draft = header + text
        let span = CaptureSpan(
            start: header.utf8.count, end: draft.utf8.count, kind: "sase_block_payload",
            sasePayloadSource: .init(
                lineStart: 0, structuralPrefix: prefix, lineEnding: ""))
        let parse = CaptureParseResponse(
            ok: true, schemaVersion: 1, grammar: 52, input: draft, body: "Draft",
            mode: "task", route: "demo", spans: [span])
        return (try XCTUnwrap(SasePayload.all(in: parse).first), draft)
    }

    private func fence(_ text: String, prefix: String = "\t") throws -> (SasePayload, String) {
        let header = "```sase\n" + prefix
        let draft = header + text + "\n```"
        let span = CaptureSpan(
            start: header.utf8.count, end: (header + text).utf8.count,
            kind: "sase_block_payload",
            sasePayloadSource: .init(
                lineStart: "```sase\n".utf8.count, structuralPrefix: prefix, lineEnding: "\n"))
        let parse = CaptureParseResponse(
            ok: true, schemaVersion: 1, grammar: 52, input: draft, body: "",
            mode: "task", route: "demo", spans: [span])
        return (try XCTUnwrap(SasePayload.all(in: parse).first), draft)
    }

    private func item(_ object: [String: Any]) throws -> SaseLspCompletionItem {
        try XCTUnwrap(SaseLspCompletionItem(object))
    }

    func testQueryIsTheTrailingNonWhitespaceRunAndTriggerIsTheCharacterBefore() throws {
        let (payload, _) = try tail("#plan")
        let end = try XCTUnwrap(payload.position(atDraftUTF16: payload.lines[0].draftRange.upperBound))
        XCTAssertEqual(SaseCompletion.query(in: payload, at: end), "#plan")
        XCTAssertEqual(SaseCompletion.characterBefore(in: payload, at: end), "n")
        let hash = try XCTUnwrap(payload.position(atDraftUTF16: payload.lines[0].draftRange.location + 1))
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
            item([
                "label": "zebra", "filterText": "z", "sortText": "02",
            ]),
            item([
                "label": "#plan", "filterText": "plan", "sortText": "01",
            ]),
            item([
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
        let fenceItem = try item([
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
        let single = try item(["label": "%m:@xlarge", "sortText": "02"])
        XCTAssertEqual(
            SaseCompletion.ranked([fenceItem, single], query: "", isTail: true).map(\.label),
            ["%m:@xlarge"])
        XCTAssertEqual(
            SaseCompletion.ranked([fenceItem, single], query: "", isTail: false).map(\.label),
            ["%m:@xlarge", "fence"])
    }

    func testSnippetAcceptMapsSameLineTextEditAndPlainFenceReindents() throws {
        let (payload, draft) = try tail("#p")
        let snippet = try item([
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

        let (fencePayload, fenceDraft) = try fence("+demo")
        let multiline = try item([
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
