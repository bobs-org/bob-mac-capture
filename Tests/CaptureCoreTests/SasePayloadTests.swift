import Foundation
import XCTest

@testable import CaptureCore

final class SasePayloadTests: XCTestCase {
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

    func testRevisionIsAdditiveAndOldParsesStayInert() throws {
        XCTAssertEqual(CaptureGrammarGate.minimumRevision, 15)
        XCTAssertEqual(CaptureGrammarGate.saseBlockRevision, 52)
        XCTAssertFalse(CaptureGrammarGate.supportsSaseBlocks(nil))
        XCTAssertFalse(CaptureGrammarGate.supportsSaseBlocks(51))
        XCTAssertTrue(CaptureGrammarGate.supportsSaseBlocks(52))
        XCTAssertTrue(CaptureGrammarGate.supportsSaseBlocks(53))
        let tail = try parse("tail")
        let old = CaptureParseResponse(
            ok: true, schemaVersion: 1, grammar: 51, input: tail.input,
            body: tail.body, mode: tail.mode, spans: tail.spans
        )
        XCTAssertTrue(SasePayload.all(in: old).isEmpty)
        XCTAssertNil(tail.spans.first?.sasePayloadSource)
        XCTAssertEqual(
            captureSemanticCategory(forSpanKind: "sase_block_payload"), .saseBlockPayload)
    }

    func testBobConformanceVectorsMatchFullResponsesAndDocuments() throws {
        struct Vector: Decodable {
            let input: String
            let grammar: Int
            let spans: [CaptureSpan]
            let needs: [String]
        }
        let vectors = try JSONDecoder().decode([Vector].self, from: fixture("parse"))
        let cases = [
            ("tail", "🧪 #plan"),
            ("crlf", "+demo #plan\n\nCheck {{ bead_id }}"),
            ("unclosed", "#plan\n+demo"),
        ]
        XCTAssertEqual(vectors.count, cases.count)
        for (vector, example) in zip(vectors, cases) {
            let response = try parse(example.0)
            XCTAssertEqual(response.input, vector.input)
            XCTAssertEqual(response.grammar, vector.grammar)
            XCTAssertEqual(response.needs, vector.needs)
            XCTAssertEqual(
                response.spans.filter { $0.kind == "sase_block_payload" }, vector.spans)
            let payloads = SasePayload.all(in: response)
            XCTAssertEqual(payloads.count, 1)
            let payload = try XCTUnwrap(payloads.first)
            XCTAssertEqual(payload.text, example.1)
            XCTAssertEqual(payload.isTail, example.0 == "tail")
            XCTAssertEqual(
                payload.lines.map(\.source), vector.spans.compactMap(\.sasePayloadSource))
            for (index, line) in payload.lines.enumerated() {
                let range = line.draftRange
                XCTAssertEqual((response.input as NSString).substring(with: range), line.text)
                for offset in range.location...NSMaxRange(range) {
                    let position = payload.position(atDraftUTF16: offset)
                    if utf8Offset(in: response.input, utf16Offset: offset) == nil {
                        XCTAssertNil(position)
                    } else {
                        XCTAssertEqual(
                            position, .init(line: index, character: offset - range.location))
                        XCTAssertEqual(position.flatMap(payload.draftUTF16), offset)
                    }
                }
            }
        }
    }

    func testCRLFAndIndentationAreOutsideTheDocumentButBlankLineHasACaret() throws {
        let response = try parse("crlf")
        let payload = try XCTUnwrap(SasePayload.all(in: response).first)
        XCTAssertEqual(payload.lines[0].source.lineEnding, "\r\n")
        XCTAssertEqual(payload.lines[0].source.structuralPrefix, "\t")
        let blank = payload.lines[1].draftRange
        XCTAssertEqual(blank.length, 0)
        XCTAssertEqual(SasePayload.at(caretUTF16: blank.location, in: response), payload)
        XCTAssertFalse(payload.isEmptyTail)
        XCTAssertNil(payload.position(atDraftUTF16: blank.location - 1))
        XCTAssertNil(payload.position(atDraftUTF16: blank.location + 1))
        XCTAssertNil(payload.position(atDraftUTF16: response.input.utf16.count))
        XCTAssertNil(payload.draftUTF16(at: .init(line: 1, character: 1)))
        XCTAssertNil(payload.draftUTF16(at: .init(line: 3, character: 0)))
        XCTAssertNil(payload.draftUTF16(at: .init(line: -1, character: 0)))
    }

    func testEachItemHasItsOwnDocumentAndCaret() throws {
        let response = try parse("two-items")
        let items = SasePayload.all(in: response)
        XCTAssertEqual(items.map(\.itemIndex), [1, 2])
        XCTAssertEqual(items.map(\.text), ["#plan", "+demo"])
        XCTAssertEqual(items.map(\.isTail), [true, false])
        XCTAssertEqual(SasePayload.at(caretUTF16: 22, in: response)?.itemIndex, 1)
        XCTAssertNil(SasePayload.at(caretUTF16: 23, in: response))
        XCTAssertEqual(SasePayload.at(caretUTF16: 45, in: response)?.itemIndex, 2)
    }

