import AppKit
import CaptureCore
import XCTest

@testable import BobMacCapture

/// Command-D through the real panel, controller, and text view: one copy lands
/// as one undoable edit, and no key held or pressed on the card captures.
@MainActor
final class CaptureTaskDuplicateHostedTests: XCTestCase {
    private static let copy = "Water the plants"

    @MainActor
    private struct Hosted {
        let fixture: GotoPanelFixture
        let controller: CapturePanelController
        let panel: NSPanel

        var model: CapturePanelModel { fixture.model }

        /// The draft editor, never the filter field's shared field editor.
        var editor: NSTextView? { Self.draftEditor(in: panel.contentView) }

        /// True when the panel handled the key, false when AppKit would get it.
        @discardableResult
        func press(
            _ keyCode: UInt16, _ modifiers: NSEvent.ModifierFlags = [],
            characters: String = "", isRepeat: Bool = false
        ) -> Bool {
            controller.routeKeyDown(
                gotoKeyEvent(
                    keyCode, modifiers: modifiers, characters: characters, isRepeat: isRepeat)
            ) == nil
        }

        @discardableResult
        func pressCommandD(isRepeat: Bool = false) -> Bool {
            press(2, .command, characters: "d", isRepeat: isRepeat)
        }

        @discardableResult
        func pressReturn(isRepeat: Bool = false) -> Bool {
            press(36, characters: "\r", isRepeat: isRepeat)
        }

        private static func draftEditor(in view: NSView?) -> NSTextView? {
            guard let view else { return nil }
            if let textView = view as? NSTextView, !textView.isFieldEditor { return textView }
            for subview in view.subviews {
                if let found = draftEditor(in: subview) { return found }
            }
            return nil
        }
    }

    // MARK: The edit

    func testReturnAddsOneCopyThatOneUndoTakesBackOut() async throws {
        let list = "Buy milk\n- Two liters\n\nCall Ana 🧭"
        let table: [(draft: String, selection: NSRange, result: String)] = [
            ("", NSRange(location: 0, length: 0), Self.copy),
            (
                "Buy milk", NSRange(location: 4, length: 4), "Buy milk\n\n" + Self.copy
            ),
            // The filter field holds the same text as the draft.
            ("water", NSRange(location: 2, length: 0), "water\n\n" + Self.copy),
            (
                list, NSRange(location: 4, length: 12),
                "Buy milk\n- Two liters\n\n\(Self.copy)\n\nCall Ana 🧭"
            ),
        ]
        for (draft, selection, result) in table {
            try await withPanel(draft, selection: selection) { hosted in
                let model = hosted.model
                try await openCard(hosted)
                if draft == "water" { await hosted.fixture.filter("water") }
                model.selectPickerRow(id: DuplicateRow.plants)
                XCTAssertTrue(hosted.pressReturn())
                XCTAssertTrue(hosted.pressReturn(isRepeat: true))
                await waitForGoto { !model.gotoCardIsOpen }
                for _ in 0..<5 {
                    XCTAssertTrue(hosted.pressReturn(isRepeat: true), "a held Return only copies")
                }

                let editor = try XCTUnwrap(hosted.editor)
                let caret = (result as NSString).range(of: Self.copy)
                let after = NSRange(location: NSMaxRange(caret), length: 0)
                XCTAssertEqual(editor.string, result)
                XCTAssertEqual(model.plainDraft, result)
                XCTAssertEqual(editor.selectedRange(), after)
                XCTAssertTrue(hosted.panel.firstResponder === editor)
                await waitForGoto { model.latestParse?.input == result }
                XCTAssertTrue(editor.isEditable)
                XCTAssertEqual(editor.selectedRange(), after)
                XCTAssertFalse(model.completionVisible)
                XCTAssertFalse(model.pickerVisible)
                XCTAssertTrue(hosted.controller.isVisible)
                XCTAssertFalse(model.isSubmitting)
                XCTAssertEqual(hosted.fixture.copies.count, 1)
                XCTAssertEqual(hosted.fixture.writes, [])

                let undo = try XCTUnwrap(editor.undoManager)
                undo.undo()
                XCTAssertEqual(editor.string, draft)
                XCTAssertEqual(editor.selectedRange(), selection)
                await waitForGoto { model.plainDraft == draft }
                undo.redo()
                XCTAssertEqual(editor.string, result)
                await waitForGoto { model.plainDraft == result }
            }
        }
    }

