import XCTest

@testable import CaptureCore

/// Tests for the `&` dependency picker index, using a JSON sample shaped like
/// Bob's `task_dependency` completion: Bob-order candidates across the
/// `in_progress` / `next` / `open` / `completed` groups, one ID-less row, one
/// `#hide` row, one already-present row, and one guarded row.
final class DependencyPickerPresentationTests: XCTestCase {
    /// The seven worked-example candidates in Bob's canonical order.
    private func workedExampleJSON() -> String {
        """
        [
          {
            "replacement": "&sase:deep-fix",
            "ref": "7:aaaa1111",
            "note_path": "sase.md",
            "locator": "sase",
            "group": "in_progress",
            "hidden": false,
            "block_id": "deep-fix",
            "requires_block_id": false,
            "block_id_suggestions": [],
            "status_symbol": "/",
            "status_name": "In Progress",
            "status_type": "in_progress",
            "text": "Fix deep bug",
            "section": "Bugs",
            "depth": 0,
            "line": 7
          },
          {
            "replacement": "&sase:outline",
            "ref": "11:bbbb2222",
            "note_path": "sase.md",
            "locator": "sase",
            "group": "next",
            "hidden": false,
            "block_id": "outline",
            "requires_block_id": false,
            "block_id_suggestions": [],
            "status_symbol": "*",
            "status_name": "Next",
            "status_type": "on_hold",
            "text": "Draft outline",
            "section": "Writing",
            "depth": 0,
            "line": 11
          },
          {
            "replacement": "&cash:budget",
            "ref": "12:cccc3333",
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
            "section": "Errands",
            "depth": 0,
            "line": 12
          },
          {
            "replacement": "",
            "ref": "1:dddd4444",
            "note_path": "cash.md",
            "locator": "cash",
            "group": "open",
            "hidden": false,
            "block_id": null,
            "requires_block_id": true,
            "block_id_suggestions": ["call-bank"],
            "status_symbol": " ",
            "status_name": "Todo",
            "status_type": "TODO",
            "text": "Call the bank",
            "section": null,
            "depth": 0,
            "line": 1
          },
          {
            "replacement": "&ref/chat/memo:ref",
            "ref": "20:eeee5555",
            "note_path": "ref/chat/memo.md",
            "locator": "ref/chat/memo",
            "group": "open",
            "hidden": true,
            "block_id": "ref",
            "requires_block_id": false,
            "block_id_suggestions": [],
            "status_symbol": " ",
            "status_name": "Todo",
            "status_type": "TODO",
            "text": "Read the memo",
            "section": null,
            "depth": 0,
            "line": 20
          },
          {
            "replacement": "&cash:budget",
            "ref": "12:cccc3333",
            "note_path": "cash.md",
            "locator": "cash",
            "group": "open",
            "hidden": false,
            "block_id": "budget",
            "requires_block_id": false,
            "block_id_suggestions": [],
            "already_dependency": true,
            "status_symbol": " ",
            "status_name": "Todo",
            "status_type": "TODO",
            "text": "Confirm grocery budget",
            "section": "Errands",
            "depth": 0,
            "line": 12
          },
          {
            "replacement": "&sase:old-ship",
            "ref": "2:ffff6666",
            "note_path": "sase.md",
            "locator": "sase",
            "group": "completed",
            "hidden": false,
            "block_id": "old-ship",
            "requires_block_id": false,
            "block_id_suggestions": [],
            "disabled_reason": "Completed tasks never block",
            "status_symbol": "x",
            "status_name": "Done",
            "status_type": "DONE",
            "text": "Ship old release",
            "section": null,
            "depth": 0,
            "line": 2
          }
        ]
        """
    }

    private func workedExampleCandidates() throws -> [CaptureCompletionCandidate] {
        try JSONDecoder().decode(
            [CaptureCompletionCandidate].self,
            from: Data(workedExampleJSON().utf8)
        )
    }

    private func workedExamplePresentation(filter: String = "") throws -> CapturePickerPresentation {
        try DependencyPickerIndex(candidates: workedExampleCandidates()).presentation(filter: filter)
    }

    // MARK: - Decoding

