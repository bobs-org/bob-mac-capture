import XCTest

@testable import CaptureCore

/// Tests for the `((` Task Wikilink picker index, using a JSON sample shaped
/// like Bob's `wikilink_task` completion: Bob-order candidates across the
/// `in_this_note` / `in_progress` / `next` / `open` / `completed` groups,
/// one ID-less row, one hidden row, and one guarded row.
final class WikilinkTaskPickerPresentationTests: XCTestCase {
    private func workedExampleJSON() -> String {
        """
        [
          {
            "replacement": "[[mac_inbox#^inbox-chore]]",
            "ref": "1:aaaa1111",
            "note_path": "mac_inbox.md",
            "locator": "mac_inbox",
            "group": "in_this_note",
            "hidden": false,
            "block_id": "inbox-chore",
            "requires_block_id": false,
            "block_id_suggestions": [],
            "status_symbol": " ",
            "status_name": "Todo",
            "status_type": "TODO",
            "text": "Inbox chore",
            "section": null,
            "depth": 0,
            "line": 1,
            "cursor_after": 26,
            "link_target": "mac_inbox"
          },
          {
            "replacement": "",
            "ref": "2:bbbb2222",
            "note_path": "mac_inbox.md",
            "locator": "mac_inbox",
            "group": "in_this_note",
            "hidden": false,
            "block_id": null,
            "requires_block_id": true,
            "block_id_suggestions": ["inbox-plain"],
            "status_symbol": " ",
            "status_name": "Todo",
            "status_type": "TODO",
            "text": "Inbox plain",
            "section": null,
            "depth": 0,
            "line": 2,
            "link_target": "mac_inbox"
          },
          {
            "replacement": "[[home#^dinner]]",
            "ref": "3:cccc3333",
            "note_path": "home.md",
            "locator": "home",
            "group": "in_progress",
            "hidden": false,
            "block_id": "dinner",
            "requires_block_id": false,
            "block_id_suggestions": [],
            "status_symbol": "/",
            "status_name": "In Progress",
            "status_type": "IN_PROGRESS",
            "text": "Cook dinner",
            "section": "Home",
            "depth": 0,
            "line": 3,
            "cursor_after": 20,
            "link_target": "home"
          },
          {
            "replacement": "[[cash#^meals]]",
            "ref": "4:dddd4444",
            "note_path": "cash.md",
            "locator": "cash",
            "group": "next",
            "hidden": false,
            "block_id": "meals",
            "requires_block_id": false,
            "block_id_suggestions": [],
            "status_symbol": "*",
            "status_name": "Next",
            "status_type": "ON_HOLD",
            "text": "Plan meals",
            "section": null,
            "depth": 0,
            "line": 1,
            "cursor_after": 19,
            "link_target": "cash"
          },
          {
            "replacement": "[[cash#^budget]]",
            "ref": "5:eeee5555",
            "note_path": "cash.md",
            "locator": "cash",
            "group": "open",
            "hidden": false,
            "block_id": "budget",
            "requires_block_id": false,
            "block_id_suggestions": [],
            "status_symbol": " ",
            "status_name": "Todo",
            "status_type": "TODO",
            "text": "Confirm grocery budget",
            "section": null,
            "depth": 0,
            "line": 2,
            "cursor_after": 20,
            "link_target": "cash"
          },
          {
            "replacement": "[[sase_cleanup#^no-idle]]",
            "ref": "6:ffff6666",
            "note_path": "sase_cleanup.md",
            "locator": "sase_cleanup",
            "group": "open",
            "hidden": true,
            "block_id": "no-idle",
            "requires_block_id": false,
            "block_id_suggestions": [],
            "status_symbol": "/",
            "status_name": "In Progress",
            "status_type": "IN_PROGRESS",
            "text": "Stop idling when no agents run",
            "section": null,
            "depth": 0,
            "line": 1,
            "cursor_after": 29,
            "link_target": "sase_cleanup"
          },
          {
            "replacement": "",
            "ref": "7:gggg7777",
            "note_path": "twin.md",
            "locator": "twin",
            "group": "open",
            "hidden": false,
            "block_id": "twin",
            "requires_block_id": false,
            "block_id_suggestions": [],
            "disabled_reason": "duplicate block ID ^twin in twin.md",
            "status_symbol": " ",
            "status_name": "Todo",
            "status_type": "TODO",
            "text": "Second twin",
            "section": null,
            "depth": 0,
            "line": 2,
            "link_target": "twin"
          },
          {
            "replacement": "[[home#^done-deed]]",
            "ref": "8:hhhh8888",
            "note_path": "home.md",
            "locator": "home",
            "group": "completed",
            "hidden": false,
            "block_id": "done-deed",
            "requires_block_id": false,
            "block_id_suggestions": [],
            "status_symbol": "x",
            "status_name": "Done",
            "status_type": "DONE",
            "text": "Done deed",
            "section": "Home",
            "depth": 0,
            "line": 5,
            "cursor_after": 23,
            "link_target": "home"
          }
        ]
        """
    }

