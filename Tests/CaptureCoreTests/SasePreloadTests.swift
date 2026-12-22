import Foundation
import XCTest

@testable import CaptureCore

final class SasePreloadTests: XCTestCase {
    private func fixture(_ name: String) throws -> Data {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/sase-block/\(name).json")
        return try Data(contentsOf: url)
    }

    private func parse(_ name: String) throws -> CaptureParseResponse {
        try JSONDecoder().decode(CaptureParseResponse.self, from: fixture("parse-\(name)"))
    }

    private func preview(_ name: String) throws -> CaptureCommandSuccess {
        try JSONDecoder().decode(CaptureCommandSuccess.self, from: fixture("preview-\(name)"))
    }

    private func previewPresent(text: String) throws -> CaptureCommandSuccess {
        let raw = try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/sase-block/preview-present.json"))
        let swapped = raw.replacingOccurrences(of: "+demo #plan", with: text)
        return try JSONDecoder().decode(
            CaptureCommandSuccess.self, from: Data(swapped.utf8))
    }

    private func apply(_ edit: SaseDraftEdit, to draft: String) -> (String, Int) {
        let result = (draft as NSString).replacingCharacters(
            in: edit.replacementRange, with: edit.replacementText)
        return (result, edit.resultingSelection.location)
    }

    func testSingleLinePreloadFillsEmptyTail() throws {
        let parse = try parse("empty")
        let preview = try preview("present")
        XCTAssertTrue(
            SasePreload.isPreloadAvailable(
                draft: parse.input, parse: parse, preview: preview))
        XCTAssertEqual(
            SasePreload.preloadHint(draft: parse.input, parse: parse, preview: preview),
            "⇧⌘E Edit sase block")
        let edit = try XCTUnwrap(
            SasePreload.preloadEdit(draft: parse.input, parse: parse, preview: preview))
        let (result, caret) = apply(edit, to: parse.input)
        XCTAssertEqual(result, "@work+preview %sase: +demo #plan")
        XCTAssertEqual(caret, result.utf16.count)
    }

    func testBareTargetSingleLinePreloadInsertsOnHeader() throws {
        let parse = try parse("present")
        let preview = try preview("present")
        XCTAssertEqual(
            SasePreload.preloadHint(draft: parse.input, parse: parse, preview: preview),
            "⇧⌘E Edit sase block")
        let edit = try XCTUnwrap(
            SasePreload.preloadEdit(draft: parse.input, parse: parse, preview: preview))
        let (result, caret) = apply(edit, to: parse.input)
        XCTAssertEqual(result, "@work+preview %sase: +demo #plan")
        XCTAssertEqual(caret, result.utf16.count)
    }

    func testBareTargetMultiLinePreloadBecomesChildFence() throws {
        let parse = try parse("present")
        let preview = try previewPresent(text: "+demo #plan\\nsecond line")
        let edit = try XCTUnwrap(
            SasePreload.preloadEdit(draft: parse.input, parse: parse, preview: preview))
        let (result, caret) = apply(edit, to: parse.input)
        XCTAssertEqual(
            result, "@work+preview\n```sase\n+demo #plan\nsecond line\n```")
        XCTAssertEqual(caret, result.utf16.count - "```".utf16.count - 1)
    }

