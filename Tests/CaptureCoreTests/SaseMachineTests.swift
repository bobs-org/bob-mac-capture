import Foundation
import XCTest

@testable import CaptureCore

/// Grammar-54 machine routing over replies recorded from a real two-machine
/// Bob by `Scripts/generate-sase-machine-fixtures.sh`.
final class SaseMachineTests: XCTestCase {
    private func fixture(_ name: String) throws -> Data {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/sase-machine/\(name).json")
        return try Data(contentsOf: url)
    }

    private func parse(_ name: String, grammar: Int? = nil) throws -> CaptureParseResponse {
        var data = try fixture("parse-\(name)")
        if let grammar {
            var object = try XCTUnwrap(
                JSONSerialization.jsonObject(with: data) as? [String: Any])
            object["grammar"] = grammar
            data = try JSONSerialization.data(withJSONObject: object)
        }
        return try JSONDecoder().decode(CaptureParseResponse.self, from: data)
    }

    private func completion(_ name: String) throws -> CaptureCompletionResponse {
        try JSONDecoder().decode(
            CaptureCompletionResponse.self, from: fixture("complete-\(name)"))
    }

    private func preview(
        _ name: String, storedText: String? = nil
    ) throws -> CaptureCommandSuccess {
        var data = try fixture("preview-\(name)")
        if let storedText {
            var object = try XCTUnwrap(
                JSONSerialization.jsonObject(with: data) as? [String: Any])
            var block = try XCTUnwrap(object["existing_sase_block"] as? [String: Any])
            block["text"] = storedText
            object["existing_sase_block"] = block
            data = try JSONSerialization.data(withJSONObject: object)
        }
        return try JSONDecoder().decode(CaptureCommandSuccess.self, from: data)
    }

    private func apply(_ edit: SaseDraftEdit?, to draft: String) throws -> (String, Int) {
        let edit = try XCTUnwrap(edit)
        return (
            (draft as NSString).replacingCharacters(
                in: edit.replacementRange, with: edit.replacementText),
            edit.resultingSelection.location
        )
    }

    // MARK: - Marker bounds

    func testMachinesNeedGrammar54() {
        XCTAssertEqual(CaptureGrammarGate.saseMachineRevision, 54)
        XCTAssertFalse(CaptureGrammarGate.supportsSaseMachines(nil))
        XCTAssertFalse(CaptureGrammarGate.supportsSaseMachines(53))
        XCTAssertTrue(CaptureGrammarGate.supportsSaseMachines(54))
    }

    func testTailMarkerCoversTheMachineAndItsSpace() throws {
        for (name, marker, machine, hue) in [
            ("apollo-recipe", "%sase:apollo ", "apollo", PomodoroHomeHue.orange),
            ("athena", "%sase:athena ", "athena", .blue),
            ("apollo-glued", "%sase:apollo", "apollo", .orange),
        ] {
            let parse = try parse(name)
            let payload = try XCTUnwrap(SasePayload.all(in: parse).first, name)
            let draft = parse.input as NSString
            XCTAssertTrue(payload.isTail, name)
            XCTAssertEqual(
                draft.substring(with: try XCTUnwrap(payload.tailMarkerRange)), marker, name)
            let named = try XCTUnwrap(payload.machine, name)
            XCTAssertEqual(named.name, machine, name)
            XCTAssertEqual(named.hue, hue, name)
            XCTAssertEqual(draft.substring(with: named.draftRange), machine, name)
        }
    }

    func testUnnamedTailsKeepTheirMarkerWithAndWithoutTheSpace() throws {
        for (name, marker) in [
            ("colon", "%sase:"), ("default", "%sase: "), ("default-recipe", "%sase: "),
            ("glued-recipe", "%sase:"), ("spaced-hash", "%sase: "),
        ] {
            let parse = try parse(name)
            let payload = try XCTUnwrap(SasePayload.all(in: parse).first, name)
            XCTAssertNil(payload.machine, name)
            XCTAssertEqual(
                (parse.input as NSString).substring(
                    with: try XCTUnwrap(payload.tailMarkerRange)), marker, name)
        }
    }

