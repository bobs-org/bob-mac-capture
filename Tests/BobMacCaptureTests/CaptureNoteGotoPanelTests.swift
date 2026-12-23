import AppKit
import CaptureCore
import Foundation
import XCTest

@testable import BobMacCapture

/// Go To Notes panel wiring: the two Go To keys, switching scopes, reserved keys,
/// read-only dispatch, and the untouched draft behind the card.
@MainActor
final class CaptureNoteGotoPanelTests: XCTestCase {
    func testNotesListsTheWholeCatalogIncludingViews() async throws {
        let fixture = try GotoPanelFixture()
        let model = fixture.model
        await fixture.openNotes()

        XCTAssertTrue(model.pickerSourceIsNoteGoto)
        XCTAssertEqual(model.picker?.candidates.count, GotoPanelFixture.noteRowCount)
        XCTAssertTrue(model.picker?.candidates.contains { $0.kind == "view" } ?? false)
        await fixture.filter("monthly")
        XCTAssertEqual(model.pickerPresentation?.orderedRowIDs, ["Views/Monthly.base"])
        XCTAssertEqual(model.plainDraft, "Buy milk")
        XCTAssertTrue(fixture.writes.isEmpty)
    }

    func testSwitchKeepsTheCardMountedAndServesWarmRows() async throws {
        let fixture = try GotoPanelFixture()
        let model = fixture.model
        await fixture.openTasks()
        await waitForGoto { !model.noteGotoSnapshotStore.isEmpty }
        let taskBudget = model.picker?.visibleRowBudget
        await fixture.filter("cash")

        model.openOrSwitchGoto()
        // The card never closes: its source changes in place, and the warm
        // rows land before Bob answers.
        XCTAssertTrue(model.pickerSourceIsNoteGoto)
        XCTAssertEqual(model.picker?.candidates.count, GotoPanelFixture.noteRowCount)
        XCTAssertEqual(model.picker?.filterText, "cash")
        await model.waitForPickerPresentationForTests()
        XCTAssertEqual(model.pickerPresentation?.orderedRowIDs, ["Areas/cash.md"])
        XCTAssertEqual(model.picker?.visibleRowBudget, taskBudget)
        XCTAssertEqual(model.statusText, "Go To Notes, 1 of 5")

        // Prefetch at open, then one revalidation for the visible scope.
        await waitForGoto { fixture.count(of: GotoPanelFixture.livingNotes) == 2 }
        await waitForLateGotoReply()
        XCTAssertEqual(fixture.count(of: GotoPanelFixture.livingNotes), 2)
        XCTAssertEqual(model.pickerPresentation?.orderedRowIDs, ["Areas/cash.md"])
    }

    func testHeldRowsCannotBeOpenedAcrossASwitch() async throws {
        let fixture = try GotoPanelFixture()
        let model = fixture.model
        let recorder = GotoOpenRecorder(on: model)
        await fixture.openTasks()
        await waitForGoto { !model.noteGotoSnapshotStore.isEmpty }

        model.openOrSwitchGoto()
        // Notes is the scope, but its rows are still being prepared.
        model.acceptPickerRow(id: "sase.md|6:41d049f2", submitAfterInsert: false)
        XCTAssertTrue(recorder.opened.isEmpty)
        XCTAssertTrue(model.pickerVisible)
        XCTAssertEqual(model.plainDraft, "Buy milk")
    }

    func testSwitchAnnouncesEachScopeWithItsCount() async throws {
        let fixture = try GotoPanelFixture()
        let model = fixture.model
        await fixture.openTasks()
        await waitForGoto { !model.noteGotoSnapshotStore.isEmpty }
        await fixture.switchScope(to: .notes)
        XCTAssertEqual(model.statusText, "Go To Notes, 5 notes")
        await fixture.switchScope(to: .tasks)
        XCTAssertEqual(model.statusText, "Go To Tasks, 8 tasks")
    }

