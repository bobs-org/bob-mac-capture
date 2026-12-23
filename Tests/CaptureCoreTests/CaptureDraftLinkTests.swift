import Foundation
import XCTest

@testable import CaptureCore

/// Task Wikilinks (`((`) to the draft's own tasks: the `In this capture`
/// rows, Bob's link and naming edits, and the preview warning for a block link
/// that finds nothing. Fixtures come from a real Bob through
/// `Scripts/generate-draft-link-fixtures.sh`; `older-bob` is the same
/// completion without `--draft-candidates`.
final class CaptureDraftLinkTests: XCTestCase {
    private static let pick = """
        @sase_bob
        - Create the bøb-beads dir ^bob-beads-dir
        - Plan the move ((
        - Migrate bead creation
        """
    private static let mid = """
        @sase_bob
        - Create the bøb-beads dir ^bob-beads-dir
        - Plan ((bead)) then ship
        - Migrate bead creation
        """

    // MARK: - Request

    func testATaskWikilinkAsksForDraftCandidates() throws {
        func wants(_ name: String, _ cursor: Int) throws -> Bool {
            CaptureDraftRefPresentation.wantsDraftCandidates(
                in: try parse(name), cursorUTF8: cursor)
        }
        XCTAssertTrue(try wants("pick", 71), "after `((`")
        XCTAssertTrue(try wants("mid", 64), "inside the query of `((bead))`")
        XCTAssertTrue(try wants("mid", 68), "after `))`")
        XCTAssertTrue(try wants("multi", 78), "after a multiword query")
        XCTAssertFalse(try wants("pick", 60), "in the task text")

        // The same caret on an older grammar keeps the old command line.
        var object = try object("parse-pick")
        object["grammar"] = 52
        let older: CaptureParseResponse = try decode(object)
        XCTAssertFalse(
            CaptureDraftRefPresentation.wantsDraftCandidates(in: older, cursorUTF8: 71))
    }

    func testAGenericPlaceholderAsksOnlyWhenItNeedsATaskWikilink() throws {
        var object = try object("parse-pick")
        object["spans"] = [["start": 69, "end": 71, "kind": "interactive_placeholder"]]
        object["items"] = [Any]()
        for (needs, expected) in [(["wikilink_task"], true), (["task_link"], false)] {
            object["needs"] = needs
            let parse: CaptureParseResponse = try decode(object)
            XCTAssertEqual(
                CaptureDraftRefPresentation.wantsDraftCandidates(in: parse, cursorUTF8: 71),
                expected, "\(needs)")
        }
    }

    // MARK: - Rows

    func testDraftTasksLeadThePickerAboveThisNote() throws {
        let presentation = try index("pick").presentation(filter: "")
        XCTAssertEqual(
            presentation.sections.map(\.title), ["In this capture", "This note", "mac_inbox.md"])
        XCTAssertEqual(presentation.sections.first?.kind, .inDraft)
        XCTAssertEqual(Array(presentation.orderedRowIDs.prefix(2)), ["draft:1", "draft:3"])
        XCTAssertEqual(presentation.countText, "5 tasks")
    }

    func testANamedDraftTaskInsertsItsLinkAlone() throws {
        let row = try row("draft:1", in: "pick")
        XCTAssertEqual(row.displayText, "Create the bøb-beads dir")
        XCTAssertEqual(row.positionText, "↑ above")
        XCTAssertEqual(row.route, "sase_bob")
        XCTAssertEqual(row.blockID, "bob-beads-dir")
        XCTAssertEqual(row.insertion, "[[sase_bob#^bob-beads-dir]]")
        XCTAssertNil(row.draftSplice)
        XCTAssertNil(row.pendingBlockID)
        XCTAssertNil(row.badgeText)
        XCTAssertNil(row.chipText)
        // Bob sends no status for a task that is not saved yet.
        XCTAssertEqual(row.detail.statusText, "Item 1, previous task")
        XCTAssertEqual(row.detail.summary, "")
        XCTAssertEqual(
            WikilinkTaskPickerIndex.actionLine(for: row),
            "↩ inserts [[sase_bob#^bob-beads-dir]]")
        XCTAssertEqual(
            row.accessibilityLabel,
            "In this capture. Item 1, previous task. Create the bøb-beads dir. "
                + "Note sase_bob, block bob-beads-dir. Inserts [[sase_bob#^bob-beads-dir]].")
    }

