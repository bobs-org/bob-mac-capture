import Foundation
import XCTest

@testable import CaptureCore

/// Bob's `%sa` reply above a note, and the keys that follow it. The replies are
/// recorded from a real Bob by `Scripts/generate-sase-block-fixtures.sh`.
final class SaseShortcutTests: XCTestCase {
    private let head = "Fix @work:demo %o:agent "
    private let note = "\n- detail"

    // MARK: - Bob's replies

    func testThreeExpansionsKeepTheNoteAndTheOlderSpace() throws {
        // fixture, text after the marker, inserted bytes, caret, stops for the menu
        let cases: [(String, String, String, Int, Bool)] = [
            ("one-rewrite-note", "%sase: \n- detail", "se: ", 31, false),
            ("one-rewrite-space", "%sase: \n- detail", "se:", 31, false),
            ("two-rewrite-note", "%sase:\n- detail", "se:", 30, true),
            ("two-rewrite-space", "%sase: \n- detail", "se:", 30, true),
            ("one-rewrite-crlf", "%sase: \r\n- detail", "se: ", 31, false),
            ("two-rewrite-crlf", "%sase:\r\n- detail", "se:", 30, true),
        ]
        for (name, tail, inserted, caret, menu) in cases {
            let reply = try rewrite(name)
            let expansion = try XCTUnwrap(expand(reply, 27), name)
            XCTAssertEqual(expansion.draft, head + tail, name)
            XCTAssertEqual(expansion.caretUTF8, caret, name)
            XCTAssertEqual(expansion.opensMachineMenu, menu, name)
            XCTAssertEqual(text(expansion.inserted, in: expansion.draft), inserted, name)

            let back = try XCTUnwrap(expansion.backspaceEdit, name)
            XCTAssertEqual(back.draft, reply.input, name)
            XCTAssertEqual(back.caretUTF8, 27, name)
            XCTAssertEqual(apply(back, to: expansion.draft), reply.input, name)
        }
    }

    func testUnicodeOffsetsStayInBytes() throws {
        for (name, caret) in [("one-rewrite-unicode", 29), ("two-rewrite-unicode", 28)] {
            let reply = try rewrite(name)
            let expansion = try XCTUnwrap(expand(reply, 25), name)
            XCTAssertEqual(expansion.caretUTF8, caret, name)
            XCTAssertTrue(expansion.draft.hasSuffix("\n- détail"), name)
            XCTAssertEqual(expansion.backspaceEdit?.draft, reply.input, name)
        }
    }

    func testBobsRefusalsAreNotExpansions() throws {
        for (name, caret) in [
            ("two-spaces", 27), ("mid-token", 27), ("open-route", 9), ("open-task", 10),
        ] {
            let reply = try rewrite("one-rewrite-decline-\(name)")
            XCTAssertFalse(reply.changed, name)
            XCTAssertNil(expand(reply, caret), name)
        }
    }

    func testARepliedEditMustBeExactlyTheShortcut() throws {
        let good = try rewrite("one-rewrite-space")
        XCTAssertNotNil(expand(good, 27))
        XCTAssertNil(expand(good, 26), "another caret")
        XCTAssertNil(
            SaseDirectiveExpansion(response: good, draft: good.input + "!", caretUTF8: 27),
            "a newer draft")

        func altered(
            text: String? = nil, cursor: Int? = 31, rule: String = "expand_sase_directive",
            edits: [CaptureRewriteEdit]? = nil
        ) -> CaptureRewriteResponse {
            CaptureRewriteResponse(
                ok: true, schemaVersion: 1, input: good.input, text: text ?? good.text,
                changed: true, cursor: cursor, rule: rule, edits: edits ?? good.edits)
        }
        XCTAssertNotNil(expand(altered(), 27))
        XCTAssertNil(expand(altered(rule: "expand_sigil_alias"), 27))
        XCTAssertNil(expand(altered(text: good.text + " "), 27))
        for cursor in [nil, 27, 29, 32, 99] {
            XCTAssertNil(expand(altered(cursor: cursor), 27), "\(cursor ?? -1)")
        }
        XCTAssertNil(expand(altered(edits: []), 27))
        XCTAssertNil(expand(altered(edits: good.edits + good.edits), 27))

        // `se:` may cross a Space only when one is there.
        let slot = try rewrite("two-rewrite-note")
        XCTAssertNil(
            expand(
                CaptureRewriteResponse(
                    ok: true, schemaVersion: 1, input: slot.input, text: slot.text,
                    changed: true, cursor: 31, rule: slot.rule, edits: slot.edits), 27))
    }

    func testAFailedReplyIsNotAnExpansion() throws {
        for name in Self.expansions {
            XCTAssertNotNil(expand(try altered(name) { _ in }, 27), name)
            XCTAssertNil(expand(try altered(name) { $0["ok"] = false }, 27), name)
            XCTAssertNil(expand(try altered(name) { $0["changed"] = false }, 27), name)
        }
    }

