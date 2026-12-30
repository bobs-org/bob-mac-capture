import AppKit
import CaptureCore
import Foundation
import XCTest

@testable import BobMacCapture

/// Go To Tasks panel wiring over an untouched draft: opening, dispatch, keys,
/// the Closed scope, and every way out.
@MainActor
final class CaptureTaskGotoPanelTests: XCTestCase {
    private func identifiedCandidate() -> CaptureCompletionCandidate {
        CaptureCompletionCandidate(
            replacement: "",
            route: "sase",
            taskRef: "6:41d049f2",
            target: "/tmp/bob-fixture/sase.md",
            blockID: "deep-fix",
            statusSymbol: "*",
            statusName: "Next",
            text: "Fix deep bug",
            section: "Bugs",
            line: 6,
            group: "queued",
            notePath: "sase.md"
        )
    }

    private func idlessCandidate() -> CaptureCompletionCandidate {
        CaptureCompletionCandidate(
            replacement: "",
            route: "sase",
            taskRef: "7:446bd057",
            target: "/tmp/bob-fixture/sase.md",
            statusSymbol: " ",
            statusName: "Todo",
            text: "Fix flaky gkeep test",
            section: "Bugs",
            line: 7,
            group: "note",
            notePath: "sase.md"
        )
    }

    private func expectedURL(
        line: Int,
        ref: String,
        blockID: String? = nil
    ) -> URL {
        ObsidianOpenURL.taskGotoURL(
            path: "/tmp/bob-fixture/sase.md",
            line: line,
            ref: ref,
            blockID: blockID
        )!
    }

    private func installTwoRowPicker(
        stash: CanceledDraftStash? = nil,
        draft: String = "Buy milk"
    ) -> CapturePanelModel {
        let model = CapturePanelModel(canceledDraftStash: stash)
        model.installTaskGotoPickerForPreviews(
            candidates: [identifiedCandidate(), idlessCandidate()],
            draft: draft
        )
        return model
    }

    // MARK: Dispatch

    func testNeedStatusAndSourceStrings() {
        XCTAssertEqual(CapturePickerNeed.taskGoto.statusText, "Press ⌃⇧F to search tasks")
        XCTAssertEqual(CapturePickerSource.taskGoto.scopeCaption, "Go To · Tasks")
        XCTAssertNil(CapturePickerSource.taskGoto.triggerByte)
    }

    func testAcceptDispatchesURLAndDismissesKeepingTheDraft() {
        for draft in ["", "Buy milk", "Buy milk\n\nCall the bank"] {
            let stash = CanceledDraftStash(capacity: 10)
            let model = installTwoRowPicker(stash: stash, draft: draft)
            let recorder = GotoOpenRecorder(on: model)

            model.acceptPickerRow(id: "sase.md|6:41d049f2", submitAfterInsert: false)

            XCTAssertEqual(
                recorder.opened,
                [expectedURL(line: 6, ref: "6:41d049f2", blockID: "deep-fix")]
            )
            XCTAssertEqual(recorder.dismissals, 1)
            XCTAssertEqual(model.plainDraft, draft)
            XCTAssertFalse(model.pickerVisible)
            XCTAssertFalse(model.gotoCardIsOpen)
            XCTAssertFalse(model.editorInputLocked)
            XCTAssertTrue(stash.entries.isEmpty)
            XCTAssertFalse(model.taskGotoDispatchInFlight)
            if !draft.isEmpty {
                XCTAssertEqual(model.statusText, "Draft retained")
            }
        }
    }

    func testCommandReturnEqualsReturnAndDoesNotCapture() {
        let model = installTwoRowPicker()
        let recorder = GotoOpenRecorder(on: model)
        model.acceptPickerRow(id: "sase.md|6:41d049f2", submitAfterInsert: true)
        XCTAssertEqual(recorder.opened.count, 1)
        XCTAssertEqual(model.plainDraft, "Buy milk")
        XCTAssertFalse(model.isSubmitting)
    }

    func testIdlessRowOpensDirectlyWithNoPrompt() {
        let model = installTwoRowPicker()
        let recorder = GotoOpenRecorder(on: model)
        model.acceptPickerRow(id: "sase.md|7:446bd057", submitAfterInsert: false)
        XCTAssertEqual(recorder.opened, [expectedURL(line: 7, ref: "7:446bd057")])
        XCTAssertFalse(model.taskIDPromptVisible)
        XCTAssertEqual(model.plainDraft, "Buy milk")
    }