    func testSwitchWithoutWarmRowsShowsTheLoadingCard() async throws {
        let fixture = try GotoPanelFixture(environment: [
            "FAKE_BOB_GOTO_NOTES_DELAY_SECONDS": "0.5"
        ])
        let model = fixture.model
        await fixture.openTasks()

        // The notes were warming behind the task rows. Drop any that already
        // arrived, in the same turn as the switch, so the card has to load.
        model.noteGotoSnapshotStore.invalidate()
        model.openOrSwitchGoto()
        XCTAssertTrue(model.pickerSourceIsNoteGoto)
        XCTAssertEqual(model.pickerPresentation?.emptyState, .loadingGoto(.notes))
        XCTAssertEqual(model.pickerPresentation?.orderedRowIDs, [])

        await fixture.waitForRows(.notes)
        XCTAssertEqual(model.statusText, "Go To Notes, 5 notes")
        XCTAssertTrue(model.pickerPresentation?.orderedRowIDs.contains("Areas/cash.md") ?? false)
    }

    func testFailedNotesFetchMountsTheUnavailableCard() async throws {
        let fixture = try GotoPanelFixture(environment: ["FAKE_BOB_GOTO_FAIL_NOTES": "1"])
        let model = fixture.model
        await fixture.openTasks()

        model.openOrSwitchGoto()
        await waitForGoto { model.pickerPresentation?.emptyState == .gotoUnavailable(.notes) }
        XCTAssertEqual(model.statusText, "Couldn't load notes")
        XCTAssertTrue(model.pickerSourceIsNoteGoto)

        // Tasks is still one press away.
        await fixture.switchScope(to: .tasks)
        XCTAssertEqual(model.picker?.candidates.count, GotoPanelFixture.taskRowCount)
        XCTAssertEqual(model.plainDraft, "Buy milk")
        XCTAssertTrue(fixture.writes.isEmpty)
    }

    func testSelectionSurvivesTheRevalidation() async throws {
        let fixture = try GotoPanelFixture(environment: [
            "FAKE_BOB_GOTO_NOTES_DELAY_SECONDS": "0.4"
        ])
        let model = fixture.model
        await fixture.openTasks()
        await waitForGoto { !model.noteGotoSnapshotStore.isEmpty }
        await fixture.switchScope(to: .notes)
        let first = try XCTUnwrap(model.picker?.selectedRowID)

        // Move off the first row while the real fetch is still running.
        model.selectNextPickerRow()
        let moved = try XCTUnwrap(model.picker?.selectedRowID)
        XCTAssertNotEqual(moved, first)
        await waitForLateGotoReply()
        XCTAssertEqual(model.picker?.selectedRowID, moved)
    }

    func testAcceptDispatchesLineLessOpenURLAndDoesNotCapture() async throws {
        let stash = CanceledDraftStash(capacity: 10)
        let fixture = try GotoPanelFixture(stash: stash)
        let model = fixture.model
        let recorder = GotoOpenRecorder(on: model)
        await fixture.openNotes()

        model.acceptPickerRow(id: "Areas/cash.md", submitAfterInsert: true)

        XCTAssertEqual(recorder.opened.count, 1)
        let url = try XCTUnwrap(recorder.opened.first)
        XCTAssertEqual(url.scheme, "obsidian")
        XCTAssertEqual(url.host, "bob-open-notes")
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(items.first { $0.name == "count" }?.value, "1")
        XCTAssertEqual(
            items.first { $0.name == "path1" }?.value,
            "/tmp/bob-note-goto-fixture-vault/vault/Areas/cash.md"
        )
        XCTAssertNil(items.first { $0.name == "line1" })
        XCTAssertEqual(recorder.dismissals, 1)
        XCTAssertEqual(model.plainDraft, "Buy milk")
        XCTAssertFalse(model.pickerVisible)
        XCTAssertTrue(stash.entries.isEmpty)
        XCTAssertTrue(fixture.writes.isEmpty)
    }