    func testAnEditorThatNoLongerHoldsTheDraftIsLeftAlone() async throws {
        try await withPanel("Buy milk", selection: NSRange(location: 8, length: 0)) { hosted in
            try await openCard(hosted)
            let editor = try XCTUnwrap(hosted.editor)
            let apply = try XCTUnwrap(hosted.model.applyDraftEditorEdit)
            let edit = CaptureNativeRewriteEdit(
                replacementRange: NSRange(location: 8, length: 0),
                replacementText: "\n\n" + Self.copy,
                resultingSelection: NSRange(location: 26, length: 0),
                expectedDraft: "Buy milk",
                resultingDraft: "Buy milk\n\n" + Self.copy)
            // The panel tests cover what a refused edit says. This asks at once,
            // because the card closes as soon as SwiftUI reports the new text.
            editor.textStorage?.replaceCharacters(
                in: NSRange(location: 0, length: 0), with: "2x ")
            XCTAssertFalse(apply(edit))
            XCTAssertEqual(editor.string, "2x Buy milk")
            XCTAssertEqual(hosted.fixture.writes, [])
        }
    }

    // MARK: Keys

    func testCommandDOpensFromEveryPlaceAndDoesNothingOnItsOwnCard() async throws {
        try await withPanel("") { hosted in
            let model = hosted.model
            XCTAssertTrue(hosted.pressCommandD(isRepeat: true))
            XCTAssertFalse(model.gotoCardIsOpen)
            try await openCard(hosted)
            XCTAssertTrue(hosted.pressCommandD())
            XCTAssertTrue(model.pickerSourceIsTaskDuplicate)
            XCTAssertTrue(hosted.press(3, .control, characters: "\u{6}"))
            await hosted.fixture.waitForRows(.tasks)
            XCTAssertTrue(hosted.pressCommandD())
            await hosted.fixture.waitForDuplicateRows()
            XCTAssertTrue(hosted.press(53))
            XCTAssertFalse(model.gotoCardIsOpen)
        }
        try await withPanel("Buy milk @", selection: NSRange(location: 10, length: 0)) { hosted in
            await waitForGoto { hosted.model.completionVisible }
            try await openCard(hosted)
            XCTAssertFalse(hosted.model.completionVisible)
        }
        try await withPanel(
            "Install new UPS battery",
            environment: ["FAKE_BOB_RELATED_FIXTURE": "capture-related/recapture.json"]
        ) { hosted in
            await waitForGoto { hosted.model.similarRowsVisibleForKeys }
            XCTAssertTrue(hosted.press(18, .command, characters: "1"))
            XCTAssertTrue(hosted.model.isSimilarRowFocused)
            try await openCard(hosted)
        }
    }

    func testCommandDStaysWithTheInputMethodAndOutOfOtherCards() async throws {
        try await withPanel("") { hosted in
            let model = hosted.model
            let editor = try XCTUnwrap(hosted.editor)
            XCTAssertTrue(hosted.panel.makeFirstResponder(editor))
            editor.setMarkedText(
                "に", selectedRange: NSRange(location: 1, length: 0),
                replacementRange: NSRange(location: NSNotFound, length: 0))
            XCTAssertFalse(hosted.pressCommandD())
            XCTAssertFalse(model.pickerVisible)
            XCTAssertFalse(hosted.controller.takesDuplicateFromMenu)
            editor.unmarkText()
        }
        try await withPanel("", stash: stashOfOne()) { hosted in
            let model = hosted.model
            model.presentStashPicker()
            XCTAssertTrue(model.isStashPickerPresented)
            XCTAssertTrue(hosted.pressCommandD())
            XCTAssertTrue(model.isStashPickerPresented)
            XCTAssertFalse(model.pickerVisible)
            model.dismissStashPicker()

            model.openSnippetPicker()
            XCTAssertTrue(model.isSnippetPickerPresented)
            XCTAssertTrue(hosted.pressCommandD())
            XCTAssertTrue(model.isSnippetPickerPresented)
            XCTAssertFalse(model.pickerVisible)
        }
    }

