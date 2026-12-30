import Foundation
import XCTest

@testable import CaptureCore

final class SaseRecipeLineTests: XCTestCase {
    private func apply(_ edit: SaseDirectiveExpansion.Edit, to draft: String) -> String {
        let range = stringRange(in: draft, byteRange: edit.range)!
        return draft.replacingCharacters(in: range, with: edit.replacement)
    }

    private func apply(_ edit: SaseDraftEdit, to draft: String) -> (String, Int) {
        let result = (draft as NSString).replacingCharacters(
            in: edit.replacementRange, with: edit.replacementText)
        return (result, edit.resultingSelection.location)
    }

    private func makeRewrite(
        input: String,
        editStart: Int,
        editEnd: Int,
        replacement: String,
        cursor: Int?,
        rule: String = SaseDirectiveExpansion.rule,
        ok: Bool = true,
        changed: Bool = true
    ) -> CaptureRewriteResponse {
        var text = input
        if let range = stringRange(in: input, start: editStart, end: editEnd) {
            text.replaceSubrange(range, with: replacement)
        }
        return CaptureRewriteResponse(
            ok: ok,
            schemaVersion: 1,
            input: input,
            text: text,
            changed: changed,
            cursor: cursor,
            rule: rule,
            edits: [
                CaptureRewriteEdit(
                    range: CaptureRange(start: editStart, end: editEnd),
                    replacement: replacement)
            ]
        )
    }

    // MARK: - Grammar gate

    func testGrammar66Gate() {
        XCTAssertEqual(CaptureGrammarGate.saseRecipeLineRevision, 66)
        XCTAssertFalse(CaptureGrammarGate.supportsSaseRecipeLines(nil))
        XCTAssertFalse(CaptureGrammarGate.supportsSaseRecipeLines(65))
        XCTAssertTrue(CaptureGrammarGate.supportsSaseRecipeLines(66))
        XCTAssertTrue(CaptureGrammarGate.supportsSaseRecipeLines(67))
    }

    // MARK: - SaseDirectiveExpansion (grammar 66 shapes)