    func testDecodingReadsDependencyFields() throws {
        let candidates = try workedExampleCandidates()
        let first = try XCTUnwrap(candidates.first)
        XCTAssertEqual(first.replacement, "&sase:deep-fix")
        XCTAssertEqual(first.notePath, "sase.md")
        XCTAssertEqual(first.locator, "sase")
        XCTAssertEqual(first.group, "in_progress")
        XCTAssertFalse(first.hidden)
        XCTAssertFalse(first.alreadyDependency)
        XCTAssertNil(first.disabledReason)

        let idLess = candidates[3]
        XCTAssertEqual(idLess.notePath, "cash.md")
        XCTAssertTrue(idLess.requiresBlockID)
        XCTAssertEqual(idLess.blockIDSuggestions, ["call-bank"])

        let hidden = candidates[4]
        XCTAssertTrue(hidden.hidden)
        XCTAssertEqual(hidden.notePath, "ref/chat/memo.md")

        let guarded = candidates[6]
        XCTAssertEqual(guarded.disabledReason, "Completed tasks never block")
    }

    func testDecodingDefaultsWhenKeysAbsent() throws {
        let candidate = try JSONDecoder().decode(
            CaptureCompletionCandidate.self,
            from: Data("""
            {"replacement": "@sase:deep-fix", "route": "sase", "block_id": "deep-fix"}
            """.utf8)
        )
        XCTAssertNil(candidate.notePath)
        XCTAssertNil(candidate.locator)
        XCTAssertFalse(candidate.alreadyDependency)
        XCTAssertNil(candidate.disabledReason)
        XCTAssertFalse(candidate.hidden)
    }

    func testAlreadyDependencyDuplicateKeyDedupes() throws {
        // The already-present row repeats the cash/budget identity: the
        // index keys on `note_path|ref`, so it collapses into one entry.
        let index = try DependencyPickerIndex(candidates: workedExampleCandidates())
        XCTAssertEqual(index.count, 6)
    }

    func testDependencyContextRawValue() {
        XCTAssertEqual(CaptureCompletionContext(rawContext: "task_dependency"), .taskDependency)
        XCTAssertNil(CaptureCompletionContext(rawContext: "task_dependenc"))
    }

    func testDependencyInlineRowReadsAsPrerequisite() throws {
        let candidates = try workedExampleCandidates()
        let content = completionRowContent(
            for: candidates[0],
            context: "task_dependency",
            query: ""
        )
        XCTAssertEqual(content.contextLabel, "Prerequisite")
        XCTAssertEqual(content.primaryText, "Fix deep bug")
        XCTAssertEqual(content.secondaryText, "sase:deep-fix · Bugs")
    }

    func testDependencyOwnerDecodes() throws {
        let response = try JSONDecoder().decode(
            CaptureCompletionResponse.self,
            from: Data("""
            {
              "ok": true, "schema_version": 1, "cursor": 30,
              "replacement": {"start": 0, "end": 9},
              "context": "task_dependency", "candidates": [],
              "query": "cash:bu",
              "owner": {
                "kind": "existing_task", "route": "body", "block_id": "excercise",
                "text": "Exercise", "note_path": "body.md",
                "status_symbol": "/", "status_name": "In Progress"
              }
            }
            """.utf8)
        )
        XCTAssertEqual(response.query, "cash:bu")
        XCTAssertEqual(response.owner?.headerText, "@body+excercise")
        XCTAssertEqual(response.owner?.text, "Exercise")
        XCTAssertEqual(response.owner?.notePath, "body.md")
        XCTAssertEqual(response.owner?.statusSymbol, "/")
        XCTAssertEqual(response.owner?.statusName, "In Progress")
        XCTAssertEqual(response.owner?.locationSubtitle, "body.md ^excercise · In Progress")
        XCTAssertTrue(response.owner?.isExistingTask ?? false)
    }

    func testDependencyResponseToleratesOlderBob() throws {
        let response = try JSONDecoder().decode(
            CaptureCompletionResponse.self,
            from: Data("""
            {
              "ok": true, "schema_version": 1, "cursor": 1,
              "replacement": {"start": 0, "end": 1},
              "context": "task_link", "candidates": []
            }
            """.utf8)
        )
        XCTAssertNil(response.query)
        XCTAssertNil(response.owner)
    }

