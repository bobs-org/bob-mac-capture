import Foundation
import XCTest

@testable import CaptureCore

/// Which byte the app asks `bob capture-complete` about. The `block-id-prompt-*`
/// fixtures are real answers recorded by
/// `Scripts/generate-block-id-prompt-fixtures.sh`.
final class CaptureCompletionCursorTests: XCTestCase {
    func testAnEmptyBlockIDIsAskedForAtTheCaret() throws {
        // Fixture, the need the panel reports, and the caret after `^` or `:`.
        let cases: [(stem: String, need: CapturePickerNeed, caret: Int, context: String)] = [
            ("caret", .blockID, 23, "task_block_id"),
            ("caret-related", .blockID, 23, "task_block_id"),
            ("colon-related", .pomodoroID, 23, "pomodoro_block_id"),
            ("recipe-colon", .pomodoroID, 23, "pomodoro_block_id"),
            ("caret-relating", .relationTarget, 23, "task_block_id"),
            ("below-parent", .taskParent, 34, "task_block_id"),
            ("below-name", .blockID, 39, "task_block_id"),
            ("bullet", .blockID, 24, "project_task_block_id"),
        ]
        for (stem, need, caret, context) in cases {
            let parse = try parse(stem)
            XCTAssertTrue(
                CaptureCompletionCursor.asksAtCaret(in: parse, caretUTF8: caret), stem)
            XCTAssertNil(
                CaptureCompletionCursor.tokenStart(in: parse, caretUTF8: caret, need: need), stem)

            let answer = try completion(stem, at: caret)
            XCTAssertEqual(answer.context, context, stem)
            XCTAssertEqual(answer.replacement, CaptureRange(start: caret, end: caret), stem)
            XCTAssertEqual(answer.blockID?.intent, .new, stem)
            XCTAssertEqual(
                answer.blockID?.suggestions, [stem == "bullet" ? "hi" : "answer-gate"], stem)

            // One byte earlier Bob answers for the note name, or not at all.
            let early = try completion(stem, at: caret - 1)
            XCTAssertEqual(early.context, stem == "bullet" ? nil : "route", stem)
            XCTAssertNil(early.blockID, stem)
        }
    }

    func testNestedRequirementUsesItsOwnLineBetweenNamedRows() throws {
        let draft = try parse("nested-list")
        let caret = 56
        XCTAssertEqual(draft.needs, ["block_id"])
        XCTAssertTrue(CaptureCompletionCursor.asksAtCaret(in: draft, caretUTF8: caret))
        let answer = try completion("nested-list", at: caret)
        let field = try XCTUnwrap(answer.blockID)
        XCTAssertEqual(answer.context, "project_task_block_id")
        XCTAssertEqual(field.ownerLine, 3)
        XCTAssertEqual(field.markerLine(in: draft.input), field.ownerLine)
        XCTAssertEqual(field.body, "Accept an empty file")
        let id = try XCTUnwrap(field.suggestions.first)
        XCTAssertEqual(id, "accept-empty")
        let splice = try XCTUnwrap(field.splice)
        XCTAssertEqual(splice, CaptureBlockIDSplice(range: CaptureRange(start: caret, end: caret)))
        let edit = try XCTUnwrap(splice.applied(id: id, to: draft.input))
        XCTAssertEqual(edit.caret, caret + id.utf8.count)
        XCTAssertEqual(
            edit.draft,
            "@file\n- Ship import ^ship\n  - [ ] Accept an empty file ^accept-empty"
                + "\n  - Why ^why\n- Write docs ^docs")
    }

    func testAnotherTokenOfTheSameDraftKeepsItsWholePool() throws {
        let relating = try parse("caret-relating")
        XCTAssertFalse(CaptureCompletionCursor.asksAtCaret(in: relating, caretUTF8: 27))
        XCTAssertEqual(
            CaptureCompletionCursor.tokenStart(in: relating, caretUTF8: 27, need: .relationTarget),
            24)
        let pool = try completion("caret-relating", at: 24)
        XCTAssertEqual(pool.context, "relation_to")
        XCTAssertEqual(pool.query, "")
        XCTAssertEqual(pool.replacement, CaptureRange(start: 24, end: 27))

        // The first item still picks its parent task.
        let below = try parse("below-parent")
        XCTAssertFalse(CaptureCompletionCursor.asksAtCaret(in: below, caretUTF8: 9))
        XCTAssertEqual(
            CaptureCompletionCursor.tokenStart(in: below, caretUTF8: 9, need: .taskParent), 6)
    }