    func testFirstLineAndBeneathTaskAndChildBulletExpansions() throws {
        struct Case {
            let label: String
            let draft: String
            let caret: Int
            let editStart: Int
            let replacement: String
            let cursor: Int
            let opensMachineMenu: Bool
            let expectedDraft: String
            let expectedClear: String
        }

        let cases: [Case] = [
            Case(
                label: "first-line LF single machine",
                draft: "Fix it %sa\n- note",
                caret: 10,
                editStart: 7,
                replacement: "\n  %sase: ",
                cursor: 17,
                opensMachineMenu: false,
                expectedDraft: "Fix it \n  %sase: \n- note",
                expectedClear: "Fix it \n  %sase!\n- note"
            ),
            Case(
                label: "first-line CRLF single machine",
                draft: "Fix it %sa\r\n- note",
                caret: 10,
                editStart: 7,
                replacement: "\r\n  %sase: ",
                cursor: 18,
                opensMachineMenu: false,
                expectedDraft: "Fix it \r\n  %sase: \r\n- note",
                expectedClear: "Fix it \r\n  %sase!\r\n- note"
            ),
            Case(
                label: "first-line bare CR single machine",
                draft: "Fix it %sa\r- note",
                caret: 10,
                editStart: 7,
                replacement: "\r  %sase: ",
                cursor: 17,
                opensMachineMenu: false,
                expectedDraft: "Fix it \r  %sase: \r- note",
                expectedClear: "Fix it \r  %sase!\r- note"
            ),
            Case(
                label: "first-line older space single machine",
                draft: "Fix it %sa \n- note",
                caret: 10,
                editStart: 7,
                replacement: "\n  %sase:",
                cursor: 17,
                opensMachineMenu: false,
                expectedDraft: "Fix it \n  %sase: \n- note",
                expectedClear: "Fix it \n  %sase! \n- note"
            ),
            Case(
                label: "first-line two machines",
                draft: "Fix it %sa\n- note",
                caret: 10,
                editStart: 7,
                replacement: "\n  %sase:",
                cursor: 16,
                opensMachineMenu: true,
                expectedDraft: "Fix it \n  %sase:\n- note",
                expectedClear: "Fix it \n  %sase!\n- note"
            ),
            Case(
                label: "first-line two machines with older space",
                draft: "Fix it %sa \n- note",
                caret: 10,
                editStart: 7,
                replacement: "\n  %sase:",
                cursor: 16,
                opensMachineMenu: true,
                expectedDraft: "Fix it \n  %sase: \n- note",
                expectedClear: "Fix it \n  %sase! \n- note"
            ),
            Case(
                label: "alone on line column 0",
                draft: "Fix it\n%sa",
                caret: 10,
                editStart: 7,
                replacement: "  %sase: ",
                cursor: 16,
                opensMachineMenu: false,
                expectedDraft: "Fix it\n  %sase: ",
                expectedClear: "Fix it\n  %sase!"
            ),
            Case(
                label: "alone on line 2 spaces",
                draft: "Fix it\n  %sa",
                caret: 12,
                editStart: 9,
                replacement: "%sase: ",
                cursor: 16,
                opensMachineMenu: false,
                expectedDraft: "Fix it\n  %sase: ",
                expectedClear: "Fix it\n  %sase!"
            ),
            Case(
                label: "child dash bullet",
                draft: "Fix it\n- %sa\n- note",
                caret: 12,
                editStart: 7,
                replacement: "  %sase: ",
                cursor: 16,
                opensMachineMenu: false,
                expectedDraft: "Fix it\n  %sase: \n- note",
                expectedClear: "Fix it\n  %sase!\n- note"
            ),
            Case(
                label: "indented child star bullet with two machines",
                draft: "Fix it\n  * %sa",
                caret: 14,
                editStart: 7,
                replacement: "  %sase:",
                cursor: 15,
                opensMachineMenu: true,
                expectedDraft: "Fix it\n  %sase:",
                expectedClear: "Fix it\n  %sase!"
            ),
            Case(
                label: "child plus bullet with older space",
                draft: "Fix it\n+ %sa ",
                caret: 12,
                editStart: 7,
                replacement: "  %sase:",
                cursor: 16,
                opensMachineMenu: false,
                expectedDraft: "Fix it\n  %sase: ",
                expectedClear: "Fix it\n  %sase! "
            ),
            Case(
                label: "unicode before caret",
                draft: "Fix é🧪 %sa\n- détail",
                caret: 14,
                editStart: 11,
                replacement: "\n  %sase: ",
                cursor: 21,
                opensMachineMenu: false,
                expectedDraft: "Fix é🧪 \n  %sase: \n- détail",
                expectedClear: "Fix é🧪 \n  %sase!\n- détail"
            ),
        ]

        for item in cases {
            let reply = makeRewrite(
                input: item.draft,
                editStart: item.editStart,
                editEnd: item.caret,
                replacement: item.replacement,
                cursor: item.cursor
            )
            let expansion = try XCTUnwrap(
                SaseDirectiveExpansion(
                    response: reply, draft: item.draft, caretUTF8: item.caret),
                item.label
            )
            XCTAssertEqual(expansion.draft, item.expectedDraft, item.label)
            XCTAssertEqual(expansion.caretUTF8, item.cursor, item.label)
            XCTAssertEqual(expansion.opensMachineMenu, item.opensMachineMenu, item.label)

            // Backspace restores exact replaced text (`%sa` or `- %sa`) and caret.
            let back = try XCTUnwrap(expansion.backspaceEdit, item.label)
            XCTAssertEqual(back.draft, item.draft, item.label)
            XCTAssertEqual(back.caretUTF8, item.caret, item.label)
            XCTAssertEqual(apply(back, to: expansion.draft), item.draft, item.label)

            // Full spelling `se:` keeps the recipe line and drops typed letters.
            guard case .extendSpelling(let afterS) = expansion.action(typed: "s"),
                case .extendSpelling(let afterSE) = afterS.action(typed: "e"),
                case .reconcile(let colonEdit, let afterColon?) = afterSE.action(typed: ":")
            else {
                XCTFail("expected se: reconciliation for \(item.label)")
                continue
            }
            XCTAssertEqual(colonEdit.draft, item.expectedDraft, item.label)
            XCTAssertEqual(colonEdit.caretUTF8, item.cursor, item.label)
            XCTAssertEqual(apply(colonEdit, to: afterSE.draft), item.expectedDraft, item.label)
            XCTAssertNil(afterColon.backspaceEdit, item.label)

            // `se!` swaps just `se:` -> `se!`, preserving line ending and indent.
            guard case .reconcile(let clearEdit, nil) = afterSE.action(typed: "!") else {
                XCTFail("expected se! reconciliation for \(item.label)")
                continue
            }
            XCTAssertEqual(clearEdit.draft, item.expectedClear, item.label)
            XCTAssertEqual(apply(clearEdit, to: afterSE.draft), item.expectedClear, item.label)
        }
    }

