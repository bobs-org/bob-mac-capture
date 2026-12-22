import AppKit
import CaptureCore
import XCTest

@testable import BobMacCapture

@MainActor
final class SaseDirectiveExpansionTests: XCTestCase {
    private let fixtures = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures")

    func testBobExpansionBackspaceAndUndoRestoreTheLiteralTrigger() async throws {
        let (model, editor) = makeEditor("Fix @work:demo %o:agent %s")
        defer { model.closeRetainingDraft() }
        try await typeShortcut("a", into: model, editor: editor)
        XCTAssertEqual(editor.string, "Fix @work:demo %o:agent %sase: ")
        XCTAssertEqual(editor.selectedRange().location, (editor.string as NSString).length)

        XCTAssertTrue(
            CapturePanelController.deleteSaseDirectiveExpansionInEditableTextView(
                firstResponder: editor, model: model
            ))
        XCTAssertEqual(editor.string, "Fix @work:demo %o:agent %sa")

        let temporary = FileManager.default.temporaryDirectory
            .appendingPathComponent("sase-directive-undo-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let (undoModel, undoController, undoEditor, undoPanel) = makeHostedEditor(
            "Fix @work:demo %o:agent %s", record: temporary.appendingPathComponent("bob.record"),
            delayedRewrite: false)
        undoPanel.makeKeyAndOrderFront(nil)
        XCTAssertTrue(undoPanel.makeFirstResponder(undoEditor))
        defer { undoPanel.orderOut(nil) }
        defer { undoModel.closeRetainingDraft() }
        XCTAssertNotNil(undoEditor.undoManager)
        XCTAssertNotNil(
            typeKey(
                keyEvent(0, "a"), into: undoEditor, model: undoModel,
                controller: undoController
            )
        )
        try await waitFor {
            undoEditor.string == "Fix @work:demo %o:agent %sase: "
        }
        undoEditor.undoManager?.undo()
        XCTAssertEqual(undoEditor.string, "Fix @work:demo %o:agent %sa")
    }

    func testRapidFullSpellingKeepsSearchPayloadAndReconcilesColonAndClear() async throws {
        let (model, editor) = makeEditor("Fix @work:demo %o:agent %s")
        defer { model.closeRetainingDraft() }
        try await typeShortcut("a", into: model, editor: editor)
        try typeContinuation("s", into: model, editor: editor)
        try typeContinuation("e", into: model, editor: editor)

        let colon = model.saseDirectiveExpansionKeyAction(
            typed: ":", text: editor.string,
            caretUTF8: editor.string.utf8.count, canAbsorb: true
        )
        guard case .removeTypedContinuation(let duplicate) = colon else {
            return XCTFail("Expected the duplicate `se:` tail to reconcile")
        }
        editor.insertText("", replacementRange: duplicate)
        model.plainDraft = editor.string
        model.editorTextDidChange(cursorUTF8Offset: editor.string.utf8.count)
        XCTAssertEqual(editor.string, "Fix @work:demo %o:agent %sase: ")

        let (searchModel, searchEditor) = makeEditor("Fix @work:demo %o:agent %s")
        defer { searchModel.closeRetainingDraft() }
        try await typeShortcut("a", into: searchModel, editor: searchEditor)
        for character in "search" {
            let text = searchEditor.string
            let action = searchModel.saseDirectiveExpansionKeyAction(
                typed: String(character), text: text,
                caretUTF8: text.utf8.count, canAbsorb: true
            )
            if case .insertLiteral(let literal) = action {
                XCTAssertEqual(literal, String(character))
            } else {
                XCTAssertEqual(action, .passThrough)
            }
            searchEditor.insertText(String(character), replacementRange: searchEditor.selectedRange())
            searchModel.plainDraft = searchEditor.string
            searchModel.editorTextDidChange(cursorUTF8Offset: searchEditor.string.utf8.count)
        }
        XCTAssertEqual(searchEditor.string, "Fix @work:demo %o:agent %sase: search")

        let (clearModel, clearEditor) = makeEditor("Fix @work:demo %o:agent %s")
        defer { clearModel.closeRetainingDraft() }
        try await typeShortcut("a", into: clearModel, editor: clearEditor)
        try typeContinuation("s", into: clearModel, editor: clearEditor)
        try typeContinuation("e", into: clearModel, editor: clearEditor)
        let clear = clearModel.saseDirectiveExpansionKeyAction(
            typed: "!", text: clearEditor.string,
            caretUTF8: clearEditor.string.utf8.count, canAbsorb: true
        )
        guard case .removeAutomaticSuffix(let suffix) = clear else {
            return XCTFail("Expected the automatic suffix to leave the user's `%sase!`")
        }
        clearEditor.insertText("", replacementRange: suffix)
        clearEditor.insertText("!", replacementRange: clearEditor.selectedRange())
        XCTAssertEqual(clearEditor.string, "Fix @work:demo %o:agent %sase!")
    }