    func testHintAgreesWithEditForEveryParseFixture() throws {
        let dir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/sase-block")
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path)
            .compactMap { name -> String? in
                guard name.hasPrefix("parse-"), name.hasSuffix(".json") else { return nil }
                return String(name.dropFirst("parse-".count).dropLast(".json".count))
            }
            .sorted()
        XCTAssertFalse(names.isEmpty)
        let preview = try preview("present")
        for name in names {
            let parse = try parse(name)
            let hint = SasePreload.preloadHint(
                draft: parse.input, parse: parse, preview: preview)
            let edit = SasePreload.preloadEdit(
                draft: parse.input, parse: parse, preview: preview)
            XCTAssertEqual(
                hint != nil, edit != nil, "hint/edit disagree for parse-\(name)")
            if hint != nil {
                XCTAssertEqual(hint, "⇧⌘E Edit sase block")
            }
        }
    }

    func testBareTargetPreloadDoesNotRewriteOtherItemPayload() throws {
        let input = "@work Fix %sase: #plan\n\n@work+preview"
        let object: [String: Any] = [
            "ok": true,
            "schema_version": 1,
            "grammar": 52,
            "input": input,
            "body": "Fix",
            "mode": "task",
            "route": "work",
            "section": NSNull(),
            "block_id": NSNull(),
            "needs": [],
            "spans": [
                ["start": 0, "end": 5, "kind": "route"],
                [
                    "start": 17, "end": 22, "kind": "sase_block_payload",
                    "sase_payload_source": [
                        "line_start": 0, "structural_prefix": "", "line_ending": "\n",
                    ],
                ],
                ["start": 24, "end": 29, "kind": "task_toggle_route"],
                ["start": 30, "end": 37, "kind": "task_toggle_block_id"],
            ],
            "diagnostics": [],
            "items": [
                [
                    "index": 1,
                    "range": ["start": 0, "end": 22],
                    "line_start": 1, "line_end": 1,
                    "body": "Fix", "mode": "task", "route": "work",
                    "section": NSNull(), "block_id": NSNull(), "needs": [],
                ],
                [
                    "index": 2,
                    "range": ["start": 24, "end": 37],
                    "line_start": 3, "line_end": 3,
                    "body": "", "mode": "task_toggle", "route": "work",
                    "section": NSNull(), "block_id": "preview", "needs": [],
                ],
            ],
        ]
        let parse = try JSONDecoder().decode(
            CaptureParseResponse.self,
            from: JSONSerialization.data(withJSONObject: object))
        let preview = try preview("present")
        XCTAssertEqual(
            SasePreload.preloadHint(draft: parse.input, parse: parse, preview: preview),
            "⇧⌘E Edit sase block")
        let edit = try XCTUnwrap(
            SasePreload.preloadEdit(draft: parse.input, parse: parse, preview: preview))
        let (result, caret) = apply(edit, to: parse.input)
        XCTAssertEqual(result, "@work Fix %sase: #plan\n\n@work+preview %sase: +demo #plan")
        XCTAssertEqual(caret, result.utf16.count)
        XCTAssertTrue(result.hasPrefix("@work Fix %sase: #plan\n\n"))
    }

    func testMultiLinePreloadBecomesChildFence() throws {
        let parse = try parse("empty")
        let preview = try previewPresent(text: "+demo #plan\\nsecond line")
        let edit = try XCTUnwrap(
            SasePreload.preloadEdit(draft: parse.input, parse: parse, preview: preview))
        let (result, caret) = apply(edit, to: parse.input)
        XCTAssertEqual(
            result, "@work+preview\n```sase\n+demo #plan\nsecond line\n```")
        XCTAssertEqual(caret, result.utf16.count - "```".utf16.count - 1)
    }

    func testPreloadKeepsAgentHeader() throws {
        let parse = try parse("agent")
        let preview = try preview("agent")
        let edit = try XCTUnwrap(
            SasePreload.preloadEdit(draft: parse.input, parse: parse, preview: preview))
        let (result, _) = apply(edit, to: parse.input)
        XCTAssertTrue(result.hasPrefix(parse.input.components(separatedBy: "%sase:")[0]))
        XCTAssertTrue(result.contains("%o:agent"))
    }

    func testPreloadRefusesWrongTarget() throws {
        let parse = try parse("empty")
        let preview = try preview("invalid")
        XCTAssertFalse(
            SasePreload.isPreloadAvailable(
                draft: parse.input, parse: parse, preview: preview))
        XCTAssertNil(SasePreload.preloadEdit(draft: parse.input, parse: parse, preview: preview))
    }

    func testPreloadRefusesAbsentBlock() throws {
        let parse = try parse("empty")
        let preview = try preview("absent")
        XCTAssertFalse(
            SasePreload.isPreloadAvailable(
                draft: parse.input, parse: parse, preview: preview))
        XCTAssertNil(
            SasePreload.preloadHint(draft: parse.input, parse: parse, preview: preview))
    }

    func testPreloadRefusesStaleParse() throws {
        let parse = try parse("empty")
        let preview = try preview("present")
        XCTAssertFalse(
            SasePreload.isPreloadAvailable(
                draft: "@work+preview %sase: changed", parse: parse, preview: preview))
    }

    func testPromotionSplitsTailAtCaret() throws {
        let parse = try parse("replace")
        let caret = "@work+preview %sase: %m:@xlarge".utf16.count
        let edit = try XCTUnwrap(
            SasePreload.promotionEdit(draft: parse.input, caretUTF16: caret, parse: parse))
        let (result, split) = apply(edit, to: parse.input)
        XCTAssertEqual(
            result, "@work+preview\n```sase\n%m:@xlarge\n #plan\n```")
        let fenceHead = "@work+preview\n```sase\n%m:@xlarge".utf16.count
        XCTAssertEqual(split, fenceHead)
    }

    func testPromotionKeepsAgentHeader() throws {
        let parse = try parse("agent")
        let caret = parse.input.utf16.count
        let edit = try XCTUnwrap(
            SasePreload.promotionEdit(draft: parse.input, caretUTF16: caret, parse: parse))
        let (result, split) = apply(edit, to: parse.input)
        XCTAssertEqual(result, "@work+preview %o:agent\n```sase\n#plan\n```")
        XCTAssertEqual(split, result.utf16.count - "```".utf16.count - 1)
    }

    func testEditsRefuseClosedGate() throws {
        let raw = try fixture("parse-empty")
        let old = String(decoding: raw, as: UTF8.self).replacingOccurrences(
            of: "\"grammar\":53", with: "\"grammar\":51")
        let parse = try JSONDecoder().decode(
            CaptureParseResponse.self, from: Data(old.utf8))
        let preview = try preview("present")
        XCTAssertFalse(
            SasePreload.isPreloadAvailable(
                draft: parse.input, parse: parse, preview: preview))
        XCTAssertNil(
            SasePreload.promotionEdit(
                draft: parse.input, caretUTF16: 0, parse: parse))
        XCTAssertNil(
            SasePreload.fenceNewlineEdit(
                draft: parse.input, caretUTF16: 0, parse: parse))
    }

    func testPromotionRefusesEmptyTail() throws {
        let parse = try parse("empty")
        XCTAssertNil(
            SasePreload.promotionEdit(
                draft: parse.input, caretUTF16: parse.input.utf16.count, parse: parse))
    }

    func testFenceNewlineIsPlain() throws {
        let parse = try parse("two-items")
        let caret = "@work Fix %sase: #plan\n\n@work Second\n```sase\n+de".utf16.count
        let edit = try XCTUnwrap(
            SasePreload.fenceNewlineEdit(draft: parse.input, caretUTF16: caret, parse: parse))
        let (result, next) = apply(edit, to: parse.input)
        XCTAssertEqual(
            result,
            "@work Fix %sase: #plan\n\n@work Second\n```sase\n+de\nmo\n```")
        XCTAssertEqual(next, caret + 1)
    }

    func testFenceNewlineRefusesTails() throws {
        let parse = try parse("tail")
        XCTAssertNil(
            SasePreload.fenceNewlineEdit(
                draft: parse.input, caretUTF16: parse.input.utf16.count, parse: parse))
    }

    func testExistingBlockPresentation() throws {
        let present = try XCTUnwrap(SaseExistingBlockPresentation(try preview("present")))
        XCTAssertTrue(present.isPresent)
        XCTAssertEqual(present.locator, "work:preview")
        XCTAssertEqual(present.lines, ["+demo #plan"])
        XCTAssertEqual(present.captionText, "Existing sase block · work:preview · line 7")
        let invalid = try XCTUnwrap(SaseExistingBlockPresentation(try preview("invalid")))
        XCTAssertFalse(invalid.isPresent)
        XCTAssertEqual(invalid.diagnostics.count, 1)
    }

    func testSettledCaptureRejectsOtherTargets() throws {
        let parse = try parse("empty")
        XCTAssertNotNil(
            SasePreload.settledCapture(
                draft: parse.input, parse: parse, preview: try preview("present")))
        XCTAssertNil(
            SasePreload.settledCapture(
                draft: parse.input, parse: parse, preview: try preview("invalid")))
    }

    func testSaseEditedMarksRecipeBlocks() throws {
        let block = try XCTUnwrap(try preview("replace").taskBlocks.first)
        XCTAssertTrue(block.roles.contains("sase_block_edited"))
        let presentation = CaptureTaskBlockPresentation(block: block, dryRun: true)
        XCTAssertTrue(presentation.rows.contains { $0.saseEdited })
        XCTAssertTrue(
            presentation.rows.contains {
                $0.saseEdited && $0.change == .changed && $0.beforeContent == "+demo #plan"
            })
        let plain = CaptureTaskBlock(
            relativeTarget: "work.md", route: "work", line: 6, text: "Review draft")
        let plainPresentation = CaptureTaskBlockPresentation(block: plain, dryRun: true)
        XCTAssertFalse(plainPresentation.rows.contains { $0.saseEdited })
    }
}