    func testMalformedRecipeLineRepliesAreRejected() {
        // Removing task text is always rejected.
        let removesTask = makeRewrite(
            input: "Fix %sa", editStart: 0, editEnd: 7, replacement: "\n  %sase: ", cursor: 10)
        XCTAssertNil(
            SaseDirectiveExpansion(response: removesTask, draft: "Fix %sa", caretUTF8: 7))

        let removesBulletNote = makeRewrite(
            input: "Fix\n- note %sa",
            editStart: 4, editEnd: 14, replacement: "  %sase: ", cursor: 13)
        XCTAssertNil(
            SaseDirectiveExpansion(
                response: removesBulletNote, draft: "Fix\n- note %sa", caretUTF8: 14))

        let removesBulletTag = makeRewrite(
            input: "Fix\n- %o:agent %sa",
            editStart: 4, editEnd: 18, replacement: "  %sase: ", cursor: 13)
        XCTAssertNil(
            SaseDirectiveExpansion(
                response: removesBulletTag, draft: "Fix\n- %o:agent %sa", caretUTF8: 18))

        let nonLineStartBullet = makeRewrite(
            input: "x- %sa", editStart: 1, editEnd: 6, replacement: "  %sase: ", cursor: 10)
        XCTAssertNil(
            SaseDirectiveExpansion(
                response: nonLineStartBullet, draft: "x- %sa", caretUTF8: 6))

        // Two line endings, extra text, or wrong suffix are all rejected.
        for badReplacement in [
            "\n\n  %sase: ",
            "\r\n\n  %sase: ",
            "\r\r  %sase: ",
            "\n  %sase: #plan",
            "\n  %sase:  ",
            "\n- %sase: ",
            "\n  %sase!",
            "  ",
        ] {
            let draft = "Fix %sa"
            let reply = makeRewrite(
                input: draft,
                editStart: 4,
                editEnd: 7,
                replacement: badReplacement,
                cursor: 4 + badReplacement.utf8.count
            )
            XCTAssertNil(
                SaseDirectiveExpansion(response: reply, draft: draft, caretUTF8: 7),
                "must reject \(badReplacement.debugDescription)"
            )
        }

        // Wrong caret or second separator space are rejected.
        let draft = "Fix %sa"
        for badCursor in [nil, 0, 4, 12, 13, 15, Int.max, Int.min] {
            let reply = makeRewrite(
                input: draft,
                editStart: 4,
                editEnd: 7,
                replacement: "\n  %sase: ",
                cursor: badCursor
            )
            XCTAssertNil(
                SaseDirectiveExpansion(response: reply, draft: draft, caretUTF8: 7),
                "cursor \(String(describing: badCursor))"
            )
        }
        let doubleSpace = makeRewrite(
            input: "Fix %sa ",
            editStart: 4,
            editEnd: 7,
            replacement: "\n  %sase: ",
            cursor: 14
        )
        XCTAssertNil(
            SaseDirectiveExpansion(response: doubleSpace, draft: "Fix %sa ", caretUTF8: 7))
    }

    // MARK: - CaptureExpansionLeadPlan (grammar 66)