    // MARK: - Grouped view

    func testGroupedSectionsFollowBobOrder() throws {
        let presentation = try workedExamplePresentation()
        XCTAssertEqual(presentation.mode, .grouped)
        let titles = presentation.sections.map { $0.title }
        XCTAssertEqual(titles, ["In Progress", "Next", "cash.md", "ref/chat/memo.md", "Closed history"])
        XCTAssertEqual(presentation.countText, "6 tasks")
    }

    func testHiddenRowsSortLastWithinSection() throws {
        let presentation = try workedExamplePresentation()
        // The hidden memo is the only row in its note section; the open
        // cash section keeps Bob order with the ID-less row in place.
        let cash = try XCTUnwrap(presentation.sections.first { $0.title == "cash.md" })
        XCTAssertEqual(cash.rows.count, 2)
        XCTAssertEqual(cash.rows[0].displayText, "Confirm grocery budget")
    }

    func testClosedHistoryIsSeparate() throws {
        let presentation = try workedExamplePresentation()
        let history = try XCTUnwrap(presentation.sections.last)
        XCTAssertEqual(history.title, "Closed history")
        XCTAssertEqual(history.subtitle, "Non-blocking")
        XCTAssertEqual(history.rows.count, 1)
    }

    /// Closed `~` and `~~` lists are one untitled section, because the scope
    /// capsule already says Closed.
    func testClosedRelationScopeIsOneUntitledSectionInBobOrder() throws {
        for direction in [DependencyPickerDirection.linksTo, .linkedFrom] {
            let index = DependencyPickerIndex(
                candidates: closedHistoryCandidates(),
                direction: direction,
                includesClosedTasks: true
            )
            let presentation = index.presentation(filter: "")
            XCTAssertEqual(presentation.sections.map(\.id), ["closed"])
            let section = try XCTUnwrap(presentation.sections.first)
            XCTAssertEqual(section.kind, .matches)
            XCTAssertEqual(section.title, "")
            XCTAssertNil(section.subtitle)
            XCTAssertEqual(
                section.rows.map(\.id),
                ["c.md|0:row", "a.md|1:row", "b.md|2:row"]
            )
            XCTAssertEqual(section.rows.first?.detail.summary, "Closed history")
        }
    }

    /// An older Bob still mixes closed rows into `&`, where the copy says
    /// they never block.
    func testClosedHistorySummaries() {
        let prerequisite = DependencyPickerIndex(candidates: closedHistoryCandidates())
        let row = prerequisite.presentation(filter: "").sections.last?.rows.first
        XCTAssertEqual(row?.detail.summary, "Closed history — selecting never blocks")
        let relation = DependencyPickerIndex(
            candidates: closedHistoryCandidates(), direction: .linksTo)
        let mixed = relation.presentation(filter: "").sections.last
        XCTAssertEqual(mixed?.title, "Closed history")
        XCTAssertEqual(mixed?.rows.first?.detail.summary, "Closed history")
    }