    func testOnlyTheEditThatFitsTheOlderSpaceIsAccepted() throws {
        // What follows `%sa`, the inserted bytes, and the carets each allows.
        let cases: [(after: String, inserted: String, carets: Set<Int>)] = [
            (note, "se: ", [31]), ("\r" + note, "se: ", [31]), ("", "se: ", [31]),
            (note, "se:", [30]), ("\r" + note, "se:", [30]), ("", "se:", [30]),
            (" " + note, "se:", [30, 31]), (" \r" + note, "se:", [30, 31]), (" ", "se:", [30, 31]),
            // A second separator, or an edit that is not at the line's end.
            (" " + note, "se: ", []), (" \r" + note, "se: ", []), (" ", "se: ", []),
            ("  " + note, "se:", []), ("  " + note, "se: ", []), ("x", "se: ", []),
            (" x", "se:", []), (note, "se", []), (note, "se:  ", []), (note, "", []),
        ]
        for (after, inserted, carets) in cases {
            for cursor in 26...33 {
                let label = "\(after.debugDescription) + \(inserted.debugDescription) @ \(cursor)"
                let reply = CaptureRewriteResponse(
                    ok: true, schemaVersion: 1, input: head + "%sa" + after,
                    text: head + "%sa" + inserted + after, changed: true, cursor: cursor,
                    rule: "expand_sase_directive",
                    edits: [
                        CaptureRewriteEdit(
                            range: CaptureRange(start: 27, end: 27), replacement: inserted)
                    ])
                let expansion = expand(reply, 27)
                XCTAssertEqual(expansion != nil, carets.contains(cursor), label)
                guard let expansion else { continue }
                XCTAssertEqual(expansion.caretUTF8, cursor, label)
                XCTAssertEqual(expansion.opensMachineMenu, cursor == 30, label)
                XCTAssertTrue(expansion.draft.hasSuffix(after), label)
                XCTAssertEqual(expansion.backspaceEdit?.draft, reply.input, label)
            }
        }
    }

    func testASecondSeparatorInTheRecordedReplyIsRejected() throws {
        // The bytes rebuild and the cursor is 31, but two spaces would follow.
        let reply = try altered("one-rewrite-space") {
            $0["edits"] = [["range": ["start": 27, "end": 27], "replacement": "se: "]]
            $0["text"] = self.head + "%sase:  " + self.note
        }
        XCTAssertEqual(reply.cursor, 31)
        XCTAssertEqual(reply.coveringEdit(in: reply.input), reply.edits.first)
        XCTAssertNil(expand(reply, 27))
    }

    func testAnyDecodedCursorIsComparedWithoutOverflow() throws {
        for name in Self.expansions {
            let good = try XCTUnwrap(try rewrite(name).cursor)
            for cursor in [
                Int.min, Int.min + 1, -1, 0, 26, 27, 28, 29, 32, 33, 1_000, Int.max - 1, Int.max,
            ] {
                let reply = try altered(name) { $0["cursor"] = cursor }
                XCTAssertEqual(reply.cursor, cursor, name)
                XCTAssertNil(expand(reply, 27), "\(name) \(cursor)")
            }
            XCTAssertNil(expand(try altered(name) { $0["cursor"] = nil }, 27), name)
            XCTAssertNotNil(expand(try altered(name) { $0["cursor"] = good }, 27), name)
        }
    }

    func testAnyTriggerOffsetIsCheckedBeforeItIsUsed() throws {
        let good = try rewrite("one-rewrite-space")
        for caret in [Int.min, Int.min + 2, -1, 0, 1, 2, 3, 26, 28, 1_000, Int.max] {
            XCTAssertNil(expand(good, caret), "\(caret)")
            let moved = try altered("one-rewrite-space") {
                $0["edits"] = [["range": ["start": caret, "end": caret], "replacement": "se:"]]
            }
            XCTAssertNil(expand(moved, caret), "edit at \(caret)")
            XCTAssertNil(expand(moved, 27), "edit at \(caret)")
        }
        // The shortest draft that can hold the trigger.
        let short = CaptureRewriteResponse(
            ok: true, schemaVersion: 1, input: "%sa", text: "%sase: ", changed: true, cursor: 7,
            rule: "expand_sase_directive",
            edits: [
                CaptureRewriteEdit(range: CaptureRange(start: 3, end: 3), replacement: "se: ")
            ])
        XCTAssertNotNil(expand(short, 3))
        XCTAssertNil(expand(short, 2))
    }

    // MARK: - The full spelling