    func testLeadAcceptsLegacyAndRecipeLineAndRejectsMalformed() throws {
        let base = "Fix it %o:agent"
        let at = base.utf8.count
        for insertion in [
            " %sase:",
            "\n  %sase:",
            "\r\n  %sase:",
            "\r  %sase:",
            "\n\t  %sase:",
            "\n%sase:",
        ] {
            let lead = CaptureExpansionLead(
                text: "%sase:",
                insertAt: at,
                insertion: insertion,
                cursorAfter: at + insertion.utf8.count
            )
            let plan = try XCTUnwrap(
                CaptureExpansionLeadPlan.make(draft: base, lead: lead, expectedInsertAt: at),
                insertion.debugDescription
            )
            XCTAssertEqual(plan.draft, base + insertion)
            XCTAssertEqual(plan.caretUTF8, at + insertion.utf8.count)
            XCTAssertEqual(
                (plan.draft as NSString).replacingCharacters(in: plan.removalUTF16, with: ""),
                base
            )
        }

        // Malformed leads must be rejected: two line endings, other text, wrong caret.
        for badInsertion in [
            "",
            "%sase:",
            "  %sase:",
            "\n\n  %sase:",
            "\r\n\n  %sase:",
            "\r\r  %sase:",
            "\n- %sase:",
            "\n  %sase: ",
            "\n  %sase: #plan",
            "\n  %sase!",
        ] {
            let lead = CaptureExpansionLead(
                text: "%sase:",
                insertAt: at,
                insertion: badInsertion,
                cursorAfter: at + badInsertion.utf8.count
            )
            XCTAssertNil(
                CaptureExpansionLeadPlan.make(draft: base, lead: lead, expectedInsertAt: at),
                "must reject \(badInsertion.debugDescription)"
            )
        }

        // Off-caret insertAt is rejected when checked against the expanded tag's caret.
        let shifted = CaptureExpansionLead(
            text: "%sase:",
            insertAt: at - 1,
            insertion: "\n  %sase:",
            cursorAfter: at - 1 + "\n  %sase:".utf8.count
        )
        XCTAssertNil(
            CaptureExpansionLeadPlan.make(draft: base, lead: shifted, expectedInsertAt: at))
    }

    // MARK: - SasePayload bare CR & recipe line

    func testPayloadAcceptsRecipeLineWithLFCRLFAndBareCR() throws {
        for eol in ["\n", "\r\n", "\r"] {
            let head = "@work Fix"
            let lineStart = head.utf8.count + eol.utf8.count
            let markerStart = lineStart + 2
            let markerEnd = markerStart + "%sase:".utf8.count
            let payloadStart = markerEnd + 1
            let payloadText = "#plan"
            let payloadEnd = payloadStart + payloadText.utf8.count
            let draft = "\(head)\(eol)  %sase: \(payloadText)\(eol)- note"
            let parse = CaptureParseResponse(
                ok: true,
                schemaVersion: 1,
                grammar: 66,
                input: draft,
                body: "Fix",
                mode: "task",
                route: "work",
                spans: [
                    CaptureSpan(start: markerStart, end: markerEnd, kind: "directive"),
                    CaptureSpan(
                        start: payloadStart,
                        end: payloadEnd,
                        kind: "sase_block_payload",
                        sasePayloadSource: SasePayloadSource(
                            lineStart: lineStart,
                            structuralPrefix: "",
                            lineEnding: eol,
                            markerStart: markerStart,
                            markerEnd: markerEnd
                        )
                    ),
                ]
            )
            let payload = try XCTUnwrap(SasePayload.all(in: parse).first, eol.debugDescription)
            XCTAssertTrue(payload.isTail, eol.debugDescription)
            XCTAssertEqual(payload.text, payloadText, eol.debugDescription)
            XCTAssertEqual(payload.lines[0].source.lineEnding, eol, eol.debugDescription)
        }

        // Reject `lineEnding: "\r"` when the draft actually has `"\r\n"`.
        let crlfDraft = "@work Fix\r\n  %sase: #plan\r\n- note"
        let badParse = CaptureParseResponse(
            ok: true,
            schemaVersion: 1,
            grammar: 66,
            input: crlfDraft,
            body: "Fix",
            mode: "task",
            spans: [
                CaptureSpan(
                    start: 20,
                    end: 25,
                    kind: "sase_block_payload",
                    sasePayloadSource: SasePayloadSource(
                        lineStart: 11,
                        structuralPrefix: "",
                        lineEnding: "\r",
                        markerStart: 13,
                        markerEnd: 19
                    )
                )
            ]
        )
        XCTAssertTrue(SasePayload.all(in: badParse).isEmpty)
    }