    func testFenceOpenerNamesItsMachineWithoutTheSigil() throws {
        let parse = try parse("fence")
        let payload = try XCTUnwrap(SasePayload.all(in: parse).first)
        XCTAssertFalse(payload.isTail)
        XCTAssertEqual(payload.text, "#plan")
        let machine = try XCTUnwrap(payload.machine)
        XCTAssertEqual(machine.name, "apollo")
        XCTAssertEqual(
            (parse.input as NSString).substring(with: machine.draftRange), "apollo")
        XCTAssertNil(SasePayload.all(in: try self.parse("fence-unnamed")).first?.machine)
    }

    func testEachItemReadsItsOwnMachine() throws {
        let payloads = SasePayload.all(in: try parse("two-items"))
        XCTAssertEqual(payloads.map(\.machine?.name), ["apollo", "athena"])
        XCTAssertEqual(payloads.map(\.isTail), [true, false])
    }

    func testAnOlderBobStillUsesTheLiteralMarker() throws {
        // The same bytes at grammar 53 carry no usable machine: the literal
        // match sees a header it does not know and stays inert.
        XCTAssertTrue(SasePayload.all(in: try parse("apollo-recipe", grammar: 53)).isEmpty)
        let plain = try parse("default-recipe", grammar: 53)
        let payload = try XCTUnwrap(SasePayload.all(in: plain).first)
        XCTAssertEqual(payload.tailMarkerRange?.length, "%sase: ".utf16.count)
        XCTAssertFalse(SaseMachineSlot.contains(caretUTF8: 13, in: plain))
        XCTAssertFalse(
            SaseMachineSlot.contains(caretUTF8: 13, in: try parse("colon", grammar: 53)))
    }

    // MARK: - Machine slot

    func testSlotIsTheGluedNameOnly() throws {
        let cases: [(String, Set<Int>)] = [
            ("colon", [13]),
            ("p", [13, 14]),
            ("unknown", [13, 14]),
            ("apollo-glued", Set(13...19)),
            ("apollo-recipe", Set(13...19)),
            ("default", [13]),
            ("default-recipe", [13]),
            ("glued-recipe", []),
            ("fence", []),
        ]
        for (name, expected) in cases {
            let parse = try parse(name)
            let slot = (0...parse.input.utf8.count).filter {
                SaseMachineSlot.contains(caretUTF8: $0, in: parse)
            }
            XCTAssertEqual(Set(slot), expected, name)
        }
    }

    func testMachineSpansPaintBobsHueAndUnknownNamesStayMuted() throws {
        let named = try XCTUnwrap(
            parse("apollo").spans.first { $0.kind == "sase_machine" })
        XCTAssertEqual(captureSemanticCategory(forSpan: named), .saseMachine(.orange))
        let unknown = try XCTUnwrap(
            parse("unknown").spans.first { $0.kind == "sase_machine" })
        XCTAssertEqual(captureSemanticCategory(forSpan: unknown), .saseMachine(nil))
    }

    // MARK: - Menu rows

    func testMenuRowsShowNamesLettersAndHues() throws {
        let menu = CapturePlaceMenuPresentation(
            response: try completion("colon"), selectedIndex: 0,
            machineContext: SaseMachineMenuContext())
        XCTAssertTrue(menu.isMachineMenu)
        XCTAssertTrue(menu.uppercasesTitle)
        XCTAssertEqual(menu.title, "Machine")
        XCTAssertEqual(menu.caption, "Where should this run?")
        XCTAssertEqual(menu.rows.map(\.label), ["athena", "apollo"])
        XCTAssertEqual(menu.rows.map(\.detail), ["default · home server", "rendezvous server"])
        XCTAssertEqual(menu.rows.map(\.hue), [.blue, .orange])
        XCTAssertEqual(menu.rows.map(\.acceleratorRange), [1..<2, 1..<2])
        XCTAssertEqual(
            menu.rows[1].accessibilityLabel,
            "Where should this run?, apollo, rendezvous server, type p to choose")
        XCTAssertEqual(menu.footer, "⏎ default · ⎋ close")
    }

