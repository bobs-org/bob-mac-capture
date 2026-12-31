import Foundation
import XCTest

@testable import CaptureCore

/// The recorded calls come from `Scripts/generate-task-duplicate-fixtures.sh`.
final class CaptureTaskDuplicateTests: XCTestCase {
    private struct Recorded {
        let name: String
        let note: String
        let ref: String
        let line: Int
        let draft: String
        let exit: Int32
        let reply: String

        func decode(_ other: String? = nil, exit status: Int32? = nil) throws
            -> CaptureTaskDuplicateResponse
        {
            let result = BobProcessResult(
                generation: 1, command: ["bob", "capture-draft"], exitStatus: status ?? exit,
                stdout: other ?? reply, stderr: ""
            )
            return try CaptureTaskDuplicateResponse.decode(
                result, notePath: note, ref: ref, draft: draft, using: JSONDecoder()
            )
        }

        func copy() throws -> CaptureTaskDuplicate {
            switch try decode() {
            case .success(let copy): return copy
            case .refusal(let refusal): throw BobClientError.unsupportedOption(refusal.message)
            }
        }

        /// The draft with the copy in it, and the text before the new caret.
        func placed() throws -> (draft: String, toCaret: String) {
            let copy = try copy()
            let text = NSMutableString(string: draft)
            text.insert(copy.insertion, at: copy.location)
            return (text as String, text.substring(to: copy.caret))
        }
    }

    private static let fixtures = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures")

    private func recorded() throws -> [String: Recorded] {
        let url = Self.fixtures.appendingPathComponent("task-duplicate-replies.tsv")
        let lines = String(decoding: try Data(contentsOf: url), as: UTF8.self)
            .split(separator: "\n")
        let calls = try lines.map { line in
            let columns = line.split(separator: "\t").map(String.init)
            XCTAssertEqual(columns.count, 7)
            return Recorded(
                name: columns[0], note: columns[1], ref: columns[2],
                line: try XCTUnwrap(Int(columns[3])),
                draft: try JSONDecoder().decode(String.self, from: Data(columns[4].utf8)),
                exit: try XCTUnwrap(Int32(columns[5])), reply: columns[6]
            )
        }
        return Dictionary(uniqueKeysWithValues: calls.map { ($0.name, $0) })
    }

    private func call(_ name: String) throws -> Recorded {
        try XCTUnwrap(try recorded()[name], name)
    }

    private func client(_ overrides: [String: String] = [:]) -> BobProcessClient {
        BobProcessClient(
            executablePath: Self.fixtures.appendingPathComponent("fake-bob").path,
            environment: ["HOME": NSTemporaryDirectory(), "PATH": "/usr/bin:/bin"]
                .merging(overrides) { _, value in value }
        )
    }

    // MARK: - Replies

    func testEveryRecordedCopyOnlyAddsTextAndEndsAtItsTitle() throws {
        for call in try recorded().values where call.exit == 0 {
            let copy = try call.copy()
            let placed = try call.placed()
            let removed = NSMutableString(string: placed.draft)
            removed.deleteCharacters(
                in: NSRange(location: copy.location, length: copy.insertion.utf16.count))
            XCTAssertTrue(
                (removed as String).utf8.elementsEqual(call.draft.utf8), call.name)
            let title = call.name.contains("parser") || call.name == "notes"
                ? "Fix the parser" : call.name == "closed" ? "Paint the fence" : "Water the plants"
            XCTAssertTrue(placed.toCaret.hasSuffix(title), call.name)
        }
    }

    func testCopiesLandOnTheirOwnLinesWithEveryLineBreak() throws {
        let expected = [
            "empty": "Water the plants",
            "again": "Water the plants\n\nWater the plants",
            "one-line": "Buy milk\n\nWater the plants",
            "selection": "Buy milk\n- Two liters\n\nWater the plants\n\nCall Ana 🧭",
            "emoji": "Ship 🧪\n\nWater the plants",
            "lf": "Caf\u{e9} 🧪\n\nWater the plants\n\nGo 🧭",
            "crlf": "Caf\u{e9} 🧪\n\nWater the plants\r\n\r\nGo 🧭",
            "cr": "Caf\u{e9} 🧪\n\nWater the plants\r\rGo 🧭",
            "lf-gap": "Caf\u{e9} 🧪\n\nWater the plants\n\nGo 🧭",
            "crlf-end": "Caf\u{e9} 🧪\r\n\r\nWater the plants",
            "cr-end": "Caf\u{e9} 🧪\r\rWater the plants",
            "spaces": "   \nWater the plants",
        ]
        for (name, draft) in expected {
            let placed = try call(name).placed().draft
            XCTAssertTrue(placed.utf8.elementsEqual(draft.utf8), "\(name): \(placed.debugDescription)")
        }
    }