    func testDirectiveMenuUsesBobFieldsAfterTaskTag() async throws {
        let (model, _) = makeEditor("@work+preview %o:agent %")
        defer { model.closeRetainingDraft() }
        model.editorTextDidChange(cursorUTF8Offset: model.plainDraft.utf8.count)
        try await waitFor { model.completionResponse?.context == "directive" }

        let response = try XCTUnwrap(model.completionResponse)
        let row = try XCTUnwrap(response.candidates.first { $0.token == "%sase:" })
        XCTAssertEqual(row.group, "task")
        XCTAssertEqual(row.kind, "directive")
        XCTAssertEqual(row.replacement, "%sase: ")
        XCTAssertEqual(try XCTUnwrap(row.cursorAfter), response.replacement.start + 7)
        XCTAssertNil(row.recordContinuation)
        let content = model.rowContent(for: row)
        XCTAssertEqual(content.contextLabel, "CAPTURE AS")
        XCTAssertEqual(content.category, .directive)
        XCTAssertEqual(content.primaryText, "%sase:  SASE recipe")
        XCTAssertEqual(content.secondaryText, "Save a recipe on this task")
        XCTAssertEqual(content.detailText, "Type %sa to start. The rest of this line is the recipe.")
    }

    func testDelayedBobReplaysImmediateRecipeTextAfterTheExpansion() async throws {
        let temporary = FileManager.default.temporaryDirectory
            .appendingPathComponent("sase-directive-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let record = temporary.appendingPathComponent("bob.record")
        let (model, controller, editor, panel) = makeHostedEditor(
            "Fix @work:demo %o:agent %s", record: record, delayedRewrite: true)
        defer { panel.orderOut(nil) }

        XCTAssertNotNil(typeKey(keyEvent(0, "a"), into: editor, model: model, controller: controller))
        let typedKeys: [(UInt16, String)] = [(20, "#"), (35, "p"), (37, "l"), (0, "a"), (45, "n")]
        for (keyCode, character) in typedKeys {
            let modifiers: NSEvent.ModifierFlags = character == "#" ? .shift : []
            XCTAssertNil(
                typeKey(
                    keyEvent(keyCode, character, modifiers: modifiers),
                    into: editor, model: model, controller: controller
                )
            )
        }
        try await waitFor {
            editor.string == "Fix @work:demo %o:agent %sase: #plan"
                && controller.replayedKeyRouteCountForTesting == 5
        }
        XCTAssertTrue(panel.firstResponder === editor)
        let recordText = try String(contentsOf: record)
        let rewrites = recordText.components(separatedBy: .newlines)
            .filter { $0.hasPrefix("argv=capture-rewrite ") }
        XCTAssertEqual(nonCloseAliasRewriteCalls(in: recordText).count, 1)
        XCTAssertEqual(
            rewrites.filter { !$0.hasSuffix("-- xx") },
            ["argv=capture-rewrite --cursor 27 --format json -- Fix @work:demo %o:agent %sa"],
            rewrites.joined(separator: "\n")
        )
    }

    func testDelayedBobAndQueuedReturnDoNotSubmitAnEmptyRecipe() async throws {
        let temporary = FileManager.default.temporaryDirectory
            .appendingPathComponent("sase-directive-return-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let record = temporary.appendingPathComponent("bob.record")
        let (model, controller, editor, panel) = makeHostedEditor(
            "Fix @work:demo %o:agent %s", record: record, delayedRewrite: true)
        defer { panel.orderOut(nil) }

        XCTAssertNotNil(typeKey(keyEvent(0, "a"), into: editor, model: model, controller: controller))
        XCTAssertNil(typeKey(keyEvent(36, "\r"), into: editor, model: model, controller: controller))
        try await waitFor {
            editor.string == "Fix @work:demo %o:agent %sase: "
                && controller.replayedKeyRouteCountForTesting == 1
        }
        try await Task.sleep(for: .milliseconds(500))
        let writes = (try String(contentsOf: record)).components(separatedBy: .newlines)
            .filter { $0.hasPrefix("argv=capture --format json ") && !$0.contains("--dry-run") }
        XCTAssertTrue(writes.isEmpty, writes.joined(separator: "\n"))
    }

    private func makeEditor(_ draft: String) -> (CapturePanelModel, NSTextView) {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: fixtures.appendingPathComponent("fake-bob").path,
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            debounceNanoseconds: 0
        )
        let editor = NSTextView()
        editor.isEditable = true
        editor.allowsUndo = true
        editor.string = draft
        editor.setSelectedRange(NSRange(location: (draft as NSString).length, length: 0))
        model.plainDraft = draft
        model.applyNativeRewriteEdit = { edit in
            CapturePanelController.applySeparatorToggleInEditableTextView(
                edit, firstResponder: editor)
        }
        return (model, editor)
    }

    private func makeHostedEditor(
        _ draft: String,
        record: URL,
        delayedRewrite: Bool
    ) -> (CapturePanelModel, CapturePanelController, NSTextView, NSPanel) {
        var environment = [
            "HOME": "/tmp",
            "PATH": "/usr/bin:/bin",
            "FAKE_BOB_RECORD_PATH": record.path,
        ]
        if delayedRewrite {
            environment["FAKE_BOB_REWRITE_DELAY_SECONDS"] = "0.15"
        }
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: fixtures.appendingPathComponent("fake-bob").path,
                environment: environment
            ),
            debounceNanoseconds: 0
        )
        let controller = CapturePanelController(model: model)
        controller.typeAheadNow = { 0 }
        let panel = controller.makePanelIfNeeded()
        let editor = NSTextView()
        editor.isEditable = true
        editor.allowsUndo = true
        editor.string = draft
        editor.setSelectedRange(NSRange(location: (draft as NSString).length, length: 0))
        model.plainDraft = draft
        panel.contentView = editor
        XCTAssertTrue(panel.makeFirstResponder(editor))
        controller.replayedKeyForTesting = { event in
            editor.insertText(event.characters ?? "", replacementRange: editor.selectedRange())
            model.plainDraft = editor.string
            model.editorTextDidChange(cursorUTF8Offset: editor.string.utf8.count)
        }
        return (model, controller, editor, panel)
    }

    private func typeKey(
        _ event: NSEvent,
        into editor: NSTextView,
        model: CapturePanelModel,
        controller: CapturePanelController
    ) -> NSEvent? {
        guard let routed = controller.routeKeyDown(event) else {
            return nil
        }
        editor.insertText(routed.characters ?? "", replacementRange: editor.selectedRange())
        model.plainDraft = editor.string
        model.editorTextDidChange(cursorUTF8Offset: editor.string.utf8.count)
        return routed
    }

    private func keyEvent(
        _ keyCode: UInt16,
        _ characters: String,
        modifiers: NSEvent.ModifierFlags = []
    ) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: modifiers,
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: characters,
            charactersIgnoringModifiers: characters,
            isARepeat: false,
            keyCode: keyCode
        )!
    }

    private func typeShortcut(
        _ typed: String,
        into model: CapturePanelModel,
        editor: NSTextView
    ) async throws {
        let selection = editor.selectedRange()
        model.noteSaseDirectiveExpansionIntent(
            typed: typed, text: editor.string, selectedRange: selection, hasMarkedText: false)
        editor.insertText(typed, replacementRange: selection)
        model.plainDraft = editor.string
        model.editorTextDidChange(cursorUTF8Offset: editor.string.utf8.count)
        try await waitFor { editor.string == "Fix @work:demo %o:agent %sase: " }
    }

    private func typeContinuation(
        _ typed: String,
        into model: CapturePanelModel,
        editor: NSTextView
    ) throws {
        let text = editor.string
        XCTAssertEqual(
            model.saseDirectiveExpansionKeyAction(
                typed: typed, text: text, caretUTF8: text.utf8.count, canAbsorb: true
            ),
            .passThrough
        )
        editor.insertText(typed, replacementRange: editor.selectedRange())
        model.plainDraft = editor.string
        model.editorTextDidChange(cursorUTF8Offset: editor.string.utf8.count)
    }

    private func waitFor(
        timeout: Duration = .seconds(5),
        _ predicate: () -> Bool
    ) async throws {
        let deadline = ContinuousClock.now + timeout
        while !predicate() {
            guard ContinuousClock.now < deadline else {
                throw SaseLspError.timedOut("SASE directive expansion")
            }
            try await Task.sleep(for: .milliseconds(10))
        }
    }
}
