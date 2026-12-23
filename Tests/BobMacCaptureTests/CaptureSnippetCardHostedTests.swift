import AppKit
import CaptureCore
import XCTest

@testable import BobMacCapture

/// The New snippet card in the real capture panel: keys, focus, saving, and closing.
@MainActor
final class CaptureSnippetCardHostedTests: XCTestCase {
    private let draft = "Ship the capture panel today"
    /// "the capture panel" in `draft`.
    private let selection = NSRange(location: 5, length: 17)

    private func makeHarness(
        _ draft: String? = nil, selection: NSRange? = nil
    ) async throws -> SnippetCardHarness {
        try await SnippetCardHarness(
            draft: draft ?? self.draft, selection: selection ?? self.selection)
    }

    private func assertDraftIsRestored(_ harness: SnippetCardHarness, line: UInt = #line) {
        XCTAssertNil(harness.card, line: line)
        XCTAssertFalse(harness.model.snippetCardShellVisible, line: line)
        XCTAssertTrue(harness.panel.firstResponder === harness.editor, line: line)
        XCTAssertEqual(harness.editor.string, draft, line: line)
        XCTAssertEqual(harness.model.plainDraft, draft, line: line)
        XCTAssertEqual(harness.editor.selectedRange(), selection, line: line)
    }

    // MARK: - Opening

    func testKeysTypedRightAfterTReachTriggerAndNeverTheDraft() async throws {
        let harness = try await makeHarness()
        defer { harness.close() }
        try harness.pressOpen()
        // No wait: the field is not on screen yet.
        XCTAssertNil(harness.focus)
        try harness.type("cxp")
        try harness.press(51, "\u{7f}")
        XCTAssertEqual(harness.card?.trigger, "cx")
        XCTAssertEqual(harness.card?.text, "the capture panel")
        try await harness.wait("Trigger has the keyboard") { harness.focus == .trigger }
        XCTAssertEqual(harness.triggerField?.stringValue, "cx")
        try harness.type("q")
        XCTAssertEqual(harness.card?.trigger, "cxq", "The next key adds to what was typed")
        XCTAssertEqual(harness.editor.string, draft)
        XCTAssertEqual(harness.model.plainDraft, draft)
    }

    func testTheHeldTThatOpensTheCardTypesNothing() async throws {
        let harness = try await makeHarness()
        defer { harness.close() }
        try harness.pressOpen()
        for _ in 0..<3 {
            XCTAssertFalse(try harness.press(17, "t", isRepeat: true))
        }
        try await harness.wait("Trigger has the keyboard") { harness.focus == .trigger }
        XCTAssertFalse(try harness.press(17, "t", isRepeat: true))
        XCTAssertEqual(harness.card?.trigger, "")
        try harness.press(17, "t")
        XCTAssertEqual(harness.card?.trigger, "t")
    }

    func testControlCanStayHeldAndOpeningAgainOnlyRefocuses() async throws {
        let harness = try await makeHarness()
        defer { harness.close() }
        try harness.press(5, "\u{7}", .control)
        try harness.press(17, "\u{14}", .control)
        try await harness.wait("Trigger has the keyboard") { harness.focus == .trigger }
        try harness.type("cp")
        harness.controller.openSnippetCard()
        XCTAssertEqual(harness.card?.trigger, "cp")
        XCTAssertFalse(harness.model.canOpenSnippetPicker)
        harness.controller.openSnippetPicker()
        XCTAssertFalse(harness.model.isSnippetPickerPresented)
    }