    func testShiftReturnDoesNothing() {
        let model = installTwoRowPicker()
        let recorder = GotoOpenRecorder(on: model)
        model.acceptPickerRowAndStart(id: "sase.md|6:41d049f2")
        XCTAssertTrue(recorder.opened.isEmpty)
        XCTAssertEqual(model.plainDraft, "Buy milk")
        XCTAssertTrue(model.pickerVisible)
        XCTAssertTrue(model.pickerSourceIsTaskGoto)
        XCTAssertFalse(model.pickerSourceIsTaskLink)
    }

    func testDispatchFailureKeepsPickerAndDraft() {
        let model = installTwoRowPicker()
        let recorder = GotoOpenRecorder(on: model, result: false)
        model.acceptPickerRow(id: "sase.md|6:41d049f2", submitAfterInsert: false)
        XCTAssertEqual(recorder.opened.count, 1)
        XCTAssertEqual(recorder.dismissals, 0)
        XCTAssertTrue(model.pickerVisible)
        XCTAssertEqual(model.plainDraft, "Buy milk")
        XCTAssertEqual(model.statusText, "Couldn't open Obsidian")
        XCTAssertFalse(model.taskGotoDispatchInFlight)
    }

    func testMissingDestinationKeepsPickerOpen() {
        let model = CapturePanelModel()
        model.installTaskGotoPickerForPreviews(
            candidates: [
                CaptureCompletionCandidate(
                    replacement: "",
                    route: "inbox",
                    taskRef: "1:abcd1234",
                    text: "Call the bank",
                    line: 1,
                    notePath: "Inbox.md"
                )
            ],
            draft: "Buy milk"
        )
        let recorder = GotoOpenRecorder(on: model)
        model.acceptPickerRow(id: "Inbox.md|1:abcd1234", submitAfterInsert: false)
        XCTAssertTrue(recorder.opened.isEmpty)
        XCTAssertTrue(model.pickerVisible)
        XCTAssertEqual(model.plainDraft, "Buy milk")
        XCTAssertEqual(
            model.statusText,
            "bob sent no location for this task — update bob"
        )
    }

    func testDoubleReturnDuringInFlightOpensOnce() {
        let model = installTwoRowPicker()
        let recorder = GotoOpenRecorder(on: model, result: nil)
        model.acceptPickerRow(id: "sase.md|6:41d049f2", submitAfterInsert: false)
        XCTAssertTrue(model.taskGotoDispatchInFlight)
        model.acceptPickerRow(id: "sase.md|6:41d049f2", submitAfterInsert: true)
        XCTAssertEqual(recorder.opened.count, 1)
        // The Go To key waits for the open too.
        model.openOrSwitchGoto()
        XCTAssertTrue(model.pickerSourceIsTaskGoto)

        recorder.reply(true)
        XCTAssertEqual(recorder.dismissals, 1)
        XCTAssertEqual(model.plainDraft, "Buy milk")
        XCTAssertFalse(model.taskGotoDispatchInFlight)
    }

    func testOpenReplyAfterTheCardClosedDismissesNothing() {
        let model = installTwoRowPicker()
        let recorder = GotoOpenRecorder(on: model, result: nil)
        model.acceptPickerRow(id: "sase.md|6:41d049f2", submitAfterInsert: false)
        model.discardDraft()
        XCTAssertFalse(model.gotoCardIsOpen)

        recorder.reply(true)
        XCTAssertEqual(recorder.dismissals, 0)
    }

    // MARK: Router