    func testAnUnnamedDraftTaskCarriesBothEditsAndNeverTheIDPrompt() throws {
        let row = try row("draft:3", in: "pick")
        XCTAssertEqual(row.positionText, "↓ below")
        XCTAssertEqual(row.route, "sase_bob")
        XCTAssertEqual(row.blockID, "migrate-bead", "the suggestion renders and filters")
        XCTAssertNil(row.pendingBlockID)
        XCTAssertEqual(row.insertion, "[[sase_bob#^migrate-bead]]")
        XCTAssertEqual(
            WikilinkTaskPickerIndex.actionLine(for: row),
            "↩ Inserts [[sase_bob#^migrate-bead]] and names item 3 ^migrate-bead")
        XCTAssertEqual(
            row.accessibilityLabel,
            "In this capture. Item 3, below. Migrate bead creation. "
                + "Note sase_bob, suggested block migrate-bead. "
                + "Inserts [[sase_bob#^migrate-bead]] and names item 3 ^migrate-bead.")

        let completion = try completion("pick")
        let applied = try XCTUnwrap(
            row.draftSplice?.applied(
                to: Self.pick, token: completion.replacement, widensToToken: false))
        XCTAssertEqual(
            applied.draft,
            Self.pick.replacingOccurrences(of: "((", with: "[[sase_bob#^migrate-bead]]")
                + " ^migrate-bead")
        XCTAssertEqual(applied.caret, 95)
        XCTAssertEqual(applied.range, CaptureRange(start: 69, end: 95), "one replacement")
    }

    func testProjectSiblingsKeepTheirOwnRows() throws {
        let candidates = try completion("project").candidates.filter { $0.inDraft != nil }
        XCTAssertEqual(candidates.map { $0.inDraft?.item }, [1, 1, 1])
        XCTAssertEqual(
            candidates.map(WikilinkTaskPickerIndex.key(for:)),
            ["draft:1", "draft:1.2", "draft:1.1"]
        )
        let rows = try index("project").presentation(filter: "").sections.first?.rows ?? []
        XCTAssertEqual(rows.map(\.blockID), ["prj", "pay", "book"])
        XCTAssertEqual(rows.map { $0.draftSplice == nil }, [true, true, false])
    }

    func testADisabledDraftTaskShowsBobsReasonAndInsertsNothing() throws {
        let rows = try index("disabled").presentation(filter: "").sections.first?.rows ?? []
        XCTAssertEqual(rows.count, 3)
        let reason = "a template makes this task once per row, so no one link can name it"
        for row in rows {
            XCTAssertTrue(row.isGuarded)
            XCTAssertNil(row.insertion)
            XCTAssertNil(row.draftSplice)
            XCTAssertNil(row.pendingBlockID)
            XCTAssertEqual(row.badgeText, reason)
            XCTAssertEqual(row.positionText, "↑ above")
            XCTAssertEqual(WikilinkTaskPickerIndex.actionLine(for: row), reason)
            XCTAssertEqual(row.detail.summary, "", "the strip shows the reason once")
            XCTAssertTrue(row.accessibilityLabel.hasSuffix("\(reason)."), row.accessibilityLabel)
        }
    }