    func testNoticesAndTheResolvedOriginalComeFromBob() throws {
        XCTAssertEqual(try call("notes").copy().notices, ["Left out 1 subtask"])
        XCTAssertEqual(try call("empty").copy().notices, [])
        XCTAssertEqual(try call("empty").copy().original, "work.md:12:75631799")
        // The task moved down a line after it was listed as line 12.
        XCTAssertEqual(try call("moved").copy().original, "work.md:13:75631799")
    }

    func testRefusalsKeepBobsWords() throws {
        XCTAssertEqual(
            try call("changed").decode(),
            .refusal(
                CaptureTaskDuplicateRefusal(
                    code: CaptureTaskDuplicate.taskChangedCode,
                    message: "That task changed. Pick it again."))
        )
        XCTAssertEqual(
            try call("refused").decode(),
            .refusal(
                CaptureTaskDuplicateRefusal(
                    code: "draft_would_change",
                    message: "Finish the `@@` home on line 1 first."))
        )
    }

    func testUnknownKeysAreIgnored() throws {
        let call = try call("one-line")
        let reply = call.reply.replacingOccurrences(
            of: #""ok":true"#, with: #""ok":true,"later":{"added":[1]}"#)
        XCTAssertNotEqual(reply, call.reply)
        XCTAssertEqual(try call.decode(reply), try call.decode())
    }

    func testAnythingButAPlainInsertionIsRejected() throws {
        let call = try call("one-line")
        func assertRejected(
            _ old: String, _ new: String, exit: Int32 = 0, line: UInt = #line
        ) {
            let reply = call.reply.replacingOccurrences(of: old, with: new)
            XCTAssertNotEqual(reply, call.reply, line: line)
            XCTAssertThrowsError(try call.decode(reply, exit: exit), line: line)
        }
        let insert = #""text":"\n\nWater the plants""#
        let text = #""text":"Water the plants"}"#
        // A line the draft lacks.
        assertRejected(#""after_line":1"#, #""after_line":0"#)
        assertRejected(#""after_line":1"#, #""after_line":2"#)
        // A caret on any other line.
        assertRejected(#""caret_line":3"#, #""caret_line":1"#)
        assertRejected(#""caret_line":3"#, #""caret_line":4"#)
        assertRejected(#""line":12"#, #""line":0"#)
        // Words around the copy, a missing copy, or one on the typed line.
        assertRejected(insert, #""text":"\n\n- Water the plants""#)
        assertRejected(insert, #""text":"\n\nWater the plants\n more""#)
        assertRejected(insert, #""text":"\n\n""#)
        assertRejected(insert, #""text":"Water the plants""#)
        assertRejected(text, #""text":""}"#)
        assertRejected(text, #""text":"\nWater the plants"}"#)
        assertRejected(#""notices":[],"#, "")
        assertRejected(#""schema_version":1"#, #""schema_version":2"#)
        assertRejected(#""ok":true"#, #""ok":false"#)
        XCTAssertThrowsError(try call.decode(exit: 1))
        XCTAssertThrowsError(try call.decode(exit: 2))
        XCTAssertThrowsError(try call.decode("", exit: 0))
        let refused = try self.call("refused")
        XCTAssertThrowsError(try refused.decode(exit: 0))
        XCTAssertThrowsError(try refused.decode(exit: 3))
    }

    // MARK: - Line numbers

    func testLineNumbersCountEveryKindOfBreak() {
        for (separator, name) in [("\n", "LF"), ("\r\n", "CRLF"), ("\r", "CR")] {
            let draft = "Caf\u{e9} 🧪" + separator + separator + "e\u{301}"
            let width = separator.utf16.count
            XCTAssertEqual(CaptureDraftLines.number(at: 0, in: draft), 1, name)
            XCTAssertEqual(CaptureDraftLines.number(at: 7, in: draft), 1, name)
            XCTAssertEqual(CaptureDraftLines.number(at: 7 + width, in: draft), 2, name)
            XCTAssertEqual(CaptureDraftLines.number(at: 7 + 2 * width, in: draft), 3, name)
            XCTAssertEqual(CaptureDraftLines.number(at: 9 + 2 * width, in: draft), 3, name)
            XCTAssertEqual(CaptureDraftLines.utf16Range(ofLine: 1, in: draft), 0..<7, name)
            XCTAssertEqual(
                CaptureDraftLines.utf16Range(ofLine: 2, in: draft), (7 + width)..<(7 + width), name)
            XCTAssertEqual(
                CaptureDraftLines.utf16Range(ofLine: 3, in: draft),
                (7 + 2 * width)..<(9 + 2 * width), name)
            XCTAssertNil(CaptureDraftLines.utf16Range(ofLine: 4, in: draft), name)
        }
        XCTAssertEqual(CaptureDraftLines.number(at: 0, in: ""), 1)
        XCTAssertEqual(CaptureDraftLines.number(at: 2, in: "a\n"), 2)
        XCTAssertEqual(CaptureDraftLines.utf16Range(ofLine: 2, in: "a\n"), 2..<2)
        XCTAssertNil(CaptureDraftLines.utf16Range(ofLine: 0, in: "a"))
    }

    // MARK: - Client

    func testClientSendsTheTaskTheLineAndTheDraft() async throws {
        let record = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: record) }
        let bob = client(["FAKE_BOB_RECORD_PATH": record.path])
        let selection = try call("selection")
        let reply = try await bob.taskDuplicate(
            notePath: selection.note, ref: selection.ref, draft: selection.draft,
            line: selection.line)
        XCTAssertEqual(reply, try selection.decode())
        let calls = try String(contentsOf: record, encoding: .utf8)
        XCTAssertTrue(
            calls.contains(
                "argv=capture-draft --format json --note work.md --task-ref 12:75631799 "
                    + "--at 2 -- Buy milk\n- Two liters\n\nCall Ana 🧭\n"))

        _ = try await bob.captureRelated(
            "Water the plants", excluding: ["work.md:12:75631799", "a.md:3:00000000"])
        XCTAssertTrue(
            try String(contentsOf: record, encoding: .utf8).contains(
                "argv=capture-related --format json --exclude work.md:12:75631799 "
                    + "--exclude a.md:3:00000000 -- Water the plants\n"))
    }

    func testOldBobIsRememberedUntilTheExecutableChanges() async throws {
        for kind in ["command", "option"] {
            let record = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: record) }
            let bob = client([
                "FAKE_BOB_RECORD_PATH": record.path, "FAKE_BOB_DUPLICATE_UNSUPPORTED": kind,
            ])
            func calls() -> Int {
                ((try? String(contentsOf: record, encoding: .utf8)) ?? "")
                    .components(separatedBy: "argv=capture-draft").count - 1
            }
            func assertOld() async {
                do {
                    _ = try await bob.taskDuplicate(
                        notePath: "work.md", ref: "12:75631799", draft: "", line: 1)
                    XCTFail("Expected an upgrade error")
                } catch {
                    XCTAssertEqual(
                        CaptureTaskDuplicate.failureText(for: error),
                        CaptureTaskDuplicate.unsupportedText)
                }
            }
            bob.identityTokenProvider = { "old" }
            await assertOld()
            await assertOld()
            XCTAssertEqual(calls(), 1, kind)
            bob.identityTokenProvider = { "new" }
            await assertOld()
            XCTAssertEqual(calls(), 2, kind)
        }
    }

    func testOtherFailuresAreNotRemembered() async throws {
        let bob = client(["FAKE_BOB_DUPLICATE_STDOUT": "{}"])
        for _ in 0..<2 {
            do {
                _ = try await bob.taskDuplicate(
                    notePath: "work.md", ref: "12:75631799", draft: "", line: 1)
                XCTFail("Expected a malformed reply")
            } catch {
                guard case BobClientError.malformedJSON = error else {
                    return XCTFail("\(error)")
                }
                XCTAssertEqual(
                    CaptureTaskDuplicate.failureText(for: error),
                    "Bob couldn't copy that task. Try again.")
            }
        }
        XCTAssertEqual(
            CaptureTaskDuplicate.failureText(
                for: BobClientError.timedOut(command: ["bob"], seconds: 3)),
            "Bob took too long to copy that task. Try again.")
    }

    // MARK: - Exclusions

    func testExclusionsFollowUndoAndRedo() {
        var copies = CaptureDuplicateExclusions()
        copies.follow("anything")
        XCTAssertEqual(copies.active, [])
        copies.record("a.md:1:aa", before: "", after: "A")
        XCTAssertEqual(copies.active, [], "Not until the draft holds the copy")
        copies.follow("A")
        XCTAssertEqual(copies.active, ["a.md:1:aa"])
        copies.record("b.md:2:bb", before: "A", after: "A\n\nB")
        copies.follow("A\n\nB")
        copies.follow("A\n\nB!")
        XCTAssertEqual(copies.active, ["a.md:1:aa", "b.md:2:bb"])
        copies.follow("A\n\nB")
        copies.follow("A")
        XCTAssertEqual(copies.active, ["a.md:1:aa"])
        copies.follow("")
        XCTAssertEqual(copies.active, [])
        copies.follow("A")
        XCTAssertEqual(copies.active, ["a.md:1:aa"], "Redo from an empty draft")
        copies.follow("A\n\nB")
        XCTAssertEqual(copies.active, ["a.md:1:aa", "b.md:2:bb"])
    }

    func testAnEmptiedDraftKeepsNothingUnlessUndoBringsItBack() {
        var copies = CaptureDuplicateExclusions()
        copies.record("a.md:1:aa", before: "x", after: "x\n\nA")
        copies.follow("x\n\nA")
        copies.follow("x\n\nA more")
        copies.follow("")
        XCTAssertEqual(copies.active, [])
        copies.follow("x\n\nA more")
        XCTAssertEqual(copies.active, ["a.md:1:aa"])
        copies.follow("")
        copies.follow("n")
        copies.follow("new")
        XCTAssertEqual(copies.active, [])
        copies.reset()
        copies.follow("x\n\nA")
        XCTAssertEqual(copies.active, [], "A stashed or captured draft starts over")
    }

    func testExclusionsOutliveOneItemThatLeavesTheDraft() {
        var whole = CaptureDuplicateExclusions()
        whole.record("b.md:2:bb", before: "A", after: "A\n\nB")
        whole.follow("A\n\nB")
        whole.follow("A\n\nB!")

        // The other item is sent, and the edited copy stays.
        var copies = whole
        copies.follow("A")
        copies.follow("")
        copies.reset()
        copies.restore(whole)
        copies.follow("B!")
        XCTAssertEqual(copies.active, ["b.md:2:bb"])

        // The copy is sent, and the draft from before it stays.
        copies = whole
        copies.follow("B!")
        copies.reset()
        copies.restore(whole)
        copies.follow("A")
        XCTAssertEqual(copies.active, [])

        // Nothing is sent, and the item alone got a copy of its own.
        copies = whole
        copies.follow("A")
        XCTAssertEqual(copies.active, [])
        copies.record("c.md:3:cc", before: "A", after: "A\n\nC")
        copies.follow("A\n\nC")
        copies.restore(whole)
        copies.follow("A\n\nC\n\nB!")
        XCTAssertEqual(copies.active, ["b.md:2:bb", "c.md:3:cc"])
    }

    func testExclusionsDropAFailedEditAndRepeatNoOriginal() {
        var copies = CaptureDuplicateExclusions()
        copies.record("a.md:1:aa", before: "", after: "A")
        copies.forgetLast()
        copies.follow("A")
        XCTAssertEqual(copies.active, [])
        copies.reset()
        copies.record("a.md:1:aa", before: "", after: "A")
        copies.follow("A")
        copies.record("a.md:1:aa", before: "A", after: "A\n\nA")
        copies.follow("A\n\nA")
        XCTAssertEqual(copies.active, ["a.md:1:aa"])
        // One letter, two spellings: only the exact draft counts.
        copies.reset()
        copies.record("a.md:1:aa", before: "", after: "Caf\u{e9}")
        copies.follow("Cafe\u{301}")
        XCTAssertEqual(copies.active, [])
    }
}