    func testRouterMappingsForTaskGoto() {
        let router = CaptureKeyCommandRouter()
        let context = CaptureKeyRoutingContext(
            pickerVisible: true,
            pickerSourceIsTaskLink: false,
            pickerSourceIsTaskGoto: true
        )
        for (keyCode, modifiers): (UInt16, NSEvent.ModifierFlags) in [
            (36, []), (76, []), (48, []), (36, .command), (36, .control),
        ] {
            XCTAssertEqual(
                router.command(
                    for: gotoKeyEvent(keyCode, modifiers: modifiers), context: context),
                .acceptPickerRow
            )
        }
        for modifiers: NSEvent.ModifierFlags in [
            .shift, .option, [.control, .shift], [.command, .shift],
        ] {
            XCTAssertEqual(
                router.command(for: gotoKeyEvent(36, modifiers: modifiers), context: context),
                .consumeKey
            )
        }
        XCTAssertEqual(
            router.command(for: gotoKeyEvent(8, modifiers: .control), context: context),
            .stashDraftAndClose
        )
        XCTAssertEqual(
            router.command(
                for: gotoKeyEvent(7, modifiers: .command, characters: "x"),
                context: context
            ),
            .togglePickerClosedTasks
        )
        XCTAssertEqual(
            router.command(
                for: gotoKeyEvent(7, modifiers: .command, characters: "x"),
                context: CaptureKeyRoutingContext(
                    keyIsRepeat: true,
                    pickerVisible: true,
                    pickerSourceIsTaskGoto: true
                )
            ),
            .consumeKey
        )
        XCTAssertNil(
            router.command(
                for: gotoKeyEvent(7, modifiers: .command, characters: "x"),
                context: CaptureKeyRoutingContext(pickerVisible: true)
            )
        )
        let inFlight = CaptureKeyRoutingContext(
            pickerVisible: true,
            pickerDispatchInFlight: true
        )
        for event in [
            gotoKeyEvent(36),
            gotoKeyEvent(8, modifiers: .control),
            gotoKeyEvent(3, modifiers: .control),
            gotoKeyEvent(3, modifiers: [.control, .shift]),
            gotoKeyEvent(0, characters: "a"),
        ] {
            XCTAssertEqual(router.command(for: event, context: inFlight), .consumeKey)
        }
    }

    // MARK: Opening

    func testOpeningShowsTasksOverTheDraftAndWarmsNotes() async throws {
        let fixture = try GotoPanelFixture()
        let model = fixture.model
        await fixture.openTasks()

        XCTAssertTrue(model.pickerSourceIsTaskGoto)
        XCTAssertFalse(model.picker?.includesClosedTasks ?? true)
        XCTAssertFalse(model.pickerSourceIsTaskLink)
        XCTAssertEqual(model.picker?.filterText, "")
        XCTAssertEqual(model.picker?.candidates.count, GotoPanelFixture.taskRowCount)
        XCTAssertNil(model.completionResponse)
        XCTAssertEqual(model.plainDraft, "Buy milk")
        XCTAssertNil(model.pickerMarkerHighlight)
        XCTAssertTrue(model.editorInputLocked)
        await waitForGoto { fixture.count(of: GotoPanelFixture.livingNotes) == 1 }
        XCTAssertEqual(fixture.count(of: GotoPanelFixture.openTasks), 1)
        XCTAssertTrue(fixture.writes.isEmpty)
    }

    func testWarmTasksPaintBeforeBobAnswers() async throws {
        let fixture = try GotoPanelFixture()
        let model = fixture.model
        await fixture.openTasks()
        model.escapePicker()
        XCTAssertFalse(model.pickerVisible)

        fixture.arm(.delayOpen)
        model.openOrSwitchGoto()
        XCTAssertEqual(model.picker?.candidates.count, GotoPanelFixture.taskRowCount)
        await model.waitForPickerPresentationForTests()
        XCTAssertEqual(
            model.pickerPresentation?.orderedRowIDs.count, GotoPanelFixture.taskRowCount)
        // One revalidation per scope and card, and it repaints nothing.
        await waitForGoto { fixture.count(of: GotoPanelFixture.openTasks) == 2 }
        let selected = model.picker?.selectedRowID
        await waitForLateGotoReply()
        XCTAssertEqual(model.picker?.selectedRowID, selected)
        XCTAssertEqual(fixture.count(of: GotoPanelFixture.openTasks), 2)
    }

    func testColdOpenShowsTheLoadingCardThenAnnouncesTheRows() async throws {
        let fixture = try GotoPanelFixture()
        let model = fixture.model
        fixture.arm(.delayOpen)
        model.plainDraft = "Buy milk"
        model.openOrSwitchGoto()

        XCTAssertTrue(model.pickerSourceIsTaskGoto)
        XCTAssertEqual(model.pickerPresentation?.emptyState, .loadingGoto(.tasks))
        // Typing while the rows load filters them when they land.
        model.updatePickerFilter("bank")
        await fixture.waitForRows(.tasks)
        XCTAssertEqual(model.picker?.filterText, "bank")
        XCTAssertEqual(model.pickerPresentation?.orderedRowIDs, ["mac_inbox.md|4:bf5e981c"])
        XCTAssertEqual(model.statusText, "Go To Tasks, 1 of 8")
    }

