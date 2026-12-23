import Foundation
import XCTest

@testable import CaptureCore

/// Same-capture dependencies (grammar 53): the `In this capture` picker rows,
/// Bob's two-line splice, `draft_ref` paint and underlines, and the
/// `this capture` pill. Fixtures come from a real Bob through
/// `Scripts/generate-draft-dependency-fixtures.sh`; `older-bob` is the same
/// completion without `--draft-candidates`.
final class CaptureDraftDependencyTests: XCTestCase {
    private static let unnamed = "@bob\n- Design the parsør\n- Write docs\n- Implement &"

    // MARK: - Grammar gate

    func testGrammarFiftyThreeGatesDraftRefs() {
        XCTAssertEqual(CaptureGrammarGate.draftRefRevision, 53)
        XCTAssertFalse(CaptureGrammarGate.supportsDraftRefs(nil))
        XCTAssertFalse(CaptureGrammarGate.supportsDraftRefs(52))
        XCTAssertTrue(CaptureGrammarGate.supportsDraftRefs(53))
        XCTAssertTrue(CaptureGrammarGate.supportsDraftRefs(54))
    }

    func testOnlyRelationshipSpotsAskForDraftCandidates() throws {
        let sigil = try parse("sigil")
        XCTAssertTrue(CaptureDraftRefPresentation.wantsDraftCandidates(in: sigil, cursorUTF8: 59))
        XCTAssertFalse(CaptureDraftRefPresentation.wantsDraftCandidates(in: sigil, cursorUTF8: 10))
        XCTAssertFalse(CaptureDraftRefPresentation.wantsDraftCandidates(in: sigil, cursorUTF8: 30))

        // The same caret on an older grammar keeps the old command line.
        var object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: fixtureData("parse-sigil")) as? [String: Any])
        object["grammar"] = 52
        let older = try JSONDecoder().decode(
            CaptureParseResponse.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertFalse(CaptureDraftRefPresentation.wantsDraftCandidates(in: older, cursorUTF8: 59))
    }

    // MARK: - Picker

    func testDraftRowsLeadThePickerWithThePreviousTaskFirst() throws {
        let presentation = try index("named").presentation(filter: "")
        XCTAssertEqual(
            presentation.sections.map(\.title), ["In this capture", "This note", "sase.md"])
        XCTAssertEqual(presentation.sections.first?.kind, .inDraft)
        XCTAssertEqual(
            Array(presentation.orderedRowIDs.prefix(2)), ["draft:2", "draft:1"])

        // `& ↵` and `. ↵` both type `&-`.
        let previous = try XCTUnwrap(presentation.rowsByID["draft:2"])
        XCTAssertEqual(previous.insertion, "&-")
        XCTAssertEqual(previous.displayText, "Write docs")
        XCTAssertEqual(previous.positionText, "↑ above")
        XCTAssertEqual(previous.route, "2 · bob")
        XCTAssertNil(previous.badgeText)
        XCTAssertNil(previous.draftSplice)
        XCTAssertNil(previous.pendingBlockID)
        XCTAssertFalse(previous.isGuarded)
        XCTAssertTrue(
            previous.accessibilityLabel.hasPrefix(
                "In this capture. Item 2, previous task. Write docs. Note bob."),
            previous.accessibilityLabel)

        let named = try XCTUnwrap(presentation.rowsByID["draft:1"])
        XCTAssertEqual(named.insertion, "&^design")
        XCTAssertNil(named.draftSplice)
    }

    func testOlderBobKeepsTheVaultOnlyPicker() throws {
        let presentation = try index("older-bob").presentation(filter: "")
        XCTAssertEqual(presentation.sections.map(\.title), ["This note", "sase.md"])
        XCTAssertTrue(presentation.rowsByID.values.allSatisfy { $0.positionText == nil })
        // Without draft rows a leading `^` is an ordinary query.
        XCTAssertEqual(try index("older-bob").presentation(filter: "^cables").mode, .filtered)

        let candidate = try XCTUnwrap(completion("older-bob").candidates.first)
        XCTAssertNil(candidate.inDraft)
        XCTAssertNil(candidate.draftTaskRef)
        XCTAssertTrue(candidate.draftEdits.isEmpty)
        XCTAssertNil(candidate.finalCursor)
        XCTAssertNil(candidate.actionSummary)
    }

    func testCaretFilterNarrowsToThisCapture() throws {
        let index = try index("named")
        let all = index.presentation(filter: "^")
        XCTAssertEqual(all.sections.map(\.title), ["In this capture"])
        XCTAssertEqual(all.orderedRowIDs, ["draft:2", "draft:1"])
        XCTAssertEqual(all.countText, "2 of 4")
        // The draft can seed the filter with its own sigil.
        XCTAssertEqual(index.presentation(filter: "&^").orderedRowIDs, ["draft:2", "draft:1"])

        XCTAssertEqual(index.presentation(filter: "^design").orderedRowIDs, ["draft:1"])
        XCTAssertEqual(index.presentation(filter: "^docs").orderedRowIDs, ["draft:2"])

        // `cables` is a vault task, so `^cables` matches nothing here.
        XCTAssertEqual(index.presentation(filter: "cables").matchCount, 1)
        let miss = index.presentation(filter: "^cables")
        XCTAssertEqual(miss.matchCount, 0)
        XCTAssertEqual(miss.emptyState?.title, "No matching tasks in this capture")
        XCTAssertEqual(
            miss.emptyState?.message, "Nothing here matches “^cables” — Esc clears the filter.")
    }

    func testHyphenFilterPicksThePreviousTaskBeforeHyphenatedNames() throws {
        let presentation = try index("named").presentation(filter: "-")
        XCTAssertEqual(presentation.orderedRowIDs.first, "draft:2")
        XCTAssertGreaterThan(presentation.matchCount, 1, "the vault row `deep-link` also matches")
        // A longer query is an ordinary search again.
        XCTAssertFalse(
            try index("named").presentation(filter: "-link").orderedRowIDs.contains("draft:2"))
    }

    func testDisabledDraftRowShowsBobsReasonBesideItsPosition() throws {
        let index = try index("cycle")
        let row = try XCTUnwrap(index.presentation(filter: "").rowsByID["draft:1"])
        XCTAssertTrue(row.isGuarded)
        XCTAssertNil(row.insertion)
        XCTAssertEqual(row.positionText, "↑ above")
        XCTAssertEqual(row.badgeText, "would create a dependency cycle")
        XCTAssertEqual(index.actionLine(for: row), "would create a dependency cycle")
    }

    func testRelationPickerCarriesDraftRowsInItsOwnSpelling() throws {
        let index = DependencyPickerIndex(
            candidates: try completion("relation").candidates, direction: .linksTo)
        let rows = index.presentation(filter: "").sections.first?.rows ?? []
        XCTAssertEqual(rows.map(\.insertion), ["~-", "~^design"])
    }

    func testBelowBadge() {
        let below = CaptureDraftTaskPosition(item: 4, relation: "below")
        XCTAssertEqual(below.badgeText, "↓ below")
        XCTAssertEqual(below.spokenText, "below")
        XCTAssertFalse(below.isPrevious)
    }

    // MARK: - Splice

    func testUnnamedRowShowsBobsSummaryAndCarriesBothEdits() throws {
        let index = try index("unnamed")
        let row = try XCTUnwrap(index.presentation(filter: "").rowsByID["draft:1"])
        XCTAssertEqual(row.draftSplice?.edits.count, 2)
        XCTAssertEqual(
            index.actionLine(for: row),
            "↩ Inserts &^design-pars-r and names item 1 ^design-pars-r")

        let applied = try XCTUnwrap(
            row.draftSplice?.applied(
                to: Self.unnamed,
                token: completion("unnamed").replacement,
                trailing: " "
            ))
        XCTAssertEqual(
            applied.draft,
            "@bob\n- Design the parsør ^design-pars-r\n- Write docs\n- Implement &^design-pars-r ")
        XCTAssertEqual(applied.caret, applied.draft.utf8.count)
        XCTAssertEqual(applied.tokenRange, CaptureRange(start: 66, end: 81))
        // One replacement covers both lines, so one Undo reverts them.
        XCTAssertEqual(applied.range, CaptureRange(start: 25, end: 52))
        let covered = try XCTUnwrap(stringRange(in: Self.unnamed, byteRange: applied.range))
        XCTAssertEqual(
            Self.unnamed.replacingCharacters(in: covered, with: applied.written), applied.draft)
    }

    func testSpliceNamesATaskBelowTheReference() throws {
        let draft = "- Prep &\n- Ship it"
        let splice = CaptureDraftSplice(
            edits: [
                CaptureDraftEdit(start: 18, end: 18, replacement: " ^ship"),
                CaptureDraftEdit(start: 7, end: 8, replacement: "&^ship"),
            ],
            finalCursor: 13
        )
        let applied = try XCTUnwrap(
            splice.applied(to: draft, token: CaptureRange(start: 7, end: 8)))
        XCTAssertEqual(applied.draft, "- Prep &^ship\n- Ship it ^ship")
        XCTAssertEqual(applied.caret, 13)
        XCTAssertEqual(applied.range, CaptureRange(start: 7, end: 18))
        XCTAssertEqual(applied.tokenRange, CaptureRange(start: 7, end: 13))
    }

    func testSpliceReplacesAFilterTypedAfterBobsRange() throws {
        let draft = "- Design\n- Mid\n- Build &des"
        let splice = CaptureDraftSplice(
            edits: [
                CaptureDraftEdit(start: 8, end: 8, replacement: " ^design"),
                CaptureDraftEdit(start: 23, end: 24, replacement: "&^design"),
            ],
            finalCursor: 39
        )
        let applied = try XCTUnwrap(
            splice.applied(to: draft, token: CaptureRange(start: 23, end: 27)))
        XCTAssertEqual(applied.draft, "- Design ^design\n- Mid\n- Build &^design")
        XCTAssertEqual(applied.caret, 39)
    }

    func testSpliceRefusesEditsThatDoNotFitTheDraft() throws {
        let splice = try XCTUnwrap(
            try index("unnamed").presentation(filter: "").rowsByID["draft:1"]?.draftSplice)
        let token = CaptureRange(start: 51, end: 52)
        XCTAssertNotNil(splice.applied(to: Self.unnamed, token: token))
        // A shorter draft, a token that moved, and an offset inside `ø`.
        XCTAssertNil(splice.applied(to: "@bob\n- Design", token: token))
        XCTAssertNil(splice.applied(to: Self.unnamed, token: CaptureRange(start: 50, end: 52)))
        let split = CaptureDraftSplice(
            edits: [
                CaptureDraftEdit(start: 23, end: 23, replacement: " ^x"),
                CaptureDraftEdit(start: 51, end: 52, replacement: "&^x"),
            ],
            finalCursor: 57
        )
        XCTAssertNil(split.applied(to: Self.unnamed, token: token))
        let overlapping = CaptureDraftSplice(
            edits: [
                CaptureDraftEdit(start: 40, end: 52, replacement: "x"),
                CaptureDraftEdit(start: 51, end: 52, replacement: "&^x"),
            ],
            finalCursor: 43
        )
        XCTAssertNil(overlapping.applied(to: Self.unnamed, token: token))
    }

    // MARK: - Editor

    func testDraftRefSpansTakeTheirSigilsHue() throws {
        XCTAssertEqual(
            CaptureDraftRefPresentation.categories(in: try parse("hues").spans),
            [35: .blockedTaskSigil, 56: .relationSigil])
        XCTAssertEqual(
            CaptureDraftRefPresentation.categories(in: try parse("anchors").spans),
            [47: .route, 62: .route, 71: .blockedTaskSigil])
        // The open sigil is not a complete reference yet.
        XCTAssertTrue(CaptureDraftRefPresentation.categories(in: try parse("sigil").spans).isEmpty)
    }

    func testCaretOnEitherEndUnderlinesTheOther() throws {
        let anchors = try parse("anchors")
        func endpoints(_ cursor: Int?) -> [CaptureRange] {
            CaptureDraftRefPresentation.endpointRanges(in: anchors, cursorUTF8: cursor)
        }
        let design = CaptureRange(start: 26, end: 32)
        XCTAssertEqual(endpoints(65), [design], "on `&^design`")
        XCTAssertEqual(endpoints(48), [design], "after `&-`")
        XCTAssertEqual(
            endpoints(28),
            [CaptureRange(start: 47, end: 48), CaptureRange(start: 62, end: 69)],
            "on `^design`")
        XCTAssertEqual(endpoints(10), [])
        XCTAssertEqual(endpoints(74), [], "`*^docs` names no task")
        XCTAssertEqual(endpoints(nil), [])

        // `&-` onto an unnamed task has no ID to underline.
        XCTAssertEqual(
            CaptureDraftRefPresentation.endpointRanges(
                in: try parse("previous-unnamed"), cursorUTF8: 32),
            [])
    }

    func testOnlyAnUnknownAnchorReopensCompletion() throws {
        XCTAssertTrue(
            CaptureDraftRefPresentation.caretTouchesUnresolvedAnchor(
                in: try parse("unknown"), cursorUTF8: 40))
        let anchors = try parse("anchors")
        for finished in [48, 69] {
            XCTAssertFalse(
                CaptureDraftRefPresentation.caretTouchesUnresolvedAnchor(
                    in: anchors, cursorUTF8: finished))
        }
    }

    func testTargetHintNamesTheTaskBobResolved() throws {
        let markers = try parse("anchors").items.flatMap(\.dependencies)
        // A name remembered from another line's `&-` must not leak in.
        let names = ["&-": "Some other task"]
        XCTAssertEqual(
            markers.map { CaptureRelationshipCopy.displayName(for: $0, names: names) },
            ["Design the parser", "Design the parser"])
        let unknown = try XCTUnwrap(try parse("unknown").items.last?.dependencies.first)
        XCTAssertEqual(CaptureRelationshipCopy.displayName(for: unknown, names: names), "&^nope")
    }

    // MARK: - Preview

    func testPillMarksOnlyRowsWhoseOtherTaskIsInThisCapture() throws {
        let depends = try preview("depends").normalizedCaptures
        let docs = CaptureRelationshipPresentation(capture: depends[1])
        XCTAssertEqual(docs.rows.map(\.isInDraft), [true, false], "draft row, then vault row")
        XCTAssertEqual(
            docs.rows[0].accessibilityLabel, docs.rows[0].text + ", this capture")
        XCTAssertEqual(docs.rows[1].accessibilityLabel, docs.rows[1].text)
        let implement = CaptureRelationshipPresentation(capture: depends[2])
        XCTAssertEqual(implement.rows.map(\.isInDraft), [true, true], "`&^design` and `~-`")

        // Both `*` rows have an `in_draft` prerequisite, this item. Only the
        // blocked task that Bob marks `dependent_in_draft` wears the pill.
        let blocks = try preview("blocks").normalizedCaptures
        let prep = CaptureRelationshipPresentation(capture: blocks[1])
        XCTAssertEqual(prep.rows.map(\.isInDraft), [true, false])
        XCTAssertTrue(prep.rows[1].text.contains("Fix the deep-link parser"))
    }

    func testOlderBobGivesTheBlocksRowNoPill() throws {
        var object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: fixtureData("preview-blocks")) as? [String: Any])
        var captures = try XCTUnwrap(object["captures"] as? [[String: Any]])
        var updates = try XCTUnwrap(captures[1]["dependency_updates"] as? [[String: Any]])
        XCTAssertEqual(updates[0].removeValue(forKey: "dependent_in_draft") as? Bool, true)
        captures[1]["dependency_updates"] = updates
        object["captures"] = captures
        let older = try JSONDecoder().decode(
            CaptureCommandSuccess.self, from: JSONSerialization.data(withJSONObject: object))
        let prep = CaptureRelationshipPresentation(capture: older.normalizedCaptures[1])
        XCTAssertEqual(prep.rows.map(\.isInDraft), [false, false])
    }

    func testProjectRowsNameTheTaskThatOwnsEachOne() throws {
        let project = try XCTUnwrap(try preview("project").normalizedCaptures.first)
        let rows = CaptureRelationshipPresentation(capture: project).rows
        XCTAssertEqual(
            rows.map(\.text),
            [
                "⛓ “Book hotel” depends on · Fix the deep-link parser · sase.md ^deep-link · Todo",
                "🧱 “Book hotel” blocks · Order new cables · bob.md ^cables · Todo → Blocked",
                "⛓ “Pack” ^bags depends on · Book hotel · bob_trip.md ^hotel · Blocked",
                "🧱 “Pack” ^gifts blocks · Pack · bob_trip.md ^bags · Blocked",
                "🪢 “Pack” ^bags links to “Fix the deep-link parser”   sase.md ^deep-link",
                "🪢 “Order new cables” now links to “Pack” ^gifts   bob.md ^cables",
            ])
        XCTAssertEqual(rows.map(\.isInDraft), [false, false, true, true, false, false])
        XCTAssertEqual(rows[3].accessibilityLabel, rows[3].text + ", this capture")
    }

    func testOlderPreviewHasNoPill() throws {
        let url = Self.fixtures.appendingPathComponent("task-dependency-preview-new-task.json")
        let capture = try JSONDecoder().decode(
            CaptureCommandSuccess.self, from: Data(contentsOf: url))
        let rows = CaptureRelationshipPresentation(capture: capture).rows
        XCTAssertFalse(rows.isEmpty)
        XCTAssertTrue(rows.allSatisfy { !$0.isInDraft })
    }

    // MARK: - Helpers

    private static let fixtures = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures")

    private func fixtureData(_ name: String) throws -> Data {
        try Data(
            contentsOf: Self.fixtures.appendingPathComponent("draft-dependency-\(name).json"))
    }

    private func completion(_ name: String) throws -> CaptureCompletionResponse {
        try JSONDecoder().decode(
            CaptureCompletionResponse.self, from: fixtureData("complete-\(name)"))
    }

    private func parse(_ name: String) throws -> CaptureParseResponse {
        try JSONDecoder().decode(CaptureParseResponse.self, from: fixtureData("parse-\(name)"))
    }

    private func preview(_ name: String) throws -> CaptureCommandSuccess {
        try JSONDecoder().decode(CaptureCommandSuccess.self, from: fixtureData("preview-\(name)"))
    }

    private func index(_ name: String) throws -> DependencyPickerIndex {
        DependencyPickerIndex(candidates: try completion(name).candidates)
    }
}
