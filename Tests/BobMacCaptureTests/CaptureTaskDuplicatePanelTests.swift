import AppKit
import CaptureCore
import Foundation
import XCTest

@testable import BobMacCapture

/// The Duplicate card without a text view: its rows, both flips, every reply
/// Bob can give, and the keys the router keeps for it.
@MainActor
final class CaptureTaskDuplicatePanelTests: XCTestCase {
    // MARK: Opening and flipping

    func testItShowsTheGoToRowsWithItsOwnWords() async throws {
        let fixture = try GotoPanelFixture.duplicate()
        let model = fixture.model
        await fixture.openDuplicate()
        let rows = model.pickerPresentation?.orderedRowIDs
        XCTAssertEqual(rows?.count, 4)
        XCTAssertEqual(model.picker?.source.scopeCaption, "Duplicate")
        XCTAssertEqual(model.statusText, "Tasks to duplicate, 4 tasks")
        XCTAssertTrue(model.gotoCardIsOpen)

        model.openOrSwitchGoto(duplicates: true)
        XCTAssertTrue(model.pickerSourceIsTaskDuplicate, "Command-D again does nothing")
        model.openOrSwitchGoto()
        await model.waitForPickerPresentationForTests()
        XCTAssertTrue(model.pickerSourceIsTaskGoto)
        XCTAssertEqual(model.pickerPresentation?.orderedRowIDs, rows)
        await waitForLateGotoReply()
        XCTAssertEqual(fixture.count(of: GotoPanelFixture.openTasks), 1, "both share one list")
        XCTAssertEqual(model.plainDraft, "Buy milk")
    }

    func testBothFlipsKeepTheFilterTheRowAndTheClosedSetting() async throws {
        let fixture = try GotoPanelFixture.duplicate()
        let model = fixture.model
        await fixture.openTasks()
        await fixture.filter("the")
        model.selectPickerRow(id: DuplicateRow.passport)
        let budget = model.picker?.visibleRowBudget

        model.openOrSwitchGoto(duplicates: true)
        await model.waitForPickerPresentationForTests()
        XCTAssertTrue(model.pickerSourceIsTaskDuplicate)
        XCTAssertEqual(model.picker?.filterText, "the")
        XCTAssertEqual(model.picker?.selectedRowID, DuplicateRow.passport)
        XCTAssertEqual(model.picker?.visibleRowBudget, budget)

        model.togglePickerClosedTasks()
        await fixture.waitForDuplicateRows(closed: true)
        XCTAssertEqual(model.pickerPresentation?.orderedRowIDs, [DuplicateRow.closedFence])
        XCTAssertEqual(
            model.picker?.source.scopeCaption(
                includesClosedTasks: true, includesArchivedNotes: false),
            "Duplicate · Closed")

        for duplicates in [false, true] {
            model.openOrSwitchGoto(duplicates: duplicates)
            await model.waitForPickerPresentationForTests()
            XCTAssertEqual(model.pickerSourceIsTaskDuplicate, duplicates)
            XCTAssertEqual(model.picker?.filterText, "the")
            XCTAssertEqual(model.picker?.includesClosedTasks, true)
            XCTAssertEqual(model.picker?.selectedRowID, DuplicateRow.closedFence)
        }
        XCTAssertEqual(fixture.count(of: GotoPanelFixture.closedTasks), 1)
        XCTAssertEqual(fixture.count(of: GotoPanelFixture.openTasks), 1)
    }

    func testAFlipWhileClosedRowsLoadStillShowsThem() async throws {
        let fixture = try GotoPanelFixture.duplicate()
        await fixture.openTasks()
        fixture.arm(.delayClosed)
        fixture.model.togglePickerClosedTasks()
        fixture.model.openOrSwitchGoto(duplicates: true)
        await fixture.waitForDuplicateRows(closed: true)
        XCTAssertEqual(
            fixture.model.pickerPresentation?.orderedRowIDs, [DuplicateRow.closedFence])
    }