    func testFailedFetchMountsTheUnavailableCard() async throws {
        let fixture = try GotoPanelFixture(environment: ["FAKE_BOB_GOTO_FAIL_TASKS": "1"])
        let model = fixture.model
        model.plainDraft = "Buy milk"
        model.openOrSwitchGoto()
        await waitForGoto { model.pickerPresentation?.emptyState == .gotoUnavailable(.tasks) }

        XCTAssertEqual(model.statusText, "Couldn't load tasks")
        XCTAssertTrue(model.pickerSourceIsTaskGoto)
        XCTAssertEqual(model.plainDraft, "Buy milk")
    }

    func testOlderBobNamesTheUpdateInBothScopesAndIsNotAskedAgain() async throws {
        let fixture = try GotoPanelFixture(environment: ["FAKE_BOB_GOTO_UNSUPPORTED": "1"])
        let model = fixture.model
        model.plainDraft = "Buy milk"
        model.openOrSwitchGoto()
        await waitForGoto { model.pickerPresentation?.emptyState == .gotoUnsupported(.tasks) }
        XCTAssertEqual(model.statusText, "Update bob to search tasks")
        XCTAssertEqual(
            model.pickerPresentation?.emptyState?.title, "Update bob to search tasks")

        await waitForGoto { fixture.requests.filter { $0.contains("--goto") }.count == 2 }
        model.openOrSwitchGoto()
        XCTAssertEqual(model.pickerPresentation?.emptyState, .gotoUnsupported(.notes))
        XCTAssertEqual(model.statusText, "Update bob to search notes")

        model.escapePicker()
        XCTAssertFalse(model.pickerVisible)
        model.openOrSwitchGoto()
        XCTAssertEqual(model.pickerPresentation?.emptyState, .gotoUnsupported(.tasks))
        await waitForLateGotoReply()
        XCTAssertEqual(fixture.requests.filter { $0.contains("--goto") }.count, 2)
        XCTAssertEqual(model.plainDraft, "Buy milk")
    }

    func testDraftSlashesFromAnOlderBobOpenNothing() async throws {
        let fixture = try GotoPanelFixture(environment: ["FAKE_BOB_GRAMMAR_59": "1"])
        let model = fixture.model
        for draft in ["/", "//"] {
            model.plainDraft = draft
            model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
            await waitForGoto { model.latestParse?.input == draft }
            await waitForLateGotoReply()
            XCTAssertFalse(model.pickerVisible)
            XCTAssertFalse(model.pickerChipVisible)
            XCTAssertFalse(model.completionVisible)
            XCTAssertEqual(model.plainDraft, draft)
        }
    }

    func testLateDraftAnalysisNeverReplacesTheCard() async throws {
        // `^` opens the active-task picker by itself; its reply lands late here.
        let fixture = try GotoPanelFixture(environment: [
            "FAKE_BOB_CAPTURE_COMPLETE_DELAY_SECONDS": "0.4"
        ])
        let model = fixture.model
        model.plainDraft = "^"
        model.editorTextDidChange(cursorUTF8Offset: 1)
        await waitForGoto {
            fixture.requests.contains {
                $0.hasPrefix("argv=capture-complete") && $0.hasSuffix("-- ^")
            }
        }
        model.openOrSwitchGoto()
        await fixture.waitForRows(.tasks)
        await waitForLateGotoReply()
        XCTAssertTrue(model.pickerSourceIsTaskGoto)
        XCTAssertEqual(model.picker?.candidates.count, GotoPanelFixture.taskRowCount)
        XCTAssertEqual(model.plainDraft, "^")

        // Closing asks again, so the draft's own picker is one step away.
        model.escapePicker()
        await waitForGoto { model.pickerChip?.source == .activeTask }
        XCTAssertEqual(model.plainDraft, "^")
    }

