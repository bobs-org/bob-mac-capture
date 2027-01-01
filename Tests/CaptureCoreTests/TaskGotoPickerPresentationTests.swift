import XCTest

@testable import CaptureCore

final class TaskGotoPickerPresentationTests: XCTestCase {
    private func candidates() throws -> [CaptureCompletionCandidate] {
        let fixture = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/task-goto-candidates.json")
        return try JSONDecoder().decode(
            [CaptureCompletionCandidate].self,
            from: Data(contentsOf: fixture)
        )
    }

    private func closedCandidates() throws -> [CaptureCompletionCandidate] {
        let fixture = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/task-goto-complete-closed.json")
        let object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(contentsOf: fixture)) as? [String: Any]
        )
        let data = try JSONSerialization.data(withJSONObject: try XCTUnwrap(object["candidates"]))
        return try JSONDecoder().decode([CaptureCompletionCandidate].self, from: data)
    }

    func testDecodesTaskGotoDestinationFieldsAndBuildsSelectableRows() throws {
        let candidates = try candidates()
        XCTAssertEqual(candidates[0].notePath, "Areas/dev.md")
        XCTAssertEqual(candidates[0].target, "/Users/example/Vault/Areas/dev.md")
        XCTAssertEqual(candidates[0].taskRef, "42:abcd1234")
        XCTAssertNil(candidates[0].blockID)

        let index = TaskLinkPickerIndex(candidates: candidates, mode: .taskGoto)
        let presentation = index.presentation(filter: "")
        XCTAssertEqual(presentation.mode, .grouped)
        XCTAssertEqual(presentation.countText, "3 tasks")

        let idless = try XCTUnwrap(presentation.row(id: "Areas/dev.md|42:abcd1234"))
        XCTAssertTrue(idless.isSelectable)
        XCTAssertNil(idless.insertion)
        XCTAssertNil(idless.pendingBlockID)
        XCTAssertNil(idless.blockID)
        // The text gains its year once the fixture's date is no longer this year.
        XCTAssertEqual(
            idless.scheduledText,
            TaskLinkPickerIndex.formattedScheduledDate("2026-10-03")
        )
        XCTAssertFalse(idless.pullsForward)
        XCTAssertEqual(
            index.actionLine(for: idless),
            "↩ Opens Areas/dev.md at line 42"
        )
        XCTAssertEqual(
            idless.taskGotoDestination,
            CaptureTaskGotoDestination(
                target: "/Users/example/Vault/Areas/dev.md",
                notePath: "Areas/dev.md",
                line: 42,
                ref: "42:abcd1234"
            )
        )
    }

    func testTaskGotoKeepsTheTaskLinkCatalogOrderAndQueryRanking() throws {
        let candidates = try candidates()
        let goto = TaskLinkPickerIndex(candidates: candidates, mode: .taskGoto)
        let link = TaskLinkPickerIndex(candidates: candidates)

        let gotoAll = goto.presentation(filter: "")
        let linkAll = link.presentation(filter: "")
        XCTAssertEqual(
            gotoAll.sections.flatMap(\.rows).map(\.displayText),
            linkAll.sections.flatMap(\.rows).map(\.displayText)
        )

        let gotoMatches = goto.presentation(filter: "ship")
        let linkMatches = link.presentation(filter: ":ship")
        XCTAssertEqual(
            gotoMatches.sections.flatMap(\.rows).map(\.displayText),
            linkMatches.sections.flatMap(\.rows).map(\.displayText)
        )
        XCTAssertEqual(gotoMatches.orderedRowIDs, ["Projects/Launch.md|9:beef9876"])

        let project = try XCTUnwrap(gotoMatches.row(id: "Projects/Launch.md|9:beef9876"))
        XCTAssertEqual(
            goto.actionLine(for: project),
            "↩ Opens Projects/Launch.md at ^ship-it"
        )
        XCTAssertEqual(
            project.taskGotoDestination?.target,
            "/Users/example/Vault/Projects/Launch.md"
        )

        let inbox = try XCTUnwrap(gotoAll.row(id: "Inbox.md|4:1020abcd"))
        XCTAssertEqual(
            goto.actionLine(for: inbox),
            "↩ Opens Inbox.md at line 4"
        )
    }

    func testMissingTaskGotoDestinationDoesNotBecomeALinkOrBlockIDPrompt() throws {
        let candidate = CaptureCompletionCandidate(
            replacement: "",
            route: "inbox",
            taskRef: "1:abcd1234",
            requiresBlockID: true,
            text: "Call the bank",
            line: 1,
            notePath: "Inbox.md"
        )
        let index = TaskLinkPickerIndex(candidates: [candidate], mode: .taskGoto)
        let row = try XCTUnwrap(index.presentation(filter: "").row(id: "Inbox.md|1:abcd1234"))

        XCTAssertTrue(row.isSelectable)
        XCTAssertNil(row.insertion)
        XCTAssertNil(row.pendingBlockID)
        XCTAssertNil(row.taskGotoDestination)
        XCTAssertEqual(index.actionLine(for: row), "Task location unavailable")
    }

    func testCompletedTasksTrailOpenRowsAndUseVaultPathKeys() throws {
        let all = try closedCandidates()
        let index = TaskLinkPickerIndex(candidates: all, mode: .taskGoto)
        let presentation = index.presentation(filter: "")
        let openCandidates = all.filter { $0.group != "completed" }
        let openOnly = TaskLinkPickerIndex(candidates: openCandidates, mode: .taskGoto)
            .presentation(filter: "")

        XCTAssertEqual(
            Array(presentation.orderedRowIDs.prefix(openOnly.orderedRowIDs.count)),
            openOnly.orderedRowIDs
        )
        XCTAssertEqual(presentation.sections.last?.title, "Completed")
        XCTAssertEqual(presentation.sections.last?.kind, .other)
        XCTAssertEqual(
            presentation.sections.last?.rows.map(\.id),
            [
                "done/old.md|12:deadbeef", "mac_inbox.md|13:cafebabe",
                "References/old.md|12:deadbeef",
            ]
        )

        let done = try XCTUnwrap(presentation.row(id: "done/old.md|12:deadbeef"))
        XCTAssertEqual(done.glyph, .task(.done))
        XCTAssertNil(done.scheduledText)
        XCTAssertEqual(done.chipText, "Archived")
        XCTAssertEqual(done.taskGotoDestination?.target, "/tmp/bob-fixture/done/old.md")
        XCTAssertEqual(
            index.actionLine(for: done),
            "↩ Opens done/old.md at ^old-fix"
        )
        let duplicateLocator = try XCTUnwrap(presentation.row(id: "References/old.md|12:deadbeef"))
        XCTAssertEqual(duplicateLocator.route, "shared")
    }

    func testFilteredGoToMatchesKeepOpenTasksBeforeCompletedTasks() throws {
        var all = try closedCandidates()
        all.insert(
            CaptureCompletionCandidate(
                replacement: "",
                route: "old-work",
                taskRef: "1:11111111",
                statusSymbol: " ",
                statusName: "Todo",
                text: "Old issue follow-up",
                line: 1,
                group: "note",
                notePath: "Areas/old-work.md"
            ),
            at: 0
        )
        let index = TaskLinkPickerIndex(candidates: all, mode: .taskGoto)
        let rows = index.presentation(filter: "old").sections.flatMap(\.rows)

        XCTAssertGreaterThan(rows.count, 1)
        XCTAssertEqual(rows.first?.id, "Areas/old-work.md|1:11111111")
        XCTAssertTrue(
            rows.dropFirst().allSatisfy {
                $0.id.contains("|") && $0.id != "Areas/old-work.md|1:11111111"
            })
    }

    func testCompletedOnlyCandidatesGroupIntoSingleCompletedSection() throws {
        let closed = try closedCandidates()
        XCTAssertFalse(closed.isEmpty)
        XCTAssertTrue(closed.allSatisfy { $0.group == "completed" })
        let index = TaskLinkPickerIndex(
            candidates: closed,
            mode: .taskGoto,
            includesClosedTasks: true
        )
        let presentation = index.presentation(filter: "")
        XCTAssertEqual(presentation.sections.count, 1)
        XCTAssertEqual(presentation.sections.first?.title, "")
        XCTAssertEqual(presentation.sections.first?.kind, .matches)
        XCTAssertEqual(
            presentation.sections.first?.rows.map(\.id),
            [
                "done/old.md|12:deadbeef", "mac_inbox.md|13:cafebabe",
                "References/old.md|12:deadbeef",
            ]
        )
        XCTAssertEqual(
            presentation.orderedRowIDs,
            [
                "done/old.md|12:deadbeef", "mac_inbox.md|13:cafebabe",
                "References/old.md|12:deadbeef",
            ]
        )
        let filtered = index.presentation(filter: "old").sections.flatMap(\.rows)
        XCTAssertEqual(filtered.count, 2)
        XCTAssertTrue(filtered.allSatisfy { $0.id.contains("old.md|12:deadbeef") })
    }

    func testTaskGotoSourceNeedAndCompletionContextStrings() throws {
        XCTAssertNil(CapturePickerSource.taskGoto.triggerByte)
        XCTAssertEqual(CapturePickerSource.taskGoto.scopeSymbolText, "⌃F")
        XCTAssertEqual(CapturePickerSource.taskGoto.gotoScope, .tasks)
        XCTAssertEqual(CapturePickerSource.noteGoto.gotoScope, .notes)
        XCTAssertNil(CapturePickerSource.taskLink.gotoScope)
        XCTAssertEqual(CapturePickerSource.taskGoto.scopeCaption, "Go To · Tasks")
        XCTAssertEqual(
            CapturePickerSource.taskGoto.scopeCaption(includesClosedTasks: true),
            "Go To · Closed"
        )
        XCTAssertEqual(
            CapturePickerSource.taskGoto.filterPlaceholder,
            "Search tasks to open by text, note, or ^id"
        )
        XCTAssertEqual(CapturePickerSource.taskGoto.appearedAnnouncementPrefix, "Go To Tasks")
        XCTAssertEqual(
            CapturePickerSource.taskGoto.keyHintItems(includesClosedTasks: true)
                .first(where: { $0.keys == "⌘X" })?.action,
            "Show Open"
        )
        let emptyCompleted = TaskLinkPickerIndex(
            candidates: [],
            mode: .taskGoto,
            includesClosedTasks: true
        ).presentation(filter: "")
        XCTAssertEqual(emptyCompleted.emptyState, .noClosedTasks)
        XCTAssertEqual(emptyCompleted.emptyState?.title, "No closed tasks")
        XCTAssertTrue(
            CapturePickerSource.taskGoto.keyHintsAccessibilityLabel()
                .contains("Control F to switch to notes")
        )
        XCTAssertEqual(CapturePickerNeed.taskGoto.statusText, "Press ⌃⇧F to search tasks")
        XCTAssertEqual(
            CapturePickerSource.taskGoto.chipHelp, "Search tasks to open (Control-Shift-F).")
        XCTAssertFalse(CapturePickerNeed.taskGoto.usesTokenStartPool)
        XCTAssertEqual(CaptureCompletionContext(rawContext: "task_goto"), .taskGoto)

        let candidate = try candidates()[0]
        let content = completionRowContent(for: candidate, context: "task_goto", query: "")
        XCTAssertEqual(content.contextLabel, "Task to open")
        XCTAssertEqual(content.secondaryText, "Areas/dev.md:line 42")
        XCTAssertTrue(content.accessibilityHint.contains("without changing the vault"))
    }

    func testDuplicateShowsGoToRowsWithItsOwnWords() throws {
        let source = CapturePickerSource.taskDuplicate
        XCTAssertEqual(source.gotoScope, .tasks)
        XCTAssertTrue(source.isGoto)
        XCTAssertNil(source.triggerByte)
        XCTAssertEqual(source.closedTaskScopeKind, .taskGoto)
        XCTAssertTrue(source.supportsClosedTaskScope)
        XCTAssertEqual(source.scopeSymbolText, "⌘D")
        XCTAssertEqual(source.scopeCaption, "Duplicate")
        XCTAssertEqual(source.scopeCaption(includesClosedTasks: true), "Duplicate · Closed")
        XCTAssertEqual(source.appearedAnnouncementPrefix, "Tasks to duplicate")
        XCTAssertEqual(source.chipIcon, "plus.square.on.square")
        XCTAssertEqual(
            source.keyHintVariants().map { $0.map(\.keys) }, [["↑↓", "↩", "⌘X", "⌃F", "esc"]])
        XCTAssertEqual(
            source.keyHintItems(includesClosedTasks: true).map(\.action),
            ["Move", "Insert Copy", "Show Open", "Go To", "Clear / Cancel"])
        // Go To names the other verb, and drops it first in a narrow panel.
        XCTAssertEqual(
            CapturePickerSource.taskGoto.keyHintVariants().map { $0.map(\.keys) },
            [["↑↓", "↩", "⌃F", "⌘X", "⌘D", "esc"], ["↑↓", "↩", "⌃F", "⌘X", "esc"]])

        let candidates = try candidates()
        for filter in ["", "e"] {
            let goto = TaskLinkPickerIndex(candidates: candidates, mode: .taskGoto)
                .presentation(filter: filter)
            let index = TaskLinkPickerIndex(candidates: candidates, mode: .taskDuplicate)
            let duplicate = index.presentation(filter: filter)
            XCTAssertFalse(goto.orderedRowIDs.isEmpty)
            XCTAssertEqual(duplicate, goto)
            let row = try XCTUnwrap(duplicate.orderedRowIDs.first.flatMap(duplicate.row(id:)))
            XCTAssertNil(row.insertion)
            XCTAssertNil(row.pendingBlockID)
            XCTAssertEqual(index.actionLine(for: row), "Inserts a copy into your draft")
        }

        func empty(_ closed: Bool, _ filter: String = "") -> CapturePickerEmptyState? {
            TaskLinkPickerIndex(
                candidates: filter.isEmpty ? [] : candidates, mode: .taskDuplicate,
                includesClosedTasks: closed
            ).presentation(filter: filter).emptyState
        }
        XCTAssertEqual(empty(false), .noTasksToDuplicate)
        XCTAssertEqual(empty(true), .noClosedTasks)
        XCTAssertEqual(
            empty(false, "zzzz"), .noMatches(query: "zzzz", noun: "tasks to duplicate"))
        XCTAssertEqual(
            CapturePickerEmptyState.gotoUnsupported(.tasks, duplicates: true).title,
            "Update bob to duplicate tasks")
        XCTAssertTrue(
            CapturePickerEmptyState.gotoUnavailable(.tasks, duplicates: true).message
                .contains("then Command-D to try again"))
    }

    func testTaskGotoURLStrictlyEncodesAndValidatesProtocolParameters() throws {
        let url = try XCTUnwrap(
            ObsidianOpenURL.taskGotoURL(
                path: "/Users/bryan/Vault/Café + notes & more # 100% = yes.md",
                line: 42,
                ref: "42:abcd1234",
                blockID: "cash-notes"
            )
        )
        XCTAssertEqual(url.scheme, "obsidian")
        XCTAssertEqual(url.host, "bob-goto-task")
        XCTAssertEqual(
            url.absoluteString,
            "obsidian://bob-goto-task?path=/Users/bryan/Vault/Caf%C3%A9%20%2B%20notes%20%26%20more%20%23%20100%25%20%3D%20yes.md&line=42&ref=42%3Aabcd1234&block=cash-notes"
        )
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(
            components.queryItems?.map(\.name),
            ["path", "line", "ref", "block"]
        )
        XCTAssertEqual(
            components.queryItems?.first { $0.name == "path" }?.value,
            "/Users/bryan/Vault/Café + notes & more # 100% = yes.md"
        )

        XCTAssertNil(ObsidianOpenURL.taskGotoURL(path: "relative.md", line: 1, ref: "1:abcd1234"))
        XCTAssertNil(ObsidianOpenURL.taskGotoURL(path: "/note.md", line: 0, ref: "1:abcd1234"))
        XCTAssertNil(ObsidianOpenURL.taskGotoURL(path: "/note.md", line: 1, ref: "01:abcd1234"))
        XCTAssertNil(ObsidianOpenURL.taskGotoURL(path: "/note.md", line: 1, ref: "1:ABCDEF12"))
        XCTAssertNil(
            ObsidianOpenURL.taskGotoURL(
                path: "/note.md",
                line: 1,
                ref: "1:abcd1234",
                blockID: "bad_id"
            )
        )
    }

    func testTaskGotoURLOmitsRefQueryItemWhenRefIsNil() throws {
        let url = try XCTUnwrap(
            ObsidianOpenURL.taskGotoURL(path: "/note.md", line: 1, ref: nil)
        )
        XCTAssertEqual(url.absoluteString, "obsidian://bob-goto-task?path=/note.md&line=1")
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.queryItems?.map(\.name), ["path", "line"])
        XCTAssertNil(components.queryItems?.first { $0.name == "ref" })
    }

    func testTaskGotoURLStillRejectsInvalidNonNilRef() {
        XCTAssertNil(ObsidianOpenURL.taskGotoURL(path: "/note.md", line: 1, ref: "1:ABCDEF12"))
        XCTAssertNil(ObsidianOpenURL.taskGotoURL(path: "/note.md", line: 1, ref: "01:abcd1234"))
    }
}
