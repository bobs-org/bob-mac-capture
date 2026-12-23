import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// Control-F and Control-Shift-F through the real panel, controller, and text
/// view. Over a draft the first moves the caret and the second opens Go To,
/// where the draft and its caret come back exactly as they were and no submit
/// key reaches it.
@MainActor
final class CaptureGotoHostedTests: XCTestCase {
    /// Draft text plus the selection the key is pressed with.
    private struct DraftShape {
        var name: String
        var text: String
        var selection: NSRange
    }

    private let shapes = [
        DraftShape(name: "empty", text: "", selection: NSRange(location: 0, length: 0)),
        DraftShape(name: "one line", text: "Buy milk", selection: NSRange(location: 3, length: 0)),
        DraftShape(
            name: "selected text", text: "Buy milk", selection: NSRange(location: 4, length: 4)),
        DraftShape(
            name: "multi-item",
            text: "Buy milk — 2 L\n\nCall the bank 🏦\n\nBook dentist",
            selection: NSRange(location: 20, length: 0)
        ),
    ]

    @MainActor
    private struct HostedPanel {
        let fixture: GotoPanelFixture
        let controller: CapturePanelController
        let panel: NSPanel

        var model: CapturePanelModel { fixture.model }

        /// The draft editor, never the filter field's shared field editor.
        var editor: NSTextView? { Self.draftEditor(in: panel.contentView) }

        /// Routes one key the way the panel's event monitor does. True when
        /// the panel handled it, false when the text view would get it.
        @discardableResult
        func press(
            _ keyCode: UInt16,
            _ modifiers: NSEvent.ModifierFlags = [],
            characters: String = "",
            isRepeat: Bool = false
        ) -> Bool {
            controller.routeKeyDown(
                gotoKeyEvent(
                    keyCode, modifiers: modifiers, characters: characters, isRepeat: isRepeat)
            ) == nil
        }

        @discardableResult
        func pressControlF(isRepeat: Bool = false) -> Bool {
            press(3, .control, characters: "\u{6}", isRepeat: isRepeat)
        }

        /// Opens Go To over any draft.
        @discardableResult
        func pressControlShiftF(isRepeat: Bool = false) -> Bool {
            press(3, [.control, .shift], characters: "\u{6}", isRepeat: isRepeat)
        }

        /// Control-F the way the keyboard sends it: the panel's monitor first,
        /// then AppKit, whose own key binding moves the caret. Returns whether
        /// AppKit got it.
        func sendControlF(isRepeat: Bool = false) throws -> Bool {
            let event = try XCTUnwrap(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: .control,
                    timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: panel.windowNumber, context: nil, characters: "\u{6}",
                    charactersIgnoringModifiers: "f", isARepeat: isRepeat, keyCode: 3))
            guard let passed = controller.handleMonitoredEvent(event) else { return false }
            panel.sendEvent(passed)
            return true
        }

        func tearDown() {
            model.prepareForDismissal()
            panel.orderOut(nil)
            try? FileManager.default.removeItem(at: fixture.recordURL)
        }