    func testSubmitInFlightKeepsControlFOut() async throws {
        let fixture = try GotoPanelFixture(environment: ["FAKE_BOB_DELAY_SECONDS": "0.3"])
        let model = fixture.model
        _ = GotoOpenRecorder(on: model)
        model.plainDraft = "Buy milk"
        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        XCTAssertTrue(model.isSubmitting)

        model.openOrSwitchGoto()
        XCTAssertFalse(model.pickerVisible)
        XCTAssertEqual(model.statusText, "Wait for the capture to finish")
        await waitForGoto { !model.isSubmitting }
        XCTAssertFalse(model.pickerVisible)
    }

    func testSubmitNeverReachesTheDraftBehindTheCard() async throws {
        let fixture = try GotoPanelFixture()
        let model = fixture.model
        await fixture.openTasks()
        model.installCompatibleCaptureGrammarForTests()
        for copyTaskText in [false, true] {
            model.submit(openAfterCapture: true, copyTaskText: copyTaskText)
            model.submitAfterTypeAheadReplay(
                openAfterCapture: false, copyTaskText: copyTaskText)
        }
        XCTAssertFalse(model.isSubmitting)
        await waitForLateGotoReply()
        XCTAssertTrue(fixture.writes.isEmpty)
        XCTAssertTrue(model.pickerSourceIsTaskGoto)
        XCTAssertEqual(model.plainDraft, "Buy milk")
    }

    // MARK: Closed scope

    func testCommandXShowsAndHidesCompletedTasksWhileKeepingFilterAndSelection() async throws {
        let fixture = try GotoPanelFixture()
        let model = fixture.model
        await fixture.openTasks()
        await fixture.filter("fix")

        model.togglePickerClosedTasks()
        await showsClosed(fixture)
        XCTAssertEqual(model.picker?.filterText, "fix")
        XCTAssertNotNil(model.pickerPresentation?.row(id: "done/old.md|12:deadbeef"))
        XCTAssertNil(model.pickerPresentation?.row(id: "sase.md|6:41d049f2"))
        XCTAssertTrue(
            model.picker?.candidates.allSatisfy { $0.group == "completed" } ?? false
        )
        XCTAssertEqual(
            model.picker?.selectedRowID,
            CapturePickerNavigation.first(in: model.pickerPresentation?.orderedRowIDs ?? [])
        )
        XCTAssertEqual(model.statusText, "Showing closed tasks, 3 matches")

        model.togglePickerClosedTasks()
        await showsOpen(fixture)
        XCTAssertEqual(model.statusText, "Showing open tasks, 8 matches")
        XCTAssertEqual(model.picker?.filterText, "fix")
        XCTAssertNil(model.pickerPresentation?.row(id: "done/old.md|12:deadbeef"))
        XCTAssertNotNil(model.pickerPresentation?.row(id: "sase.md|6:41d049f2"))
        XCTAssertTrue(
            model.picker?.candidates.allSatisfy { $0.group != "completed" } ?? false
        )
        XCTAssertEqual(
            model.picker?.selectedRowID,
            CapturePickerNavigation.first(in: model.pickerPresentation?.orderedRowIDs ?? [])
        )
        XCTAssertEqual(fixture.count(of: GotoPanelFixture.closedTasks), 1)
        XCTAssertEqual(fixture.count(of: GotoPanelFixture.openTasks), 1)
    }

    func testClosedSettingEndsWithTheCard() async throws {
        let fixture = try GotoPanelFixture()
        let model = fixture.model
        await fixture.openTasks()
        model.togglePickerClosedTasks()
        await showsClosed(fixture)

        model.escapePicker()
        XCTAssertFalse(model.pickerVisible)
        XCTAssertFalse(model.pickerChipVisible)

        model.openOrSwitchGoto()
        await fixture.waitForRows(.tasks)
        XCTAssertFalse(model.picker?.includesClosedTasks ?? true)
        XCTAssertEqual(model.picker?.candidates.count, GotoPanelFixture.taskRowCount)
    }

    func testUnsupportedClosedTasksKeepsPickerOpenWithUpdateHint() async throws {
        let fixture = try GotoPanelFixture()
        let model = fixture.model
        await fixture.openTasks()

        fixture.arm(.unsupportedClosed)
        model.togglePickerClosedTasks()
        await waitForGoto {
            model.picker?.warnings.contains("Update bob to show closed tasks") == true
        }

        XCTAssertTrue(model.pickerVisible)
        XCTAssertFalse(model.picker?.includesClosedTasks ?? true)
        XCTAssertEqual(model.picker?.candidates.count, GotoPanelFixture.taskRowCount)
        XCTAssertEqual(model.statusText, "Update bob to show closed tasks")
    }