    func testOpenFailureKeepsPickerAndDoubleAcceptDispatchesOnce() async throws {
        let fixture = try GotoPanelFixture()
        let model = fixture.model
        await fixture.openNotes()
        _ = GotoOpenRecorder(on: model, result: false)
        model.acceptPickerRow(id: "Areas/cash.md", submitAfterInsert: false)
        XCTAssertTrue(model.pickerVisible)
        XCTAssertEqual(model.plainDraft, "Buy milk")
        XCTAssertEqual(model.statusText, "Couldn't open Obsidian")

        let recorder = GotoOpenRecorder(on: model, result: nil)
        model.acceptPickerRow(id: "Areas/cash.md", submitAfterInsert: false)
        model.acceptPickerRow(id: "Areas/cash.md", submitAfterInsert: true)
        XCTAssertEqual(recorder.opened.count, 1)
        XCTAssertTrue(model.taskGotoDispatchInFlight)
        recorder.reply(true)
        XCTAssertFalse(model.taskGotoDispatchInFlight)
        XCTAssertFalse(model.pickerVisible)
        XCTAssertEqual(recorder.dismissals, 1)
    }

    func testEscapeAndBackspaceCloseWithoutPeelingToTasks() async throws {
        for leave: @MainActor (CapturePanelModel) -> Void in [
            { $0.escapePicker() }, { $0.removePickerTrigger() },
        ] {
            let fixture = try GotoPanelFixture()
            let model = fixture.model
            await fixture.openNotes()
            leave(model)
            XCTAssertFalse(model.pickerVisible)
            XCTAssertFalse(model.pickerChipVisible)
            XCTAssertEqual(model.plainDraft, "Buy milk")
        }
    }

    func testLeavingStashesTheDraftBehindTheNotesCard() async throws {
        let stash = CanceledDraftStash(capacity: 10)
        let fixture = try GotoPanelFixture(stash: stash)
        let model = fixture.model
        await fixture.openNotes()
        XCTAssertNotNil(model.stashDraftForTermination())
        XCTAssertEqual(stash.entries.map(\.text), ["Buy milk"])

        let recorder = GotoOpenRecorder(on: model)
        model.stashDraftAndClose()
        XCTAssertEqual(stash.entries.first?.text, "Buy milk")
        XCTAssertEqual(model.plainDraft, "")
        XCTAssertFalse(model.gotoCardIsOpen)
        XCTAssertEqual(recorder.dismissals, 1)
    }

    // MARK: Router

    func testRouterReservesNotesKeys() {
        let router = CaptureKeyCommandRouter()
        let notes = CaptureKeyRoutingContext(
            pickerHasSelection: true,
            pickerVisible: true,
            pickerSourceIsNoteGoto: true,
            pickerFilterIsEmpty: true
        )
        for (keyCode, modifiers): (UInt16, NSEvent.ModifierFlags) in [
            (36, []), (48, []), (36, .command), (36, .control),
        ] {
            XCTAssertEqual(
                router.command(for: gotoKeyEvent(keyCode, modifiers: modifiers), context: notes),
                .acceptPickerRow
            )
        }
        for modifiers: NSEvent.ModifierFlags in [
            .shift, .option, [.control, .shift], [.command, .shift],
        ] {
            XCTAssertEqual(
                router.command(for: gotoKeyEvent(36, modifiers: modifiers), context: notes),
                .consumeKey
            )
        }
        XCTAssertEqual(
            router.command(
                for: gotoKeyEvent(7, modifiers: .command, characters: "x"), context: notes),
            .toggleGotoArchivedNotes
        )
        XCTAssertEqual(
            router.command(
                for: gotoKeyEvent(7, modifiers: .command, characters: "x", isRepeat: true),
                context: notes
            ),
            .consumeKey
        )
    }