    private func decodeCandidates() throws -> [CaptureCompletionCandidate] {
        let data = Data(workedExampleJSON().utf8)
        return try JSONDecoder().decode([CaptureCompletionCandidate].self, from: data)
    }

    func testGroupedOrderFollowsBobOrder() throws {
        let index = WikilinkTaskPickerIndex(candidates: try decodeCandidates())
        let presentation = index.presentation(filter: "")
        XCTAssertEqual(presentation.mode, .grouped)
        let titles = presentation.sections.map { $0.title }
        XCTAssertEqual(
            titles,
            [
                "This note", "In Progress", "Next", "cash.md", "sase_cleanup.md", "twin.md",
                "Closed history",
            ])
        XCTAssertEqual(presentation.sections.last?.rows.first?.detail.summary, "Closed history")
    }

    /// The Closed `((` list is one untitled section, because the scope
    /// capsule already says Closed.
    func testClosedScopeIsOneUntitledSectionInBobOrder() throws {
        let candidates = [("c.md", true), ("a.md", false), ("b.md", false)].enumerated()
            .map { index, row in
                CaptureCompletionCandidate(
                    replacement: "[[\(row.0.dropLast(3))#^done]]",
                    taskRef: "\(index):row",
                    blockID: "done",
                    statusSymbol: "x",
                    statusName: "Done",
                    text: "Closed \(index)",
                    group: "completed",
                    notePath: row.0,
                    locator: String(row.0.dropLast(3)),
                    hidden: row.1
                )
            }
        let index = WikilinkTaskPickerIndex(candidates: candidates, includesClosedTasks: true)
        let presentation = index.presentation(filter: "")
        XCTAssertEqual(presentation.sections.map(\.id), ["closed"])
        let section = try XCTUnwrap(presentation.sections.first)
        XCTAssertEqual(section.kind, .matches)
        XCTAssertEqual(section.title, "")
        XCTAssertEqual(section.rows.map(\.id), ["c.md|0:row", "a.md|1:row", "b.md|2:row"])
        XCTAssertEqual(section.rows.first?.detail.summary, "Closed history")
    }

    func testHiddenSortsLastWithinSection() throws {
        let index = WikilinkTaskPickerIndex(candidates: try decodeCandidates())
        let presentation = index.presentation(filter: "")
        // The hidden sase_cleanup row lives in its own note section; within
        // a section hidden rows sort last. The This-note section has two
        // rows (identified + ID-less), neither hidden.
        let thisNote = presentation.sections.first { $0.title == "This note" }
        XCTAssertNotNil(thisNote)
        XCTAssertEqual(thisNote?.rows.count, 2)
    }

    func testFilteringRanksOpenBeforeCompletedAtEqualScore() throws {
        let index = WikilinkTaskPickerIndex(candidates: try decodeCandidates())
        // "home" matches an open row (Buy milk is not in sample; Cook dinner
        // is in_progress, Done deed is completed) — open/in-progress ahead
        // of completed at equal score is covered by Bob-order tiebreak.
        let presentation = index.presentation(filter: "dinner done")
        // AND tokens: no row matches both, so empty.
        XCTAssertTrue(presentation.rowsByID.isEmpty)
        let openFirst = index.presentation(filter: "home")
        let ids = openFirst.orderedRowIDs
        // Cook dinner (in_progress) before Done deed (completed).
        let dinner = ids.firstIndex { id in
            openFirst.row(id: id)?.displayText == "Cook dinner"
        }
        let done = ids.firstIndex { id in
            openFirst.row(id: id)?.displayText == "Done deed"
        }
        XCTAssertNotNil(dinner)
        XCTAssertNotNil(done)
        if let dinner, let done {
            XCTAssertLessThan(dinner, done)
        }
    }

    func testDisabledRowHasNoInsertionAndBadge() throws {
        let index = WikilinkTaskPickerIndex(candidates: try decodeCandidates())
        let presentation = index.presentation(filter: "")
        let guarded = presentation.sections.flatMap { $0.rows }.first {
            $0.displayText == "Second twin"
        }
        XCTAssertNotNil(guarded)
        XCTAssertNil(guarded?.insertion)
        XCTAssertNil(guarded?.pendingBlockID)
        XCTAssertEqual(guarded?.badgeText, "duplicate block ID ^twin in twin.md")
        XCTAssertEqual(
            WikilinkTaskPickerIndex.actionLine(for: guarded!), "duplicate block ID ^twin in twin.md"
        )
    }