    func testAFlipFromNotesKeepsTheFilterAndLeadsBackToTasks() async throws {
        let fixture = try GotoPanelFixture.duplicate()
        let model = fixture.model
        await fixture.openNotes()
        await fixture.filter("water")
        model.openOrSwitchGoto(duplicates: true)
        await fixture.waitForDuplicateRows()
        XCTAssertEqual(model.picker?.filterText, "water")
        XCTAssertEqual(model.picker?.selectedRowID, DuplicateRow.plants)

        model.openOrSwitchGoto()
        await fixture.waitForRows(.tasks)
        XCTAssertEqual(model.picker?.filterText, "water")
        await fixture.switchScope(to: .notes)
        XCTAssertEqual(model.plainDraft, "Buy milk")
    }

    func testAColdOrOldBobSaysSoInItsOwnWords() async throws {
        let failed = try GotoPanelFixture(environment: ["FAKE_BOB_GOTO_FAIL_TASKS": "1"])
        failed.model.openOrSwitchGoto(duplicates: true)
        await waitForGoto {
            failed.model.pickerPresentation?.emptyState
                == .gotoUnavailable(.tasks, duplicates: true)
        }
        XCTAssertTrue(failed.model.pickerSourceIsTaskDuplicate)

        let old = try GotoPanelFixture(environment: ["FAKE_BOB_GOTO_UNSUPPORTED": "1"])
        old.model.openOrSwitchGoto(duplicates: true)
        await waitForGoto {
            old.model.pickerPresentation?.emptyState
                == .gotoUnsupported(.tasks, duplicates: true)
        }
        XCTAssertEqual(old.model.statusText, CaptureTaskDuplicate.unsupportedText)
    }

    func testAPendingCaptureKeepsItShut() async throws {
        let fixture = try GotoPanelFixture.duplicate(environment: ["FAKE_BOB_DELAY_SECONDS": "0.3"])
        let model = fixture.model
        _ = GotoOpenRecorder(on: model)
        model.plainDraft = "Buy milk"
        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        XCTAssertTrue(model.isSubmitting)
        XCTAssertFalse(model.canOpenTaskDuplicate)
        model.openOrSwitchGoto(duplicates: true)
        XCTAssertFalse(model.pickerVisible)
        XCTAssertEqual(model.statusText, "Wait for the capture to finish")
        await waitForGoto { !model.isSubmitting }
    }

    func testTheMenuItemFollowsInsertSnippetAndCanFlipGoTo() async throws {
        let fixture = try GotoPanelFixture.duplicate()
        let model = fixture.model
        let delegate = AppDelegate()
        let editMenu = try XCTUnwrap(AppDelegate.makeMainMenu().items[1].submenu)
        let titles = editMenu.items.map(\.title)
        let item = try XCTUnwrap(editMenu.items.first { $0.title == "Duplicate Task…" })
        XCTAssertEqual(
            titles.firstIndex(of: "Insert Snippet…"),
            titles.firstIndex(of: "Duplicate Task…").map { $0 + 1 })
        XCTAssertEqual(item.keyEquivalent, "d")
        XCTAssertEqual(item.keyEquivalentModifierMask, .command)
        XCTAssertFalse(delegate.validateMenuItem(item))

        delegate.panelModel = model
        XCTAssertFalse(delegate.validateMenuItem(item), "the panel is hidden")
        model.prepareForPresentation()
        XCTAssertTrue(delegate.validateMenuItem(item))
        model.isSubmitting = true
        XCTAssertFalse(delegate.validateMenuItem(item))
        model.isSubmitting = false

        await fixture.openTasks()
        XCTAssertTrue(delegate.validateMenuItem(item), "it can flip Go To")
        delegate.duplicateTask(nil)
        await fixture.waitForDuplicateRows()
        XCTAssertFalse(delegate.validateMenuItem(item), "it is already open")
        model.prepareForDismissal()
    }

    // MARK: Copying

