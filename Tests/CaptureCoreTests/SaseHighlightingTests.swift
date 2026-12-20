import Foundation
import XCTest

@testable import CaptureCore

final class SaseHighlightingTests: XCTestCase {
    private func range(_ line: Int, _ start: Int, _ end: Int) -> SaseLspRange {
        .init(start: .init(line: line, character: start), end: .init(line: line, character: end))
    }

    func testDiagnosticsLeaveCRLFAndStructuralBytesAlone() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/sase-block/parse-crlf.json")
        let parse = try JSONDecoder().decode(CaptureParseResponse.self, from: Data(contentsOf: url))
        let payload = try XCTUnwrap(SasePayload.all(in: parse).first)
        let span = SaseLspRange(
            start: .init(line: 0, character: 6), end: .init(line: 2, character: 5))
        let draft = parse.input as NSString
        XCTAssertEqual(
            payload.draftRanges(for: span).map(draft.substring(with:)), ["#plan", "", "Check"])
        XCTAssertEqual(payload.draftRanges(for: range(1, 0, 0)), [payload.lines[1].draftRange])
        XCTAssertEqual(payload.draftRanges(for: range(0, 0, 12)), [])
        XCTAssertEqual(payload.draftRanges(for: range(3, 0, 1)), [])
        let overlay = SaseTokenOverlay(
            tokens: [.init(range: range(2, 0, 5), type: "string", modifiers: [])], in: payload)
        XCTAssertEqual(
            overlay.draftTokens(in: payload).map { draft.substring(with: $0.0) }, ["Check"])
    }

    func testOnlyUntouchedTokensShiftAcrossSuccessiveUTF16EditsAndHeaderChanges() throws {
        func tail(_ header: String, _ text: String) throws -> SasePayload {
            let draft = header + text
            let span = CaptureSpan(
                start: header.utf8.count, end: draft.utf8.count, kind: "sase_block_payload",
                sasePayloadSource: .init(lineStart: 0, structuralPrefix: "", lineEnding: ""))
            let parse = CaptureParseResponse(
                ok: true, schemaVersion: 1, grammar: 52, input: draft, body: "",
                mode: "task", spans: [span])
            return try XCTUnwrap(SasePayload.all(in: parse).first)
        }
        let first = try tail("Draft %sase: ", "🧪 +demo #plan")
        let second = try tail("Draft %sase: ", "🧪 test +demo #plan")
        let header = "🚀 Draft %sase: "
        let last = try tail(header, "🧪 test +d #plan")
        let tokens = [range(0, 1, 2), range(0, 3, 8), range(0, 9, 14), range(0, 14, 99)].map {
            SaseLspToken(range: $0, type: "macro", modifiers: [])
        }
        var overlay = SaseTokenOverlay(tokens: tokens, in: first)
        XCTAssertEqual(overlay.draftTokens(in: first).count, 2)
        overlay.shift(from: first.text, to: second.text)
        overlay.shift(from: second.text, to: last.text)
        let draft = (header + last.text) as NSString
        XCTAssertEqual(overlay.draftTokens(in: last).map { $0.0 }, [draft.range(of: "#plan")])
    }
}
