import Foundation
import XCTest

@testable import CaptureCore

/// `%c*`: which stars ask Bob, which replies may land, and the menu row that
/// does the same. Fixtures come from `Scripts/generate-clip-fixtures.sh`.
final class CaptureClipExpansionTests: XCTestCase {
    // MARK: - The star

    func testOnlyAStarThatFinishesAWholeTokenAsksBob() {
        for (draft, asks) in [
            ("Fix issue %c|", true),
            ("%c|", true),
            ("Fix issue %c3|", true),
            ("Fix issue %c!|", true),
            ("Fix issue %c3!|", true),
            ("Fix é🧪 %c|\n- détail", true),
            ("Fix issue\r\n- %c|\r\n- after", true),
            ("Fix issue %c| later", true),
            ("Fix issue |", false),
            ("Fix issue %|", false),
            ("Fix issue %c|later", false),
            ("Fix issue %|c", false),
            ("Fix issue %c!3|", false),
            ("Fix issue %c!!|", false),
            ("Fix issue %c*|", false),
            ("Fix issue %c:text-9634a4b3811cd619|", false),
            ("Fix issue %clip|", false),
            ("Fix issue %c٣|", false),
            ("Fix issue \\%c|", false),
            ("50%c|", false),
            ("|", false),
        ] {
            let (text, caret) = split(draft)
            XCTAssertEqual(
                CaptureClipExpansion.starFinishesToken(in: text, caretUTF8: caret), asks, draft)
        }
        XCTAssertFalse(CaptureClipExpansion.starFinishesToken(in: "%c", caretUTF8: 3))
        XCTAssertFalse(CaptureClipExpansion.starFinishesToken(in: "é%c", caretUTF8: 1))
    }

    // MARK: - Bob's reply

    func testEveryRecordedExpansionIsOneEditFromTheStarsCaret() throws {
        for (name, caret) in [
            ("bullets", 13), ("children", 13), ("unicode", 16), ("crlf", 13), ("slot", 15),
            ("file", 14), ("image", 12), ("history", 14),
        ] {
            let reply = try rewrite(name)
            let expansion = try XCTUnwrap(
                CaptureClipExpansion(response: reply, draft: reply.input, caretUTF8: caret), name)
            var draft = reply.input
            draft.replaceSubrange(
                try XCTUnwrap(stringRange(in: draft, byteRange: expansion.edit.range)),
                with: expansion.edit.replacement)
            XCTAssertEqual(Array(draft.utf8), Array(reply.text.utf8), name)
            XCTAssertEqual(expansion.cursorUTF8, reply.cursor, name)
        }
    }

    func testBulletsLandAfterTheOnesAlreadyThere() throws {
        let reply = try rewrite("children")
        let expansion = try XCTUnwrap(
            CaptureClipExpansion(response: reply, draft: reply.input, caretUTF8: 13))

        XCTAssertEqual(expansion.edit.range.end, reply.input.utf8.count, "well past the star")
        XCTAssertEqual(expansion.cursorUTF8, reply.text.utf8.count)
        XCTAssertTrue(reply.text.hasPrefix("Fix issue\n- check CI\n  - twice\n- assertion failed"))
    }

    func testBobsRefusalsAreNotExpansions() throws {
        for (name, caret, notices) in [
            ("empty", 15, ["Clipboard empty. Copy text and retype the star."]),
            ("refused", 10, ["`%c` may appear once per line"]),
            ("literal", 9, []),
        ] {
            let reply = try rewrite(name)
            XCTAssertNil(
                CaptureClipExpansion(response: reply, draft: reply.input, caretUTF8: caret), name)
            XCTAssertEqual(reply.notices, notices, name)
        }
    }

    func testAReplyMustMatchItsRuleDraftAndCaret() throws {
        let good = try rewrite("bullets")
        let draft = good.input
        XCTAssertNotNil(CaptureClipExpansion(response: good, draft: draft, caretUTF8: 13))

        for (label, response) in [
            ("not ok", copy(good, ok: false)),
            ("other rule", copy(good, rule: "expand_sigil_alias")),
            ("no rule", copy(good, rule: nil)),
            ("no cursor", copy(good, cursor: nil)),
            ("cursor past the end", copy(good, cursor: 78)),
            ("negative cursor", copy(good, cursor: .min)),
            ("no edit", copy(good, edits: [])),
            ("edit does not make the text", copy(good, text: good.text + "!")),
        ] {
            XCTAssertNil(
                CaptureClipExpansion(response: response, draft: draft, caretUTF8: 13), label)
        }
        XCTAssertNil(CaptureClipExpansion(response: good, draft: draft + " ", caretUTF8: 13))
        for caret in [9, 14, -1, Int.max] {
            XCTAssertNil(
                CaptureClipExpansion(response: good, draft: draft, caretUTF8: caret), "\(caret)")
        }
    }