    func testARelationBeforeARecipeAsksAtItsOwnStart() throws {
        let parse = try parse("recipe-relating")
        XCTAssertFalse(CaptureCompletionCursor.asksAtCaret(in: parse, caretUTF8: 26))
        XCTAssertEqual(
            CaptureCompletionCursor.tokenStart(in: parse, caretUTF8: 26, need: .relationTarget),
            23)
        for (cursor, query) in [(23, ""), (26, "ta")] {
            let answer = try completion("recipe-relating", at: cursor)
            XCTAssertEqual(answer.context, "relation_to")
            XCTAssertEqual(answer.query, query)
            XCTAssertEqual(answer.replacement, CaptureRange(start: 23, end: 26))
            XCTAssertTrue(
                answer.candidates.contains { $0.replacement == "~tasks:target" }, "\(cursor)")
        }
    }

    func testPickersStillAskWhereTheirTokenStarts() throws {
        for (stem, need, caret, start) in [
            ("merge-in", CapturePickerNeed.mergeInSource, 14, 11), ("link", .taskLink, 3, 0),
        ] {
            let parse = try parse(stem)
            XCTAssertFalse(CaptureCompletionCursor.asksAtCaret(in: parse, caretUTF8: caret), stem)
            XCTAssertEqual(
                CaptureCompletionCursor.tokenStart(in: parse, caretUTF8: caret, need: need), start,
                stem)
            XCTAssertEqual(
                try completion(stem, at: start).replacement, CaptureRange(start: start, end: caret),
                stem)
        }
    }

    func testAPlaceholderAwayFromTheCaretIsNotItsToken() throws {
        let related = try parse("caret-related")
        for caret in [21, 24, 37] {
            XCTAssertFalse(
                CaptureCompletionCursor.asksAtCaret(in: related, caretUTF8: caret), "\(caret)")
        }
        // The text after `+ta` belongs to the second item, not to the parent.
        let below = try parse("below-parent")
        for caret in [5, 10, 20] {
            XCTAssertNil(
                CaptureCompletionCursor.tokenStart(
                    in: below, caretUTF8: caret, need: .taskParent), "\(caret)")
        }
        // At the start of `^` the caret still ends the note name.
        XCTAssertFalse(
            CaptureCompletionCursor.asksAtCaret(in: try parse("caret"), caretUTF8: 22))
    }

    func testActiveTaskAndWikilinkPoolsStartAfterTheirSigil() throws {
        let active = try synthetic(needs: ["active_task"], placeholder: 0...4)
        let link = try synthetic(needs: ["wikilink_task"], placeholder: 4...9)
        for (parse, need, caret, expected) in [
            (active, CapturePickerNeed.activeTask, 4, 1), (active, .activeTask, 1, 1),
            (active, .activeTask, 0, 0), (active, .activeTask, 5, nil),
            (link, .wikilinkTask, 9, 6), (link, .wikilinkTask, 6, 6),
            (link, .wikilinkTask, 5, 5), (link, .wikilinkTask, 4, 4),
            (link, .wikilinkTask, 3, nil),
        ] as [(CaptureParseResponse, CapturePickerNeed, Int, Int?)] {
            XCTAssertEqual(
                CaptureCompletionCursor.tokenStart(in: parse, caretUTF8: caret, need: need),
                expected, "\(need) at \(caret)")
        }
        XCTAssertNil(CaptureCompletionCursor.tokenStart(in: active, caretUTF8: 4, need: nil))
    }

    func testNeedsWithoutAPoolAskAtTheCaret() {
        XCTAssertFalse(CapturePickerNeed.blockID.usesTokenStartPool)
        XCTAssertFalse(CapturePickerNeed.pomodoroID.usesTokenStartPool)
        XCTAssertFalse(CapturePickerNeed.dependencyTarget.usesTokenStartPool)
        // `< +sa` must not refill from the warm parent-task pool, which also
        // holds tasks that cannot be merged.
        XCTAssertTrue(CapturePickerNeed.mergeInSource.usesTokenStartPool)
    }

    // MARK: - Fixtures

    private func parse(_ stem: String) throws -> CaptureParseResponse {
        try decode("parse-\(stem)")
    }

    private func completion(_ stem: String, at cursor: Int) throws -> CaptureCompletionResponse {
        try decode("complete-\(stem)-\(cursor)")
    }

    private func synthetic(
        needs: [String], placeholder: ClosedRange<Int>
    ) throws -> CaptureParseResponse {
        let object: [String: Any] = [
            "ok": true, "schema_version": 1, "input": "", "body": "", "mode": "incomplete",
            "needs": needs, "diagnostics": [],
            "spans": [
                [
                    "start": placeholder.lowerBound, "end": placeholder.upperBound,
                    "kind": "interactive_placeholder",
                ]
            ],
        ]
        return try JSONDecoder().decode(
            CaptureParseResponse.self, from: JSONSerialization.data(withJSONObject: object))
    }

    private func decode<Response: Decodable>(_ name: String) throws -> Response {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/block-id-prompt-\(name).json")
        return try JSONDecoder().decode(Response.self, from: Data(contentsOf: url))
    }
}