    func testFullSpellingAboveANoteReconcilesInEveryLayout() throws {
        // fixture, after `%sase:`, after `%sase!`
        let cases = [
            ("one-rewrite-note", "%sase: \n- detail", 31, "%sase!\n- detail"),
            ("one-rewrite-space", "%sase: \n- detail", 31, "%sase! \n- detail"),
            ("two-rewrite-note", "%sase:\n- detail", 30, "%sase!\n- detail"),
            ("two-rewrite-space", "%sase: \n- detail", 30, "%sase! \n- detail"),
        ]
        for (name, colon, colonCaret, clear) in cases {
            let typed = try spell("se", from: try XCTUnwrap(expand(try rewrite(name), 27)))
            XCTAssertEqual(typed.caretUTF8, colonCaret + 2, name)
            XCTAssertNil(typed.backspaceEdit, name)

            guard case .reconcile(let edit, let next?) = typed.action(typed: ":") else {
                return XCTFail(name)
            }
            XCTAssertEqual(edit.draft, head + colon, name)
            XCTAssertEqual(edit.caretUTF8, colonCaret, name)
            XCTAssertEqual(apply(edit, to: typed.draft), edit.draft, name)
            XCTAssertTrue(next.matches(draft: edit.draft, caretUTF8: edit.caretUTF8), name)
            XCTAssertNil(next.backspaceEdit, "Backspace after the full spelling is ordinary")

            guard case .reconcile(let cleared, nil) = typed.action(typed: "!") else {
                return XCTFail(name)
            }
            XCTAssertEqual(cleared.draft, head + clear, name)
            XCTAssertEqual(cleared.caretUTF8, 30, name)
            XCTAssertEqual(apply(cleared, to: typed.draft), cleared.draft, name)
        }
    }

    func testOneRedundantSpaceIsAbsorbedAfterTheColonToo() throws {
        let start = try XCTUnwrap(expand(try rewrite("one-rewrite-note"), 27))
        XCTAssertEqual(start.action(typed: " "), .consume)
        guard case .reconcile(_, let next?) = try spell("se", from: start).action(typed: ":")
        else { return XCTFail("Expected the colon to reconcile") }
        XCTAssertEqual(next.action(typed: " "), .consume)
        // The spelling is over: these are recipe text, not another marker.
        for key in ["s", ":", "!", "#"] {
            guard case .insertPayload = next.action(typed: key) else { return XCTFail(key) }
        }
    }

    func testMachineSlotKeepsKeysForBobAndOneSeparator() throws {
        let bare = try XCTUnwrap(expand(try rewrite("two-rewrite-note"), 27))
        XCTAssertEqual(bare.action(typed: " "), .passThrough)
        let spaced = try XCTUnwrap(expand(try rewrite("two-rewrite-space"), 27))
        XCTAssertEqual(spaced.action(typed: " "), .moveCaret(caretUTF8: 31))
        for key in ["a", "p", "#", "!", ":"] {
            XCTAssertEqual(bare.action(typed: key), .passThrough, key)
            XCTAssertEqual(spaced.action(typed: key), .passThrough, key)
        }
        XCTAssertEqual(try spell("s", from: bare).action(typed: "p"), .passThrough)
    }

    func testOtherKeysBecomeRecipeTextWithoutLosingWhatWasTyped() throws {
        let start = try XCTUnwrap(expand(try rewrite("one-rewrite-note"), 27))
        for key in ["#", "!", "é", "/"] {
            guard case .insertPayload(let scope) = start.action(typed: key) else {
                return XCTFail(key)
            }
            let draft = head + "%sase: \(key)" + note
            XCTAssertTrue(scope.contains(caretUTF8: 31 + key.utf8.count, in: draft), key)
        }
        // `search` shares two letters with the marker and stays whole.
        let typed = try spell("se", from: start)
        XCTAssertEqual(typed.draft, head + "%sase: se" + note)
        guard case .insertPayload(let scope) = typed.action(typed: "a") else {
            return XCTFail("Expected recipe text")
        }
        XCTAssertTrue(scope.contains(caretUTF8: 37, in: head + "%sase: search" + note))
        for key in ["", "ab", "\u{F702}", "\t", "\u{1B}"] {
            XCTAssertEqual(start.action(typed: key), .passThrough, key.debugDescription)
        }
    }

    // MARK: - Whose caret it is