    func testFailedClosedRequestKeepsOpenRowsAndCanBeRetried() async throws {
        let fixture = try GotoPanelFixture()
        let model = fixture.model
        await fixture.openTasks()

        fixture.arm(.failClosed)
        model.togglePickerClosedTasks()
        await waitForGoto { model.statusText == "Couldn't load closed tasks · ⌘X Retry" }
        XCTAssertTrue(model.pickerVisible)
        XCTAssertFalse(model.picker?.includesClosedTasks ?? true)
        XCTAssertEqual(model.picker?.candidates.count, GotoPanelFixture.taskRowCount)

        model.togglePickerClosedTasks()
        await showsClosed(fixture)
    }

    func testSecondToggleWinsOverAnEarlierSlowSnapshot() async throws {
        let fixture = try GotoPanelFixture()
        let model = fixture.model
        await fixture.openTasks()
        await fixture.filter("Call")
        let selected = try XCTUnwrap(model.picker?.selectedRowID)

        fixture.arm(.delayClosed)
        model.togglePickerClosedTasks()
        await waitForGoto { fixture.used(.delayClosed) }
        model.togglePickerClosedTasks()
        await waitForGoto { model.statusText == "Showing open tasks, 8 matches" }
        await waitForLateGotoReply()

        XCTAssertFalse(model.picker?.includesClosedTasks ?? true)
        XCTAssertEqual(model.picker?.candidates.count, GotoPanelFixture.taskRowCount)
        XCTAssertEqual(model.picker?.filterText, "Call")
        XCTAssertEqual(model.picker?.selectedRowID, selected)
    }

    func testClosedRowsAreCachedForTheCard() async throws {
        let fixture = try GotoPanelFixture()
        let model = fixture.model
        await fixture.openTasks()
        model.togglePickerClosedTasks()
        await showsClosed(fixture)
        model.togglePickerClosedTasks()
        await showsOpen(fixture)
        model.togglePickerClosedTasks()
        await showsClosed(fixture)

        XCTAssertEqual(model.statusText, "Showing closed tasks, 3 matches")
        XCTAssertEqual(fixture.count(of: GotoPanelFixture.closedTasks), 1)
    }

    func testClosedReplyFromAnEarlierCardChangesNothing() async throws {
        for outcome in [nil, GotoPanelFixture.Marker.failClosed] {
            let fixture = try GotoPanelFixture()
            let model = fixture.model
            await fixture.openTasks()
            fixture.arm(.delayClosed)
            if let outcome {
                fixture.arm(outcome)
            }
            model.togglePickerClosedTasks()
            await waitForGoto { fixture.used(.delayClosed) }
            model.escapePicker()

            model.openOrSwitchGoto()
            await fixture.waitForRows(.tasks)
            await waitForLateGotoReply()
            XCTAssertFalse(model.picker?.includesClosedTasks ?? true)
            XCTAssertEqual(model.picker?.candidates.count, GotoPanelFixture.taskRowCount)
            XCTAssertEqual(model.picker?.warnings, [])
        }
    }

    func testTurningOffFallsBackWhenSelectedCompletedRowDisappears() async throws {
        let fixture = try GotoPanelFixture()
        let model = fixture.model
        await fixture.openTasks()
        model.togglePickerClosedTasks()
        await showsClosed(fixture)
        let completedID = "done/old.md|12:deadbeef"
        model.selectPickerRow(id: completedID)

        model.togglePickerClosedTasks()
        await showsOpen(fixture)

        let selectedID = try XCTUnwrap(model.picker?.selectedRowID)
        XCTAssertNotEqual(selectedID, completedID)
        XCTAssertEqual(
            selectedID,
            CapturePickerNavigation.first(in: model.pickerPresentation?.orderedRowIDs ?? [])
        )
    }

    func testAcceptingCompletedRowOpensItsVaultArchivePath() async throws {
        let fixture = try GotoPanelFixture()
        let model = fixture.model
        let recorder = GotoOpenRecorder(on: model)
        await fixture.openTasks()
        model.togglePickerClosedTasks()
        await showsClosed(fixture)

        model.acceptPickerRow(id: "done/old.md|12:deadbeef", submitAfterInsert: false)

        XCTAssertEqual(
            recorder.opened,
            [
                ObsidianOpenURL.taskGotoURL(
                    path: "/tmp/bob-fixture/done/old.md",
                    line: 12,
                    ref: "12:deadbeef",
                    blockID: "old-fix"
                )!
            ]
        )
        XCTAssertEqual(model.plainDraft, "Buy milk")
    }