    func testAnUnnamedDraftTaskNeedsBothEdits() throws {
        var object = try object("complete-pick")
        let candidates = try XCTUnwrap(object["candidates"] as? [[String: Any]])
        let edits = try XCTUnwrap(candidates[1]["draft_edits"] as? [[String: Any]])
        XCTAssertEqual(edits.count, 2)
        for partial in [[edits[0]], [edits[1]], [edits[0], edits[0]], []] {
            var broken = candidates
            broken[1]["draft_edits"] = partial
            object["candidates"] = broken
            let completion: CaptureCompletionResponse = try decode(object)
            let row = try XCTUnwrap(
                WikilinkTaskPickerIndex(candidates: completion.candidates)
                    .presentation(filter: "").rowsByID["draft:3"])
            // The link alone would point at a block nothing creates.
            XCTAssertNil(row.insertion)
            XCTAssertNil(row.draftSplice)
            XCTAssertNil(row.pendingBlockID)
            XCTAssertEqual(row.badgeText, "Bob sent incomplete edits for this task")
        }
    }

    // MARK: - Filter

    func testAFilterRanksDraftAndVaultRowsTogether() throws {
        let presentation = try index("pick").presentation(filter: "bead")
        XCTAssertEqual(presentation.sections.map(\.id), ["matches"])
        XCTAssertEqual(
            Set(presentation.orderedRowIDs.filter { $0.hasPrefix("draft:") }),
            ["draft:1", "draft:3"])
        XCTAssertEqual(presentation.matchCount, 4, "two vault rows match too")
        XCTAssertEqual(presentation.rowsByID["draft:3"]?.positionText, "↓ below")
        // The suggested ID is searchable before the task has it.
        let byID = try index("pick").presentation(filter: "migrate-bead")
        XCTAssertEqual(byID.orderedRowIDs, ["draft:3"])
        XCTAssertEqual(byID.rowsByID["draft:3"]?.blockIDMatchRanges, [0..<12])
    }

    func testADraftTaskWinsATie() {
        let vault = CaptureCompletionCandidate(
            replacement: "[[home#^pack]]", taskRef: "1:abc", blockID: "pack",
            text: "Pack bags", linkTarget: "home", group: "open", notePath: "home.md")
        let draft = CaptureCompletionCandidate(
            replacement: "[[home#^pack]]", blockID: "pack",
            text: "Pack bags", linkTarget: "home", group: "in_draft",
            draftTaskRef: "draft:2", inDraft: CaptureDraftTaskPosition(item: 2, relation: "below"))
        let index = WikilinkTaskPickerIndex(candidates: [vault, draft])
        XCTAssertEqual(
            index.presentation(filter: "pack").orderedRowIDs, ["draft:2", "home.md|1:abc"])
    }

    func testALeadingCaretNarrowsToThisCapture() throws {
        let index = try index("pick")
        for filter in ["^", "((^"] {
            let narrowed = index.presentation(filter: filter)
            XCTAssertEqual(narrowed.sections.map(\.title), ["In this capture"])
            XCTAssertEqual(narrowed.orderedRowIDs, ["draft:1", "draft:3"])
            XCTAssertEqual(narrowed.countText, "2 of 5")
        }
        XCTAssertEqual(index.presentation(filter: "^dir").orderedRowIDs, ["draft:1"])
        XCTAssertEqual(index.presentation(filter: "^migrate").orderedRowIDs, ["draft:3"])

        // `cables` is a vault task, and closed history cannot hold a draft task.
        XCTAssertEqual(index.presentation(filter: "cables").matchCount, 1)
        let miss = index.presentation(filter: "^cables")
        XCTAssertEqual(miss.matchCount, 0)
        XCTAssertEqual(miss.emptyState?.title, "No matching tasks in this capture")
        XCTAssertEqual(miss.emptyState?.offersClosedScopeToggle, false)
    }

    func testAnOlderBobKeepsTheOldRowsAndTheOldCaretFilter() throws {
        let older = try completion("older-bob")
        XCTAssertTrue(older.candidates.allSatisfy { $0.inDraft == nil })
        let index = try index("older-bob")
        XCTAssertEqual(
            index.presentation(filter: "").sections.map(\.title), ["This note", "mac_inbox.md"])
        let miss = index.presentation(filter: "^cables")
        XCTAssertEqual(miss.emptyState?.title, "No open tasks match “^cables”")
        XCTAssertEqual(miss.emptyState?.offersClosedScopeToggle, true)
    }