    func testFooterFollowsTheSelectionAndTheUntouchedLead() throws {
        let response = try completion("chain-colon")
        let lead = try XCTUnwrap(completion("chain-a").autoApply?.lead?.footerHint)
        func footer(_ selected: Int?, _ context: SaseMachineMenuContext) -> String {
            CapturePlaceMenuPresentation(
                response: response, selectedIndex: selected, machineContext: context
            ).footer
        }
        let chained = SaseMachineMenuContext(leadFooterHint: lead)
        XCTAssertEqual(footer(0, chained), "⏎ default · ⌫ keep %o:agent")
        XCTAssertEqual(footer(1, chained), "⏎ choose · ⌫ keep %o:agent")
        XCTAssertEqual(footer(1, SaseMachineMenuContext()), "⏎ choose · ⎋ close")
        XCTAssertEqual(
            footer(nil, SaseMachineMenuContext(storedRecipe: .present)),
            "⇥ edit recipe · type a letter to move it · ⎋ close")
        XCTAssertEqual(
            footer(nil, SaseMachineMenuContext(storedRecipe: .unknown)),
            "↓ choose · type a letter · ⎋ close")
        // Bob's own unselected menu keeps Bob's words.
        XCTAssertEqual(
            CapturePlaceMenuPresentation(
                response: try completion("apollo-glued"), selectedIndex: nil,
                machineContext: SaseMachineMenuContext()
            ).footer, "⏎ choose · ⎋ close")
    }

    func testNotebookMenusKeepTheirTitleCase() throws {
        let menu = CapturePlaceMenu(
            kind: "notebook_section", title: "Sections", caption: "Notebook",
            resultsLabel: "sections", footerHint: "⏎ choose")
        let response = CaptureCompletionResponse(
            ok: true, schemaVersion: 1, cursor: 0,
            replacement: CaptureRange(start: 0, end: 0), context: "section", candidates: [],
            placeMenu: menu)
        XCTAssertFalse(
            CapturePlaceMenuPresentation(response: response, selectedIndex: nil)
                .uppercasesTitle)
    }

    // MARK: - Expansion and the typed chain

    func testUniqueLetterExpandsTheMachineAndAbsorbsItsSpace() throws {
        let plan = try XCTUnwrap(
            CaptureTypeExpansionPlan.make(
                draft: "Fix it %sase:p", response: try completion("p")))
        XCTAssertEqual(plan.expandedDraft, "Fix it %sase:apollo ")
        XCTAssertEqual(plan.caretUTF16, 20)
        XCTAssertEqual(plan.peeledDraft, "Fix it %sase:")
        XCTAssertTrue(plan.absorbableOvertype.hasSuffix(" "))
        XCTAssertNil(plan.expansionLead)

        let prefix = try XCTUnwrap(
            CaptureTypeExpansionPlan.make(
                draft: "Fix it %sase:ap", response: try completion("ap")))
        XCTAssertEqual(prefix.absorbableOvertype, "ollo ")
        XCTAssertNil(
            CaptureTypeExpansionPlan.make(
                draft: "Fix it %sase:a", response: try completion("a")))
    }