    // MARK: Switching scopes

    func testTwoSwitchesReturnToTasksWithFilterAndClosedSetting() async throws {
        let fixture = try GotoPanelFixture()
        let model = fixture.model
        await fixture.openTasks()
        let budget = try XCTUnwrap(model.picker?.visibleRowBudget)
        await fixture.filter("fix")
        model.togglePickerClosedTasks()
        await showsClosed(fixture)
        let closedID = "References/old.md|12:deadbeef"
        model.selectPickerRow(id: closedID)

        await fixture.switchScope(to: .notes)
        XCTAssertEqual(model.picker?.filterText, "fix")
        XCTAssertEqual(model.picker?.visibleRowBudget, budget)

        await fixture.switchScope(to: .tasks)
        XCTAssertEqual(model.picker?.filterText, "fix")
        XCTAssertTrue(model.picker?.includesClosedTasks ?? false)
        XCTAssertEqual(model.picker?.candidates.count, GotoPanelFixture.closedTaskRowCount)
        XCTAssertEqual(model.picker?.selectedRowID, closedID)
        XCTAssertEqual(model.picker?.visibleRowBudget, budget)
        XCTAssertEqual(model.plainDraft, "Buy milk")
        XCTAssertEqual(fixture.count(of: GotoPanelFixture.closedTasks), 1)

        // Opening the card warms Notes, and the first switch asks for them again.
        await waitForGoto { fixture.count(of: GotoPanelFixture.livingNotes) == 2 }

        // The retained open rows still answer Command-X without a request.
        let requests = fixture.requests
        model.togglePickerClosedTasks()
        await showsOpen(fixture)
        XCTAssertEqual(fixture.requests, requests)
    }

    func testSwitchingAwayBeforeClosedRowsArriveAsksForThemAgain() async throws {
        let fixture = try GotoPanelFixture()
        let model = fixture.model
        await fixture.openTasks()
        fixture.arm(.delayClosed)
        model.togglePickerClosedTasks()
        await waitForGoto { fixture.used(.delayClosed) }

        await fixture.switchScope(to: .notes)
        await waitForLateGotoReply()
        XCTAssertTrue(model.pickerSourceIsNoteGoto)
        XCTAssertEqual(model.picker?.candidates.count, GotoPanelFixture.noteRowCount)

        model.openOrSwitchGoto()
        await showsClosed(fixture)
        XCTAssertEqual(fixture.count(of: GotoPanelFixture.closedTasks), 2)
    }

    func testTypingStaysLocalUntilAMissSettles() async throws {
        let fixture = try GotoPanelFixture()
        let model = fixture.model
        await fixture.openTasks()
        await waitForGoto { fixture.count(of: GotoPanelFixture.livingNotes) == 1 }
        let requests = fixture.requests

        for filter in ["b", "ba", "bank", "/bank", "//"] {
            await fixture.filter(filter)
        }
        XCTAssertEqual(fixture.requests, requests)
        await waitForGoto { fixture.count(of: GotoPanelFixture.closedTasks) == 1 }
        await fixture.filter("unused")
        await waitForGoto {
            model.pickerPresentation?.emptyState?.message == "⌘X Show Closed · 1 match"
        }
        XCTAssertTrue(model.pickerSourceIsTaskGoto)
        XCTAssertEqual(model.picker?.filterText, "unused")
        XCTAssertEqual(fixture.count(of: GotoPanelFixture.closedTasks), 1)
    }

    // MARK: Leaving

    func testLiveAcceptByReturnTabAndCommandReturn() async throws {
        for submitAfter in [false, true] {
            let stash = CanceledDraftStash(capacity: 10)
            let fixture = try GotoPanelFixture(stash: stash)
            let model = fixture.model
            let recorder = GotoOpenRecorder(on: model)
            await fixture.openTasks()

            model.acceptSelectedPickerRow(submitAfterInsert: submitAfter)

            XCTAssertEqual(
                recorder.opened,
                [expectedURL(line: 6, ref: "6:41d049f2", blockID: "deep-fix")]
            )
            XCTAssertEqual(recorder.dismissals, 1)
            XCTAssertEqual(model.plainDraft, "Buy milk")
            XCTAssertTrue(stash.entries.isEmpty)
            XCTAssertTrue(fixture.writes.isEmpty)
        }
    }