    func testReturnAddsOneCopyAfterTheSelectionsLastLine() async throws {
        let copy = "Water the plants"
        let list = "Buy milk\n- Two liters\n\nCall Ana 🧭"
        let twoLines = NSRange(location: 4, length: 12)
        let table:
            [(name: String, draft: String, selection: NSRange?, line: Int, result: String)] = [
                ("an empty draft", "", nil, 1, copy),
                ("one line", "Buy milk", NSRange(location: 3, length: 0), 1, "Buy milk\n\n" + copy),
                ("spaces", "   ", nil, 1, "   \n" + copy),
                ("a last empty line", "Ship 🧪\n", nil, 2, "Ship 🧪\n\n" + copy),
                (
                    "a selection across lines", list, twoLines, 2,
                    "Buy milk\n- Two liters\n\n\(copy)\n\nCall Ana 🧭"
                ),
            ]
        for (name, draft, selection, line, result) in table {
            let fixture = try GotoPanelFixture.duplicate()
            let model = fixture.model
            let last = NSRange(location: draft.utf16.count, length: 0)
            await fixture.openDuplicate(over: draft, selection: selection ?? last)
            fixture.copy(DuplicateRow.plants)
            XCTAssertEqual(model.picker?.busyRowID, DuplicateRow.plants, name)
            XCTAssertEqual(model.plainDraft, draft, name)
            await waitForGoto { !model.gotoCardIsOpen }

            XCTAssertEqual(model.plainDraft, result, name)
            let end = try XCTUnwrap(result.range(of: copy)).upperBound
            XCTAssertEqual(
                model.collapsedSelectionUTF8Offset(), result[..<end].utf8.count, name)
            XCTAssertFalse(model.completionVisible, name)
            XCTAssertNil(model.pickerChip, name)
            XCTAssertNil(model.duplicateStatus, "nothing was left out of it: \(name)")
            XCTAssertEqual(fixture.writes, [], name)
            XCTAssertEqual(fixture.copies.count, 1, name)
            let sent =
                "argv=capture-draft --format json --note work.md --task-ref 12:75631799 "
                + "--at \(line) -- "
            XCTAssertTrue(fixture.copies.first?.hasPrefix(sent) == true, name)
        }
    }

    func testAClosedTaskCanBeCopiedAndAFilterLikeTheDraftChangesNothing() async throws {
        let closed = try GotoPanelFixture.duplicate()
        await closed.openDuplicate(over: "")
        closed.model.togglePickerClosedTasks()
        await closed.waitForDuplicateRows(closed: true)
        closed.copy(DuplicateRow.closedFence)
        await waitForGoto { !closed.model.gotoCardIsOpen }
        XCTAssertEqual(closed.model.plainDraft, "Paint the fence")

        let same = try GotoPanelFixture.duplicate()
        await same.openDuplicate(over: "water")
        await same.filter("water")
        same.copy(DuplicateRow.plants)
        await waitForGoto { !same.model.gotoCardIsOpen }
        XCTAssertEqual(same.model.plainDraft, "water\n\nWater the plants")
    }

    func testTheNoticeStaysUntilTheNextEdit() async throws {
        let fixture = try GotoPanelFixture.duplicate()
        let model = fixture.model
        await fixture.openDuplicate(over: "")
        fixture.copy(DuplicateRow.parser)
        await waitForGoto { !model.gotoCardIsOpen }
        XCTAssertEqual(
            model.plainDraft,
            "Fix the parser\n- [ ] Handle CRLF\n- **Test ideas**\n  - Try an empty file")
        XCTAssertEqual(model.duplicateStatus, "Left out 1 subtask")
        model.editorTextDidChange()
        XCTAssertEqual(model.duplicateStatus, "Left out 1 subtask", "a late callback is no edit")
        model.plainDraft += "!"
        model.editorTextDidChange()
        XCTAssertNil(model.duplicateStatus)
    }

    // MARK: Refusals and failures

    func testARefusalStaysUntilTheRowOrTheFilterChanges() async throws {
        let fixture = try GotoPanelFixture.duplicate()
        let model = fixture.model
        let reason = "Finish the `@@` home on line 1 first."
        await fixture.openDuplicate(over: "@@")
        fixture.copy(DuplicateRow.plants)
        await fixture.waitForRefusal(reason)
        XCTAssertTrue(model.pickerSourceIsTaskDuplicate)
        XCTAssertEqual(model.picker?.selectedRowID, DuplicateRow.plants)
        XCTAssertEqual(model.plainDraft, "@@")
        model.selectPickerRow(id: DuplicateRow.parser)
        XCTAssertNil(model.picker?.duplicateRefusal)

        fixture.copy(DuplicateRow.plants)
        await fixture.waitForRefusal(reason)
        await fixture.filter("water")
        XCTAssertNil(model.picker?.duplicateRefusal)
        XCTAssertEqual(model.plainDraft, "@@")
        XCTAssertEqual(fixture.writes, [])
    }