    func testNoReturnChordCapturesFromTheCard() async throws {
        try await withPanel("Buy milk") { hosted in
            let model = hosted.model
            try await openCard(hosted)
            let chords: [NSEvent.ModifierFlags] = [
                .command, .control, .shift, .option, [.control, .shift], [.command, .shift],
                [.command, .control],
            ]
            for filter in ["", "zzzz"] {
                await hosted.fixture.filter(filter)
                for keyCode: UInt16 in [36, 76] {
                    for modifiers in chords {
                        XCTAssertTrue(hosted.press(keyCode, modifiers, characters: "\r"))
                    }
                }
            }
            // Nothing is selected, so even a plain Return is a dead key.
            XCTAssertNil(model.picker?.selectedRowID)
            XCTAssertTrue(hosted.pressReturn())
            XCTAssertTrue(hosted.press(48, characters: "\t"))
            await waitForLateGotoReply()
            XCTAssertTrue(model.pickerSourceIsTaskDuplicate)
            XCTAssertEqual(hosted.fixture.copies, [])
            XCTAssertEqual(hosted.fixture.writes, [])
            XCTAssertEqual(hosted.editor?.string, "Buy milk")
        }
    }

    func testEscapeWhileBobCopiesKeepsTheCardAndHeldEscapeDoesNotCloseIt() async throws {
        let selection = NSRange(location: 4, length: 4)
        try await withPanel("Buy milk", selection: selection) { hosted in
            let model = hosted.model
            try await openCard(hosted)
            hosted.fixture.holdCopies()
            model.selectPickerRow(id: DuplicateRow.plants)
            hosted.pressReturn()
            XCTAssertTrue(model.taskDuplicateInFlight)
            XCTAssertTrue(hosted.press(36, .command, characters: "\r"))
            XCTAssertTrue(hosted.press(0, characters: "a"))
            XCTAssertTrue(model.taskDuplicateInFlight)

            XCTAssertTrue(hosted.press(53))
            XCTAssertFalse(model.taskDuplicateInFlight)
            XCTAssertTrue(hosted.press(53, isRepeat: true))
            XCTAssertTrue(model.pickerSourceIsTaskDuplicate)
            hosted.fixture.releaseCopies()
            await waitForLateGotoReply()
            XCTAssertEqual(hosted.editor?.string, "Buy milk")
            XCTAssertTrue(model.pickerSourceIsTaskDuplicate)

            XCTAssertTrue(hosted.press(53))
            XCTAssertFalse(model.gotoCardIsOpen)
            await waitForGoto { hosted.editor?.selectedRange() == selection }
            XCTAssertEqual(hosted.fixture.writes, [])
        }
    }

    // MARK: Similar tasks

    func testTheOriginalsStayOutOfSimilarTasksWhileTheirCopiesAreInTheDraft() async throws {
        let stash = CanceledDraftStash(capacity: 10)
        try await withPanel("", stash: stash) { hosted in
            let fixture = hosted.fixture
            let plants = "work.md:12:75631799"
            let parser = "work.md:7:a407d9dd"
            @MainActor func copy(_ row: String) async throws {
                try await openCard(hosted)
                hosted.model.selectPickerRow(id: row)
                hosted.pressReturn()
                await waitForGoto { !hosted.model.gotoCardIsOpen }
            }
            @MainActor func expect(_ originals: [String], after edits: Int) async {
                await waitForGoto { fixture.relatedExclusions.count == edits }
                XCTAssertEqual(fixture.relatedExclusions.last, originals)
            }
            try await copy(DuplicateRow.plants)
            await expect([plants], after: 1)
            try await copy(DuplicateRow.parser)
            await expect([plants, parser], after: 2)

            let editor = try XCTUnwrap(hosted.editor)
            let undo = try XCTUnwrap(editor.undoManager)
            undo.undo()
            await expect([plants], after: 3)
            undo.undo()
            XCTAssertEqual(editor.string, "")
            await waitForGoto { hosted.model.plainDraft.isEmpty }
            undo.redo()
            await expect([plants], after: 4)
            undo.redo()
            await expect([plants, parser], after: 5)

            hosted.press(8, .control, characters: "\u{3}")
            XCTAssertEqual(stash.entries.count, 1)
            hosted.controller.show()
            await waitForGoto { hosted.editor != nil }
            try await type(Self.copy, in: hosted)
            await expect([], after: 6)
            await waitForLateGotoReply()
            XCTAssertEqual(fixture.relatedExclusions.count, 6, "one read per edit, as before")
        }
    }