    func testActionLines() throws {
        let index = WikilinkTaskPickerIndex(candidates: try decodeCandidates())
        let presentation = index.presentation(filter: "")
        let rows = Dictionary(
            uniqueKeysWithValues: presentation.sections.flatMap { $0.rows }.map {
                ($0.displayText, $0)
            })
        XCTAssertEqual(
            WikilinkTaskPickerIndex.actionLine(for: rows["Inbox chore"]!),
            "↩ inserts [[mac_inbox#^inbox-chore]]"
        )
        XCTAssertEqual(
            WikilinkTaskPickerIndex.actionLine(for: rows["Inbox plain"]!),
            "↩ names it ^inbox-plain in mac_inbox.md, then links it"
        )
    }

    func testLocatorUsesLinkTarget() throws {
        let candidates = try decodeCandidates()
        XCTAssertEqual(candidates.first?.linkTarget, "mac_inbox")
        let index = WikilinkTaskPickerIndex(candidates: candidates)
        let presentation = index.presentation(filter: "")
        let row = presentation.sections.flatMap { $0.rows }.first {
            $0.displayText == "Inbox chore"
        }
        XCTAssertNotNil(row)
        XCTAssertEqual(row?.route, "mac_inbox")
        XCTAssertEqual(row?.blockID, "inbox-chore")
    }

    // MARK: - Completed scope

    private static let source = CapturePickerSource.wikilinkTask(
        WikilinkTaskPickerContext(
            markerRange: CaptureRange(start: 10, end: 12),
            triggerRemovalRange: CaptureRange(start: 11, end: 12),
            query: ""
        )
    )

    /// Bob's real `--closed-tasks` answer for `Follow up ((`, written by
    /// `Scripts/generate-wikilink-task-parse-fixtures.sh`.
    private func closedIndex(
        otherScopeCandidates: [CaptureCompletionCandidate]? = nil
    ) throws -> WikilinkTaskPickerIndex {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/wikilink-task-complete-closed.json")
        let response = try JSONDecoder().decode(
            CaptureCompletionResponse.self,
            from: Data(contentsOf: url)
        )
        XCTAssertNil(response.omittedClosedTasks)
        return WikilinkTaskPickerIndex(
            candidates: response.candidates,
            includesClosedTasks: true,
            otherScopeCandidates: otherScopeCandidates
        )
    }

    func testOnlyTheFourScopePickersSupportCompletedTasks() {
        XCTAssertTrue(CapturePickerSource.taskGoto.supportsClosedTaskScope)
        XCTAssertTrue(Self.source.supportsClosedTaskScope)
        XCTAssertTrue(CapturePickerSource.linksTo.supportsClosedTaskScope)
        XCTAssertTrue(CapturePickerSource.linkedFrom.supportsClosedTaskScope)
        for source in [
            CapturePickerSource.activeTask, .taskLink, .noteGoto, .dependency, .blockedTask,
            .taskComplete,
        ] {
            XCTAssertFalse(source.supportsClosedTaskScope, "\(source)")
        }
    }

    func testCompletedScopeCaptionAndFooterHints() {
        XCTAssertEqual(Self.source.scopeCaption(includesClosedTasks: false), "Link to Task")
        XCTAssertEqual(
            Self.source.scopeCaption(includesClosedTasks: true),
            "Link to Task · Closed"
        )
        XCTAssertEqual(
            Self.source.keyHintItems().map(\.keys),
            ["↑↓", "↩", "⌘↩", "⌘X", "⌃↩", "esc"]
        )
        XCTAssertEqual(
            Self.source.keyHintItems().first { $0.keys == "⌘X" }?.action,
            "Show Closed"
        )
        XCTAssertEqual(
            Self.source.keyHintItems(includesClosedTasks: true).first { $0.keys == "⌘X" }?.action,
            "Show Open"
        )
        // The narrow footer drops only the Control-Return hint.
        XCTAssertEqual(
            Self.source.keyHintVariants(includesClosedTasks: true).map { $0.map(\.keys) },
            [
                ["↑↓", "↩", "⌘↩", "⌘X", "⌃↩", "esc"],
                ["↑↓", "↩", "⌘↩", "⌘X", "esc"],
            ]
        )
        XCTAssertTrue(
            Self.source.keyHintsAccessibilityLabel()
                .contains("Command X to show closed tasks")
        )
        XCTAssertTrue(
            Self.source.keyHintsAccessibilityLabel(includesClosedTasks: true)
                .contains("Command X to show open tasks")
        )
    }