        private static func draftEditor(in view: NSView?) -> NSTextView? {
            guard let view else { return nil }
            if let textView = view as? NSTextView, textView.isEditable, !textView.isFieldEditor {
                return textView
            }
            for subview in view.subviews {
                if let found = draftEditor(in: subview) {
                    return found
                }
            }
            return nil
        }
    }

    // MARK: The draft survives

    /// One panel takes every draft shape through every way out of the card. A
    /// draft's first parse is the slow part, so the shapes share it.
    func testEveryWayOutOfTheCardKeepsEveryDraftShape() async throws {
        let hosted = try await makePanel(shapes[0])
        defer { hosted.tearDown() }
        for shape in shapes {
            try await place(shape, in: hosted)
            try await checkEscape(hosted, shape)
            try await place(shape, in: hosted)
            await checkFailedOpen(hosted, shape)
            try await place(shape, in: hosted)
            await checkOpen(hosted, shape)
        }
    }

    private func checkEscape(_ hosted: HostedPanel, _ shape: DraftShape) async throws {
        XCTAssertTrue(hosted.pressControlShiftF(), shape.name)
        await hosted.fixture.waitForRows(.tasks)
        XCTAssertEqual(hosted.editor?.string, shape.text, shape.name)

        XCTAssertTrue(hosted.press(53), shape.name)
        XCTAssertFalse(hosted.model.pickerVisible, shape.name)
        await assertDraftUnchanged(hosted, shape)
        await waitForGoto { hosted.editor?.selectedRange() == shape.selection }
    }

    private func checkFailedOpen(_ hosted: HostedPanel, _ shape: DraftShape) async {
        let recorder = GotoOpenRecorder(on: hosted.model, result: false, hosted: true)
        hosted.pressControlShiftF()
        await hosted.fixture.waitForRows(.tasks)
        hosted.press(36, characters: "\r")

        XCTAssertEqual(recorder.opened.count, 1, shape.name)
        XCTAssertTrue(hosted.controller.isVisible, shape.name)
        XCTAssertTrue(hosted.model.pickerSourceIsTaskGoto, shape.name)
        XCTAssertEqual(hosted.model.statusText, "Couldn't open Obsidian", shape.name)
        await assertDraftUnchanged(hosted, shape)
        hosted.press(53)
        XCTAssertFalse(hosted.model.gotoCardIsOpen, shape.name)
    }

    private func checkOpen(_ hosted: HostedPanel, _ shape: DraftShape) async {
        let recorder = GotoOpenRecorder(on: hosted.model, hosted: true)
        hosted.pressControlShiftF()
        await hosted.fixture.waitForRows(.tasks)
        XCTAssertTrue(hosted.press(36, characters: "\r"), shape.name)

        XCTAssertEqual(recorder.opened.count, 1, shape.name)
        XCTAssertFalse(hosted.controller.isVisible, shape.name)
        XCTAssertFalse(hosted.model.gotoCardIsOpen, shape.name)
        hosted.controller.show()
        await assertDraftUnchanged(hosted, shape)
        XCTAssertFalse(hosted.model.pickerVisible, shape.name)
    }

    // MARK: Submit keys

    func testNoSubmitKeyCapturesTheDraftWithOrWithoutASelectedRow() async throws {
        let hosted = try await makePanel(shapes[1])
        defer { hosted.tearDown() }
        let model = hosted.model
        let recorder = GotoOpenRecorder(on: model, result: false, hosted: true)
        hosted.pressControlShiftF()
        await hosted.fixture.waitForRows(.tasks)
        await waitForGoto { !model.noteGotoSnapshotStore.isEmpty }

        for scope in CaptureGotoScope.allCases {
            if scope == .notes {
                hosted.pressControlF()
                await hosted.fixture.waitForRows(.notes)
            }
            let before = recorder.opened.count
            pressEverySubmitKey(hosted)
            // Return, Enter, Command-Return, Control-Return, and Tab open.
            XCTAssertEqual(recorder.opened.count, before + 5, scope.rawValue)

            await hosted.fixture.filter("zzzz")
            XCTAssertNil(model.picker?.selectedRowID, scope.rawValue)
            pressEverySubmitKey(hosted)
            XCTAssertEqual(recorder.opened.count, before + 5, scope.rawValue)
            await hosted.fixture.filter("")
        }

        await waitForLateGotoReply()
        XCTAssertEqual(hosted.fixture.writes, [])
        XCTAssertFalse(model.isSubmitting)
        XCTAssertTrue(model.pickerSourceIsNoteGoto)
        await assertDraftUnchanged(hosted, shapes[1])
    }

    func testNoSubmitKeyCapturesTheDraftWhileRowsLoad() async throws {
        let hosted = try await makePanel(shapes[1])
        defer { hosted.tearDown() }
        hosted.fixture.arm(.delayOpen)
        // Showing the panel starts warming the task rows. Drop any that already
        // arrived, in the same turn as the key, so the card has to load.
        hosted.model.completionSnapshotStore.invalidate()
        hosted.pressControlShiftF()
        XCTAssertEqual(hosted.model.pickerPresentation?.emptyState, .loadingGoto(.tasks))
        pressEverySubmitKey(hosted)

        await hosted.fixture.waitForRows(.tasks)
        await waitForLateGotoReply()
        XCTAssertEqual(hosted.fixture.writes, [])
        await assertDraftUnchanged(hosted, shapes[1])
    }

    // MARK: Keys

    func testControlFSwitchesScopesInPlaceAndIgnoresAutoRepeat() async throws {
        let hosted = try await makePanel(shapes[1])
        defer { hosted.tearDown() }
        let model = hosted.model
        hosted.pressControlShiftF()
        await hosted.fixture.waitForRows(.tasks)
        XCTAssertTrue(hosted.pressControlF(isRepeat: true))
        XCTAssertTrue(hosted.pressControlShiftF(isRepeat: true))
        XCTAssertTrue(model.pickerSourceIsTaskGoto)

        // Type through the field's own editor, as the keyboard does.
        await waitForGoto { self.filterField(hosted)?.currentEditor() != nil }
        let typed = try XCTUnwrap(filterField(hosted)?.currentEditor() as? NSTextView)
        typed.insertText("fix", replacementRange: typed.selectedRange())
        await waitForGoto { model.picker?.filterText == "fix" }
        hosted.pressControlF()
        await hosted.fixture.waitForRows(.notes)
        XCTAssertEqual(model.picker?.filterText, "fix")
        // The caret stays after the text, so the next key extends the filter
        // instead of replacing it.
        let kept = try XCTUnwrap(filterField(hosted)?.currentEditor())
        XCTAssertEqual(kept.string, "fix")
        XCTAssertEqual(kept.selectedRange, NSRange(location: 3, length: 0))

        hosted.pressControlF()
        await hosted.fixture.waitForRows(.tasks)
        XCTAssertEqual(model.picker?.filterText, "fix")
        await assertDraftUnchanged(hosted, shapes[1])
    }

    func testControlShiftFClosesACompletionListAndLeavesItsDraftAlone() async throws {
        let shape = DraftShape(
            name: "route list", text: "Buy milk @", selection: NSRange(location: 10, length: 0))
        let hosted = try await makePanel(shape)
        defer { hosted.tearDown() }
        await waitForGoto { hosted.model.completionVisible }

        XCTAssertFalse(hosted.pressControlF())
        XCTAssertFalse(hosted.model.gotoCardIsOpen)
        XCTAssertTrue(hosted.pressControlShiftF())
        XCTAssertFalse(hosted.model.completionVisible)
        await hosted.fixture.waitForRows(.tasks)
        hosted.press(53)
        await assertDraftUnchanged(hosted, shape)
    }

    func testGotoKeysStayWithTheInputMethodWhileComposing() async throws {
        let hosted = try await makePanel(shapes[0])
        defer { hosted.tearDown() }
        let editor = try XCTUnwrap(hosted.editor)
        XCTAssertTrue(hosted.panel.makeFirstResponder(editor))
        editor.setMarkedText(
            "に",
            selectedRange: NSRange(location: 1, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: 0)
        )
        XCTAssertTrue(editor.hasMarkedText())

        XCTAssertFalse(hosted.pressControlF())
        XCTAssertFalse(hosted.pressControlShiftF())
        XCTAssertFalse(hosted.model.pickerVisible)
        editor.unmarkText()
    }

    func testEitherKeyOpensGotoOverAnEmptyDraft() async throws {
        let hosted = try await makePanel(shapes[0])
        defer { hosted.tearDown() }
        for press in [hosted.pressControlF, hosted.pressControlShiftF] {
            // A key still held down from before opens nothing.
            XCTAssertTrue(press(true))
            XCTAssertFalse(hosted.model.gotoCardIsOpen)
            XCTAssertTrue(press(false))
            XCTAssertTrue(hosted.model.pickerSourceIsTaskGoto)
            await hosted.fixture.waitForRows(.tasks)
            XCTAssertTrue(hosted.press(53))
            XCTAssertFalse(hosted.model.gotoCardIsOpen)
        }
    }

    // MARK: The caret

    func testControlFMovesTheCaretOverADraftAndOpensNothing() async throws {
        let hosted = try await makePanel(shapes[1])
        defer { hosted.tearDown() }
        let length = (shapes[1].text as NSString).length
        // One press, then the repeats of a held key. The last one is at the end.
        for location in [4, 5, 6, 7, length, length] {
            try await checkControlF(hosted, shapes[1], isRepeat: location > 4, movesTo: location)
        }

        // A selection collapses to its end, as Right Arrow does.
        try await place(shapes[2], in: hosted)
        try await checkControlF(hosted, shapes[2], movesTo: NSMaxRange(shapes[2].selection))

        // One press crosses a whole emoji.
        let bank = (shapes[3].text as NSString).range(of: "🏦")
        XCTAssertEqual(bank.length, 2)
        var beforeBank = shapes[3]
        beforeBank.selection = NSRange(location: bank.location, length: 0)
        try await place(beforeBank, in: hosted)
        try await checkControlF(hosted, beforeBank, movesTo: NSMaxRange(bank))

        // Spaces and newlines are a draft too: the caret has somewhere to go.
        let blank = DraftShape(
            name: "blank", text: "  \n ", selection: NSRange(location: 1, length: 0))
        try await place(blank, in: hosted)
        for location in 2...4 {
            try await checkControlF(hosted, blank, movesTo: location)
        }
    }

    private func checkControlF(
        _ hosted: HostedPanel,
        _ shape: DraftShape,
        isRepeat: Bool = false,
        movesTo location: Int,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws {
        let editor = try XCTUnwrap(hosted.editor, file: file, line: line)
        XCTAssertTrue(hosted.panel.makeFirstResponder(editor), file: file, line: line)
        XCTAssertTrue(
            try hosted.sendControlF(isRepeat: isRepeat), shape.name, file: file, line: line)
        XCTAssertEqual(
            editor.selectedRange(), NSRange(location: location, length: 0), shape.name,
            file: file, line: line)
        XCTAssertFalse(hosted.model.pickerVisible, shape.name, file: file, line: line)
        await assertDraftUnchanged(hosted, shape, file: file, line: line)
    }

    func testControlFLeavesAFocusedSimilarRowForTheCaret() async throws {
        let shape = DraftShape(
            name: "similar task", text: "Install new UPS battery",
            selection: NSRange(location: 3, length: 0))
        let hosted = try await makePanel(
            shape, environment: ["FAKE_BOB_RELATED_FIXTURE": "capture-related/recapture.json"])
        defer { hosted.tearDown() }
        let model = hosted.model
        await waitForGoto { model.similarRowsVisibleForKeys }
        XCTAssertTrue(hosted.press(18, .command, characters: "1"))
        XCTAssertTrue(model.isSimilarRowFocused)

        try await checkControlF(hosted, shape, movesTo: 4)
        XCTAssertFalse(model.isSimilarRowFocused)
        XCTAssertEqual(hosted.fixture.writes, [])

        // From a focused row, Control-Shift-F still opens Go To.
        await waitForGoto { model.similarRowsVisibleForKeys }
        XCTAssertTrue(hosted.press(18, .command, characters: "1"))
        XCTAssertTrue(model.isSimilarRowFocused)
        XCTAssertTrue(hosted.pressControlShiftF())
        XCTAssertTrue(model.pickerSourceIsTaskGoto)
        await assertDraftUnchanged(hosted, shape)
    }

    /// SwiftUI can deliver the last edit after the next key-down.
    func testControlFJudgesTheLiveEditorBeforeSwiftUIReportsTheEdit() throws {
        let typed = try makeEditor("|")
        defer { close(typed) }
        typed.textView.insertText("B", replacementRange: typed.textView.selectedRange())
        XCTAssertEqual(typed.text, "B")
        XCTAssertEqual(typed.model.plainDraft, "")
        XCTAssertNotNil(typed.controller.routeKeyDown(controlF))
        XCTAssertFalse(typed.model.gotoCardIsOpen)

        let deleted = try makeEditor("B|")
        defer { close(deleted) }
        deleted.textView.deleteBackward(nil)
        XCTAssertEqual(deleted.text, "")
        XCTAssertEqual(deleted.model.plainDraft, "B")
        XCTAssertNil(deleted.controller.routeKeyDown(controlF))
        XCTAssertTrue(deleted.model.gotoCardIsOpen)
        XCTAssertEqual(deleted.model.plainDraft, "")
    }

    private var controlF: NSEvent { gotoKeyEvent(3, modifiers: .control, characters: "\u{6}") }

    private func makeEditor(_ marked: String) throws -> HostedCaptureEditor {
        try HostedCaptureEditor(
            marked,
            recordURL: FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString),
            environment: [:]
        )
    }

    private func close(_ editor: HostedCaptureEditor) {
        editor.close()
        try? FileManager.default.removeItem(at: editor.recordURL)
    }

    func testControlCStashesTheDraftBehindTheCard() async throws {
        let stash = CanceledDraftStash(capacity: 10)
        let hosted = try await makePanel(shapes[3], stash: stash)
        defer { hosted.tearDown() }
        hosted.pressControlShiftF()
        await hosted.fixture.waitForRows(.tasks)

        XCTAssertTrue(hosted.press(8, .control, characters: "\u{3}"))
        XCTAssertEqual(stash.entries.map(\.text), [shapes[3].text])
        XCTAssertEqual(hosted.model.plainDraft, "")
        XCTAssertFalse(hosted.controller.isVisible)
        XCTAssertFalse(hosted.model.gotoCardIsOpen)
    }

    // MARK: Helpers

    private func makePanel(
        _ shape: DraftShape,
        stash: CanceledDraftStash? = nil,
        environment: [String: String] = [:],
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws -> HostedPanel {
        let fixture = try GotoPanelFixture(stash: stash, environment: environment)
        let controller = CapturePanelController(model: fixture.model)
        let panel = controller.makePanelIfNeeded()
        let hosted = HostedPanel(fixture: fixture, controller: controller, panel: panel)
        controller.show()
        await waitForGoto(file: file, line: line) {
            panel.contentView?.layoutSubtreeIfNeeded()
            return hosted.editor != nil
        }
        try await place(shape, in: hosted, file: file, line: line)
        return hosted
    }

    /// Makes `shape` the whole draft, waits for its parse, and selects its range.
    /// A blank draft is never sent to Bob, so it has no parse to wait for.
    private func place(
        _ shape: DraftShape,
        in hosted: HostedPanel,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws {
        let editor = try XCTUnwrap(hosted.editor, file: file, line: line)
        if editor.string != shape.text {
            let whole = NSRange(location: 0, length: (editor.string as NSString).length)
            editor.insertText(shape.text, replacementRange: whole)
            let model = hosted.model
            let isBlank = shape.text.allSatisfy(\.isWhitespace)
            await waitForGoto(file: file, line: line) {
                model.plainDraft == shape.text
                    && (isBlank || model.latestParse?.input == shape.text)
            }
        }
        editor.setSelectedRange(shape.selection)
        await waitForGoto(file: file, line: line) {
            hosted.editor?.selectedRange() == shape.selection
        }
    }

    private func assertDraftUnchanged(
        _ hosted: HostedPanel,
        _ shape: DraftShape,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        let bytes = Array(shape.text.utf8)
        XCTAssertEqual(
            Array(hosted.model.plainDraft.utf8), bytes, shape.name, file: file, line: line)
        await waitForGoto(file: file, line: line) {
            hosted.editor.map { Array($0.string.utf8) } == bytes
        }
    }

    private func pressEverySubmitKey(
        _ hosted: HostedPanel, file: StaticString = #filePath, line: UInt = #line
    ) {
        let keys: [(UInt16, NSEvent.ModifierFlags)] = [
            (36, []), (76, []), (36, .command), (36, .control), (48, []),
            (36, .shift), (36, .option), (36, [.control, .shift]), (36, [.command, .shift]),
        ]
        for (keyCode, modifiers) in keys {
            XCTAssertTrue(
                hosted.press(keyCode, modifiers, characters: keyCode == 48 ? "\t" : "\r"),
                "key \(keyCode) modifiers \(modifiers.rawValue)", file: file, line: line)
            XCTAssertTrue(hosted.model.gotoCardIsOpen, file: file, line: line)
        }
    }

    private func filterField(_ hosted: HostedPanel) -> CapturePickerFilterNSTextField? {
        CapturePanelController.findPickerFilterField(
            in: hosted.panel.contentView, firstResponder: hosted.panel.firstResponder)
    }
}