    func testTheEditMenuOpensTheCard() async throws {
        let harness = try await makeHarness()
        defer { harness.close() }
        let delegate = AppDelegate()
        delegate.panelModel = harness.model
        let menu = try XCTUnwrap(AppDelegate.makeMainMenu().items[1].submenu)
        let item = try XCTUnwrap(menu.items.last)
        XCTAssertEqual(item.title, "New Snippet…")
        XCTAssertEqual(item.action, #selector(AppDelegate.newSnippet(_:)))
        XCTAssertTrue(delegate.validateMenuItem(item))
        delegate.newSnippet(nil)
        XCTAssertEqual(harness.card?.title, "New snippet")
        XCTAssertFalse(delegate.validateMenuItem(item), "The card is open already")
    }

    func testTheCardDoesNotOpenDuringACapture() async throws {
        let harness = try await makeHarness()
        defer { harness.close() }
        harness.model.isSubmitting = true
        harness.controller.openSnippetCard()
        XCTAssertNil(harness.card)
        XCTAssertEqual(harness.model.statusText, "Wait for the capture to finish")
        harness.model.isSubmitting = false
        harness.controller.openSnippetCard()
        XCTAssertNotNil(harness.card)
    }

    func testARecipeStartsInSaseScope() throws {
        let draft = "@demo Draft %sase: "
        let model = CapturePanelModel(snipstopCatalogStore: try RecordedSnipstop.store())
        let snipstop = FakeSnipstop()
        model.snippetCard.makeClient = { snipstop }
        let start = draft.utf8.count
        let payload = CaptureSpan(
            start: start, end: start, kind: "sase_block_payload",
            sasePayloadSource: SasePayloadSource(
                lineStart: 0, structuralPrefix: "", lineEnding: ""))
        model.adoptEditorPlainTextIfChanged(draft)
        model.applyParseForTests(
            CaptureParseResponse(
                ok: true, schemaVersion: 1, grammar: 52, input: draft, body: "Draft",
                mode: "task", route: "demo", spans: [payload]),
            draft: draft, cursorUTF8: start)

        model.openSnippetCard(anchorSelection: NSRange(location: start, length: 0))
        XCTAssertEqual(model.snippetCard.card?.scope, .sase)
        model.snippetCard.pressEscape()
        XCTAssertNil(model.snippetCard.card)
        model.openSnippetCard(anchorSelection: NSRange(location: 0, length: 0))
        XCTAssertEqual(model.snippetCard.card?.scope, .global)
    }

    // MARK: - Keys

    func testTabReturnAndShiftReturnMoveBetweenAndInsideTheFields() async throws {
        let harness = try await makeHarness(selection: NSRange(location: 4, length: 0))
        defer { harness.close() }
        try await harness.open()
        try harness.pressReturn(.shift)
        XCTAssertEqual(harness.focus, .trigger, "Shift-Return does nothing in Trigger")
        try harness.type("cpan")
        try harness.pressReturn()
        try await harness.wait("Return goes to an empty Text") { harness.focus == .text }
        try harness.type("one")
        try harness.pressReturn(.shift)
        try harness.type("two")
        XCTAssertEqual(harness.card?.text, "one\ntwo")
        XCTAssertEqual(harness.textField?.string, "one\ntwo")
        try harness.pressTab()
        try await harness.wait("Tab goes to Trigger") { harness.focus == .trigger }
        try harness.type("s")
        XCTAssertEqual(harness.card?.trigger, "cpans", "Tab keeps the text and the caret's end")
        try harness.pressTab(.shift)
        try await harness.wait("Shift-Tab goes back") { harness.focus == .text }
        XCTAssertEqual(harness.snipstop.saves, [])
    }

    func testEscapeAndControlBracketRestoreTheExactSelection() async throws {
        let harness = try await makeHarness()
        defer { harness.close() }
        for code: UInt16 in [53, 33] {
            try await harness.open()
            try harness.type("cp")
            try harness.press(code, "\u{1b}", code == 33 ? .control : [])
            assertDraftIsRestored(harness)
            // Held down, the key does not go on to close the panel.
            for _ in 0..<3 {
                XCTAssertFalse(
                    try harness.press(
                        code, "\u{1b}", code == 33 ? .control : [], isRepeat: true))
            }
            XCTAssertTrue(harness.controller.isVisible)
            try await harness.settle()
            assertDraftIsRestored(harness)
        }
    }

    func testQTypesInAFieldAndClosesTheCardOutsideOne() async throws {
        let harness = try await makeHarness()
        defer { harness.close() }
        try await harness.open()
        try harness.type("q")
        XCTAssertEqual(harness.card?.trigger, "q")
        try harness.pressTab()
        try await harness.wait("Text has the keyboard") { harness.focus == .text }
        try harness.type("q")
        XCTAssertEqual(harness.card?.text, "the capture panelq")
        _ = harness.panel.makeFirstResponder(nil)
        try harness.type("q")
        assertDraftIsRestored(harness)
    }

    func testCaptureShortcutsDoNothingBehindTheCard() async throws {
        let harness = try await makeHarness()
        defer { harness.close() }
        try await harness.open()
        let shortcuts: [(UInt16, String, NSEvent.ModifierFlags)] = [
            (36, "\r", .command), (36, "\r", .control), (46, "m", .command),
            (14, "E", [.command, .shift]), (14, "e", .command), (42, "\\", .command),
            (8, "\u{3}", .control), (17, "\u{14}", .control), (18, "1", .command),
            (23, "5", .command), (3, "\u{6}", [.control, .shift]), (5, "\u{7}", .control),
        ]
        for (code, characters, modifiers) in shortcuts {
            XCTAssertFalse(try harness.press(code, characters, modifiers), "\(characters)")
        }
        XCTAssertNotNil(harness.card)
        XCTAssertTrue(harness.controller.isVisible)
        XCTAssertFalse(harness.controller.eventNotes.isPresented)
        XCTAssertFalse(harness.controller.meetingNotes.isPresented)
        XCTAssertFalse(harness.model.isTemplateShelfPresented)
        XCTAssertFalse(harness.model.editorLeaderPending)
        XCTAssertFalse(harness.model.isSubmitting)
        XCTAssertFalse(harness.model.primaryActionEnabled)
        XCTAssertEqual(harness.editor.string, draft)
    }

    func testControlSChangesTheScope() async throws {
        let harness = try await makeHarness()
        defer { harness.close() }
        try await harness.open()
        XCTAssertEqual(harness.card?.scope, .global)
        try harness.press(1, "\u{13}", .control)
        XCTAssertEqual(harness.card?.scope, .sase)
        XCTAssertFalse(harness.model.isStashPickerPresented)
    }

    func testUndoWorksInEachFieldAndNeverReachesTheDraft() async throws {
        let harness = try await makeHarness()
        defer { harness.close() }
        func perform(_ action: String) async throws {
            _ = harness.panel.firstResponder?.tryToPerform(Selector((action)), with: nil)
            XCTAssertEqual(harness.editor.string, draft)
            try await harness.settle()
        }
        try await harness.open()
        try harness.type("ab")
        try await perform("undo:")
        XCTAssertEqual(harness.card?.trigger, "")
        XCTAssertEqual(harness.triggerField?.stringValue, "")
        try await perform("redo:")
        XCTAssertEqual(harness.card?.trigger, "ab")
        XCTAssertEqual(harness.triggerField?.stringValue, "ab")

        try harness.pressTab()
        try await harness.wait("Text has the keyboard") { harness.focus == .text }
        try harness.type("!!")
        for _ in 0..<3 {
            try await perform("undo:")
        }
        XCTAssertEqual(harness.card?.text, "the capture panel")
        XCTAssertEqual(harness.textField?.string, "the capture panel")
        XCTAssertEqual(harness.card?.trigger, "ab")
        XCTAssertEqual(harness.editor.string, draft)
        XCTAssertEqual(harness.model.plainDraft, draft)
    }

    func testACompositionInAFieldGetsReturnAndEscape() async throws {
        let harness = try await makeHarness()
        defer { harness.close() }
        try await harness.open()
        let fieldEditor = try XCTUnwrap(harness.triggerField?.currentEditor() as? NSTextView)
        let textView: () throws -> NSTextView = { try XCTUnwrap(harness.textField) }
        for editor in [{ fieldEditor }, textView] {
            let view = try editor()
            _ = harness.panel.makeFirstResponder(
                view === fieldEditor ? harness.triggerField : view)
            view.setMarkedText(
                "に", selectedRange: NSRange(location: 1, length: 0),
                replacementRange: view.selectedRange())
            XCTAssertTrue(view.hasMarkedText())
            for (code, characters) in [(36, "\r"), (53, "\u{1b}"), (48, "\t")] {
                let event = try XCTUnwrap(
                    NSEvent.keyEvent(
                        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                        windowNumber: harness.panel.windowNumber, context: nil,
                        characters: characters, charactersIgnoringModifiers: characters,
                        isARepeat: false, keyCode: UInt16(code)))
                XCTAssertTrue(harness.controller.handleMonitoredEvent(event) === event)
            }
            XCTAssertNotNil(harness.card)
            view.unmarkText()
        }
        XCTAssertEqual(harness.snipstop.saves, [])
    }

    func testSmartSubstitutionsNeverChangeWhatWasTyped() async throws {
        let harness = try await makeHarness()
        defer { harness.close() }
        try await harness.open()
        try harness.type("a")
        let text = try XCTUnwrap(harness.textField)
        XCTAssertFalse(text.isRichText)
        for view in [try XCTUnwrap(harness.triggerField?.currentEditor() as? NSTextView), text] {
            XCTAssertFalse(view.isAutomaticDashSubstitutionEnabled)
            XCTAssertFalse(view.isAutomaticQuoteSubstitutionEnabled)
            XCTAssertFalse(view.isAutomaticTextReplacementEnabled)
            XCTAssertFalse(view.isAutomaticSpellingCorrectionEnabled)
        }
    }

    // MARK: - Saving

    func testReturnSavesWaitsUntilLiveRestoresTheEditorAndPublishes() async throws {
        let harness = try await makeHarness()
        defer { harness.close() }
        harness.holdsLive = true
        harness.snipstop.held = [.save, .publish]
        try await harness.open()
        try harness.type("cpan")
        try await harness.waitForCheck()
        try harness.pressReturn()
        XCTAssertEqual(harness.card?.isLocked, true)
        XCTAssertEqual(
            harness.snipstop.checks.last,
            SnipstopSaveRequest(
                verb: .add, trigger: "cpan", scope: .global, text: "the capture panel"))
        // Locked: neither typing nor Escape changes anything.
        try harness.type("x")
        try harness.pressEscape()
        XCTAssertEqual(harness.card?.trigger, "cpan")
        try await harness.wait("the save starts") { !harness.snipstop.saves.isEmpty }
        harness.snipstop.held.remove(.save)
        try await harness.settle()
        XCTAssertNotNil(harness.card, "The card waits until the snippet is live")
        XCTAssertEqual(harness.snipstop.publishes, [])

        harness.holdsLive = false
        try await harness.wait("the card closes") { harness.card == nil }
        assertDraftIsRestored(harness)
        try await harness.wait("the publish starts") { !harness.snipstop.publishes.isEmpty }
        XCTAssertEqual(harness.receipt, "cpan saved and ready to use")
        XCTAssertEqual(
            harness.snipstop.publishes, [SnipstopPublishRequest(expectedTriggers: ["cpan"])])
        harness.snipstop.held.remove(.publish)
        try await harness.wait("the publish ends") {
            harness.receipt == "cpan saved, committed, and pushed"
        }
        XCTAssertEqual(
            harness.announcements,
            ["cpan saved and ready to use", "cpan saved, committed, and pushed"])
        XCTAssertEqual(harness.snipstop.saves.count, 1)
        XCTAssertFalse(harness.model.isSubmitting)
        try await harness.settle()
        assertDraftIsRestored(harness)
    }

    func testAHeldReturnSavesNothingAndNeverSubmitsTheDraft() async throws {
        let harness = try await makeHarness(selection: NSRange(location: 4, length: 0))
        defer { harness.close() }
        try await harness.open()
        try harness.type("cpan")
        try harness.pressReturn()
        for _ in 0..<5 {
            XCTAssertFalse(try harness.pressReturn(isRepeat: true))
        }
        try await harness.wait("Return goes to Text") { harness.focus == .text }
        try harness.type("hi")
        XCTAssertFalse(try harness.pressReturn(isRepeat: true))
        XCTAssertEqual(harness.snipstop.saves, [])

        try harness.pressReturn()
        try await harness.wait("the card closes") {
            XCTAssertFalse((try? harness.pressReturn(isRepeat: true)) ?? true)
            return harness.card == nil
        }
        for _ in 0..<5 {
            XCTAssertFalse(try harness.pressReturn(isRepeat: true))
        }
        XCTAssertEqual(harness.snipstop.saves.count, 1)
        XCTAssertEqual(harness.editor.string, draft)
        XCTAssertFalse(harness.model.isSubmitting)
    }

    func testAFailedSaveKeepsEveryCharacterAndReturnTriesAgain() async throws {
        let harness = try await makeHarness()
        defer { harness.close() }
        harness.snipstop.onSave = { _ in
            throw SnipstopProcessError.timedOut(command: [], seconds: 90)
        }
        try await harness.open("cp", "!")
        let typed = harness.card?.text
        try harness.pressReturn()
        try await harness.wait("the save fails") {
            harness.card?.status.sentence == "snipstop took too long to answer"
        }
        XCTAssertEqual(harness.card?.trigger, "cp")
        XCTAssertEqual(harness.card?.text, typed)
        XCTAssertEqual(harness.focus, .text)
        XCTAssertEqual(harness.snipstop.publishes, [])
        try harness.type("!")
        XCTAssertEqual(harness.card?.text, "the capture panel!!")

        harness.snipstop.onSave = { _ in try RecordedSnipstop.reply("save-add") }
        try harness.pressReturn()
        try await harness.wait("the card closes") { harness.card == nil }
        assertDraftIsRestored(harness)
    }

    /// The trigger was free when it was checked, and taken when it was saved.
    func testATriggerTakenMeanwhileKeepsTheCardOpen() async throws {
        let harness = try await makeHarness()
        defer { harness.close() }
        harness.snipstop.onSave = { _ in try RecordedSnipstop.reply("save-raced") }
        try await harness.open()
        try harness.type("late")
        try harness.pressReturn()
        try await harness.wait("the collision shows") { harness.card?.collision != nil }
        XCTAssertEqual(harness.card?.isLocked, false)
        XCTAssertEqual(harness.card?.trigger, "late")
        XCTAssertEqual(harness.card?.text, "the capture panel")
        try harness.pressReturn()
        try await harness.settle()
        XCTAssertEqual(harness.snipstop.saves.count, 1, "A collision blocks Return")
    }

    func testASaveThatTheListDoesNotShowSaysSo() async throws {
        let harness = try await makeHarness()
        defer { harness.close() }
        harness.isLive = false
        harness.snipstop.held = [.publish]
        try await harness.open()
        try harness.type("cpan")
        try harness.pressReturn()
        try await harness.wait("the card closes") { harness.card == nil }
        XCTAssertEqual(harness.receipt, "cpan saved, but this list has not refreshed")
    }

    // MARK: - Hiding and late replies

    func testHidingThePanelKeepsTheCardAndWhatWasTyped() async throws {
        let harness = try await makeHarness()
        defer { harness.close() }
        try await harness.open("cp", "!")
        harness.model.panelDismisser()
        XCTAssertFalse(harness.controller.isVisible)
        XCTAssertEqual(harness.card?.trigger, "cp")

        harness.controller.show()
        XCTAssertEqual(harness.model.focusRequest.target, .snippetCard)
        try await harness.wait("Text has the keyboard again") { harness.focus == .text }
        XCTAssertEqual(harness.card?.text, "the capture panel!")
        try harness.type("?")
        XCTAssertEqual(harness.card?.text, "the capture panel!?")
        try harness.pressEscape()
        assertDraftIsRestored(harness)
    }

    func testASaveFinishesWhileThePanelIsHidden() async throws {
        let harness = try await makeHarness()
        defer { harness.close() }
        harness.snipstop.held = [.save]
        try await harness.open()
        try harness.type("cpan")
        try harness.pressReturn()
        harness.model.panelDismisser()
        harness.snipstop.held = []
        try await harness.wait("the publish ends") {
            harness.receipt == "cpan saved, committed, and pushed"
        }
        XCTAssertNil(harness.card)
        XCTAssertFalse(harness.controller.isVisible)
        harness.controller.show()
        try await harness.wait("the editor has the keyboard") {
            harness.panel.firstResponder === harness.editor
        }
        XCTAssertEqual(harness.editor.string, draft)
    }

    func testLateRepliesAreDropped() async throws {
        let harness = try await makeHarness()
        defer { harness.close() }
        harness.snipstop.held = [.check, .escape, .dryRun]
        try await harness.open()
        try harness.type("cout")
        try await harness.wait("the check starts") { !harness.snipstop.checks.isEmpty }
        // One check at a time: the newest text is checked only after the first answers.
        try harness.type("s")
        try await harness.settle()
        XCTAssertEqual(harness.snipstop.checks.map(\.trigger), ["cout"])
        harness.snipstop.held.remove(.check)
        try await harness.wait("the newest trigger is checked") {
            harness.snipstop.checks.map(\.trigger) == ["cout", "couts"]
        }
        try await harness.waitForCheck()
        XCTAssertNil(harness.card?.collision, "The reply about cout came too late")

        // A reply for a card that was closed never reaches the next one.
        harness.snipstop.held.insert(.check)
        try harness.type("x")
        try await harness.wait("the third check starts") { harness.snipstop.checks.count == 3 }
        try harness.pressEscape()
        try await harness.open()
        harness.snipstop.held = []
        try await harness.settle()
        XCTAssertEqual(harness.card?.trigger, "")
        XCTAssertEqual(harness.card?.status.sentence, "Type a trigger")
    }

    func testClosingTheCardStartsTheAnalysisItSetAside() async throws {
        let harness = try await makeHarness()
        defer { harness.close() }
        try await harness.open()
        try harness.pressEscape()
        try harness.press(124, "\u{f703}")
        try harness.type("s")
        try await harness.wait("the draft takes keys again") {
            harness.model.plainDraft == "Ship the capture panels today"
        }
    }

    // MARK: - Size

    func testThePanelGrowsByExactlyTheCard() async throws {
        let harness = try await makeHarness()
        defer { harness.close() }
        try await harness.settle()
        let height = { harness.controller.latestContentMetricsForTests?.idealContentHeight ?? 0 }
        let before = height()
        try await harness.open()
        try await harness.settle()
        XCTAssertEqual(
            height() - before,
            CaptureSnippetCardHeightPolicy().idealHeight + CapturePanelLayout.sectionSpacing,
            accuracy: 1)
        let open = height()
        try harness.type("cout")
        try await harness.waitForCheck()
        try await harness.settle()
        XCTAssertEqual(height(), open, "Neither typing nor a collision changes the height")
        try harness.pressEscape()
        try await harness.settle()
        XCTAssertEqual(height(), before, accuracy: 1)
    }
}