    func testRouterNeverSubmitsWithoutASelectedGotoRow() {
        let router = CaptureKeyCommandRouter()
        for notes in [false, true] {
            let context = CaptureKeyRoutingContext(
                pickerHasSelection: false,
                pickerVisible: true,
                pickerSourceIsTaskGoto: !notes,
                pickerSourceIsNoteGoto: notes
            )
            for keyCode: UInt16 in [36, 76] {
                for modifiers: NSEvent.ModifierFlags in [
                    [], .command, .control, .shift, .option, [.control, .shift],
                    [.command, .shift], [.command, .control],
                ] {
                    XCTAssertEqual(
                        router.command(
                            for: gotoKeyEvent(keyCode, modifiers: modifiers), context: context),
                        .consumeKey,
                        "key \(keyCode) modifiers \(modifiers.rawValue)"
                    )
                }
            }
            XCTAssertEqual(
                router.command(for: gotoKeyEvent(48), context: context), .consumeKey)
        }
    }

    func testRouterTreatsSlashAsFilterTextInBothScopes() {
        let router = CaptureKeyCommandRouter()
        for notes in [false, true] {
            for filterIsEmpty in [false, true] {
                XCTAssertNil(
                    router.command(
                        for: gotoKeyEvent(44, characters: "/"),
                        context: CaptureKeyRoutingContext(
                            pickerVisible: true,
                            pickerSourceIsTaskGoto: !notes,
                            pickerSourceIsNoteGoto: notes,
                            pickerFilterIsEmpty: filterIsEmpty
                        )
                    )
                )
            }
        }
    }

    private static let controlFCharacters = "\u{6}"

    /// Control-F and Control-Shift-F, the two keys that can reach Go To.
    private static let gotoChords: [(name: String, modifiers: NSEvent.ModifierFlags)] = [
        ("Control-F", .control), ("Control-Shift-F", [.control, .shift]),
    ]

    private static let emptyEditor = CaptureKeyRoutingContext(
        draftIsBlank: true, draftIsEmpty: true)

    /// Every editor state over a draft that holds at least one character.
    private static let draftContexts: [(name: String, context: CaptureKeyRoutingContext)] = [
        ("editor", CaptureKeyRoutingContext()),
        ("only spaces", CaptureKeyRoutingContext(draftIsBlank: true)),
        ("completion list", CaptureKeyRoutingContext(completionVisible: true)),
        (
            "similar row",
            CaptureKeyRoutingContext(similarRowsVisible: true, similarRowFocused: true)
        ),
    ]

    private static let cardContexts: [(name: String, context: CaptureKeyRoutingContext)] = [
        (
            "tasks card",
            CaptureKeyRoutingContext(pickerVisible: true, pickerSourceIsTaskGoto: true)
        ),
        (
            "notes card",
            CaptureKeyRoutingContext(pickerVisible: true, pickerSourceIsNoteGoto: true)
        ),
    ]

    private func route(
        _ modifiers: NSEvent.ModifierFlags,
        isRepeat: Bool = false,
        in context: CaptureKeyRoutingContext
    ) -> CaptureKeyCommand? {
        CaptureKeyCommandRouter().command(
            for: gotoKeyEvent(
                3, modifiers: modifiers, characters: Self.controlFCharacters, isRepeat: isRepeat),
            context: context
        )
    }

    func testRouterLeavesControlFToTheCaretOverADraft() {
        for (name, context) in Self.draftContexts {
            for modifiers: NSEvent.ModifierFlags in [.control, [.control, .capsLock]] {
                XCTAssertNil(route(modifiers, in: context), name)
                XCTAssertNil(route(modifiers, isRepeat: true, in: context), name)
            }
        }
    }

    func testRouterOpensAndSwitchesGotoWithEitherChord() {
        let controlF = [("empty editor", Self.emptyEditor)] + Self.cardContexts
        for (name, context) in controlF {
            XCTAssertEqual(route(.control, in: context), .openOrSwitchGoto, name)
        }
        for (name, context) in controlF + Self.draftContexts {
            XCTAssertEqual(route([.control, .shift], in: context), .openOrSwitchGoto, name)
        }
    }