    func testSaseBlockRefusalExtractsOnlyLabeledInvalidSaseBlockErrors() {
        let rewrite = CaptureDiagnosticRewrite(
            start: 7, end: 9, replacement: "  ", label: "Make recipe line")
        let errorParse = CaptureParseResponse(
            ok: true,
            schemaVersion: 1,
            grammar: 66,
            input: "Fix it\n- %sase: #plan",
            body: "Fix it",
            mode: "task",
            diagnostics: [
                CaptureDiagnostic(
                    severity: "error",
                    code: "invalid_sase_block",
                    message: "Write a recipe on its own indented line",
                    rewrite: rewrite
                )
            ]
        )
        XCTAssertEqual(CaptureSaseBlockRefusal.rewrite(in: errorParse), rewrite)

        let noLabel = CaptureParseResponse(
            ok: true,
            schemaVersion: 1,
            grammar: 66,
            input: "Fix it\n- %sase: #plan",
            body: "Fix it",
            mode: "task",
            diagnostics: [
                CaptureDiagnostic(
                    severity: "error",
                    code: "invalid_sase_block",
                    message: "bad",
                    rewrite: CaptureDiagnosticRewrite(
                        start: 7, end: 9, replacement: "  ", label: "")
                )
            ]
        )
        XCTAssertNil(CaptureSaseBlockRefusal.rewrite(in: noLabel))
        XCTAssertNil(CaptureSaseBlockRefusal.rewrite(in: nil))
    }

    // MARK: - SasePreload at grammar 65 vs grammar 66