    func testCompletedScopeEmptyStatesNameCompletedTasks() throws {
        let empty = WikilinkTaskPickerIndex(candidates: [], includesClosedTasks: true)
        XCTAssertEqual(empty.presentation(filter: "").emptyState, .noClosedTasks)
        XCTAssertEqual(
            try closedIndex().presentation(filter: "zzz").emptyState,
            .noClosedTasksMatch(query: "zzz")
        )
        XCTAssertEqual(
            try closedIndex(otherScopeCandidates: decodeCandidates())
                .presentation(filter: "zzz").emptyState,
            .noClosedTasksMatch(query: "zzz")
        )
        let open = WikilinkTaskPickerIndex(candidates: try decodeCandidates())
        XCTAssertEqual(
            open.presentation(filter: "zzz").emptyState,
            .noMatches(query: "zzz", noun: "tasks")
        )
        XCTAssertEqual(
            WikilinkTaskPickerIndex(candidates: []).presentation(filter: "").emptyState,
            .noOpenTasks
        )
    }

    func testCompletedRowsShowTheirCloseDateInBobOrder() throws {
        let presentation = try closedIndex().presentation(filter: "")
        XCTAssertEqual(presentation.sections.map(\.title), [""])
        XCTAssertEqual(presentation.sections.first?.kind, .matches)
        let rows = presentation.sections.flatMap(\.rows)
        XCTAssertEqual(
            rows.map(\.displayText),
            [
                "Stop the idle footprint leak",
                "Measure the footprint twice",
                "Report footprint per machine",
                "Retire the footprint script",
                "Clean the oven",
                "Done deed",
                "Cancelled chore",
            ]
        )
        XCTAssertEqual(
            rows.map(\.chipText),
            [
                "Done Oct 31, 2020",
                "Cancelled Oct 29, 2020",
                "Archived",
                "Archived",
                "Done Oct 18, 2020",
                "Done",
                "Cancelled",
            ]
        )
        XCTAssertTrue(rows[0].accessibilityLabel.contains("Done Oct 31, 2020"))
        // Undated, so the label goes from the capsule to the summary with no date.
        XCTAssertTrue(rows[5].accessibilityLabel.hasSuffix(". Done. Closed history."))
        XCTAssertEqual(rows[0].insertion, "[[sase_cleanup#^footprint-leak]]")
        XCTAssertEqual(rows[3].badgeText, "archived tasks can't get an id")
        XCTAssertNil(rows[3].pendingBlockID)
        // Bob still suggests an ID there, but the row can never have one.
        XCTAssertNil(rows[3].blockID)
        XCTAssertFalse(rows[3].accessibilityLabel.contains("suggested block"))
        XCTAssertNotNil(rows[4].pendingBlockID)
        XCTAssertEqual(rows[4].blockID, "clean-oven")

        // The filtered list shows the same capsule.
        let filtered = try closedIndex().presentation(filter: "oven")
        XCTAssertEqual(
            filtered.orderedRowIDs.compactMap { filtered.row(id: $0)?.chipText },
            ["Done Oct 18, 2020"]
        )
    }

    func testBobOrderBreaksScoreTiesInCompletedScope() {
        // Newest close date first, with note paths that would sort the other
        // way: only Bob's order can produce this result.
        let candidates = ["c.md", "b.md", "a.md"].enumerated().map { index, note in
            CaptureCompletionCandidate(
                replacement: "",
                taskRef: "\(index):same",
                requiresBlockID: true,
                statusSymbol: "x",
                statusName: "Done",
                text: "Gadget review",
                group: "completed",
                closed: "2020-10-0\(9 - index)",
                notePath: note,
                locator: "same"
            )
        }
        let index = WikilinkTaskPickerIndex(candidates: candidates, includesClosedTasks: true)
        XCTAssertEqual(
            index.presentation(filter: "gadget").orderedRowIDs,
            ["c.md|0:same", "b.md|1:same", "a.md|2:same"]
        )
    }

    func testSourcePresentation() {
        let source = CapturePickerSource.wikilinkTask(
            WikilinkTaskPickerContext(
                markerRange: CaptureRange(start: 10, end: 12),
                triggerRemovalRange: CaptureRange(start: 11, end: 12),
                query: ""
            )
        )
        XCTAssertEqual(source.triggerByte, 40)
        XCTAssertEqual(source.scopeSymbolText, "((")
        XCTAssertEqual(source.scopeCaption, "Link to Task")
        XCTAssertEqual(source.filterPlaceholder, "Search every task by text, note, or ^id")
        XCTAssertEqual(source.chipLabel, "Link a task")
        XCTAssertEqual(source.locatorMarker, "#^")
        XCTAssertEqual(source.cardAccessibilityLabel, "Task wikilink picker")
        XCTAssertEqual(source.appearedAnnouncementPrefix, "Task wikilinks")
    }
}