    /// Three closed rows whose Bob order matches neither note path nor
    /// visibility.
    private func closedHistoryCandidates() -> [CaptureCompletionCandidate] {
        [("c.md", true), ("a.md", false), ("b.md", false)].enumerated().map { index, row in
            CaptureCompletionCandidate(
                replacement: "~\(row.0.dropLast(3)):done",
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
    }

    // MARK: - Rows

    func testIdentifiedRowInsertsBobReplacement() throws {
        let presentation = try workedExamplePresentation()
        let row = try XCTUnwrap(presentation.rowsByID["sase.md|7:aaaa1111"])
        XCTAssertEqual(row.insertion, "&sase:deep-fix")
        XCTAssertNil(row.pendingBlockID)
        XCTAssertNil(row.badgeText)
        XCTAssertEqual(row.detail.insertionPrefix, "&")
    }

    func testIDLessRowOpensExactPathFlow() throws {
        let presentation = try workedExamplePresentation()
        let row = try XCTUnwrap(presentation.rowsByID["cash.md|1:dddd4444"])
        XCTAssertNil(row.insertion)
        let pending = try XCTUnwrap(row.pendingBlockID)
        XCTAssertEqual(pending.route, "cash.md")
        XCTAssertEqual(pending.suggestions, ["call-bank"])
    }

    func testGuardedRowChangesNothing() throws {
        let presentation = try workedExamplePresentation()
        let row = try XCTUnwrap(presentation.rowsByID["sase.md|2:ffff6666"])
        XCTAssertNil(row.insertion)
        XCTAssertNil(row.pendingBlockID)
        XCTAssertEqual(row.badgeText, "Completed tasks never block")
    }

    func testActionLines() throws {
        let index = try DependencyPickerIndex(candidates: workedExampleCandidates())
        let presentation = index.presentation(filter: "")
        let identified = try XCTUnwrap(presentation.rowsByID["sase.md|7:aaaa1111"])
        XCTAssertEqual(index.actionLine(for: identified), "↩ inserts &sase:deep-fix · space adds another &")
        let idLess = try XCTUnwrap(presentation.rowsByID["cash.md|1:dddd4444"])
        XCTAssertEqual(index.actionLine(for: idLess), "↩ adds ^call-bank, then inserts &cash:call-bank")
        let guarded = try XCTUnwrap(presentation.rowsByID["sase.md|2:ffff6666"])
        XCTAssertEqual(index.actionLine(for: guarded), "Completed tasks never block")
    }

    // MARK: - Filtered view

    func testFilterRanksTextFirst() throws {
        let presentation = try workedExamplePresentation(filter: "&budget")
        XCTAssertEqual(presentation.mode, .filtered)
        XCTAssertEqual(presentation.matchCount, 1)
        let row = try XCTUnwrap(presentation.rowsByID["cash.md|12:cccc3333"])
        XCTAssertFalse(row.textMatchRanges.isEmpty)
    }

    func testFilterMatchesLocator() throws {
        let presentation = try workedExamplePresentation(filter: "memo")
        XCTAssertEqual(presentation.matchCount, 1)
        XCTAssertNotNil(presentation.rowsByID["ref/chat/memo.md|20:eeee5555"])
    }

    func testFilterNoMatches() throws {
        let presentation = try workedExamplePresentation(filter: "zzz-no-such-task")
        XCTAssertEqual(presentation.matchCount, 0)
        XCTAssertNotNil(presentation.emptyState)
    }

    // MARK: - Relation closed scope (⌘X)

    func testOpenRelationMissOffersClosedScopeWhenBobOmitsHistory() throws {
        let candidates = try workedExampleCandidates()
        let index = DependencyPickerIndex(
            candidates: candidates,
            direction: .linksTo,
            omittedClosedTasks: 2
        )
        let presentation = index.presentation(filter: "zzz-no-such-task")
        XCTAssertEqual(presentation.matchCount, 0)
        XCTAssertEqual(
            presentation.emptyState?.title,
            "No open tasks match “zzz-no-such-task”"
        )
        XCTAssertEqual(presentation.emptyState?.message, "⌘X Show Closed")
        XCTAssertTrue(presentation.emptyState?.offersClosedScopeToggle ?? false)
    }

    func testOpenRelationMissWithoutOmissionFallsBackToPlainMiss() throws {
        let candidates = try workedExampleCandidates()
        let index = DependencyPickerIndex(candidates: candidates, direction: .linksTo)
        let presentation = index.presentation(filter: "zzz-no-such-task")
        XCTAssertEqual(presentation.emptyState?.title, "No matches")
        XCTAssertFalse(presentation.emptyState?.offersClosedScopeToggle ?? true)
    }

    func testOpenOnlySourcesNeverOfferTheClosedToggle() throws {
        let candidates = try workedExampleCandidates()
        let index = DependencyPickerIndex(
            candidates: candidates,
            direction: .prerequisite,
            omittedClosedTasks: 2
        )
        let presentation = index.presentation(filter: "zzz-no-such-task")
        XCTAssertEqual(presentation.emptyState?.title, "No matches")
        XCTAssertFalse(presentation.emptyState?.offersClosedScopeToggle ?? true)
    }

    func testClosedRelationMissOffersShowOpen() throws {
        let candidates = try workedExampleCandidates()
        let index = DependencyPickerIndex(
            candidates: candidates,
            direction: .linksTo,
            includesClosedTasks: true
        )
        let presentation = index.presentation(filter: "zzz-no-such-task")
        XCTAssertEqual(
            presentation.emptyState?.title,
            "No closed tasks match “zzz-no-such-task”"
        )
        XCTAssertEqual(presentation.emptyState?.message, "⌘X Show Open")
        XCTAssertTrue(presentation.emptyState?.offersClosedScopeToggle ?? false)
    }

    func testClosedRelationMissOffersShowOpenWhenOpenCacheAlsoMisses() throws {
        let candidates = try workedExampleCandidates()
        let index = DependencyPickerIndex(
            candidates: candidates,
            direction: .linksTo,
            includesClosedTasks: true,
            otherScopeCandidates: candidates
        )
        let presentation = index.presentation(filter: "zzz-no-such-task")
        XCTAssertEqual(
            presentation.emptyState?.title,
            "No closed tasks match “zzz-no-such-task”"
        )
        XCTAssertEqual(presentation.emptyState?.message, "⌘X Show Open")
        XCTAssertTrue(presentation.emptyState?.offersClosedScopeToggle ?? false)
    }

    func testLinkedFromClosedMissNamesReadonlyArchive() throws {
        let candidates = try workedExampleCandidates()
        let index = DependencyPickerIndex(
            candidates: candidates,
            direction: .linkedFrom,
            includesClosedTasks: true
        )
        let presentation = index.presentation(filter: "zzz-no-such-task")
        XCTAssertEqual(
            presentation.emptyState?.title,
            "No editable closed tasks match “zzz-no-such-task”"
        )
        XCTAssertFalse(presentation.emptyState?.offersClosedScopeToggle ?? true)
    }

    func testClosedRelationPoolUsesCompletedEmptyState() throws {
        let index = DependencyPickerIndex(
            candidates: [],
            direction: .linksTo,
            includesClosedTasks: true
        )
        XCTAssertEqual(
            index.presentation(filter: "").emptyState?.title,
            "No closed tasks"
        )
    }

    func testOpenRelationPoolUsesOpenEmptyState() throws {
        let index = DependencyPickerIndex(candidates: [], direction: .linksTo)
        XCTAssertEqual(index.presentation(filter: "").emptyState?.title, "No open tasks")
    }

    func testClosedRelationRowShowsCloseDate() throws {
        let closedJSON = """
        [
          {
            "replacement": "~sase:old-ship",
            "ref": "2:ffff6666",
            "note_path": "sase.md",
            "locator": "sase",
            "group": "completed",
            "hidden": false,
            "block_id": "old-ship",
            "requires_block_id": false,
            "block_id_suggestions": [],
            "status_symbol": "x",
            "status_name": "Done",
            "status_type": "DONE",
            "text": "Ship old release",
            "closed": "2026-12-14",
            "line": 2
          }
        ]
        """
        let candidates = try JSONDecoder().decode(
            [CaptureCompletionCandidate].self,
            from: Data(closedJSON.utf8)
        )
        let index = DependencyPickerIndex(
            candidates: candidates,
            direction: .linksTo,
            includesClosedTasks: true
        )
        let presentation = index.presentation(filter: "")
        let row = try XCTUnwrap(presentation.row(id: "sase.md|2:ffff6666"))
        XCTAssertNil(row.scheduledText)
        XCTAssertTrue(
            ["Done Dec 14", "Done Dec 14, 2026"].contains(row.chipText),
            "unexpected chipText: \(String(describing: row.chipText))"
        )
    }

    // MARK: - Owner header

    func testOwnerlessHeaderPromptsForDependent() {
        XCTAssertEqual(
            DependencyPickerIndex.headerTitle(owner: nil, dependentText: nil),
            "Choose a prerequisite"
        )
        XCTAssertEqual(
            DependencyPickerIndex.headerSubtitle(owner: nil, dependentText: nil),
            "Then type the task, or + for an existing one"
        )
    }

    func testExistingOwnerHeader() {
        let owner = DependencyOwner(
            kind: "existing_task",
            route: "body",
            blockID: "excercise",
            text: "Exercise",
            notePath: "body.md",
            statusSymbol: "/",
            statusName: "In Progress"
        )
        XCTAssertEqual(
            DependencyPickerIndex.headerTitle(owner: owner, dependentText: nil),
            "⛓ Exercise depends on\u{2026}"
        )
        XCTAssertEqual(
            DependencyPickerIndex.headerSubtitle(owner: owner, dependentText: nil),
            "body.md ^excercise · In Progress"
        )
    }

    func testNewTaskOwnerHeaderQuotesText() {
        let owner = DependencyOwner(kind: "new_task", text: "Buy Groceries!")
        XCTAssertEqual(
            DependencyPickerIndex.headerTitle(owner: owner, dependentText: "ignored"),
            "⛓ \u{201C}Buy Groceries!\u{201D} depends on\u{2026}"
        )
        XCTAssertNil(DependencyPickerIndex.headerSubtitle(owner: owner, dependentText: "ignored"))
    }

    func testRelationHeadersQuoteOwnerAndTeachFlip() {
        let owner = DependencyOwner(kind: "new_task", text: "Owner")
        XCTAssertEqual(
            DependencyPickerIndex.headerTitle(owner: owner, direction: .linksTo),
            "🪢 \u{201C}Owner\u{201D} links to\u{2026}"
        )
        XCTAssertEqual(
            DependencyPickerIndex.headerTitle(owner: owner, direction: .linkedFrom),
            "🪢 Choose a task that will link to \u{201C}Owner\u{201D}"
        )
        XCTAssertEqual(
            DependencyPickerIndex.headerSubtitle(owner: owner, direction: .linksTo),
            "any task · ~ or = flips direction"
        )
        XCTAssertEqual(
            DependencyPickerIndex.headerTitle(owner: nil, direction: .linksTo),
            "🪢 Choose a task to link to\u{2026}"
        )
    }

    func testRelationRowsBadgeAlreadyLinkedAndArchived() throws {
        let already = CaptureCompletionCandidate(
            replacement: "~tasks:target",
            taskRef: "1:aaaa1111",
            blockID: "target",
            requiresBlockID: false,
            statusSymbol: " ",
            statusName: "Todo",
            text: "Target",
            group: "open",
            notePath: "tasks.md",
            locator: "tasks",
            alreadyLinked: true,
            existingLabel: "follow-up of",
            alsoPrerequisite: true
        )
        let archived = CaptureCompletionCandidate(
            replacement: "~~done/archive:archived-source",
            taskRef: "2:bbbb2222",
            blockID: "archived-source",
            requiresBlockID: false,
            statusSymbol: " ",
            statusName: "Todo",
            text: "Archived source",
            group: "open",
            notePath: "done/archive.md",
            locator: "done/archive"
        )
        let index = DependencyPickerIndex(
            candidates: [already, archived],
            direction: .linksTo
        )
        let presentation = index.presentation(filter: "")
        let linked = try XCTUnwrap(presentation.rowsByID["tasks.md|1:aaaa1111"])
        XCTAssertNil(linked.insertion)
        XCTAssertEqual(linked.badgeText, "Already linked · follow-up of")
        XCTAssertEqual(
            index.actionLine(for: linked),
            "Already linked · follow-up of"
        )
        let linkedChip = try XCTUnwrap(
            index.presentation(filter: "target").rowsByID["tasks.md|1:aaaa1111"]
        )
        XCTAssertEqual(linkedChip.chipText, "Already linked · follow-up of")
        let archivedRow = try XCTUnwrap(
            index.presentation(filter: "archive").rowsByID["done/archive.md|2:bbbb2222"]
        )
        XCTAssertEqual(archivedRow.chipText, "Archived")
        let identified = CaptureCompletionCandidate(
            replacement: "~tasks:source",
            taskRef: "3:cccc3333",
            blockID: "source",
            requiresBlockID: false,
            statusSymbol: " ",
            statusName: "Todo",
            text: "Source",
            group: "open",
            notePath: "tasks.md",
            locator: "tasks"
        )
        let insertIndex = DependencyPickerIndex(candidates: [identified], direction: .linksTo)
        let insertRow = try XCTUnwrap(
            insertIndex.presentation(filter: "").rowsByID["tasks.md|3:cccc3333"]
        )
        XCTAssertEqual(
            insertIndex.actionLine(for: insertRow),
            "↩ link · ⌃↩ link with a relation · ~ or = flips direction"
        )
    }

    func testThisNoteGroupRendersFirst() throws {
        let thisNote = CaptureCompletionCandidate(
            replacement: "&body:hospital-swarm",
            taskRef: "30:32a6a0da",
            blockID: "hospital-swarm",
            requiresBlockID: false,
            statusSymbol: "?",
            statusName: "Blocked",
            text: "Launch swarm to find hospital!",
            group: "in_this_note",
            notePath: "body.md",
            locator: "body"
        )
        let inProgress = CaptureCompletionCandidate(
            replacement: "&sase:deep-fix",
            taskRef: "7:aaaa1111",
            blockID: "deep-fix",
            requiresBlockID: false,
            statusSymbol: "/",
            statusName: "In Progress",
            text: "Fix deep bug",
            group: "in_progress",
            notePath: "sase.md",
            locator: "sase"
        )
        let presentation = DependencyPickerIndex(
            candidates: [thisNote, inProgress]
        ).presentation(filter: "")
        XCTAssertEqual(presentation.sections.map(\.kind), [.thisNote, .unqueuedInProgress])
        XCTAssertEqual(presentation.sections.map(\.title), ["This note", "In Progress"])
        XCTAssertEqual(presentation.sections.first?.rows.first?.displayText, "Launch swarm to find hospital!")
    }

    func testBlocksDirectionUsesStarCopyAndAlreadyBlockedState() throws {
        let candidate = CaptureCompletionCandidate(
            replacement: "*job:cleanup",
            taskRef: "4:aaaa1111",
            blockID: "cleanup",
            requiresBlockID: false,
            statusSymbol: " ",
            statusName: "Todo",
            statusType: "TODO",
            text: "Clean up",
            section: "Tasks",
            group: "open",
            notePath: "job.md",
            locator: "job"
        )
        let alreadyBlocked = CaptureCompletionCandidate(
            replacement: "*job:cleanup",
            taskRef: "5:bbbb2222",
            blockID: "cleanup",
            requiresBlockID: false,
            statusSymbol: "?",
            statusName: "Blocked",
            statusType: "BLOCKED",
            text: "Clean up",
            section: "Tasks",
            group: "open",
            notePath: "job.md",
            locator: "job",
            alreadyBlocked: true
        )
        let index = DependencyPickerIndex(
            candidates: [candidate, alreadyBlocked],
            direction: .blocks
        )
        let presentation = index.presentation(filter: "*cleanup")
        let row = try XCTUnwrap(presentation.rowsByID["job.md|4:aaaa1111"])
        XCTAssertEqual(row.insertion, "*job:cleanup")
        XCTAssertEqual(row.detail.insertionPrefix, "*")
        XCTAssertEqual(row.detail.summary, "Becomes Blocked until this is done")
        XCTAssertEqual(index.actionLine(for: row), "↩ inserts *job:cleanup · space adds another *")

        let duplicate = try XCTUnwrap(presentation.rowsByID["job.md|5:bbbb2222"])
        XCTAssertNil(duplicate.insertion)
        XCTAssertEqual(duplicate.badgeText, "Already blocked")
        XCTAssertEqual(duplicate.detail.summary, "Already blocked — accepting changes nothing")
        XCTAssertEqual(index.actionLine(for: duplicate), "Already blocked")
    }

    func testBlocksOwnerlessHeader() {
        XCTAssertEqual(
            DependencyPickerIndex.headerTitle(owner: nil, dependentText: nil, direction: .blocks),
            "Choose a task to block"
        )
    }

    func testRelationTieCapsulesAndSummaries() throws {
        let prerequisite = CaptureCompletionCandidate(
            replacement: "~tasks:target",
            taskRef: "1:aaaa1111",
            blockID: "target",
            requiresBlockID: false,
            statusSymbol: " ",
            statusName: "Todo",
            text: "Target",
            group: "open",
            notePath: "tasks.md",
            locator: "tasks",
            dependencyTie: "prerequisite",
            plainLink: nil
        )
        let dependent = CaptureCompletionCandidate(
            replacement: "~tasks:follower",
            taskRef: "2:bbbb2222",
            blockID: "follower",
            requiresBlockID: false,
            statusSymbol: " ",
            statusName: "Todo",
            text: "Follower",
            group: "open",
            notePath: "tasks.md",
            locator: "tasks",
            dependencyTie: "dependent"
        )
        let index = DependencyPickerIndex(
            candidates: [prerequisite, dependent],
            direction: .linksTo
        )
        let filtered = index.presentation(filter: "tasks")
        let prerequisiteRow = try XCTUnwrap(filtered.rowsByID["tasks.md|1:aaaa1111"])
        XCTAssertEqual(prerequisiteRow.chipText, "Prerequisite · ~ needs a label")
        XCTAssertEqual(
            prerequisiteRow.detail.summary,
            "Already tied by a dependency · a plain ~ adds nothing; add a |label to relate them"
        )
        let dependentRow = try XCTUnwrap(filtered.rowsByID["tasks.md|2:bbbb2222"])
        XCTAssertEqual(dependentRow.chipText, "Waits on this · ~ needs a label")
        XCTAssertEqual(
            dependentRow.detail.summary,
            "Already tied by a dependency · a plain ~ adds nothing; add a |label to relate them"
        )
        let grouped = index.presentation(filter: "")
        let groupedRow = try XCTUnwrap(grouped.rowsByID["tasks.md|1:aaaa1111"])
        XCTAssertEqual(
            groupedRow.detail.summary,
            "Already tied by a dependency · a plain ~ adds nothing; add a |label to relate them"
        )
    }

    func testRelationTieKeepsAlreadyLinkedChipAndShowsTieInSummary() throws {
        let labelled = CaptureCompletionCandidate(
            replacement: "~tasks:target",
            taskRef: "1:aaaa1111",
            blockID: "target",
            requiresBlockID: false,
            statusSymbol: " ",
            statusName: "Todo",
            text: "Target",
            group: "open",
            notePath: "tasks.md",
            locator: "tasks",
            alreadyLinked: true,
            existingLabel: "follow-up of",
            dependencyTie: "prerequisite"
        )
        let index = DependencyPickerIndex(candidates: [labelled], direction: .linksTo)
        let filtered = index.presentation(filter: "target")
        let row = try XCTUnwrap(filtered.rowsByID["tasks.md|1:aaaa1111"])
        XCTAssertEqual(row.chipText, "Already linked · follow-up of")
        XCTAssertEqual(
            row.detail.summary,
            "Already linked · follow-up of — accepting changes nothing · tied as a prerequisite"
        )
    }

    func testDependencyPlainLinkCapsulesAndSummaries() throws {
        let linked = CaptureCompletionCandidate(
            replacement: "&tasks:peer",
            taskRef: "1:aaaa1111",
            blockID: "peer",
            requiresBlockID: false,
            statusSymbol: " ",
            statusName: "Todo",
            text: "Peer",
            group: "open",
            notePath: "tasks.md",
            locator: "tasks",
            plainLink: "both"
        )
        let prerequisiteIndex = DependencyPickerIndex(
            candidates: [linked],
            direction: .prerequisite
        )
        let prerequisiteRow = try XCTUnwrap(
            prerequisiteIndex.presentation(filter: "peer").rowsByID["tasks.md|1:aaaa1111"]
        )
        XCTAssertEqual(prerequisiteRow.chipText, "Linked · & replaces the link")
        XCTAssertEqual(
            prerequisiteRow.detail.summary,
            "Replaces the plain link · Open · will block the dependent until finished"
        )

        let blocked = CaptureCompletionCandidate(
            replacement: "*tasks:peer",
            taskRef: "2:bbbb2222",
            blockID: "peer",
            requiresBlockID: false,
            statusSymbol: " ",
            statusName: "Todo",
            text: "Peer",
            group: "open",
            notePath: "tasks.md",
            locator: "tasks",
            plainLink: "from"
        )
        let blocksIndex = DependencyPickerIndex(candidates: [blocked], direction: .blocks)
        let blockedRow = try XCTUnwrap(
            blocksIndex.presentation(filter: "peer").rowsByID["tasks.md|2:bbbb2222"]
        )
        XCTAssertEqual(blockedRow.chipText, "Linked · * replaces the link")
        XCTAssertEqual(
            blockedRow.detail.summary,
            "Replaces the plain link · Becomes Blocked until this is done"
        )
    }
}