    // MARK: - The menu

    func testOnlyTheExpandNowRowAsksForTheRewrite() throws {
        for (name, tokens) in [("menu", ["%c", "%c!", "%c*"]), ("menu-star", ["%c*"])] {
            let menu = try JSONDecoder().decode(
                CaptureCompletionResponse.self, from: fixture(name))
            XCTAssertEqual(menu.candidates.map(\.token), tokens, name)
            XCTAssertEqual(
                menu.candidates.map { $0.recordContinuation?.rewrite ?? false },
                tokens.map { $0 == "%c*" }, name)
            XCTAssertEqual(menu.candidates.last?.recordContinuation?.cursor, 13, name)
        }
    }

    func testAContinuationWithoutTheFieldIsNotARewrite() throws {
        for json in [
            #"{"cursor":4}"#, #"{"cursor":4,"rewrite":false}"#, #"{"cursor":4,"rewrite":"yes"}"#,
        ] {
            let continuation = try JSONDecoder().decode(
                CaptureRecordContinuation.self, from: Data(json.utf8))
            XCTAssertEqual(continuation, CaptureRecordContinuation(cursor: 4), json)
        }
    }

    // MARK: - The request

    func testExpandingSendsTheFlagOnceAndOrdinaryRewritesNeverDo() async throws {
        let record = FileManager.default.temporaryDirectory
            .appendingPathComponent("clip-expand-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: record) }
        let client = client(["FAKE_BOB_CLIP_EXPAND": "1", "FAKE_BOB_RECORD_PATH": record.path])

        let reply = try await client.captureExpandClip("Fix issue %c*", cursor: 13)
        XCTAssertEqual(reply, try rewrite("bullets"))
        _ = try await client.captureRewrite("Fix issue %c*", cursor: 13)

        let calls = try String(contentsOf: record, encoding: .utf8)
            .split(separator: "\n").filter { $0.hasPrefix("argv=") }
        XCTAssertEqual(
            calls,
            [
                "argv=capture-rewrite --cursor 13 --expand-clip --format json -- Fix issue %c*",
                "argv=capture-rewrite --cursor 13 --format json -- Fix issue %c*",
            ])
    }

    func testAnOlderBobIsNamedAsOne() async {
        do {
            _ = try await client(["FAKE_BOB_CLIP_EXPAND": "old"])
                .captureExpandClip("Fix issue %c*", cursor: 13)
            XCTFail("an older bob rejects the flag")
        } catch BobClientError.unsupportedOption(let option) {
            XCTAssertEqual(option, "--expand-clip")
        } catch {
            XCTFail("\(error)")
        }
    }

    // MARK: - Helpers

    private func split(_ marked: String) -> (String, Int) {
        let caret = marked.utf8.firstIndex(of: UInt8(ascii: "|"))!
        return (
            marked.replacingOccurrences(of: "|", with: ""),
            marked.utf8.distance(from: marked.utf8.startIndex, to: caret)
        )
    }

    private func copy(
        _ reply: CaptureRewriteResponse, ok: Bool = true, text: String? = nil,
        cursor: Int? = 77, rule: String? = CaptureClipExpansion.rule,
        edits: [CaptureRewriteEdit]? = nil
    ) -> CaptureRewriteResponse {
        CaptureRewriteResponse(
            ok: ok, schemaVersion: 1, input: reply.input, text: text ?? reply.text, changed: true,
            cursor: cursor, rule: rule, edits: edits ?? reply.edits)
    }

    private var fixtures: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures")
    }

    private func fixture(_ name: String) throws -> Data {
        try Data(contentsOf: fixtures.appendingPathComponent("clip-expand-\(name).json"))
    }

    private func rewrite(_ name: String) throws -> CaptureRewriteResponse {
        try JSONDecoder().decode(CaptureRewriteResponse.self, from: fixture(name))
    }

    private func client(_ environment: [String: String]) -> BobProcessClient {
        BobProcessClient(
            executablePath: fixtures.appendingPathComponent("fake-bob").path,
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"].merging(environment) { $1 })
    }
}