    func testTheClosedScopeHoldsNoDraftTasks() throws {
        XCTAssertTrue(try completion("closed").candidates.allSatisfy { $0.inDraft == nil })
    }

    // MARK: - Ranges

    func testTheWholeClosedTokenIsReplaced() throws {
        let completion = try completion("mid-caret")
        XCTAssertEqual(completion.replacement, CaptureRange(start: 60, end: 68))
        let splice = try XCTUnwrap(try row("draft:3", in: "mid-caret").draftSplice)
        let applied = try XCTUnwrap(
            splice.applied(to: Self.mid, token: completion.replacement, widensToToken: false))
        XCTAssertEqual(
            applied.draft,
            Self.mid.replacingOccurrences(of: "((bead))", with: "[[sase_bob#^migrate-bead]]")
                + " ^migrate-bead")
    }

    func testAnExactSpliceRefusesAnyOtherRange() throws {
        let splice = try XCTUnwrap(try row("draft:3", in: "mid-caret").draftSplice)
        // A caret-clamped range would leave `ad))` behind, and a longer one
        // would take text Bob never checked.
        for end in [64, 67, 69] {
            let token = CaptureRange(start: 60, end: end)
            XCTAssertNil(splice.applied(to: Self.mid, token: token, widensToToken: false))
        }
        XCTAssertNil(
            splice.applied(
                to: "@sase_bob\n- Short", token: CaptureRange(start: 60, end: 68),
                widensToToken: false))
    }

    func testAWiderPoolKeepsOnlyDraftRowsThatEditTheProvenRange() throws {
        let caret = try completion("multi-caret")
        let start = try completion("multi-start")
        XCTAssertNotEqual(caret.replacement, start.replacement, "Bob's end follows the caret")
        let proven = CaptureProvenDraftLinks(
            draft: "draft", markerRange: caret.replacement, candidates: caret.candidates)
        XCTAssertTrue(proven.candidates.allSatisfy { $0.inDraft != nil })

        let merged = proven.merged(into: start.candidates, poolRange: start.replacement)
        let drafts = merged.filter { $0.inDraft != nil }
        XCTAssertEqual(drafts.map(\.draftTaskRef), ["draft:2", "draft:1"])
        let linkEdit = try XCTUnwrap(drafts.last?.draftEdits.last)
        XCTAssertEqual(CaptureRange(start: linkEdit.start, end: linkEdit.end), caret.replacement)
        XCTAssertEqual(
            merged.filter { $0.inDraft == nil }, start.candidates.filter { $0.inDraft == nil })
        XCTAssertGreaterThan(merged.count, caret.candidates.count)
        // The query both answers share still filters the merged rows.
        let index = WikilinkTaskPickerIndex(candidates: merged)
        XCTAssertEqual(index.count, 5)
        XCTAssertEqual(index.presentation(filter: "bead c").matchCount, 3)

        // The same range means Bob proved the wide pool too.
        let whole = try completion("mid-start")
        let same = CaptureProvenDraftLinks(
            draft: "draft", markerRange: whole.replacement, candidates: [])
        XCTAssertEqual(
            same.merged(into: whole.candidates, poolRange: whole.replacement), whole.candidates)
    }

    // MARK: - Preview warnings

    func testABatchWarningShowsOncePerMessage() throws {
        let bulk = try preview("bulk")
        XCTAssertEqual(bulk.normalizedCaptures.count, 3)
        let rows = CapturePreviewWarningRow.unresolvedBlockLinkRows(for: bulk)
        XCTAssertEqual(
            rows.map(\.text),
            [
                "[[mac_inbox#^bob-beads-dir]] finds nothing. "
                    + "Did you mean [[sase_bob#^bob-beads-dir]]?",
                "[[mac_inbox#^gone]] finds nothing. mac_inbox has no ^gone.",
            ])
        XCTAssertEqual(rows.map(\.style), [.amber, .amber])
        XCTAssertEqual(rows.first?.accessibilityLabel, "Warning: \(rows[0].text)")
        XCTAssertEqual(itemWarnings(in: bulk), [])
    }