    func testAChangedTaskReloadsTheListAndWaitsForANewChoice() async throws {
        let fixture = try GotoPanelFixture.duplicate()
        let model = fixture.model
        await fixture.openDuplicate(over: "")
        await fixture.filter("passport")
        fixture.copy(DuplicateRow.passport)
        await fixture.waitForRefusal("That task changed. Pick it again.")
        await waitForGoto { fixture.count(of: GotoPanelFixture.openTasks) == 2 }
        await waitForLateGotoReply()
        await model.waitForPickerPresentationForTests()
        XCTAssertEqual(model.picker?.filterText, "passport")
        XCTAssertNil(model.picker?.selectedRowID)
        XCTAssertEqual(model.picker?.duplicateRefusal, "That task changed. Pick it again.")

        model.acceptSelectedPickerRow(submitAfterInsert: false)
        XCTAssertFalse(model.taskDuplicateInFlight, "Return must not pick for the user")
        model.selectPickerRow(id: DuplicateRow.passport)
        XCTAssertNil(model.picker?.duplicateRefusal)
        XCTAssertEqual(model.plainDraft, "")
        XCTAssertEqual(fixture.copies.count, 1)
    }

    func testAStaleClosedRowReloadsTheClosedList() async throws {
        let fixture = try GotoPanelFixture.duplicate(
            environment: ["FAKE_BOB_DUPLICATE_CHANGED": "1"])
        let model = fixture.model
        await fixture.openDuplicate()
        model.togglePickerClosedTasks()
        await fixture.waitForDuplicateRows(closed: true)
        fixture.copy(DuplicateRow.closedFence)
        await fixture.waitForRefusal("That task changed. Pick it again.")
        await waitForGoto { fixture.count(of: GotoPanelFixture.closedTasks) == 2 }
        await waitForLateGotoReply()
        await model.waitForPickerPresentationForTests()
        XCTAssertEqual(model.picker?.includesClosedTasks, true)
        XCTAssertNil(model.picker?.selectedRowID)
        XCTAssertEqual(model.picker?.duplicateRefusal, "That task changed. Pick it again.")
        XCTAssertEqual(fixture.count(of: GotoPanelFixture.openTasks), 1)
        XCTAssertEqual(model.plainDraft, "Buy milk")
    }

    func testAnOldBobIsAskedOnce() async throws {
        for missing in ["command", "option"] {
            let fixture = try GotoPanelFixture.duplicate(
                environment: ["FAKE_BOB_DUPLICATE_UNSUPPORTED": missing])
            await fixture.openDuplicate()
            for row in [DuplicateRow.plants, DuplicateRow.parser] {
                fixture.copy(row)
                await fixture.waitForRefusal(CaptureTaskDuplicate.unsupportedText)
            }
            XCTAssertEqual(fixture.copies.count, 1, missing)
            XCTAssertEqual(fixture.model.plainDraft, "Buy milk")
        }
    }