    func testPreloadAndPromotionAtGrammar65And66() throws {
        let previewURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/sase-block/preview-present.json")
        var previewObject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(contentsOf: previewURL)) as? [String: Any])
        var existingBlock = try XCTUnwrap(
            previewObject["existing_sase_block"] as? [String: Any])
        existingBlock["machine"] = "apollo"
        previewObject["existing_sase_block"] = existingBlock
        let preview = try JSONDecoder().decode(
            CaptureCommandSuccess.self,
            from: JSONSerialization.data(withJSONObject: previewObject))

        // Bare target headerInsertion: grammar 65 writes inline; grammar 66 writes recipe line.
        for (grammar, expected) in [
            (65, "@work+preview %sase:apollo +demo #plan"),
            (66, "@work+preview\n  %sase:apollo +demo #plan"),
        ] {
            let parse = CaptureParseResponse(
                ok: true,
                schemaVersion: 1,
                grammar: grammar,
                input: "@work+preview",
                body: "",
                mode: "task_toggle",
                route: "work",
                blockID: "preview",
                spans: [
                    CaptureSpan(start: 0, end: 5, kind: "task_toggle_route"),
                    CaptureSpan(start: 6, end: 13, kind: "task_toggle_block_id"),
                ]
            )
            let edit = try XCTUnwrap(
                SasePreload.preloadEdit(draft: parse.input, parse: parse, preview: preview),
                "grammar \(grammar)"
            )
            let (result, caret) = apply(edit, to: parse.input)
            XCTAssertEqual(result, expected, "grammar \(grammar)")
            XCTAssertEqual(caret, result.utf16.count, "grammar \(grammar)")
        }

        // Inline empty tail preload: grammar 65 stays inline; grammar 66 moves to recipe line.
        let inlineDraft = "@work+preview %sase: "
        for (grammar, expected) in [
            (65, "@work+preview %sase:apollo +demo #plan"),
            (66, "@work+preview\n  %sase:apollo +demo #plan"),
        ] {
            let parse = CaptureParseResponse(
                ok: true,
                schemaVersion: 1,
                grammar: grammar,
                input: inlineDraft,
                body: "",
                mode: "incomplete",
                route: "work",
                blockID: "preview",
                needs: ["sase_payload"],
                spans: [
                    CaptureSpan(start: 0, end: 5, kind: "task_toggle_route"),
                    CaptureSpan(start: 6, end: 13, kind: "task_toggle_block_id"),
                    CaptureSpan(start: 14, end: 20, kind: "directive"),
                    CaptureSpan(
                        start: 21,
                        end: 21,
                        kind: "sase_block_payload",
                        sasePayloadSource: SasePayloadSource(
                            lineStart: 0,
                            structuralPrefix: "",
                            lineEnding: "",
                            markerStart: 14,
                            markerEnd: 20
                        )
                    ),
                ]
            )
            let edit = try XCTUnwrap(
                SasePreload.preloadEdit(draft: inlineDraft, parse: parse, preview: preview),
                "grammar \(grammar)"
            )
            let (result, caret) = apply(edit, to: inlineDraft)
            XCTAssertEqual(result, expected, "grammar \(grammar)")
            XCTAssertEqual(caret, result.utf16.count, "grammar \(grammar)")
        }

        // Empty recipe line preload fills in place at grammar 66.
        let recipeLineDraft = "@work+preview\n  %sase: "
        let recipeLineParse = CaptureParseResponse(
            ok: true,
            schemaVersion: 1,
            grammar: 66,
            input: recipeLineDraft,
            body: "",
            mode: "incomplete",
            route: "work",
            blockID: "preview",
            needs: ["sase_payload"],
            spans: [
                CaptureSpan(start: 0, end: 5, kind: "task_toggle_route"),
                CaptureSpan(start: 6, end: 13, kind: "task_toggle_block_id"),
                CaptureSpan(start: 16, end: 22, kind: "directive"),
                CaptureSpan(
                    start: 23,
                    end: 23,
                    kind: "sase_block_payload",
                    sasePayloadSource: SasePayloadSource(
                        lineStart: 14,
                        structuralPrefix: "",
                        lineEnding: "",
                        markerStart: 16,
                        markerEnd: 22
                    )
                ),
            ]
        )
        let fillEdit = try XCTUnwrap(
            SasePreload.preloadEdit(
                draft: recipeLineDraft, parse: recipeLineParse, preview: preview))
        let (filled, filledCaret) = apply(fillEdit, to: recipeLineDraft)
        XCTAssertEqual(filled, "@work+preview\n  %sase:apollo +demo #plan")
        XCTAssertEqual(filledCaret, filled.utf16.count)

        // Shift-Return on a recipe line promotes to a child fence, carrying the machine.
        let filledDraft = "@work+preview\n  %sase:apollo +demo #plan"
        let filledParse = CaptureParseResponse(
            ok: true,
            schemaVersion: 1,
            grammar: 66,
            input: filledDraft,
            body: "",
            mode: "task_toggle",
            route: "work",
            blockID: "preview",
            spans: [
                CaptureSpan(start: 0, end: 5, kind: "task_toggle_route"),
                CaptureSpan(start: 6, end: 13, kind: "task_toggle_block_id"),
                CaptureSpan(start: 16, end: 22, kind: "directive"),
                CaptureSpan(start: 22, end: 28, kind: "sase_machine"),
                CaptureSpan(
                    start: 29,
                    end: 40,
                    kind: "sase_block_payload",
                    sasePayloadSource: SasePayloadSource(
                        lineStart: 14,
                        structuralPrefix: "",
                        lineEnding: "",
                        markerStart: 16,
                        markerEnd: 22
                    )
                ),
            ]
        )
        let splitAt = "@work+preview\n  %sase:apollo +demo ".utf16.count
        let promoteEdit = try XCTUnwrap(
            SasePreload.promotionEdit(
                draft: filledDraft, caretUTF16: splitAt, parse: filledParse, preview: preview))
        let (promoted, promotedCaret) = apply(promoteEdit, to: filledDraft)
        XCTAssertEqual(promoted, "@work+preview\n```sase @apollo\n+demo \n#plan\n```")
        XCTAssertEqual(promotedCaret, "@work+preview\n```sase @apollo\n+demo ".utf16.count)
    }

    // MARK: - Recorded grammar-66 fixtures

    func testRecordedGrammar66FixturesDecodeAndValidate() throws {
        let dir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/sase-recipe-line")
        func data(_ name: String) throws -> Data {
            try Data(contentsOf: dir.appendingPathComponent("\(name).json"))
        }

        let rewriteCases: [(String, Int, Bool)] = [
            ("one-rewrite-note", 27, false),
            ("one-rewrite-space", 27, false),
            ("one-rewrite-crlf", 27, false),
            ("one-rewrite-cr", 27, false),
            ("one-rewrite-unicode", 25, false),
            ("one-rewrite-beneath", 10, false),
            ("one-rewrite-bullet", 12, false),
            ("two-rewrite-note", 27, true),
            ("two-rewrite-space", 27, true),
            ("two-rewrite-bullet", 12, true),
        ]
        for (name, caret, opensMenu) in rewriteCases {
            let reply = try JSONDecoder().decode(CaptureRewriteResponse.self, from: data(name))
            let expansion = try XCTUnwrap(
                SaseDirectiveExpansion(response: reply, draft: reply.input, caretUTF8: caret),
                name
            )
            XCTAssertEqual(expansion.opensMachineMenu, opensMenu, name)
            let back = try XCTUnwrap(expansion.backspaceEdit, name)
            XCTAssertEqual(back.draft, reply.input, name)
            XCTAssertEqual(back.caretUTF8, caret, name)
        }

        let chainA = try JSONDecoder().decode(
            CaptureCompletionResponse.self, from: data("two-complete-chain-a"))
        XCTAssertEqual(chainA.grammar, 66)
        let plan = try XCTUnwrap(
            CaptureTypeExpansionPlan.make(draft: "Fix it %o:a", response: chainA))
        XCTAssertEqual(plan.expansionLead?.insertion, "\n  %sase:")
        XCTAssertEqual(plan.expansionLead?.draft, "Fix it %o:agent\n  %sase:")

        for (name, expectedText) in [
            ("one-parse-empty", ""),
            ("one-parse-plan", "#plan"),
            ("one-parse-cr", "#plan"),
        ] {
            let parsed = try JSONDecoder().decode(CaptureParseResponse.self, from: data(name))
            XCTAssertEqual(parsed.grammar, 66, name)
            let payload = try XCTUnwrap(SasePayload.all(in: parsed).first, name)
            XCTAssertTrue(payload.isTail, name)
            XCTAssertEqual(payload.text, expectedText, name)
        }

        let refused = try JSONDecoder().decode(
            CaptureParseResponse.self, from: data("one-parse-bullet-refused"))
        let fixed = try JSONDecoder().decode(
            CaptureParseResponse.self, from: data("one-parse-bullet-fixed"))
        let rewrite = try XCTUnwrap(CaptureSaseBlockRefusal.rewrite(in: refused))
        XCTAssertEqual(rewrite.label, "Make recipe line")
        let range = try XCTUnwrap(
            stringRange(in: refused.input, start: rewrite.start, end: rewrite.end))
        var repaired = refused.input
        repaired.replaceSubrange(range, with: rewrite.replacement)
        XCTAssertEqual(repaired, fixed.input)

        let bare = try JSONDecoder().decode(
            CaptureParseResponse.self, from: data("two-parse-preload-bare"))
        let inline = try JSONDecoder().decode(
            CaptureParseResponse.self, from: data("two-parse-preload-inline"))
        let filled = try JSONDecoder().decode(
            CaptureParseResponse.self, from: data("two-parse-preload-filled"))
        let preview = try JSONDecoder().decode(
            CaptureCommandSuccess.self, from: data("two-preview-preload-present"))
        for (label, parse) in [("bare", bare), ("inline", inline)] {
            let edit = try XCTUnwrap(
                SasePreload.preloadEdit(draft: parse.input, parse: parse, preview: preview),
                label
            )
            let (result, _) = apply(edit, to: parse.input)
            XCTAssertEqual(result, "@work+preview\n  %sase:apollo +demo #plan", label)
        }
        let splitAt = "@work+preview\n  %sase:apollo +demo ".utf16.count
        let promote = try XCTUnwrap(
            SasePreload.promotionEdit(
                draft: filled.input, caretUTF16: splitAt, parse: filled, preview: preview))
        let (fenced, _) = apply(promote, to: filled.input)
        XCTAssertEqual(fenced, "@work+preview\n```sase @apollo\n+demo \n#plan\n```")
    }
}
