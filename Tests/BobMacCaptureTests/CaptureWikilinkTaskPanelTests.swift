import AppKit
import CaptureCore
import Foundation
import XCTest

@testable import BobMacCapture

/// Task Wikilink picker panel wiring: auto-open only on a written second
/// `(` and burst typing; the chip on caret moves and
/// Backspace; closed and multiword chip reopen; Escape suppression;
/// Backspace leaving `(`; accept/caret/no inline list; missing-replacement
/// no-op; filter clearing without a refetch; stale guard; the ID prompt
/// success/failure/Escape/filter-restoration/old-Bob paths;
/// `--allow-closed` for Done and Cancelled history; and the Command-X
/// completed scope with no automatic history load: a zero-match miss names
/// the closed scope instead of fetching it.
@MainActor
final class CaptureWikilinkTaskPanelTests: XCTestCase {
    private func identifiedCandidate() -> CaptureCompletionCandidate {
        CaptureCompletionCandidate(
            replacement: "[[sase_cleanup#^no-idle]]",
            taskRef: "1:fa53e656",
            blockID: "no-idle",
            requiresBlockID: false,
            statusSymbol: "/",
            statusName: "In Progress",
            statusType: "IN_PROGRESS",
            text: "Stop idling when no agents run",
            cursorAfter: 35,
            linkTarget: "sase_cleanup",
            group: "in_progress",
            notePath: "sase_cleanup.md",
            locator: "sase_cleanup"
        )
    }

    private func idlessCandidate() -> CaptureCompletionCandidate {
        CaptureCompletionCandidate(
            replacement: "",
            taskRef: "2:c37a3d45",
            requiresBlockID: true,
            statusSymbol: " ",
            statusName: "Todo",
            statusType: "TODO",
            text: "Inbox plain",
            linkTarget: "mac_inbox",
            blockIDSuggestions: ["inbox-plain"],
            group: "in_this_note",
            notePath: "mac_inbox.md",
            locator: "mac_inbox"
        )
    }

    private func historyCandidate() -> CaptureCompletionCandidate {
        CaptureCompletionCandidate(
            replacement: "",
            taskRef: "9:history000",
            requiresBlockID: true,
            statusSymbol: "x",
            statusName: "Done",
            statusType: "DONE",
            text: "Old done without id",
            linkTarget: "home",
            blockIDSuggestions: ["old-done"],
            group: "completed",
            notePath: "home.md",
            locator: "home"
        )
    }

    private func cancelledCandidate() -> CaptureCompletionCandidate {
        CaptureCompletionCandidate(
            replacement: "",
            taskRef: "6:cancelled000",
            requiresBlockID: true,
            statusSymbol: "-",
            statusName: "Cancelled",
            statusType: "CANCELLED",
            text: "Old cancelled without id",
            linkTarget: "home",
            blockIDSuggestions: ["old-cancelled"],
            group: "completed",
            notePath: "home.md",
            locator: "home"
        )
    }

    private func missingReplacementCandidate() -> CaptureCompletionCandidate {
        CaptureCompletionCandidate(
            replacement: "",
            taskRef: "3:missing000",
            requiresBlockID: false,
            statusSymbol: " ",
            statusName: "Todo",
            statusType: "TODO",
            text: "Replacement missing",
            linkTarget: "mac_inbox",
            group: "in_this_note",
            notePath: "mac_inbox.md",
            locator: "mac_inbox"
        )
    }

    private func disabledCandidate() -> CaptureCompletionCandidate {
        CaptureCompletionCandidate(
            replacement: "",
            taskRef: "7:gggg7777",
            blockID: "twin",
            requiresBlockID: false,
            statusSymbol: " ",
            statusName: "Todo",
            statusType: "TODO",
            text: "Second twin",
            linkTarget: "twin",
            group: "open",
            notePath: "twin.md",
            locator: "twin",
            disabledReason: "duplicate block ID ^twin in twin.md"
        )
    }

    private func installPicker() -> CapturePanelModel {
        let model = CapturePanelModel()
        model.installWikilinkTaskPickerForPreviews(
            candidates: [
                identifiedCandidate(), idlessCandidate(), historyCandidate(), disabledCandidate(),
            ],
            draft: "Follow up ((",
            replacement: CaptureRange(start: 10, end: 12)
        )
        return model
    }

    func testAcceptInsertsBobReplacement() {
        let model = installPicker()
        XCTAssertTrue(model.pickerVisible)
        XCTAssertTrue(model.pickerSourceIsWikilinkTask)
        model.acceptPickerRow(id: "sase_cleanup.md|1:fa53e656", submitAfterInsert: false)
        XCTAssertEqual(model.plainDraft, "Follow up [[sase_cleanup#^no-idle]]")
        XCTAssertFalse(model.pickerVisible)
        XCTAssertEqual(model.statusText, "Inserted [[sase_cleanup#^no-idle]]")
    }