    func testAgentTagCarriesTheMachineLead() throws {
        let plan = try XCTUnwrap(
            CaptureTypeExpansionPlan.make(
                draft: "Fix it %o:a", response: try completion("chain-a")))
        XCTAssertEqual(plan.expandedDraft, "Fix it %o:agent")
        XCTAssertEqual(plan.absorbableOvertype, "gent")
        let lead = try XCTUnwrap(plan.expansionLead)
        XCTAssertEqual(lead.draft, "Fix it %o:agent %sase:")
        XCTAssertEqual(lead.caretUTF16, lead.draft.utf16.count)
        XCTAssertEqual(
            (lead.draft as NSString).replacingCharacters(in: lead.removalUTF16, with: ""),
            plan.expandedDraft)
        XCTAssertFalse(lead.requiresAbsentRecipe)

        let existing = try XCTUnwrap(
            CaptureTypeExpansionPlan.make(
                draft: "@work+plain %o:a", response: try completion("plain-a")))
        XCTAssertEqual(existing.expansionLead?.requiresAbsentRecipe, true)
    }

    func testLeadRefusesOffsetsAndRequirementsItCannotCheck() {
        func lead(
            insertAt: Int = 3, cursorAfter: Int = 10,
            requires: CaptureExpansionLead.Requirement? = nil
        ) -> CaptureExpansionLeadPlan? {
            CaptureExpansionLeadPlan.make(
                draft: "é%",
                lead: CaptureExpansionLead(
                    text: "%sase:", insertAt: insertAt, insertion: " %sase:",
                    cursorAfter: cursorAfter, requires: requires))
        }
        XCTAssertEqual(lead()?.caretUTF16, 9)
        XCTAssertNil(lead(insertAt: 1, cursorAfter: 8), "inside a scalar")
        XCTAssertNil(lead(insertAt: 9, cursorAfter: 16), "past the end")
        XCTAssertNil(lead(cursorAfter: 9), "caret off the insertion")
        XCTAssertNil(lead(requires: .init(existingSaseBlock: "present")))
        XCTAssertNil(lead(requires: .init()), "a requirement this build cannot read")
    }

    // MARK: - Stored recipes

    func testStoredRecipeIsKnownOnlyFromThatTasksPreview() throws {
        func state(_ parseName: String, _ previewName: String?) throws -> SaseStoredRecipe {
            let parse = try parse(parseName)
            return SaseStoredRecipe.atCaret(
                parse.input.utf8.count, parse: parse,
                preview: try previewName.map { try preview($0) })
        }
        XCTAssertEqual(try state("colon", nil), .absent)
        XCTAssertEqual(try state("chain-colon", nil), .absent)
        XCTAssertEqual(try state("plain-colon", "plain-agent"), .absent)
        XCTAssertEqual(try state("routed-colon", "routed-agent"), .present)
        XCTAssertEqual(try state("bare-colon", "bare-agent"), .present)
        XCTAssertEqual(try state("routed-colon", nil), .unknown)
        XCTAssertEqual(try state("routed-colon", "plain-agent"), .unknown)
    }

    // MARK: - Recipe edits keep the machine

    func testPreloadBringsTheStoredMachineAlong() throws {
        let stored = try preview("routed-agent")
        let empty = try parse("routed-bare-colon")
        XCTAssertEqual(
            try apply(
                SasePreload.preloadEdit(draft: empty.input, parse: empty, preview: stored),
                to: empty.input
            ).0, "@work+routed %sase:apollo +demo #plan")

        let bare = try parse("routed-agent")
        XCTAssertEqual(
            try apply(
                SasePreload.preloadEdit(draft: bare.input, parse: bare, preview: stored),
                to: bare.input
            ).0, "@work+routed %o:agent %sase:apollo +demo #plan")

        let long = try preview("routed-agent", storedText: "+demo\n#plan")
        XCTAssertEqual(
            try apply(
                SasePreload.preloadEdit(draft: empty.input, parse: empty, preview: long),
                to: empty.input
            ).0, "@work+routed\n```sase @apollo\n+demo\n#plan\n```")
        XCTAssertEqual(
            try apply(
                SasePreload.preloadEdit(draft: bare.input, parse: bare, preview: long),
                to: bare.input
            ).0, "@work+routed %o:agent\n```sase @apollo\n+demo\n#plan\n```")
    }