    func testTailBoundariesAndClear() throws {
        let empty = try parse("empty")
        let end = empty.input.utf16.count
        XCTAssertNil(SasePayload.at(caretUTF16: end - 1, in: empty))
        let tail = try XCTUnwrap(SasePayload.at(caretUTF16: end, in: empty))
        XCTAssertTrue(tail.isEmptyTail)
        XCTAssertEqual(tail.position(atDraftUTF16: end), .init(line: 0, character: 0))
        let armed = try parse("agent")
        let recipe = try XCTUnwrap(SasePayload.all(in: armed).first)
        XCTAssertEqual(recipe.text, "#plan")
        let marker = try XCTUnwrap(recipe.tailMarkerRange)
        XCTAssertEqual((armed.input as NSString).substring(with: marker), "%sase: ")
        XCTAssertNil(recipe.position(atDraftUTF16: marker.location))
        XCTAssertTrue(SasePayload.all(in: try parse("clear")).isEmpty)
    }

    func testLiteralMarkerCheckAndUTF16Columns() throws {
        func payload(_ header: String, lineStart: Int = 0) -> SasePayload? {
            let draft = header + "🧪\t#plan"
            let span = CaptureSpan(
                start: header.utf8.count, end: draft.utf8.count, kind: "sase_block_payload",
                sasePayloadSource: .init(lineStart: lineStart, structuralPrefix: "", lineEnding: "")
            )
            let parse = CaptureParseResponse(
                ok: true, schemaVersion: 1, grammar: 52, input: draft,
                body: "", mode: "task", spans: [span]
            )
            return SasePayload.all(in: parse).first
        }
        XCTAssertNil(payload("Draft %fake: "))
        XCTAssertNil(payload("Draft %sase:  "))
        XCTAssertNil(payload("Draft %sase: ", lineStart: .max))
        let header = "🚀 %sase:"
        let recipe = try XCTUnwrap(payload(header))
        let start = header.utf16.count
        XCTAssertNil(recipe.draftUTF16(at: .init(line: 0, character: 1)))
        XCTAssertNil(recipe.position(atDraftUTF16: start + 1))
        XCTAssertEqual(recipe.draftUTF16(at: .init(line: 0, character: 3)), start + 3)
        XCTAssertEqual(recipe.position(atDraftUTF16: start + 3), .init(line: 0, character: 3))
    }

    func testExistingBlocksAndExactReplaceDiff() throws {
        let present = try preview("present")
        XCTAssertEqual(present.inferredRoute, "work")
        let record = try XCTUnwrap(present.existingSaseBlock)
        XCTAssertEqual(record.state, .present)
        XCTAssertEqual(record.text, "+demo #plan")
        XCTAssertEqual(record.line, 7)
        XCTAssertTrue(record.revision?.hasPrefix("sha256:") == true)
        XCTAssertTrue(record.diagnostics.isEmpty)
        for name in ["empty", "agent", "clear", "replace"] {
            XCTAssertEqual(try preview(name).existingSaseBlock, record)
        }

        let absent = try XCTUnwrap(preview("absent").existingSaseBlock)
        XCTAssertEqual(absent.state, .absent)
        XCTAssertNil(absent.text)
        XCTAssertNil(absent.line)
        XCTAssertNil(absent.revision)
        let invalid = try XCTUnwrap(preview("invalid").existingSaseBlock)
        XCTAssertEqual(invalid.state, .invalid)
        XCTAssertEqual(invalid.diagnostics.first?.code, "duplicate_sase_block")
        XCTAssertEqual(invalid.diagnostics.first?.line, 15)
        XCTAssertEqual(
            invalid.diagnostics.first?.message, "Keep only one direct SASE block per task.")

        let block = try XCTUnwrap(preview("replace").taskBlocks.first)
        XCTAssertTrue(block.roles.contains("sase_block_edited"))
        let change = try XCTUnwrap(block.lines.first { $0.change == .changed })
        XCTAssertEqual(change.before, "\t+demo #plan")
        XCTAssertEqual(change.text, "\t%m:@xlarge #plan")
    }

    func testMissingPreviewFieldsAndUnknownStatesDoNotFailCapture() throws {
        var object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: fixture("preview-present")) as? [String: Any])
        func decode() throws -> CaptureCommandSuccess {
            try JSONDecoder().decode(
                CaptureCommandSuccess.self, from: JSONSerialization.data(withJSONObject: object))
        }
        object["existing_sase_block"] = ["state": "future"]
        XCTAssertEqual(try decode().existingSaseBlock?.state, .unknown)
        object["existing_sase_block"] = nil
        object["inferred_route"] = nil
        XCTAssertNil(try decode().existingSaseBlock)
        XCTAssertNil(try decode().inferredRoute)
    }
}