    func testAcceptPlacesCaretAtCursorAfter() {
        let model = installPicker()
        model.acceptPickerRow(id: "sase_cleanup.md|1:fa53e656", submitAfterInsert: false)
        XCTAssertEqual(model.plainDraft, "Follow up [[sase_cleanup#^no-idle]]")
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), 35)
    }

    func testMarkerHighlightUsesBobDescriptor() {
        let model = installPicker()
        XCTAssertEqual(model.pickerMarkerHighlight, CaptureRange(start: 10, end: 12))
    }

    func testClosedChipReopenSeedsBobQuery() {
        let model = CapturePanelModel()
        model.installWikilinkTaskPickerForPreviews(
            candidates: [identifiedCandidate()],
            filter: "foo",
            draft: "Follow up ((foo))",
            replacement: CaptureRange(start: 10, end: 17)
        )
        XCTAssertTrue(model.pickerVisible)
        // First Escape clears the filter; second Escape parks the chip.
        model.escapePicker()
        model.escapePicker()
        XCTAssertTrue(model.pickerChipVisible)
        model.openPickerFromChip()
        XCTAssertTrue(model.pickerVisible)
        XCTAssertEqual(model.picker?.filterText, "foo")
    }

    func testMultiwordChipReopenSeedsBobQuery() {
        let model = CapturePanelModel()
        model.installWikilinkTaskPickerForPreviews(
            candidates: [identifiedCandidate()],
            filter: "foo bar",
            draft: "Follow up ((foo bar))",
            replacement: CaptureRange(start: 10, end: 21)
        )
        XCTAssertTrue(model.pickerVisible)
        // First Escape clears the filter; second Escape parks the chip.
        model.escapePicker()
        model.escapePicker()
        XCTAssertTrue(model.pickerChipVisible)
        model.openPickerFromChip()
        XCTAssertTrue(model.pickerVisible)
        XCTAssertEqual(model.picker?.filterText, "foo bar")
    }

    func testCancelledIdlessPromptCarriesAllowClosed() {
        let model = CapturePanelModel()
        model.installWikilinkTaskPickerForPreviews(
            candidates: [identifiedCandidate(), cancelledCandidate()],
            draft: "Follow up ((",
            replacement: CaptureRange(start: 10, end: 12)
        )
        model.acceptPickerRow(id: "home.md|6:cancelled000", submitAfterInsert: false)
        XCTAssertTrue(model.taskIDPromptVisible)
        XCTAssertTrue(model.taskIDPromptIsWikilinkTask)
        if case .wikilinkTask(_, _, _, _, _, let allowClosed, _) = model.taskIDPrompt?.purpose {
            XCTAssertTrue(allowClosed)
        } else {
            XCTFail("expected wikilinkTask purpose")
        }
    }

    func testFilterClearingRevealsFullPoolLocally() {
        let model = installPicker()
        let fullCount = model.pickerPresentation?.orderedRowIDs.count ?? 0
        XCTAssertGreaterThan(fullCount, 0)
        // Narrowing then clearing the filter recomputes rows from Bob's
        // original candidate pool without another subprocess.
        model.updatePickerFilter("zzz-no-match")
        model.updatePickerFilter("")
        XCTAssertTrue(model.pickerVisible)
        XCTAssertEqual(model.pickerPresentation?.orderedRowIDs.count, fullCount)
    }

    func testMissingReplacementKeepsPickerOpen() {
        let model = CapturePanelModel()
        model.installWikilinkTaskPickerForPreviews(
            candidates: [identifiedCandidate(), missingReplacementCandidate()],
            draft: "Follow up ((",
            replacement: CaptureRange(start: 10, end: 12)
        )
        // A row with no insertable replacement and no Add block ID flow is
        // a no-op: the draft is unchanged and the picker stays open.
        model.acceptPickerRow(id: "mac_inbox.md|3:missing000", submitAfterInsert: false)
        XCTAssertEqual(model.plainDraft, "Follow up ((")
        XCTAssertTrue(model.pickerVisible)
    }

    func testEscapePromptRestoresFilter() {
        let model = CapturePanelModel()
        model.installWikilinkTaskPickerForPreviews(
            candidates: [identifiedCandidate(), idlessCandidate()],
            filter: "plain",
            draft: "Follow up ((",
            replacement: CaptureRange(start: 10, end: 12)
        )
        model.acceptPickerRow(id: "mac_inbox.md|2:c37a3d45", submitAfterInsert: false)
        XCTAssertTrue(model.taskIDPromptVisible)
        model.cancelTaskIDPrompt()
        XCTAssertTrue(model.pickerVisible)
        XCTAssertTrue(model.pickerSourceIsWikilinkTask)
        XCTAssertEqual(model.picker?.filterText, "plain")
    }

    func testSecondParenBurstAutoOpens() async throws {
        let model = try liveModel()
        model.plainDraft = "Follow up ("
        model.editorTextDidChange(cursorUTF8Offset: 11)
        await waitUntil { model.latestParse?.input == model.plainDraft }
        model.plainDraft = "Follow up (("
        model.editorTextDidChange(cursorUTF8Offset: 12)
        await waitUntil { model.pickerVisible }
        await model.waitForPickerPresentationForTests()
        XCTAssertTrue(model.pickerSourceIsWikilinkTask)
        XCTAssertFalse(model.picker?.candidates.isEmpty ?? true)
    }

    func testWikilinkTaskSpansRemainAvailableAtTheCaret() async throws {
        let model = try liveModel()
        model.plainDraft = "Follow up ((s"
        model.editorTextDidChange(cursorUTF8Offset: 13)
        await waitUntil { model.latestParse?.input == model.plainDraft }
        // Bob's wikilink task spans still open the picker at the query.
        XCTAssertEqual(
            model.latestParse?.spans.map(\.kind),
            ["wikilink_task_delimiter", "wikilink_task_query"]
        )
        await waitUntil { model.pickerVisible }
        XCTAssertTrue(model.pickerSourceIsWikilinkTask)
        XCTAssertFalse(model.picker?.candidates.isEmpty ?? true)
    }

    func testInvalidBlockIDKeepsPromptOpen() async throws {
        let model = try liveModel()
        model.plainDraft = "Follow up (("
        model.editorTextDidChange(cursorUTF8Offset: 12)
        await waitUntil { model.pickerVisible }
        await model.waitForPickerPresentationForTests()
        await waitUntil {
            guard let presentation = model.pickerPresentation else { return false }
            return presentation.orderedRowIDs.contains {
                presentation.row(id: $0)?.pendingBlockID != nil
            }
        }
        let idlessID = try XCTUnwrap(
            model.pickerPresentation?.orderedRowIDs.first {
                model.pickerPresentation?.row(id: $0)?.pendingBlockID != nil
            }
        )
        model.acceptPickerRow(id: idlessID, submitAfterInsert: false)
        XCTAssertTrue(model.taskIDPromptVisible)
        model.updateTaskIDPromptBlockID("not an id!!")
        model.submitTaskIDPrompt()
        XCTAssertTrue(model.taskIDPromptVisible)
        XCTAssertEqual(
            model.taskIDPrompt?.errorMessage, "Use only letters, numbers, and hyphens.")
    }

    func testAcceptDisabledKeepsPickerOpen() {
        let model = installPicker()
        model.acceptPickerRow(id: "twin.md|7:gggg7777", submitAfterInsert: false)
        XCTAssertEqual(model.plainDraft, "Follow up ((")
        XCTAssertTrue(model.pickerVisible)
        XCTAssertEqual(model.statusText, "duplicate block ID ^twin in twin.md")
    }

    func testAcceptIdlessOpensWikilinkPrompt() {
        let model = installPicker()
        model.acceptPickerRow(id: "mac_inbox.md|2:c37a3d45", submitAfterInsert: false)
        XCTAssertFalse(model.pickerVisible)
        XCTAssertTrue(model.taskIDPromptVisible)
        XCTAssertTrue(model.taskIDPromptIsWikilinkTask)
        XCTAssertFalse(model.taskIDPromptIsTaskComplete)
        XCTAssertEqual(model.taskIDPrompt?.authoredID, "inbox-plain")
    }

    func testEscapePromptReturnsToWikilinkPicker() {
        let model = installPicker()
        model.acceptPickerRow(id: "mac_inbox.md|2:c37a3d45", submitAfterInsert: false)
        XCTAssertTrue(model.taskIDPromptVisible)
        model.cancelTaskIDPrompt()
        XCTAssertFalse(model.taskIDPromptVisible)
        XCTAssertTrue(model.pickerVisible)
        XCTAssertTrue(model.pickerSourceIsWikilinkTask)
    }

    func testBackspaceOnEmptyFilterLeavesOneParen() {
        let model = installPicker()
        XCTAssertEqual(model.plainDraft, "Follow up ((")
        model.removePickerTrigger()
        XCTAssertEqual(model.plainDraft, "Follow up (")
        XCTAssertFalse(model.pickerVisible)
    }

    func testEscapePickerSuppressesAutoOpen() {
        let model = installPicker()
        XCTAssertTrue(model.pickerVisible)
        model.escapePicker()
        XCTAssertFalse(model.pickerVisible)
        XCTAssertTrue(model.pickerChipVisible)
    }

    func testStaleDraftRefusesAccept() {
        let model = installPicker()
        model.plainDraft = "Follow up (( changed"
        model.acceptPickerRow(id: "sase_cleanup.md|1:fa53e656", submitAfterInsert: false)
        XCTAssertEqual(model.plainDraft, "Follow up (( changed")
        XCTAssertFalse(model.pickerVisible)
        XCTAssertEqual(model.statusText, "Draft changed — reopen the task picker")
    }

    func testHistoryPromptCarriesAllowClosed() {
        let model = installPicker()
        model.acceptPickerRow(id: "home.md|9:history000", submitAfterInsert: false)
        XCTAssertTrue(model.taskIDPromptVisible)
        XCTAssertTrue(model.taskIDPromptIsWikilinkTask)
        if case .wikilinkTask(_, _, _, _, _, let allowClosed, _) = model.taskIDPrompt?.purpose {
            XCTAssertTrue(allowClosed)
        } else {
            XCTFail("expected wikilinkTask purpose")
        }
    }

    func testFakeBobServesWikilinkPicker() throws {
        let fakeBob = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/fake-bob")
        let output = try runFakeBob(
            fakeBob.path,
            args: ["capture-complete", "-c", "12", "-f", "json", "--", "Follow up (("])
        let response = try JSONDecoder().decode(
            CaptureCompletionResponse.self, from: Data(output.utf8))
        XCTAssertEqual(response.context, "wikilink_task")
        XCTAssertEqual(response.picker?.kind, "wikilink_task")
        XCTAssertFalse(response.candidates.isEmpty)
        XCTAssertEqual(response.candidates.first?.linkTarget, "mac_inbox")
    }

    func testWikilinkAutoOpenFromFakeBob() async throws {
        let model = try liveModel()
        model.plainDraft = "Follow up (("
        model.editorTextDidChange(cursorUTF8Offset: 12)
        await waitUntil { model.latestParse?.input == model.plainDraft }
        XCTAssertEqual(
            model.latestParse?.spans.map(\.kind),
            ["wikilink_task_delimiter"]
        )
        await waitUntil { model.pickerVisible }
        await model.waitForPickerPresentationForTests()
        XCTAssertTrue(model.pickerSourceIsWikilinkTask)
        XCTAssertFalse(model.picker?.candidates.isEmpty ?? true)
    }

    func testCaretMoveIntoWikilinkTaskShowsReopenChip() async throws {
        let model = try liveModel()
        model.plainDraft = "Follow up ((s"
        model.editorSelectionDidChange(cursorUTF8Offset: 13)
        await waitUntil { model.latestParse?.input == model.plainDraft }
        XCTAssertEqual(
            model.latestParse?.spans.map(\.kind),
            ["wikilink_task_delimiter", "wikilink_task_query"]
        )
        await waitUntil { model.pickerChipVisible }
        XCTAssertFalse(model.pickerVisible)
    }

    func testOlderBobWithoutTaskWikilinkParseSpansKeepsTokenPlain() async throws {
        let model = try liveModel(
            environment: ["FAKE_BOB_PARSE_FIXTURE": "capture-parse-wikilink-task-old-bob.json"]
        )
        model.plainDraft = "Follow up (("
        model.editorTextDidChange(cursorUTF8Offset: 12)
        await waitUntil { model.latestParse?.input == model.plainDraft }
        XCTAssertFalse(model.pickerVisible)
        XCTAssertFalse(model.pickerChipVisible)
    }

    func testIDPromptSplicesWikilinkReplacement() async throws {
        let model = try liveModel()
        model.plainDraft = "Follow up (("
        model.editorTextDidChange(cursorUTF8Offset: 12)
        await waitUntil { model.pickerVisible }
        await model.waitForPickerPresentationForTests()
        await waitUntil {
            guard let presentation = model.pickerPresentation else { return false }
            return presentation.orderedRowIDs.contains {
                presentation.row(id: $0)?.pendingBlockID != nil
            }
        }
        let idlessID = try XCTUnwrap(
            model.pickerPresentation?.orderedRowIDs.first {
                model.pickerPresentation?.row(id: $0)?.pendingBlockID != nil
            }
        )
        let pending = try XCTUnwrap(model.pickerPresentation?.row(id: idlessID)?.pendingBlockID)
        let authored = try XCTUnwrap(pending.suggestions.first)
        model.acceptPickerRow(id: idlessID, submitAfterInsert: false)
        XCTAssertTrue(model.taskIDPromptVisible)
        XCTAssertTrue(model.taskIDPromptIsWikilinkTask)
        XCTAssertEqual(model.taskIDPrompt?.authoredID, authored)
        model.submitTaskIDPrompt()
        await waitUntil { !model.taskIDPromptVisible }
        XCTAssertTrue(model.plainDraft.contains("[["))
        XCTAssertTrue(model.plainDraft.contains("#^\(authored)]]"))
    }

    func testOldBobKeepsPromptOpen() async throws {
        let model = try liveModel(environment: ["FAKE_BOB_WIKILINK_OLD": "1"])
        model.plainDraft = "Follow up (("
        model.editorTextDidChange(cursorUTF8Offset: 12)
        await waitUntil { model.pickerVisible }
        await model.waitForPickerPresentationForTests()
        let idlessID = try XCTUnwrap(
            model.pickerPresentation?.orderedRowIDs.first {
                model.pickerPresentation?.row(id: $0)?.pendingBlockID != nil
            }
        )
        model.acceptPickerRow(id: idlessID, submitAfterInsert: false)
        XCTAssertTrue(model.taskIDPromptVisible)
        model.submitTaskIDPrompt()
        try await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertTrue(model.taskIDPromptVisible)
        XCTAssertTrue(model.taskIDPrompt?.errorMessage?.contains("too old") ?? false)
    }

    // MARK: - Completed scope (Command-X)

    private static let closedArgv =
        "argv=capture-complete --all-tasks --closed-tasks --cursor 12 --format json -- Follow up (("
    private static let openArgv =
        "argv=capture-complete --all-tasks --open-first --cursor 12 --format json -- Follow up (("
    private static let closedCount = 7
    private static let openCount = 10
    private static let closedIdentifiedRow = "sase_cleanup.md|3:c8f10177"
    private static let closedIdlessRow = "home.md|7:11586997"

    func testRouterSendsCommandXToTheWikilinkPicker() {
        let router = CaptureKeyCommandRouter()
        func command(_ context: CaptureKeyRoutingContext) -> CaptureKeyCommand? {
            router.command(for: commandXEvent(), context: context)
        }
        XCTAssertEqual(
            command(
                CaptureKeyRoutingContext(pickerVisible: true, pickerSourceIsWikilinkTask: true)
            ),
            .togglePickerClosedTasks
        )
        XCTAssertEqual(
            command(
                CaptureKeyRoutingContext(
                    keyIsRepeat: true,
                    pickerVisible: true,
                    pickerSourceIsWikilinkTask: true
                )
            ),
            .consumeKey
        )
        // Other task pickers leave Command-X to the system.
        XCTAssertNil(command(CaptureKeyRoutingContext(pickerVisible: true)))
        XCTAssertNil(
            command(CaptureKeyRoutingContext(pickerVisible: true, pickerSourceIsTaskLink: true))
        )
        XCTAssertNil(command(CaptureKeyRoutingContext(pickerSourceIsWikilinkTask: true)))
        // Relation pickers toggle; open-only `&` keeps native Cut.
        XCTAssertEqual(
            command(
                CaptureKeyRoutingContext(pickerSourceIsRelation: true, pickerVisible: true)
            ),
            .togglePickerClosedTasks
        )
        // A highlighted filter selection stays native Cut, as does an
        // in-progress composition.
        XCTAssertNil(
            command(
                CaptureKeyRoutingContext(
                    pickerVisible: true,
                    pickerSourceIsWikilinkTask: true,
                    editorSelectionIsCollapsed: false
                )
            )
        )
        XCTAssertNil(
            command(
                CaptureKeyRoutingContext(
                    pickerSourceIsRelation: true,
                    pickerVisible: true,
                    editorHasMarkedText: true
                )
            )
        )
    }

    func testCommandXSwitchesScopeBothWaysAndKeepsTheFilter() async throws {
        let (model, recordURL) = try scopeModel()
        await openPicker(model)
        XCTAssertEqual(model.picker?.candidates.count, Self.openCount)
        XCTAssertFalse(model.picker?.includesClosedTasks ?? true)
        // "stop" matches one open row and one completed row.
        model.updatePickerFilter("stop")
        await model.waitForPickerPresentationForTests()
        XCTAssertEqual(model.picker?.selectedRowID, "sase_cleanup.md|1:fa53e656")

        model.togglePickerClosedTasks()
        // The open rows stay up while Bob answers.
        XCTAssertEqual(model.statusText, "Loading closed tasks…")
        XCTAssertEqual(model.picker?.candidates.count, Self.openCount)
        await waitForScope(model, closed: true)
        XCTAssertEqual(model.picker?.filterText, "stop")
        XCTAssertTrue(
            model.picker?.candidates.allSatisfy { $0.group == "completed" } ?? false
        )
        // The open row is gone, so the selection falls to the first match.
        XCTAssertEqual(model.picker?.selectedRowID, Self.closedIdentifiedRow)
        XCTAssertEqual(model.statusText, "Showing closed tasks, 7 matches")

        model.togglePickerClosedTasks()
        await waitForScope(model, closed: false)
        XCTAssertEqual(model.picker?.filterText, "stop")
        XCTAssertEqual(model.picker?.selectedRowID, "sase_cleanup.md|1:fa53e656")
        XCTAssertEqual(model.statusText, "Showing open tasks, 10 matches")

        // One request opened the picker, then one Closed fetch. The return
        // toggle hits the cached open snapshot.
        XCTAssertEqual(argvLines(recordURL), [Self.openArgv, Self.closedArgv])
        XCTAssertEqual(model.plainDraft, "Follow up ((")
    }

    func testCommandXAsksForTheFullPoolWhenTheDraftHasAQuery() async throws {
        let (model, recordURL) = try scopeModel()
        await openPicker(model, draft: "Follow up ((s")
        XCTAssertEqual(model.picker?.filterText, "s")

        model.togglePickerClosedTasks()
        await waitForScope(model, closed: true)
        XCTAssertEqual(model.picker?.filterText, "s")
        model.updatePickerFilter("")
        await model.waitForPickerPresentationForTests()
        XCTAssertEqual(model.pickerPresentation?.orderedRowIDs.count, Self.closedCount)
        XCTAssertEqual(argvLines(recordURL).last, Self.closedArgv + "s")
    }

    func testSecondCommandXBeatsASlowFirstOne() async throws {
        let (model, recordURL) = try scopeModel()
        await openPicker(model)
        arm("delay-closed", recordURL)
        model.togglePickerClosedTasks()
        await waitUntil { !Self.isArmed("delay-closed", recordURL) }

        model.togglePickerClosedTasks()
        await waitUntil { model.statusText == "Showing open tasks, 10 matches" }
        // Long enough for the delayed closed reply to land.
        try await Task.sleep(nanoseconds: 600_000_000)
        XCTAssertFalse(model.picker?.includesClosedTasks ?? true)
        XCTAssertEqual(model.picker?.candidates.count, Self.openCount)
        XCTAssertEqual(model.statusText, "Showing open tasks, 10 matches")
    }

    func testFailedCommandXKeepsTheRowsAndCanBeRetried() async throws {
        let (model, recordURL) = try scopeModel()
        await openPicker(model)
        model.updatePickerFilter("stop")
        await model.waitForPickerPresentationForTests()
        let selected = model.picker?.selectedRowID
        arm("fail-closed", recordURL)

        model.togglePickerClosedTasks()
        await waitUntil { model.statusText == "Couldn't load closed tasks · ⌘X Retry" }
        XCTAssertTrue(model.pickerVisible)
        XCTAssertFalse(model.picker?.includesClosedTasks ?? true)
        XCTAssertEqual(model.picker?.candidates.count, Self.openCount)
        XCTAssertEqual(model.picker?.filterText, "stop")
        XCTAssertEqual(model.picker?.selectedRowID, selected)

        model.togglePickerClosedTasks()
        await waitForScope(model, closed: true)

        arm("fail-open", recordURL)
        model.togglePickerClosedTasks()
        await waitForScope(model, closed: false)
        XCTAssertEqual(model.statusText, "Showing open tasks, 10 matches")
        XCTAssertEqual(model.picker?.candidates.count, Self.openCount)
    }

    func testBobWithoutClosedTasksKeepsOpenRowsAndAsksForAnUpdate() async throws {
        let (model, _) = try scopeModel(environment: ["FAKE_BOB_CLOSED_TASKS_UNSUPPORTED": "1"])
        await openPicker(model)

        model.togglePickerClosedTasks()
        await waitUntil { model.statusText == "Update bob to show closed tasks" }
        XCTAssertTrue(model.pickerVisible)
        XCTAssertFalse(model.picker?.includesClosedTasks ?? true)
        XCTAssertEqual(model.picker?.candidates.count, Self.openCount)
        XCTAssertEqual(model.picker?.warnings, ["Update bob to show closed tasks"])

        // A second try repeats the status without stacking the warning.
        model.togglePickerClosedTasks()
        await waitUntil { model.statusText == "Update bob to show closed tasks" }
        XCTAssertEqual(model.picker?.warnings, ["Update bob to show closed tasks"])
    }

    func testCompletedScopeSurvivesEscapeToChipAndReopen() async throws {
        let (model, _) = try scopeModel()
        await openPicker(model)
        model.togglePickerClosedTasks()
        await waitForScope(model, closed: true)

        model.escapePicker()
        XCTAssertEqual(model.pickerChip?.includesClosedTasks, true)
        model.openPickerFromChip()
        await model.waitForPickerPresentationForTests()
        XCTAssertTrue(model.picker?.includesClosedTasks ?? false)
        XCTAssertEqual(model.picker?.candidates.count, Self.closedCount)

        // Command-X still works after the reopen.
        model.togglePickerClosedTasks()
        await waitForScope(model, closed: false)
    }

    func testPendingShowCompletedSurvivesEscapeToChipAndReopen() async throws {
        let (model, recordURL) = try scopeModel()
        await openPicker(model)
        arm("delay-closed", recordURL)
        model.togglePickerClosedTasks()
        await waitUntil { !Self.isArmed("delay-closed", recordURL) }
        model.escapePicker()
        XCTAssertEqual(model.pickerChip?.includesClosedTasks, true)
        XCTAssertEqual(model.pickerChip?.snapshotIncludesClosedTasks, false)

        model.openPickerFromChip()
        XCTAssertFalse(model.picker?.includesClosedTasks ?? true)
        await waitForScope(model, closed: true)
        try await Task.sleep(nanoseconds: 600_000_000)
        XCTAssertTrue(model.picker?.includesClosedTasks ?? false)
        XCTAssertEqual(model.picker?.candidates.count, Self.closedCount)
    }

    func testPendingShowOpenSurvivesEscapeToChipAndReopen() async throws {
        let (model, recordURL) = try scopeModel()
        await openPicker(model)
        model.togglePickerClosedTasks()
        await waitForScope(model, closed: true)
        model.togglePickerClosedTasks()
        await waitForScope(model, closed: false)
        XCTAssertEqual(model.statusText, "Showing open tasks, 10 matches")
        XCTAssertEqual(argvLines(recordURL), [Self.openArgv, Self.closedArgv])

        model.escapePicker()
        XCTAssertEqual(model.pickerChip?.includesClosedTasks, false)
        XCTAssertEqual(model.pickerChip?.snapshotIncludesClosedTasks, false)

        model.openPickerFromChip()
        await waitForScope(model, closed: false)
        XCTAssertFalse(model.picker?.includesClosedTasks ?? true)
        XCTAssertEqual(model.picker?.candidates.count, Self.openCount)
        // The return toggle used the session cache; chip reopen on the same
        // token keeps that Open snapshot with no extra subprocess.
        XCTAssertEqual(argvLines(recordURL), [Self.openArgv, Self.closedArgv])
    }

    func testNewTokenStartsOnOpenTasks() async throws {
        let (model, _) = try scopeModel()
        await openPicker(model)
        model.togglePickerClosedTasks()
        await waitForScope(model, closed: true)
        model.discardDraft()
        XCTAssertFalse(model.pickerVisible)

        await openPicker(model)
        XCTAssertFalse(model.picker?.includesClosedTasks ?? true)
        XCTAssertEqual(model.picker?.candidates.count, Self.openCount)
    }

    func testAcceptingACompletedRowInsertsBobsLink() async throws {
        let (model, _) = try scopeModel()
        await openPicker(model)
        model.togglePickerClosedTasks()
        await waitForScope(model, closed: true)

        model.acceptPickerRow(id: Self.closedIdentifiedRow, submitAfterInsert: false)
        XCTAssertEqual(model.plainDraft, "Follow up [[sase_cleanup#^footprint-leak]]")
        XCTAssertFalse(model.pickerVisible)
    }

    func testArchivedRowWithoutAnIDStaysDisabledInCompletedScope() async throws {
        let (model, _) = try scopeModel()
        await openPicker(model)
        model.togglePickerClosedTasks()
        await waitForScope(model, closed: true)

        model.acceptPickerRow(id: "done/sase_old.md|2:018b8d4c", submitAfterInsert: false)
        XCTAssertTrue(model.pickerVisible)
        XCTAssertFalse(model.taskIDPromptVisible)
        XCTAssertEqual(model.plainDraft, "Follow up ((")
        XCTAssertEqual(model.statusText, "archived tasks can't get an id")
    }

    func testIDPromptEscapeReturnsToTheCompletedRows() async throws {
        let (model, _) = try scopeModel()
        await openPicker(model)
        model.togglePickerClosedTasks()
        await waitForScope(model, closed: true)
        model.updatePickerFilter("oven")
        await model.waitForPickerPresentationForTests()

        model.acceptPickerRow(id: Self.closedIdlessRow, submitAfterInsert: false)
        XCTAssertTrue(model.taskIDPromptIsWikilinkTask)
        guard case .wikilinkTask(_, _, _, _, _, let allowClosed, _) = model.taskIDPrompt?.purpose
        else {
            return XCTFail("expected wikilinkTask purpose")
        }
        XCTAssertTrue(allowClosed)

        model.cancelTaskIDPrompt()
        await model.waitForPickerPresentationForTests()
        XCTAssertTrue(model.picker?.includesClosedTasks ?? false)
        XCTAssertEqual(model.picker?.filterText, "oven")
        XCTAssertEqual(model.picker?.candidates.count, Self.closedCount)
        XCTAssertEqual(model.picker?.selectedRowID, Self.closedIdlessRow)

        model.togglePickerClosedTasks()
        await waitUntil {
            model.picker?.includesClosedTasks == false
                && model.picker?.candidates.count == Self.openCount
        }
        await model.waitForPickerPresentationForTests()
        XCTAssertEqual(model.picker?.filterText, "oven")
    }

    func testIDPromptOnACompletedRowAllowsClosedTasks() async throws {
        let (model, recordURL) = try scopeModel()
        await openPicker(model)
        model.togglePickerClosedTasks()
        await waitForScope(model, closed: true)
        model.acceptPickerRow(id: Self.closedIdlessRow, submitAfterInsert: false)
        let authored = try XCTUnwrap(model.taskIDPrompt?.authoredID)
        model.submitTaskIDPrompt()
        await waitUntil { !model.taskIDPromptVisible }
        XCTAssertTrue(model.plainDraft.contains("#^\(authored)]]"))
        let request = try XCTUnwrap(
            recordedLines(recordURL).first { $0.hasPrefix("argv=capture-task-id") }
        )
        XCTAssertTrue(request.contains("--allow-closed"), request)
    }

    // MARK: - Completed scope without the automatic history load

    func testAnOpenFilterMissSendsNoClosedTasksRequest() async throws {
        let (model, recordURL) = try scopeModel()
        await openPicker(model)
        model.updatePickerFilter("footprint")
        await model.waitForPickerPresentationForTests()
        XCTAssertFalse(model.picker?.includesClosedTasks ?? true)
        XCTAssertEqual(model.picker?.candidates.count, Self.openCount)
        // A zero-match miss never fetches history on its own.
        XCTAssertEqual(argvLines(recordURL), [Self.openArgv])
        XCTAssertEqual(model.pickerPresentation?.emptyState?.title, "No matches")
        XCTAssertEqual(
            model.pickerPresentation?.emptyState?.message,
            "No tasks match \u{201C}footprint\u{201D} — Esc clears the filter."
        )
        XCTAssertFalse(model.pickerPresentation?.emptyState?.offersClosedScopeToggle ?? true)

        // Command-X reaches the closed matches explicitly and selects the first.
        model.togglePickerClosedTasks()
        await waitForScope(model, closed: true)
        XCTAssertEqual(model.picker?.selectedRowID, Self.closedIdentifiedRow)
        XCTAssertEqual(
            model.pickerPresentation?.orderedRowIDs,
            [
                Self.closedIdentifiedRow, "sase_cleanup.md|4:a79d4f05",
                "done/sase_old.md|1:f6055975", "done/sase_old.md|2:018b8d4c",
            ]
        )

        // Back on open rows: the open pool only, with no silent merge.
        model.togglePickerClosedTasks()
        await waitUntil {
            model.picker?.includesClosedTasks == false
                && model.picker?.candidates.count == Self.openCount
        }
        XCTAssertEqual(
            argvLines(recordURL),
            [Self.openArgv, Self.closedArgv]
        )
    }

    func testZeroMatchMissMakesNoRequestWhileClosedFetchIsSlow() async throws {
        let (model, recordURL) = try scopeModel()
        await openPicker(model)
        arm("delay-closed", recordURL)
        model.updatePickerFilter("footprint")
        await model.waitForPickerPresentationForTests()
        // The miss makes no request, so the armed delay marker stays put.
        XCTAssertTrue(Self.isArmed("delay-closed", recordURL))
        XCTAssertEqual(argvLines(recordURL), [Self.openArgv])
        XCTAssertFalse(model.picker?.includesClosedTasks ?? true)

        // Command-X still fetches closed explicitly and lands it.
        model.togglePickerClosedTasks()
        await waitForScope(model, closed: true)
        try await Task.sleep(nanoseconds: 600_000_000)
        XCTAssertTrue(model.picker?.includesClosedTasks ?? false)
        XCTAssertEqual(model.picker?.candidates.count, Self.closedCount)
        XCTAssertEqual(model.statusText, "Showing closed tasks, 7 matches")
    }

    func testClosedFilterMissOffersShowOpen() async throws {
        let (model, _) = try scopeModel()
        await openPicker(model)
        model.togglePickerClosedTasks()
        await waitForScope(model, closed: true)
        model.updatePickerFilter("zzz-no-such-task")
        await model.waitForPickerPresentationForTests()
        XCTAssertEqual(model.pickerPresentation?.emptyState?.title, "No matches")
        XCTAssertEqual(
            model.pickerPresentation?.emptyState?.message,
            "No completed tasks match \u{201C}zzz-no-such-task\u{201D} — Esc clears the filter."
        )
        XCTAssertFalse(model.pickerPresentation?.emptyState?.offersClosedScopeToggle ?? true)
    }

    /// A panel on fake-bob's one-shot delay and failure markers.
    private func scopeModel(
        environment: [String: String] = [:]
    ) throws -> (CapturePanelModel, URL) {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        var values = [
            "FAKE_BOB_RECORD_PATH": url.path,
            "FAKE_BOB_GOTO_DELAY_CLOSED_MARKER": url.path + ".delay-closed",
            "FAKE_BOB_GOTO_DELAY_OPEN_MARKER": url.path + ".delay-open",
            "FAKE_BOB_GOTO_FAIL_CLOSED_MARKER": url.path + ".fail-closed",
            "FAKE_BOB_GOTO_FAIL_OPEN_MARKER": url.path + ".fail-open",
            "FAKE_BOB_GOTO_DELAY_SECONDS": "0.4",
        ]
        values.merge(environment) { _, replacement in replacement }
        return (try liveModel(environment: values), url)
    }

    private func openPicker(
        _ model: CapturePanelModel,
        draft: String = "Follow up (("
    ) async {
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil { model.pickerVisible }
        await model.waitForPickerPresentationForTests()
        XCTAssertTrue(model.pickerSourceIsWikilinkTask)
    }

    private func waitForScope(
        _ model: CapturePanelModel,
        closed: Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        let count = closed ? Self.closedCount : Self.openCount
        await waitUntil(file: file, line: line) {
            model.picker?.includesClosedTasks == closed
                && model.picker?.candidates.count == count
        }
        await model.waitForPickerPresentationForTests(file: file, line: line)
    }

    private func arm(_ marker: String, _ recordURL: URL) {
        XCTAssertTrue(
            FileManager.default.createFile(
                atPath: recordURL.path + "." + marker,
                contents: Data()
            )
        )
    }

    private static func isArmed(_ marker: String, _ recordURL: URL) -> Bool {
        FileManager.default.fileExists(atPath: recordURL.path + "." + marker)
    }

    private func recordedLines(_ recordURL: URL) -> [String] {
        ((try? String(contentsOf: recordURL, encoding: .utf8)) ?? "")
            .components(separatedBy: "\n")
    }

    private func argvLines(_ recordURL: URL) -> [String] {
        recordedLines(recordURL).filter { $0.hasPrefix("argv=capture-complete") }
    }

    private func commandXEvent() -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: .command,
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: "x",
            charactersIgnoringModifiers: "x",
            isARepeat: false,
            keyCode: 7
        )!
    }

    private func liveModel(environment: [String: String] = [:]) throws -> CapturePanelModel {
        var env = ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        for (key, value) in environment {
            env[key] = value
        }
        return CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: env
            ),
            debounceNanoseconds: 5_000_000
        )
    }

    private func fakeBobPath() throws -> String {
        let source = URL(fileURLWithPath: #filePath)
        let packageRoot =
            source
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return
            packageRoot
            .appendingPathComponent("Tests/Fixtures/fake-bob")
            .path
    }

    private func waitUntil(
        timeout: TimeInterval = 5,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ condition: @escaping () -> Bool
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() > deadline {
                XCTFail("Condition not met before timeout", file: file, line: line)
                return
            }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    private func runFakeBob(_ path: String, args: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = args
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        process.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return String(data: data, encoding: .utf8) ?? ""
    }
}