    func testALoneItemDoesNotRepeatTheBatchWarning() throws {
        let lone = try preview("lone")
        XCTAssertEqual(lone.normalizedCaptures.count, 1)
        XCTAssertEqual(
            CapturePreviewWarningRow.unresolvedBlockLinkRows(for: lone).map(\.text),
            ["[[mac_inbox#^bob-beads-dir]] finds nothing. mac_inbox has no ^bob-beads-dir."])
        XCTAssertEqual(itemWarnings(in: lone), [])

        // Bob repeats nothing, but a repeated message still shows once.
        var object = try object("preview-lone")
        let warnings = try XCTUnwrap(object["warnings"] as? [Any])
        object["warnings"] = warnings + warnings
        let repeated: CaptureCommandSuccess = try decode(object)
        XCTAssertEqual(CapturePreviewWarningRow.unresolvedBlockLinkRows(for: repeated).count, 1)
    }

    func testTheRightRouteLeavesNoWarning() throws {
        let fixed = try preview("fixed")
        XCTAssertEqual(CapturePreviewWarningRow.unresolvedBlockLinkRows(for: fixed), [])
    }

    func testCloseAndStartCardsLeaveTheWarningToTheBatchRow() throws {
        let warning = try XCTUnwrap(try preview("lone").warnings.first)
        let other = CaptureWarning.text("Something else")
        for name in ["pomodoro-close-worked", "pomodoro-start-blocks"] {
            guard var object = try? object(file: name) else {
                XCTFail("missing \(name)")
                continue
            }
            object["warnings"] = try JSONSerialization.jsonObject(
                with: JSONEncoder().encode([warning, other]))
            let capture: CaptureCommandSuccess = try decode(object)
            let shown =
                CapturePomodoroClosePresentation(capture: capture)?.warnings
                ?? CapturePomodoroStartPresentation(capture: capture).map {
                    CapturePomodoroStartPresentation.startCardWarningRows(for: capture, start: $0)
                        .map(\.text)
                }
            XCTAssertEqual(shown, ["Something else"], name)
            XCTAssertEqual(
                CapturePreviewWarningRow.unresolvedBlockLinkRows(for: capture).count, 1, name)
        }
    }

    // MARK: - Helpers

    private func itemWarnings(in draft: CaptureCommandSuccess) -> [String] {
        draft.normalizedCaptures.flatMap { CapturePreviewWarningRow.leftoverRows(for: $0) }
            .map(\.text)
    }

    private func object(file: String) throws -> [String: Any] {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(file).json")
        return try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    }

    private func object(_ name: String) throws -> [String: Any] {
        try object(file: "draft-link-\(name)")
    }

    private func decode<T: Decodable>(_ object: [String: Any]) throws -> T {
        try JSONDecoder().decode(T.self, from: JSONSerialization.data(withJSONObject: object))
    }

    private func parse(_ name: String) throws -> CaptureParseResponse {
        try decode(object("parse-\(name)"))
    }

    private func completion(_ name: String) throws -> CaptureCompletionResponse {
        try decode(object("complete-\(name)"))
    }

    private func preview(_ name: String) throws -> CaptureCommandSuccess {
        try decode(object("preview-\(name)"))
    }

    private func index(_ name: String) throws -> WikilinkTaskPickerIndex {
        let completion = try completion(name)
        return WikilinkTaskPickerIndex(
            candidates: completion.candidates, omittedClosedTasks: completion.omittedClosedTasks)
    }

    private func row(_ id: String, in name: String) throws -> CapturePickerRow {
        try XCTUnwrap(try index(name).presentation(filter: "").rowsByID[id])
    }
}