    func testPreloadKeepsAMachineAlreadyNamedInTheDraft() throws {
        let moved = try parse("routed-moved")
        let result = try apply(
            SasePreload.preloadEdit(
                draft: moved.input, parse: moved, preview: try preview("routed-moved")),
            to: moved.input)
        XCTAssertEqual(result.0, "@work+routed %sase:athena +demo #plan")
        XCTAssertEqual(result.1, result.0.utf16.count)
    }

    func testMachineOnlyBlockPreloadsItsMachine() throws {
        let stored = try preview("bare-agent")
        let empty = try parse("bare-colon")
        XCTAssertEqual(
            try apply(
                SasePreload.preloadEdit(draft: empty.input, parse: empty, preview: stored),
                to: empty.input
            ).0, "@work+bare %sase:apollo ")
        let card = try XCTUnwrap(SaseExistingBlockPresentation(stored))
        XCTAssertTrue(card.isPresent)
        XCTAssertEqual(card.lines, [])
        XCTAssertEqual(card.machine, "apollo")
        XCTAssertEqual(
            card.spokenCaption, "Existing sase block · work:bare · line 12 · runs on apollo")
    }

    func testPromotionNamesTheMachineOnTheFence() throws {
        let named = try parse("apollo-recipe")
        XCTAssertEqual(
            try apply(
                SasePreload.promotionEdit(
                    draft: named.input, caretUTF16: named.input.utf16.count, parse: named),
                to: named.input
            ).0, "Fix it\n```sase @apollo\n#plan\n```")

        // A bare fence would drop the task's stored machine, so it is named.
        let kept = try parse("routed-recipe")
        let end = kept.input.utf16.count
        XCTAssertEqual(
            try apply(
                SasePreload.promotionEdit(
                    draft: kept.input, caretUTF16: end, parse: kept,
                    preview: try preview("routed-recipe")),
                to: kept.input
            ).0, "@work+routed\n```sase @apollo\n#plan\n```")

        let plain = try parse("default-recipe")
        XCTAssertEqual(
            try apply(
                SasePreload.promotionEdit(
                    draft: plain.input, caretUTF16: plain.input.utf16.count, parse: plain,
                    preview: try preview("routed-recipe")),
                to: plain.input
            ).0, "Fix it\n```sase\n#plan\n```")
    }

    // MARK: - Preview line

    func testPreviewLineSaysWhereTheRecipeRuns() throws {
        func line(_ name: String) throws -> SaseMachinePreviewLine? {
            SaseMachinePreviewLine(
                capture: try preview(name), ordinal: 1, parse: try parse(name),
                hues: ["apollo": .orange])
        }
        let runs = try XCTUnwrap(line("chain-athena"))
        XCTAssertEqual(runs.accessibilityLabel, "runs on athena")
        XCTAssertEqual(runs.hue, .blue)
        let stays = try XCTUnwrap(line("routed-recipe"))
        XCTAssertEqual(stays.accessibilityLabel, "stays on apollo")
        XCTAssertEqual(stays.hue, .orange)
        XCTAssertEqual(try line("routed-moved")?.accessibilityLabel, "runs on athena")
        XCTAssertEqual(try line("fence")?.accessibilityLabel, "runs on apollo")
        // Nothing to claim: no machine named, a fence that replaces the
        // stored block, a cleared block, or a tag beside the recipe.
        for name in ["default-recipe", "fence-unnamed", "routed-clear", "routed-agent"] {
            XCTAssertNil(try line(name), name)
        }
    }

    func testBatchPreviewNamesEachItemsMachine() throws {
        let batch = try preview("two-items")
        let parse = try parse("two-items")
        let lines = batch.normalizedCaptures.enumerated().map { index, capture in
            SaseMachinePreviewLine(
                capture: capture, ordinal: index + 1, parse: parse, hues: [:])
        }
        XCTAssertEqual(lines.map(\.?.machine), ["apollo", "athena"])
        XCTAssertEqual(lines.map(\.?.hue), [.orange, .blue])
    }
}