    func testInputScopeIsOneLineBetweenFixedText() throws {
        let draft = head + "%sase: " + note
        let scope = try XCTUnwrap(SasePayloadInputScope(draft: draft, start: 31, end: 31))
        XCTAssertTrue(scope.contains(caretUTF8: 31, in: draft))
        XCTAssertTrue(scope.contains(caretUTF8: 33, in: head + "%sase: #plan" + note))
        XCTAssertFalse(scope.contains(caretUTF8: 30, in: head + "%sase: #plan" + note))
        XCTAssertFalse(scope.contains(caretUTF8: 37, in: head + "%sase: #plan" + note))
        XCTAssertFalse(scope.contains(caretUTF8: 34, in: head + "%sase: #\nx" + note))
        XCTAssertFalse(scope.contains(caretUTF8: 33, in: head + "%sase: #plan\n- other"))
        XCTAssertFalse(scope.contains(caretUTF8: 33, in: "x" + head + "%sase: #plan" + note))
        XCTAssertFalse(scope.contains(caretUTF8: 31, in: head))
    }

    func testBobsLastRangesFollowAnEditInsideTheRecipe() throws {
        let empty = try parse("one-parse-empty")
        func owns(_ caret: Int, _ draft: String, _ last: CaptureParseResponse) -> Bool {
            SasePayload.ownsCaret(caretUTF8: caret, in: draft, lastParse: last)
        }
        XCTAssertTrue(owns(31, empty.input, empty))
        XCTAssertFalse(owns(5, empty.input, empty))
        XCTAssertTrue(owns(33, head + "%sase: #p" + note, empty))
        XCTAssertFalse(owns(5, head + "%sase: #p" + note, empty))

        let plan = try parse("one-parse-plan")
        XCTAssertTrue(owns(33, head + "%sase: #an" + note, plan), "a deletion")
        XCTAssertFalse(owns(33, head + "%sase: #\nplan" + note, plan), "a new line")
        // The next line, and text that only looks like a marker, stay ordinary.
        XCTAssertFalse(owns(46, plan.input + "x", plan))
        let clear = try parse("one-parse-clear")
        XCTAssertFalse(owns(30, clear.input, clear))
        let schedule = try parse("one-parse-schedule")
        XCTAssertFalse(owns(40, "Fix `%sase:` @work:demo %o:agent %s\n- detail", schedule))
    }

    func testTheMachineSlotIsNotRecipeText() throws {
        for (name, caret) in [("two-parse-slot", 30), ("two-parse-slot-space", 30)] {
            let slot = try parse(name)
            XCTAssertFalse(
                SasePayload.ownsCaret(caretUTF8: caret, in: slot.input, lastParse: slot), name)
            let typed = slot.input.replacingOccurrences(of: "%sase:", with: "%sase:p")
            XCTAssertFalse(
                SasePayload.ownsCaret(caretUTF8: caret + 1, in: typed, lastParse: slot), name)
        }
        let spaced = try parse("two-parse-slot-space")
        XCTAssertTrue(SasePayload.ownsCaret(caretUTF8: 31, in: spaced.input, lastParse: spaced))
    }

    // MARK: - Helpers

    private static let expansions = [
        "one-rewrite-note", "one-rewrite-space", "one-rewrite-crlf",
        "two-rewrite-note", "two-rewrite-space", "two-rewrite-crlf",
    ]

    /// A copy of a recorded reply with some of its JSON changed.
    private func altered(
        _ name: String, _ change: (inout [String: Any]) -> Void
    ) throws -> CaptureRewriteResponse {
        var reply = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: fixture(name)) as? [String: Any])
        change(&reply)
        return try JSONDecoder().decode(
            CaptureRewriteResponse.self, from: JSONSerialization.data(withJSONObject: reply))
    }

    private func expand(
        _ reply: CaptureRewriteResponse, _ caret: Int
    ) -> SaseDirectiveExpansion? {
        SaseDirectiveExpansion(response: reply, draft: reply.input, caretUTF8: caret)
    }

    private func spell(
        _ letters: String, from start: SaseDirectiveExpansion
    ) throws -> SaseDirectiveExpansion {
        try letters.reduce(start) { expansion, letter in
            guard case .extendSpelling(let next) = expansion.action(typed: String(letter)) else {
                throw CocoaError(.featureUnsupported)
            }
            return next
        }
    }

    private func text(_ range: CaptureRange, in draft: String) -> String? {
        stringRange(in: draft, byteRange: range).map { String(draft[$0]) }
    }

    /// What a native text view does with the same edit.
    private func apply(_ edit: SaseDirectiveExpansion.Edit, to draft: String) -> String? {
        utf16Range(in: draft, byteRange: edit.range).map {
            (draft as NSString).replacingCharacters(in: $0, with: edit.replacement)
        }
    }

    private func rewrite(_ name: String) throws -> CaptureRewriteResponse {
        try JSONDecoder().decode(CaptureRewriteResponse.self, from: fixture(name))
    }

    private func parse(_ name: String) throws -> CaptureParseResponse {
        try JSONDecoder().decode(CaptureParseResponse.self, from: fixture(name))
    }

    private func fixture(_ name: String) throws -> Data {
        try Data(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("Fixtures/sase-shortcut/\(name).json"))
    }
}
