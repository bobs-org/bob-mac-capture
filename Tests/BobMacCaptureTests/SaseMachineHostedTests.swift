import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// Grammar-54 machine routing in a live editor. `fake-bob` replays replies
/// recorded from a real two-machine Bob (`Tests/Fixtures/sase-machine`).
@MainActor
final class SaseMachineHostedTests: XCTestCase {
    nonisolated(unsafe) private var records: [URL] = []

    override func tearDownWithError() throws {
        for record in records {
            try? FileManager.default.removeItem(at: record)
        }
        records = []
    }

    // MARK: - The menu

    func testColonOpensTheMenuAndALetterPicksAMachine() async throws {
        let hosted = try makeHosted("Fix it %sase")
        defer { hosted.panel.orderOut(nil) }
        typeKey(":", hosted)
        await waitUntil { hosted.menuIsOpen("Fix it %sase:") }
        let menu = try XCTUnwrap(hosted.model.placeMenuPresentation())
        XCTAssertEqual(menu.rows.map(\.label), ["athena", "apollo"])
        XCTAssertEqual(menu.footer, "⏎ default · ⎋ close")
        XCTAssertEqual(hosted.model.selectedCompletionIndex, 0)
        XCTAssertTrue(hosted.model.placeMenuVisibleForShell)

        typeKey("p", hosted)
        await waitUntil { hosted.text == "Fix it %sase:apollo " }
        XCTAssertEqual(hosted.caret, 20)
        XCTAssertNil(hosted.model.completionResponse)

        // The row wrote the Space already.
        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(" ", keyCode: 49)))
        XCTAssertEqual(hosted.text, "Fix it %sase:apollo ")

        XCTAssertTrue(hosted.controller.perform(.deleteBackward))
        sync(hosted)
        XCTAssertEqual(hosted.text, "Fix it %sase:")
        await waitUntil { hosted.menuIsOpen("Fix it %sase:") }
        XCTAssertTrue(hosted.writes.isEmpty, hosted.record)
    }

    func testSpaceTakesTheDefault() async throws {
        let hosted = try makeHosted("Fix it %sase")
        defer { hosted.panel.orderOut(nil) }
        typeKey(":", hosted)
        await waitUntil { hosted.menuIsOpen("Fix it %sase:") }
        typeKey(" ", hosted, keyCode: 49)
        await waitUntil { hosted.model.latestParse?.input == "Fix it %sase: " }
        await waitUntil { hosted.model.completionResponse == nil }
        XCTAssertEqual(hosted.text, "Fix it %sase: ")
    }

    func testRecipeSigilKeepsTheDefaultThroughBobsRewrite() async throws {
        let hosted = try makeHosted("Fix it %sase")
        defer { hosted.panel.orderOut(nil) }
        typeKey(":", hosted)
        await waitUntil { hosted.menuIsOpen("Fix it %sase:") }
        typeKey("#", hosted, keyCode: 20, modifiers: .shift)
        await waitUntil { hosted.text == "Fix it %sase: #" }
        XCTAssertEqual(hosted.caret, 15)
        XCTAssertTrue(
            hosted.record.contains(
                "argv=capture-rewrite --cursor 14 --format json -- Fix it %sase:#\n"),
            hosted.record)
        hosted.textView.undoManager?.undo()
        XCTAssertEqual(hosted.text, "Fix it %sase:#")
    }

    func testShortcutOpensTheMenuAndTheFullSpellingStillLands() async throws {
        let hosted = try makeHosted("Fix it %s")
        defer { hosted.panel.orderOut(nil) }
        typeKey("a", hosted)
        await waitUntil { hosted.menuIsOpen("Fix it %sase:") }

        for letter in ["s", "e"] {
            typeKey(letter, hosted)
        }
        XCTAssertEqual(hosted.text, "Fix it %sase:se")
        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(":", keyCode: 41)))
        sync(hosted)
        XCTAssertEqual(hosted.text, "Fix it %sase:")
        await waitUntil { hosted.menuIsOpen("Fix it %sase:") }

        typeKey("p", hosted)
        await waitUntil { hosted.text == "Fix it %sase:apollo " }
    }

    func testBackspaceRightAfterTheShortcutRestoresWhatWasTyped() async throws {
        let hosted = try makeHosted("Fix it %s")
        defer { hosted.panel.orderOut(nil) }
        typeKey("a", hosted)
        await waitUntil { hosted.text == "Fix it %sase:" }
        XCTAssertTrue(hosted.controller.perform(.deleteBackward))
        XCTAssertEqual(hosted.text, "Fix it %sa")
    }

    func testReturnWritesTheDefaultAndTheNextReturnSubmits() async throws {
        let hosted = try makeHosted("Fix it %sase")
        defer { hosted.panel.orderOut(nil) }
        typeKey(":", hosted)
        await waitUntil { hosted.menuIsOpen("Fix it %sase:") }
        pressReturn(hosted)
        await waitUntil { hosted.model.plainDraft == "Fix it %sase:athena " }
        XCTAssertTrue(hosted.writes.isEmpty, hosted.record)

        hosted.mirrorModel()
        await waitUntil { hosted.model.latestParse?.input == "Fix it %sase:athena " }
        pressReturn(hosted)
        await waitUntil { !hosted.writes.isEmpty }
        XCTAssertTrue(
            hosted.writes[0].hasSuffix("-- Fix it %sase:athena "), String(hosted.writes[0]))
    }

    // MARK: - The typed chain

    func testAgentTagChainsIntoTheMenuAsSeparateUndoSteps() async throws {
        let hosted = try makeHosted("Fix it %o:")
        defer { hosted.panel.orderOut(nil) }
        typeKey("a", hosted)
        await waitUntil { hosted.menuIsOpen("Fix it %o:agent %sase:") }
        XCTAssertEqual(hosted.caret, 22)
        XCTAssertEqual(
            hosted.model.placeMenuPresentation()?.footer, "⏎ default · ⌫ keep %o:agent")
        XCTAssertEqual(hosted.model.selectedCompletionIndex, 0)

        hosted.textView.undoManager?.undo()
        XCTAssertEqual(hosted.text, "Fix it %o:agent")
        sync(hosted)
        try await settle()
        XCTAssertEqual(hosted.text, "Fix it %o:agent", "⌘Z must not chain again")
        XCTAssertNil(hosted.model.completionResponse)

        hosted.textView.undoManager?.undo()
        XCTAssertEqual(hosted.text, "Fix it %o:a")
        sync(hosted)
        try await settle()
        XCTAssertEqual(hosted.text, "Fix it %o:a")
        XCTAssertTrue(hosted.writes.isEmpty, hosted.record)
    }

    func testBackspaceTakesBackTheLeadThenPeelsTheTag() async throws {
        let hosted = try makeHosted("Fix it %o:")
        defer { hosted.panel.orderOut(nil) }
        typeKey("a", hosted)
        await waitUntil { hosted.menuIsOpen("Fix it %o:agent %sase:") }

        XCTAssertTrue(hosted.controller.perform(.deleteBackward))
        XCTAssertEqual(hosted.text, "Fix it %o:agent")
        XCTAssertNil(hosted.model.completionResponse)
        try await settle()
        XCTAssertEqual(hosted.text, "Fix it %o:agent")
        XCTAssertNil(hosted.model.completionResponse)

        XCTAssertTrue(hosted.controller.perform(.deleteBackward))
        XCTAssertEqual(hosted.text, "Fix it %o:")
    }

    func testEscapeTakesBackTheLeadAndKeepsThePanel() async throws {
        let hosted = try makeHosted("Fix it %o:")
        defer { hosted.panel.orderOut(nil) }
        typeKey("a", hosted)
        await waitUntil { hosted.menuIsOpen("Fix it %o:agent %sase:") }
        XCTAssertTrue(hosted.controller.perform(.escape))
        XCTAssertEqual(hosted.text, "Fix it %o:agent")
        XCTAssertNil(hosted.model.completionResponse)
        XCTAssertEqual(hosted.model.plainDraft, "Fix it %o:agent")
    }

    func testFinishingTheWordAgentNeverPicksAMachine() async throws {
        let hosted = try makeHosted("Fix it %o:")
        defer { hosted.panel.orderOut(nil) }
        typeKey("a", hosted)
        await waitUntil { hosted.menuIsOpen("Fix it %o:agent %sase:") }
        for letter in ["g", "e", "n", "t"] {
            XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(letter)), letter)
            XCTAssertEqual(hosted.text, "Fix it %o:agent %sase:", letter)
        }
        XCTAssertTrue(hosted.menuIsOpen("Fix it %o:agent %sase:"))
        // The word is finished, so the next letter chooses.
        typeKey("p", hosted)
        await waitUntil { hosted.text == "Fix it %o:agent %sase:apollo " }
    }

    func testSpaceOnTheLeadTakesTheDefault() async throws {
        let hosted = try makeHosted("Fix it %o:")
        defer { hosted.panel.orderOut(nil) }
        typeKey("a", hosted)
        await waitUntil { hosted.menuIsOpen("Fix it %o:agent %sase:") }
        typeKey(" ", hosted, keyCode: 49)
        XCTAssertEqual(hosted.text, "Fix it %o:agent %sase: ")
        XCTAssertFalse(hosted.model.removeExpansionLead())
    }

    func testReturnBeforeTheMenuArrivesWaitsAndTakesTheDefault() async throws {
        let hosted = try makeHosted("Fix it %o:", slowDraft: "Fix it %o:agent %sase:")
        defer { hosted.panel.orderOut(nil) }
        typeKey("a", hosted)
        await waitUntil { hosted.text == "Fix it %o:agent %sase:" }
        // Tab waits too, rather than leaving the editor.
        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent("\t", keyCode: 48)))
        XCTAssertNil(hosted.model.completionResponse)
        pressReturn(hosted)
        XCTAssertTrue(hosted.model.heldTypeExpansionReturnForTesting)
        await waitUntil { hosted.model.plainDraft == "Fix it %o:agent %sase:athena " }
        XCTAssertTrue(hosted.writes.isEmpty, hosted.record)
    }

    func testReturnHeldFromTheTagKeyFollowsTheChain() async throws {
        let hosted = try makeHosted("Fix it %o:", slowDraft: "Fix it %o:a")
        defer { hosted.panel.orderOut(nil) }
        typeKey("a", hosted)
        pressReturn(hosted)
        XCTAssertTrue(hosted.model.heldTypeExpansionReturnForTesting)
        XCTAssertEqual(hosted.text, "Fix it %o:a")
        await waitUntil { hosted.model.plainDraft == "Fix it %o:agent %sase:athena " }
        XCTAssertTrue(hosted.writes.isEmpty, hosted.record)
    }

    func testPasteNeverChains() async throws {
        let hosted = try makeHosted("Fix it %o:")
        defer { hosted.panel.orderOut(nil) }
        hosted.textView.insertText("a", replacementRange: hosted.textView.selectedRange())
        sync(hosted)
        await waitUntil { hosted.model.completionResponse?.autoApply?.lead != nil }
        try await settle()
        XCTAssertEqual(hosted.text, "Fix it %o:a")
    }

    // MARK: - Existing tasks

    func testChainWaitsForAnExistingTasksPreview() async throws {
        let hosted = try makeHosted("@work+plain %o:", slowDraft: "@work+plain %o:agent")
        defer { hosted.panel.orderOut(nil) }
        typeKey("a", hosted)
        await waitUntil { hosted.text == "@work+plain %o:agent" }
        try await settle()
        XCTAssertEqual(hosted.text, "@work+plain %o:agent", "no recipe proof yet")
        await waitUntil { hosted.menuIsOpen("@work+plain %o:agent %sase:") }
        XCTAssertEqual(hosted.model.selectedCompletionIndex, 0)

        hosted.textView.undoManager?.undo()
        XCTAssertEqual(hosted.text, "@work+plain %o:agent")
    }

    func testACaretMoveWhileWaitingCancelsTheChain() async throws {
        let hosted = try makeHosted("@work+plain %o:", slowDraft: "@work+plain %o:agent")
        defer { hosted.panel.orderOut(nil) }
        typeKey("a", hosted)
        await waitUntil { hosted.text == "@work+plain %o:agent" }
        hosted.textView.setSelectedRange(NSRange(location: 5, length: 0))
        hosted.mirrorSelection()
        hosted.model.editorSelectionDidChange(cursorUTF8Offset: 5)
        await waitUntil {
            hosted.model.previewState.heldSuccess?.existingSaseBlock?.state == .absent
        }
        try await settle()
        XCTAssertEqual(hosted.text, "@work+plain %o:agent")
    }

    func testChainNeverTouchesAStoredRecipe() async throws {
        let hosted = try makeHosted("@work+routed %o:")
        defer { hosted.panel.orderOut(nil) }
        typeKey("a", hosted)
        await waitUntil { hosted.text == "@work+routed %o:agent" }
        await waitUntil {
            hosted.model.previewState.heldSuccess?.existingSaseBlock?.state == .present
        }
        try await settle()
        XCTAssertEqual(hosted.text, "@work+routed %o:agent")
    }

    func testAStoredRecipeOpensTheMenuUnselectedAndTabEditsIt() async throws {
        let hosted = try makeHosted("@work+routed %o:agent")
        defer { hosted.panel.orderOut(nil) }
        hosted.model.editorTextDidChange(cursorUTF8Offset: hosted.text.utf8.count)
        await waitUntil {
            hosted.model.previewState.heldSuccess?.existingSaseBlock?.state == .present
        }
        hosted.textView.insertText(" %sase:", replacementRange: hosted.textView.selectedRange())
        sync(hosted)
        await waitUntil { hosted.menuIsOpen("@work+routed %o:agent %sase:") }
        XCTAssertNil(hosted.model.selectedCompletionIndex)
        XCTAssertEqual(
            hosted.model.placeMenuPresentation()?.footer,
            "⇥ edit recipe · type a letter to move it · ⎋ close")

        // Return cannot pick a machine, so the task stays where it is.
        pressReturn(hosted)
        try await settle()
        XCTAssertEqual(hosted.text, "@work+routed %o:agent %sase:")
        XCTAssertTrue(hosted.writes.isEmpty, hosted.record)

        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent("\t", keyCode: 48)))
        XCTAssertEqual(hosted.text, "@work+routed %o:agent %sase:apollo +demo #plan")
    }

    func testAnUnreportedRecipeAlsoOpensUnselected() async throws {
        let hosted = try makeHosted("@work+routed %sase")
        defer { hosted.panel.orderOut(nil) }
        typeKey(":", hosted)
        await waitUntil { hosted.menuIsOpen("@work+routed %sase:") }
        XCTAssertNil(hosted.model.selectedCompletionIndex)
        XCTAssertEqual(
            hosted.model.placeMenuPresentation()?.footer,
            "↓ choose · type a letter · ⎋ close")
        // An explicit choice still works.
        hosted.model.selectNextCompletion()
        XCTAssertEqual(hosted.model.selectedCompletionIndex, 0)
        XCTAssertTrue(hosted.model.acceptSelectedCompletion())
        XCTAssertEqual(hosted.model.plainDraft, "@work+routed %sase:athena ")
    }

    func testAStoredRecipeReportNeverReachesAnotherTask() async throws {
        let hosted = try makeHosted("@work+routed %o:agent")
        defer { hosted.panel.orderOut(nil) }
        hosted.model.editorTextDidChange(cursorUTF8Offset: hosted.text.utf8.count)
        await waitUntil {
            hosted.model.previewState.heldSuccess?.existingSaseBlock?.state == .present
        }
        hosted.textView.insertText(
            "@work+bare %sase:",
            replacementRange: NSRange(location: 0, length: hosted.text.utf16.count))
        sync(hosted)
        await waitUntil { hosted.menuIsOpen("@work+bare %sase:") }
        XCTAssertNil(hosted.model.selectedCompletionIndex)
        XCTAssertEqual(
            hosted.model.placeMenuPresentation()?.footer,
            "↓ choose · type a letter · ⎋ close")
        XCTAssertNil(hosted.model.sasePreloadEdit())
    }

    // MARK: - Go To over the chain

    func testGoToOverTheLeadLeavesItInTheDraft() async throws {
        let hosted = try makeHosted("Fix it %o:")
        defer { hosted.panel.orderOut(nil) }
        typeKey("a", hosted)
        await waitUntil { hosted.menuIsOpen("Fix it %o:agent %sase:") }

        pressControlShiftF(hosted)
        XCTAssertNil(hosted.model.completionResponse)
        await waitUntil { hosted.model.picker?.candidates.isEmpty == false }
        // This Escape closes the card. It must not also take the lead back.
        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent("\u{1b}", keyCode: 53)))
        XCTAssertFalse(hosted.model.gotoCardIsOpen)
        XCTAssertEqual(hosted.text, "Fix it %o:agent %sase:")
        XCTAssertEqual(hosted.model.plainDraft, "Fix it %o:agent %sase:")
        XCTAssertEqual(hosted.caret, 22)
        XCTAssertTrue(hosted.writes.isEmpty, hosted.record)
    }

    func testGoToCancelsAChainThatHasNotLanded() async throws {
        let hosted = try makeHosted("@work+plain %o:", slowDraft: "@work+plain %o:agent")
        defer { hosted.panel.orderOut(nil) }
        typeKey("a", hosted)
        await waitUntil { hosted.text == "@work+plain %o:agent" }

        pressControlShiftF(hosted)
        await waitUntil { hosted.model.picker?.candidates.isEmpty == false }
        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent("\u{1b}", keyCode: 53)))
        XCTAssertFalse(hosted.model.gotoCardIsOpen)
        // The dry run now proves there is no recipe, which would land the lead.
        await waitUntil {
            hosted.model.previewState.heldSuccess?.existingSaseBlock?.state == .absent
        }
        try await settle()
        XCTAssertEqual(hosted.text, "@work+plain %o:agent")
        XCTAssertEqual(hosted.model.plainDraft, "@work+plain %o:agent")
    }

    // MARK: - Preview and paint

    func testPreviewSaysWhereTheRecipeRuns() async throws {
        let hosted = try makeHosted("@work+routed %sase: #pla")
        defer { hosted.panel.orderOut(nil) }
        typeKey("n", hosted)
        await waitUntil {
            hosted.model.previewState.heldSuccess?.existingSaseBlock?.machine == "apollo"
        }
        let kept = try XCTUnwrap(hosted.model.previewState.heldSuccess)
        XCTAssertEqual(
            hosted.model.saseMachinePreviewLine(for: kept, ordinal: 1)?.accessibilityLabel,
            "stays on apollo")

        let named = try makeHosted("Fix it %sase:apollo #pla")
        defer { named.panel.orderOut(nil) }
        typeKey("n", named)
        await waitUntil { named.model.previewState.heldSuccess?.machine == "apollo" }
        let runs = try XCTUnwrap(
            named.model.saseMachinePreviewLine(
                for: try XCTUnwrap(named.model.previewState.heldSuccess), ordinal: 1))
        XCTAssertEqual(runs.accessibilityLabel, "runs on apollo")
        XCTAssertEqual(runs.hue, .orange)
        XCTAssertEqual(named.model.saseMachineHues, ["apollo": .orange])
    }

    func testMachineNameWearsBobsHueInTheDraft() throws {
        for (fixture, range, hue) in [
            ("parse-apollo-recipe", 13..<19, PomodoroHomeHue.orange),
            ("parse-fence", 20..<27, .orange),
        ] {
            let parse = try JSONDecoder().decode(
                CaptureParseResponse.self,
                from: Data(
                    contentsOf: fixtures.appendingPathComponent("sase-machine/\(fixture).json")))
            let ranges = try XCTUnwrap(
                validatedSpanRanges(in: parse.input, spans: parse.spans))
            var text = AttributedString(parse.input)
            _ = CapturePanelModel.paintHighlighting(
                &text, parse: parse, draft: parse.input, ranges: ranges)
            let source = try XCTUnwrap(
                stringRange(in: parse.input, start: range.lowerBound, end: range.upperBound))
            let start = try XCTUnwrap(AttributedString.Index(source.lowerBound, within: text))
            let run = try XCTUnwrap(text.runs.first { $0.range.contains(start) })
            let ink = NSColor(try XCTUnwrap(run.foregroundColor, fixture))
            let expected = NSColor(CaptureEditorPalette.taskTagColor(hue: hue))
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                XCTAssertEqual(
                    resolved(ink, appearance), resolved(expected, appearance), fixture)
            }
        }
    }

    // MARK: - Helpers

    private let fixtures = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures")

    @MainActor
    private struct Hosted {
        let model: CapturePanelModel
        let controller: CapturePanelController
        let textView: NSTextView
        let panel: NSPanel
        let recordURL: URL

        var text: String { textView.string }
        var caret: Int { textView.selectedRange().location }
        var record: String { (try? String(contentsOf: recordURL, encoding: .utf8)) ?? "" }
        var writes: [Substring] {
            record.split(separator: "\n").filter {
                $0.hasPrefix("argv=capture --format json") && !$0.contains("--dry-run")
            }
        }

        func menuIsOpen(_ draft: String) -> Bool {
            model.plainDraft == draft && model.completionResponse?.context == "sase_machine"
        }

        /// Accepting a row writes the model; the SwiftUI editor then shows it.
        func mirrorModel() {
            textView.string = model.plainDraft
            textView.setSelectedRange(NSRange(location: text.utf16.count, length: 0))
        }

        func mirrorSelection() {
            let offset = utf8Offset(in: text, utf16Offset: caret) ?? text.utf8.count
            if let index = attributedStringIndex(in: model.attributedDraft, utf8Offset: offset) {
                model.editorSelection = AttributedTextSelection(insertionPoint: index)
            }
        }
    }

    private func makeHosted(_ draft: String, slowDraft: String? = nil) throws -> Hosted {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("sase-machine-\(UUID().uuidString).record")
        records.append(recordURL)
        var environment = [
            "HOME": "/tmp",
            "PATH": "/usr/bin:/bin",
            "FAKE_BOB_SASE_MACHINES": "1",
            "FAKE_BOB_RECORD_PATH": recordURL.path,
        ]
        if let slowDraft {
            environment["FAKE_BOB_SASE_MACHINE_SLOW_DRAFT"] = slowDraft
        }
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: fixtures.appendingPathComponent("fake-bob").path,
                environment: environment
            ),
            debounceNanoseconds: 0
        )
        let controller = CapturePanelController(model: model)
        let panel = controller.makePanelIfNeeded()
        let textView = NSTextView()
        textView.isEditable = true
        textView.allowsUndo = true
        textView.string = draft
        textView.setSelectedRange(NSRange(location: draft.utf16.count, length: 0))
        model.plainDraft = draft
        panel.contentView = textView
        XCTAssertTrue(panel.makeFirstResponder(textView))
        let hosted = Hosted(
            model: model, controller: controller, textView: textView, panel: panel,
            recordURL: recordURL)
        hosted.mirrorSelection()
        return hosted
    }

    /// One physical key: routing sees the key-down, AppKit inserts it, and
    /// the editor binding mirrors the text back to the model.
    private func typeKey(
        _ key: String, _ hosted: Hosted, keyCode: UInt16 = 11,
        modifiers: NSEvent.ModifierFlags = []
    ) {
        XCTAssertNotNil(
            hosted.controller.routeKeyDown(
                keyEvent(key, keyCode: keyCode, modifiers: modifiers)), key)
        hosted.textView.insertText(key, replacementRange: hosted.textView.selectedRange())
        sync(hosted)
    }

    private func pressReturn(_ hosted: Hosted) {
        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent("\r", keyCode: 36)))
    }

    private func pressControlShiftF(_ hosted: Hosted) {
        XCTAssertNil(
            hosted.controller.routeKeyDown(
                keyEvent("\u{6}", keyCode: 3, modifiers: [.control, .shift])))
        XCTAssertTrue(hosted.model.gotoCardIsOpen)
    }

    private func sync(_ hosted: Hosted) {
        hosted.model.attributedDraft = AttributedString(hosted.text)
        hosted.mirrorSelection()
        hosted.model.editorTextDidChange(
            cursorUTF8Offset: utf8Offset(in: hosted.text, utf16Offset: hosted.caret))
    }

    private func keyEvent(
        _ characters: String, keyCode: UInt16 = 11, modifiers: NSEvent.ModifierFlags = []
    ) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers,
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0, context: nil,
            characters: characters, charactersIgnoringModifiers: characters,
            isARepeat: false, keyCode: keyCode)!
    }

    private func resolved(_ color: NSColor, _ appearance: NSAppearance.Name) -> NSColor? {
        var result: NSColor?
        NSAppearance(named: appearance)?.performAsCurrentDrawingAppearance {
            result = color.usingColorSpace(.sRGB)
        }
        return result
    }

    /// Lets a late reply land before asserting that nothing changed.
    private func settle() async throws {
        try await Task.sleep(nanoseconds: 300_000_000)
    }

    private func waitUntil(
        timeout: TimeInterval = 6, file: StaticString = #filePath, line: UInt = #line,
        _ condition: () -> Bool
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            guard Date() < deadline else {
                XCTFail("Condition not met before timeout", file: file, line: line)
                return
            }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }
}