    func testSendingAnotherItemKeepsTheOriginalOutWhileItsCopyStays() async throws {
        let environment = ["FAKE_BOB_ONE_ITEM": "1"]
        try await withPanel("Buy milk", environment: environment) { hosted in
            let model = hosted.model
            model.noteOpener = { _, completion in completion(nil) }
            model.captureSuccessNotifier = { _, _, _ in }
            try await openCard(hosted)
            model.selectPickerRow(id: DuplicateRow.plants)
            hosted.pressReturn()
            let whole = "Buy milk\n\n\(Self.copy)"
            await waitForGoto {
                !model.gotoCardIsOpen && model.latestParse?.input == whole
                    && hosted.editor?.isEditable == true
            }

            let editor = try XCTUnwrap(hosted.editor)
            hosted.panel.makeFirstResponder(editor)
            editor.setSelectedRange(NSRange(location: 3, length: 0))
            XCTAssertTrue(hosted.press(5, .control, characters: "\u{7}"))
            XCTAssertTrue(hosted.pressReturn())
            await waitForGoto { !model.oneItemIsBusy && model.plainDraft == Self.copy }

            await waitForGoto { hosted.fixture.relatedExclusions(for: Self.copy) != nil }
            XCTAssertEqual(
                hosted.fixture.relatedExclusions(for: Self.copy), ["work.md:12:75631799"])
        }
    }

    // MARK: Helpers

    private func stashOfOne() -> CanceledDraftStash {
        let stash = CanceledDraftStash(capacity: 5)
        _ = stash.push("old draft")
        return stash
    }

    private func openCard(_ hosted: Hosted) async throws {
        XCTAssertTrue(hosted.pressCommandD())
        XCTAssertTrue(hosted.model.pickerSourceIsTaskDuplicate)
        await hosted.fixture.waitForDuplicateRows()
    }

    private func type(_ text: String, in hosted: Hosted) async throws {
        let editor = try XCTUnwrap(hosted.editor)
        editor.insertText(
            text, replacementRange: NSRange(location: 0, length: editor.string.utf16.count))
        await waitForGoto {
            hosted.model.plainDraft == text && hosted.model.latestParse?.input == text
        }
    }

    private func withPanel(
        _ draft: String, selection: NSRange? = nil, stash: CanceledDraftStash? = nil,
        environment: [String: String] = [:], _ body: (Hosted) async throws -> Void
    ) async throws {
        let fixture = try GotoPanelFixture.duplicate(stash: stash, environment: environment)
        let controller = CapturePanelController(model: fixture.model)
        let panel = controller.makePanelIfNeeded()
        let hosted = Hosted(fixture: fixture, controller: controller, panel: panel)
        controller.show()
        defer {
            fixture.releaseCopies()
            fixture.model.prepareForDismissal()
            panel.orderOut(nil)
            try? FileManager.default.removeItem(at: fixture.recordURL)
        }
        await waitForGoto {
            panel.contentView?.layoutSubtreeIfNeeded()
            return hosted.editor != nil
        }
        if !draft.isEmpty { try await type(draft, in: hosted) }
        if let selection {
            hosted.editor?.setSelectedRange(selection)
            await waitForGoto { hosted.editor?.selectedRange() == selection }
        }
        try await body(hosted)
    }
}