    func testBackspaceOnEmptyFilterClosesAndRestoresTheSelection() async throws {
        let fixture = try GotoPanelFixture()
        let model = fixture.model
        var restored: [NSRange] = []
        model.restoreDraftEditorFocus = {
            restored.append($0)
            return true
        }
        let selection = NSRange(location: 4, length: 4)
        await fixture.openTasks(selection: selection)

        await fixture.filter("dee")
        model.removePickerTrigger()
        XCTAssertTrue(model.pickerVisible)
        await fixture.filter("")
        model.removePickerTrigger()

        XCTAssertFalse(model.pickerVisible)
        XCTAssertFalse(model.pickerChipVisible)
        XCTAssertFalse(model.editorInputLocked)
        XCTAssertEqual(model.plainDraft, "Buy milk")
        XCTAssertEqual(restored, [selection])
    }

    func testTwoStageEscapeClearsFilterThenClosesWithoutAChip() async throws {
        let fixture = try GotoPanelFixture()
        let model = fixture.model
        var restored: [NSRange] = []
        model.restoreDraftEditorFocus = {
            restored.append($0)
            return true
        }
        let caret = NSRange(location: 3, length: 0)
        await fixture.openTasks(selection: caret)
        await fixture.filter("dee")

        model.escapePicker()
        XCTAssertTrue(model.pickerVisible)
        XCTAssertEqual(model.picker?.filterText, "")
        XCTAssertTrue(restored.isEmpty)

        model.escapePicker()
        XCTAssertFalse(model.pickerVisible)
        XCTAssertFalse(model.pickerChipVisible)
        XCTAssertEqual(restored, [caret])
        XCTAssertEqual(model.plainDraft, "Buy milk")
    }

    func testControlCStashesTheDraftBehindTheCard() async throws {
        let stash = CanceledDraftStash(capacity: 10)
        let fixture = try GotoPanelFixture(stash: stash)
        let model = fixture.model
        let recorder = GotoOpenRecorder(on: model)
        for draft in ["Buy milk", "/dee"] {
            await fixture.openTasks(over: draft)
            model.stashDraftAndClose()
            XCTAssertEqual(stash.entries.first?.text, draft)
            XCTAssertEqual(model.plainDraft, "")
            XCTAssertFalse(model.gotoCardIsOpen)
            XCTAssertEqual(model.statusText, "Canceled draft stashed")
        }
        XCTAssertEqual(stash.entries.count, 2)
        XCTAssertEqual(recorder.dismissals, 2)

        await fixture.openTasks(over: "")
        model.stashDraftAndClose()
        XCTAssertEqual(stash.entries.count, 2)
        XCTAssertFalse(model.gotoCardIsOpen)
    }

    func testTerminationStashesTheDraftBehindTheCard() async throws {
        let stash = CanceledDraftStash(capacity: 10)
        let fixture = try GotoPanelFixture(stash: stash)
        await fixture.openTasks()
        XCTAssertNotNil(fixture.model.stashDraftForTermination())
        XCTAssertEqual(stash.entries.map(\.text), ["Buy milk"])
        XCTAssertEqual(fixture.model.plainDraft, "Buy milk")
    }

    // MARK: Helpers

    private func showsClosed(
        _ fixture: GotoPanelFixture,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        await shows(
            fixture, closed: true, count: GotoPanelFixture.closedTaskRowCount, file: file,
            line: line)
    }

    private func showsOpen(
        _ fixture: GotoPanelFixture,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        await shows(
            fixture, closed: false, count: GotoPanelFixture.taskRowCount, file: file, line: line)
    }

    private func shows(
        _ fixture: GotoPanelFixture,
        closed: Bool,
        count: Int,
        file: StaticString,
        line: UInt
    ) async {
        let model = fixture.model
        await waitForGoto(file: file, line: line) {
            model.pickerSourceIsTaskGoto
                && model.picker?.includesClosedTasks == closed
                && model.picker?.candidates.count == count
        }
        await model.waitForPickerPresentationForTests(file: file, line: line)
    }
}