    func testABrokenReplyOrAnEditorThatMovedOnChangesNothing() async throws {
        let broken = try GotoPanelFixture.duplicate(
            environment: ["FAKE_BOB_DUPLICATE_STDOUT": #"{"ok":true,"schema_version":1}"#])
        await broken.openDuplicate()
        broken.copy(DuplicateRow.plants)
        await broken.waitForRefusal("Bob couldn't copy that task. Try again.")
        XCTAssertEqual(broken.model.plainDraft, "Buy milk")

        let moved = try GotoPanelFixture.duplicate()
        moved.model.applyDraftEditorEdit = { _ in false }
        await moved.openDuplicate()
        moved.copy(DuplicateRow.plants)
        await moved.waitForRefusal("Couldn't add the copy. Your draft is unchanged.")
        XCTAssertTrue(moved.model.pickerSourceIsTaskDuplicate)
        XCTAssertEqual(moved.model.plainDraft, "Buy milk")
        XCTAssertNil(moved.model.duplicateStatus)
    }

    // MARK: While Bob copies

    func testASecondReturnIsIgnoredAndEscapeDropsTheLateReply() async throws {
        let fixture = try GotoPanelFixture.duplicate()
        let model = fixture.model
        await fixture.openDuplicate()
        fixture.holdCopies()
        fixture.copy(DuplicateRow.plants)
        fixture.copy(DuplicateRow.parser)
        model.togglePickerClosedTasks()
        model.openOrSwitchGoto()
        await waitForGoto { !fixture.copies.isEmpty }
        XCTAssertTrue(model.taskDuplicateInFlight)
        XCTAssertEqual(model.picker?.busyRowID, DuplicateRow.plants)
        XCTAssertEqual(model.picker?.selectedRowID, DuplicateRow.plants)
        XCTAssertTrue(model.pickerSourceIsTaskDuplicate)

        model.cancelTaskDuplicate()
        XCTAssertNil(model.picker?.busyRowID)
        fixture.releaseCopies()
        await waitForLateGotoReply()
        XCTAssertTrue(model.pickerSourceIsTaskDuplicate)
        XCTAssertEqual(model.plainDraft, "Buy milk")
        XCTAssertEqual(fixture.copies.count, 1)

        fixture.copy(DuplicateRow.plants)
        await waitForGoto { !model.gotoCardIsOpen }
        XCTAssertEqual(model.plainDraft, "Buy milk\n\nWater the plants")
    }

    func testTypingAFilterOrHidingThePanelCancelsTheCopy() async throws {
        let fixture = try GotoPanelFixture.duplicate()
        let model = fixture.model
        await fixture.openDuplicate()
        fixture.holdCopies()
        fixture.copy(DuplicateRow.plants)
        await fixture.filter("pars")
        XCTAssertFalse(model.taskDuplicateInFlight)
        XCTAssertNil(model.picker?.busyRowID)

        fixture.copy(DuplicateRow.parser)
        XCTAssertTrue(model.taskDuplicateInFlight)
        model.prepareForDismissal()
        XCTAssertFalse(model.taskDuplicateInFlight)
        XCTAssertFalse(model.gotoCardIsOpen)
        fixture.releaseCopies()
        await waitForLateGotoReply()
        XCTAssertEqual(model.plainDraft, "Buy milk")
        XCTAssertEqual(fixture.writes, [])
    }

    func testNoOtherAcceptCopiesOrCaptures() async throws {
        let fixture = try GotoPanelFixture.duplicate()
        let model = fixture.model
        await fixture.openDuplicate()
        model.acceptSelectedPickerRow(submitAfterInsert: true)
        model.acceptSelectedPickerRowAndSubmitAndOpen()
        model.acceptSelectedPickerRowAndSubmitAndCopy()
        model.acceptSelectedPickerRowAndStart()
        model.acceptSelectedPickerRowAndContinue()
        XCTAssertFalse(model.taskDuplicateInFlight)
        await waitForLateGotoReply()
        XCTAssertEqual(fixture.copies, [])
        XCTAssertEqual(fixture.writes, [])
        XCTAssertTrue(model.pickerSourceIsTaskDuplicate)
        XCTAssertEqual(model.plainDraft, "Buy milk")
    }

    // MARK: Keys

    private func route(
        _ keyCode: UInt16, _ modifiers: NSEvent.ModifierFlags = [], characters: String = "",
        isRepeat: Bool = false, in context: CaptureKeyRoutingContext
    ) -> CaptureKeyCommand? {
        CaptureKeyCommandRouter().command(
            for: gotoKeyEvent(
                keyCode, modifiers: modifiers, characters: characters, isRepeat: isRepeat),
            context: context)
    }

    private let duplicateCard = CaptureKeyRoutingContext(
        pickerHasSelection: true, pickerVisible: true, pickerSourceIsTaskDuplicate: true,
        pickerFilterIsEmpty: true)

    func testCommandDOpensOverTheDraftAndFlipsGoTo() {
        let contexts: [(String, CaptureKeyRoutingContext)] = [
            ("editor", CaptureKeyRoutingContext()),
            ("empty editor", CaptureKeyRoutingContext(draftIsBlank: true, draftIsEmpty: true)),
            ("completion list", CaptureKeyRoutingContext(completionVisible: true)),
            (
                "similar row",
                CaptureKeyRoutingContext(similarRowsVisible: true, similarRowFocused: true)
            ),
            (
                "tasks card",
                CaptureKeyRoutingContext(pickerVisible: true, pickerSourceIsTaskGoto: true)
            ),
            (
                "notes card",
                CaptureKeyRoutingContext(pickerVisible: true, pickerSourceIsNoteGoto: true)
            ),
        ]
        for (name, context) in contexts {
            XCTAssertEqual(route(2, .command, in: context), .openTaskDuplicate, name)
            XCTAssertEqual(
                route(2, [.command, .capsLock], in: context), .openTaskDuplicate, name)
            XCTAssertEqual(route(2, .command, isRepeat: true, in: context), .consumeKey, name)
            var composing = context
            composing.editorHasMarkedText = true
            XCTAssertNil(route(2, .command, in: composing), name)
            for modifiers: NSEvent.ModifierFlags in [
                [], .control, .option, [.command, .shift], [.command, .option],
                [.command, .control],
            ] {
                XCTAssertNotEqual(route(2, modifiers, in: context), .openTaskDuplicate, name)
            }
        }
    }

    func testCommandDIsSwallowedByOtherPickersAndItsOwnCard() {
        let contexts = [
            duplicateCard, CaptureKeyRoutingContext(pickerVisible: true),
            CaptureKeyRoutingContext(pickerVisible: true, pickerSourceIsTaskLink: true),
            CaptureKeyRoutingContext(
                pickerVisible: true, pickerSourceIsTaskGoto: true, pickerDispatchInFlight: true),
        ]
        for context in contexts {
            XCTAssertEqual(route(2, .command, in: context), .consumeKey)
        }
    }

    func testOnlyAFreshPlainReturnOrTabCopies() {
        var noRow = duplicateCard
        noRow.pickerHasSelection = false
        for keyCode: UInt16 in [36, 76, 48] {
            XCTAssertEqual(route(keyCode, in: duplicateCard), .acceptPickerRow)
            XCTAssertEqual(route(keyCode, isRepeat: true, in: duplicateCard), .consumeKey)
            XCTAssertEqual(route(keyCode, in: noRow), .consumeKey)
        }
        for keyCode: UInt16 in [36, 76] {
            for modifiers: NSEvent.ModifierFlags in [
                .command, .control, .shift, .option, [.control, .shift], [.command, .shift],
                [.command, .control], [.command, .option],
            ] {
                for context in [duplicateCard, noRow] {
                    XCTAssertEqual(
                        route(keyCode, modifiers, in: context), .consumeKey,
                        "key \(keyCode) modifiers \(modifiers.rawValue)")
                }
            }
        }
    }

    func testTheGoToAndClosedKeysWorkOnTheCard() {
        for modifiers: NSEvent.ModifierFlags in [.control, [.control, .shift]] {
            XCTAssertEqual(route(3, modifiers, in: duplicateCard), .openOrSwitchGoto)
            XCTAssertEqual(route(3, modifiers, isRepeat: true, in: duplicateCard), .consumeKey)
        }
        XCTAssertEqual(
            route(7, .command, characters: "x", in: duplicateCard), .togglePickerClosedTasks)
    }

    func testOnlyAnEscapeKeyWorksWhileBobCopies() {
        var busy = duplicateCard
        busy.taskDuplicateInFlight = true
        XCTAssertEqual(route(53, in: busy), .cancelTaskDuplicate)
        XCTAssertEqual(route(33, .control, characters: "\u{1b}", in: busy), .cancelTaskDuplicate)
        XCTAssertEqual(route(12, characters: "q", in: busy), .consumeKey)
        for (keyCode, modifiers): (UInt16, NSEvent.ModifierFlags) in [
            (36, []), (48, []), (36, .command), (36, .control), (125, []), (7, .command),
            (3, .control), (2, .command), (0, []), (51, []),
        ] {
            XCTAssertEqual(route(keyCode, modifiers, in: busy), .consumeKey, "key \(keyCode)")
        }
        busy.taskDuplicateEscapesOnQ = true
        XCTAssertEqual(route(12, characters: "q", in: busy), .cancelTaskDuplicate)
        XCTAssertEqual(route(12, .command, characters: "q", in: busy), .consumeKey)
    }
}