    func testRouterConsumesAGotoRepeatIgnoresCapsLockAndYieldsToComposition() {
        for (chord, modifiers) in Self.gotoChords {
            var contexts = [("empty editor", Self.emptyEditor)] + Self.cardContexts
            if modifiers.contains(.shift) {
                contexts += Self.draftContexts
            }
            for (name, context) in contexts {
                let label = "\(chord), \(name)"
                XCTAssertEqual(
                    route(modifiers, isRepeat: true, in: context), .consumeKey, label)
                XCTAssertEqual(
                    route(modifiers.union(.capsLock), in: context), .openOrSwitchGoto, label)
                var composing = context
                composing.editorHasMarkedText = true
                XCTAssertNil(route(modifiers, in: composing), label)
            }
        }
    }

    func testRouterMatchesNoOtherModifierOnF() {
        let contexts =
            [("empty editor", Self.emptyEditor)] + Self.draftContexts + Self.cardContexts
        for (name, context) in contexts {
            for modifiers: NSEvent.ModifierFlags in [
                [], .shift, .command, .option,
                [.control, .option], [.control, .command],
                [.control, .shift, .option], [.control, .shift, .command],
            ] {
                XCTAssertNotEqual(
                    route(modifiers, in: context), .openOrSwitchGoto,
                    "\(name), modifiers \(modifiers.rawValue)")
            }
        }
    }

    func testRouterKeepsBothGotoChordsOutOfOtherPickersCardsAndPrompts() {
        let contexts: [(String, CaptureKeyRoutingContext)] = [
            ("capture picker", CaptureKeyRoutingContext(pickerVisible: true)),
            ("stash picker", CaptureKeyRoutingContext(stashPickerVisible: true)),
            ("template shelf", CaptureKeyRoutingContext(templateShelfVisible: true)),
            ("snippet picker", CaptureKeyRoutingContext(snippetPickerVisible: true)),
            ("snippet card", CaptureKeyRoutingContext(snippetCardVisible: true)),
            ("block ID prompt", CaptureKeyRoutingContext(taskIDPromptVisible: true)),
            ("name prompt", CaptureKeyRoutingContext(pomodoroNamePromptVisible: true)),
            ("relation prompt", CaptureKeyRoutingContext(relationLabelPromptVisible: true)),
            ("move card", CaptureKeyRoutingContext(moveChoiceVisible: true)),
            ("took card", CaptureKeyRoutingContext(tookCardVisible: true)),
            ("email close card", CaptureKeyRoutingContext(mailCloseVisible: true)),
            ("agent TODO card", CaptureKeyRoutingContext(agentTodoVisible: true)),
            ("pull-in card", CaptureKeyRoutingContext(pullInChoiceVisible: true)),
            ("inbox route card", CaptureKeyRoutingContext(inboxRouteChoiceVisible: true)),
            ("parent picker", CaptureKeyRoutingContext(refParentPickerVisible: true)),
            ("event notes", CaptureKeyRoutingContext(gcalNoteModeVisible: true)),
            ("meeting notes", CaptureKeyRoutingContext(meetingNotesModeVisible: true)),
        ]
        for (name, context) in contexts {
            // Even with nothing typed behind it, the open surface wins.
            var overEmptyDraft = context
            overEmptyDraft.draftIsEmpty = true
            for (chord, modifiers) in Self.gotoChords {
                for candidate in [context, overEmptyDraft] {
                    XCTAssertNotEqual(
                        route(modifiers, in: candidate), .openOrSwitchGoto, "\(chord), \(name)")
                }
            }
        }
        // A capture picker's filter field keeps both as native text keys.
        for (chord, modifiers) in Self.gotoChords {
            XCTAssertNil(
                route(modifiers, in: CaptureKeyRoutingContext(pickerVisible: true)), chord)
        }
    }
}
