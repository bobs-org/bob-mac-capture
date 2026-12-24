import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// Router and live Bob wiring for the `hash_item_start` and general hash aliases.
/// Current bob types `#` for an item-start `/` and `%` for an item-start `\`.
/// `FAKE_BOB_GRAMMAR_59` replays a bob that typed `#` for `\` there, and
/// `FAKE_BOB_GRAMMAR_43_ITEM_START` one whose item-start `.` typed `#`.
@MainActor
final class CaptureHashAliasTests: XCTestCase {
    private func keyEvent(
        keyCode: UInt16,
        modifiers: NSEvent.ModifierFlags = [],
        characters: String = "",
        isRepeat: Bool = false,
        timestamp: TimeInterval = 0
    ) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: modifiers,
            timestamp: timestamp,
            windowNumber: 0,
            context: nil,
            characters: characters,
            charactersIgnoringModifiers: characters,
            isARepeat: isRepeat,
            keyCode: keyCode
        )!
    }

    private func backslashEvent(
        keyCode: UInt16 = 42,
        modifiers: NSEvent.ModifierFlags = [],
        isRepeat: Bool = false
    ) -> NSEvent {
        keyEvent(
            keyCode: keyCode,
            modifiers: modifiers,
            characters: "\\",
            isRepeat: isRepeat
        )
    }

    private func dotEvent(timestamp: TimeInterval = 0) -> NSEvent {
        keyEvent(keyCode: 47, characters: ".", timestamp: timestamp)
    }

    private func fakeBobPath() throws -> String {
        let source = URL(fileURLWithPath: #filePath)
        let packageRoot = source
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return packageRoot
            .appendingPathComponent("Tests/Fixtures/fake-bob")
            .path
    }

    private func makeHostedEditor(
        text: String = "",
        extraEnvironment: [String: String] = [:]
    ) throws -> (CapturePanelModel, CapturePanelController, NSTextView, NSPanel) {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        var environment = [
            "HOME": "/tmp",
            "PATH": "/usr/bin:/bin",
            "FAKE_BOB_RECORD_PATH": recordURL.path,
        ]
        environment.merge(extraEnvironment) { _, latest in latest }
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: environment
            ),
            debounceNanoseconds: 0
        )
        let controller = CapturePanelController(model: model)
        let panel = controller.makePanelIfNeeded()
        let textView = NSTextView()
        textView.isEditable = true
        textView.allowsUndo = true
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.string = text
        textView.setSelectedRange(NSRange(location: text.utf16.count, length: 0))
        model.plainDraft = text
        model.editorSelection = AttributedTextSelection(
            insertionPoint: model.attributedDraft.endIndex
        )
        panel.contentView = textView
        XCTAssertTrue(panel.makeFirstResponder(textView))
        return (model, controller, textView, panel)
    }

    private func syncEditorAfterInsert(model: CapturePanelModel, textView: NSTextView) {
        let text = textView.string
        let caretUTF8 =
            utf8Offset(in: text, utf16Offset: textView.selectedRange().location)
            ?? text.utf8.count
        model.plainDraft = text
        let index =
            attributedStringIndex(
                in: model.attributedDraft,
                utf8Offset: caretUTF8
            ) ?? model.attributedDraft.endIndex
        model.editorSelection = AttributedTextSelection(insertionPoint: index)
        model.editorTextDidChange(cursorUTF8Offset: caretUTF8)
    }

    private func typeBackslash(
        model: CapturePanelModel,
        controller: CapturePanelController,
        textView: NSTextView
    ) {
        XCTAssertNotNil(controller.routeKeyDown(backslashEvent()))
        textView.insertText("\\", replacementRange: textView.selectedRange())
        syncEditorAfterInsert(model: model, textView: textView)
    }

    private func typeSlash(
        model: CapturePanelModel,
        controller: CapturePanelController,
        textView: NSTextView
    ) {
        XCTAssertNotNil(controller.routeKeyDown(slashEvent()))
        textView.insertText("/", replacementRange: textView.selectedRange())
        syncEditorAfterInsert(model: model, textView: textView)
    }

    private func typeDot(
        model: CapturePanelModel,
        controller: CapturePanelController,
        textView: NSTextView,
        timestamp: TimeInterval = 0
    ) {
        XCTAssertNotNil(controller.routeKeyDown(dotEvent(timestamp: timestamp)))
        textView.insertText(".", replacementRange: textView.selectedRange())
        syncEditorAfterInsert(model: model, textView: textView)
    }

    private func typeText(
        _ text: String,
        controller: CapturePanelController,
        model: CapturePanelModel,
        textView: NSTextView
    ) {
        let event = keyEvent(keyCode: 0, characters: text)
        XCTAssertNotNil(controller.routeKeyDown(event))
        textView.insertText(text, replacementRange: textView.selectedRange())
        syncEditorAfterInsert(model: model, textView: textView)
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

    func testAliasHandoffSchedulesAnalysisWithoutDebounceGap() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let textView = NSTextView()
        textView.isEditable = true
        textView.string = ""
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "FAKE_BOB_RECORD_PATH": recordURL.path,
                ]
            ),
            debounceNanoseconds: 9_000_000_000
        )
        model.applyNativeRewriteEdit = { edit in
            CapturePanelController.applySeparatorToggleInEditableTextView(
                edit,
                firstResponder: textView
            )
        }
        CapturePanelController.noteSeparatorToggleIntentIfEligible(
            event: dotEvent(),
            firstResponder: textView,
            model: model,
            modalFieldActive: false
        )
        textView.insertText(".", replacementRange: textView.selectedRange())
        model.plainDraft = textView.string
        model.editorTextDidChange(cursorUTF8Offset: 1)
        await waitUntil(timeout: 2) { model.latestParse?.input == "@" }

        XCTAssertEqual(model.plainDraft, "@")
        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture-rewrite --cursor 1 --format json -- ."))
        XCTAssertTrue(record.contains("argv=capture-parse --format json -- @"))
    }

    func testGrammar43ItemStartKeepsDotHashAndLiteralBackslash() async throws {
        let grammar43 = [
            "FAKE_BOB_TASK_TYPE_CHOOSER": "1",
            "FAKE_BOB_GRAMMAR_43_ITEM_START": "1",
        ]
        let (dotModel, dotController, dotView, dotPanel) = try makeHostedEditor(
            extraEnvironment: grammar43
        )
        defer { dotPanel.orderOut(nil) }
        typeDot(model: dotModel, controller: dotController, textView: dotView)
        await waitUntil {
            dotModel.hashItemStartOpenerRestorable
                && dotModel.hashItemStartRestoreArm != nil
        }
        XCTAssertEqual(dotView.string, "#")
        XCTAssertEqual(dotModel.hashItemStartRestoreArm?.key, ".")

        let (slashModel, slashController, slashView, slashPanel) = try makeHostedEditor(
            extraEnvironment: grammar43
        )
        defer { slashPanel.orderOut(nil) }
        typeBackslash(model: slashModel, controller: slashController, textView: slashView)
        try await Task.sleep(nanoseconds: 150_000_000)
        XCTAssertEqual(slashView.string, "\\")
        XCTAssertNil(slashModel.hashAliasLiteralArm)
        XCTAssertNil(slashModel.hashItemStartRestoreArm)
    }

    func testBlankDraftBackslashUsesBobRewriteAndDoubleTap() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let textView = NSTextView()
        textView.isEditable = true
        textView.string = ""
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "FAKE_BOB_RECORD_PATH": recordURL.path,
                    "FAKE_BOB_TASK_TYPE_CHOOSER": "1",
                ]
            ),
            debounceNanoseconds: 0
        )
        model.applyNativeRewriteEdit = { edit in
            CapturePanelController.applySeparatorToggleInEditableTextView(
                edit,
                firstResponder: textView
            )
        }
        CapturePanelController.noteSeparatorToggleIntentIfEligible(
            event: backslashEvent(),
            firstResponder: textView,
            model: model,
            modalFieldActive: false
        )
        textView.insertText("\\", replacementRange: textView.selectedRange())
        model.plainDraft = textView.string
        model.editorTextDidChange(cursorUTF8Offset: 1)
        await waitUntil { textView.string == "%" && model.hashAliasLiteralArm != nil }

        let record = try String(contentsOf: recordURL)
        XCTAssertTrue(record.contains("argv=capture-rewrite --cursor 1 --format json -- \\"))
        XCTAssertEqual(model.plainDraft, "%")
        let arm = try XCTUnwrap(model.takeHashAliasLiteralArm())
        XCTAssertTrue(model.replaceHashAliasWithLiteralKey(arm))
        XCTAssertEqual(textView.string, "\\")
        XCTAssertEqual(model.plainDraft, "\\")
        textView.insertText("#fix", replacementRange: textView.selectedRange())
        model.plainDraft = textView.string
        XCTAssertEqual(textView.string, "\\#fix")
        XCTAssertEqual(model.plainDraft, "\\#fix")
    }

    func testItemStartSlashOpensTypeMenuWithRestoreAndLiteralArms() async throws {
        let (model, controller, textView, panel) = try makeHostedEditor(
            extraEnvironment: ["FAKE_BOB_TASK_TYPE_CHOOSER": "1"]
        )
        defer { panel.orderOut(nil) }
        typeSlash(model: model, controller: controller, textView: textView)
        await waitUntil {
            model.hashItemStartOpenerRestorable
                && model.hashItemStartRestoreArm != nil
        }
        XCTAssertEqual(textView.string, "#")
        XCTAssertEqual(model.completionResponse?.context, "task_type")
        XCTAssertEqual(model.hashItemStartRestoreArm?.key, "/")
        XCTAssertEqual(model.hashAliasLiteralArm?.key, "/")
        XCTAssertEqual(model.hashAliasLiteralArm?.sigil, "#")
        XCTAssertFalse(model.relationEqualsOpenerRestorable)

        textView.undoManager?.undo()
        XCTAssertEqual(textView.string, "/", "Undo restores the typed slash")
    }

    func testLaterItemStartSlashOpensTypeMenu() async throws {
        let prefix = "☕ Buy milk\n\n"
        let (model, controller, textView, panel) = try makeHostedEditor(
            text: prefix,
            extraEnvironment: ["FAKE_BOB_TASK_TYPE_CHOOSER": "1"]
        )
        defer { panel.orderOut(nil) }
        typeSlash(model: model, controller: controller, textView: textView)
        await waitUntil {
            model.hashItemStartOpenerRestorable
                && model.hashItemStartRestoreArm != nil
        }
        XCTAssertEqual(textView.string, prefix + "#")
        XCTAssertEqual(model.completionResponse?.context, "task_type")
        XCTAssertEqual(model.hashItemStartRestoreArm?.key, "/")
    }

    func testItemStartSlashPreservesSeparatedTitleSuffix() async throws {
        let (model, controller, textView, panel) = try makeHostedEditor(
            text: " stranded",
            extraEnvironment: ["FAKE_BOB_TASK_TYPE_CHOOSER": "1"]
        )
        defer { panel.orderOut(nil) }
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        model.editorSelection = AttributedTextSelection(
            insertionPoint: model.attributedDraft.startIndex
        )

        typeSlash(model: model, controller: controller, textView: textView)
        await waitUntil { model.completionResponse?.context == "task_type" }

        XCTAssertEqual(textView.string, "# stranded")
        XCTAssertEqual(model.plainDraft, "# stranded")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 1, length: 0))
        XCTAssertEqual(model.hashItemStartRestoreArm?.key, "/")
    }

    func testItemStartRestoreSpaceEscapeAndCtrlBracketUseOneNativeEdit() async throws {
        let restoreKeys: [(String, NSEvent, String)] = [
            ("space", keyEvent(keyCode: 49, characters: " "), "/ "),
            ("escape", keyEvent(keyCode: 53), "/"),
            (
                "ctrl bracket",
                keyEvent(keyCode: 33, modifiers: .control, characters: "["),
                "/"
            ),
        ]
        for (name, event, expected) in restoreKeys {
            let (model, controller, textView, panel) = try makeHostedEditor(
                extraEnvironment: ["FAKE_BOB_TASK_TYPE_CHOOSER": "1"]
            )
            defer { panel.orderOut(nil) }
            typeSlash(model: model, controller: controller, textView: textView)
            await waitUntil {
                model.hashItemStartOpenerRestorable
                    && model.hashItemStartRestoreArm != nil
            }
            XCTAssertEqual(textView.string, "#", name)
            XCTAssertEqual(model.hashItemStartRestoreArm?.key, "/", name)

            XCTAssertNil(controller.routeKeyDown(event), name)
            XCTAssertEqual(textView.string, expected, name)
            XCTAssertEqual(model.plainDraft, expected, name)
            XCTAssertNil(model.completionResponse, name)
            XCTAssertNil(model.hashItemStartRestoreArm, name)
            XCTAssertEqual(
                textView.selectedRange(),
                NSRange(location: expected.utf16.count, length: 0),
                name
            )

            textView.undoManager?.undo()
            XCTAssertEqual(textView.string, "#", "restoration is one native undo: \(name)")
        }
    }

    func testItemStartSecondSlashLeavesOneLiteralAfterReply() async throws {
        let (model, controller, textView, panel) = try makeHostedEditor(
            extraEnvironment: ["FAKE_BOB_TASK_TYPE_CHOOSER": "1"]
        )
        defer { panel.orderOut(nil) }
        typeSlash(model: model, controller: controller, textView: textView)
        await waitUntil {
            model.hashItemStartOpenerRestorable
                && model.hashAliasLiteralArm?.sigil == "#"
        }

        XCTAssertNil(controller.routeKeyDown(slashEvent()))
        XCTAssertEqual(textView.string, "/")
        XCTAssertEqual(model.plainDraft, "/")
        XCTAssertFalse(model.completionVisible)
        XCTAssertNil(model.hashAliasLiteralArm)
        XCTAssertNil(model.hashItemStartRestoreArm)
    }

    func testItemStartFastDoubleSlashBeforeReplyCollapsesToOne() async throws {
        let (model, controller, textView, panel) = try makeHostedEditor(
            extraEnvironment: [
                "FAKE_BOB_REWRITE_DELAY_SECONDS": "0.4",
                "FAKE_BOB_TASK_TYPE_CHOOSER": "1",
            ]
        )
        defer { panel.orderOut(nil) }
        typeSlash(model: model, controller: controller, textView: textView)
        XCTAssertEqual(textView.string, "/")
        typeSlash(model: model, controller: controller, textView: textView)
        XCTAssertEqual(textView.string, "//")

        // The probe re-asks Bob about the first slash; its `#` answer
        // collapses the pair to one literal `/` without opening the type menu.
        await waitUntil { textView.string == "/" && model.hashAliasProbe == nil }
        XCTAssertFalse(model.completionVisible)
        XCTAssertNil(model.hashAliasLiteralArm)
        XCTAssertNil(model.hashItemStartRestoreArm)

        textView.undoManager?.undo()
        XCTAssertEqual(textView.string, "//")
    }

    func testItemStartRestoreSurvivesMenuNavigationAndHandlesLaterUnicodeItem() async throws {
        let prefix = "☕ Buy milk\n\n"
        let (model, controller, textView, panel) = try makeHostedEditor(
            text: prefix,
            extraEnvironment: ["FAKE_BOB_TASK_TYPE_CHOOSER": "1"]
        )
        defer { panel.orderOut(nil) }
        typeSlash(model: model, controller: controller, textView: textView)
        await waitUntil {
            model.hashItemStartOpenerRestorable
                && model.hashItemStartRestoreArm != nil
        }
        let arm = try XCTUnwrap(model.hashItemStartRestoreArm)
        XCTAssertGreaterThan(arm.hashRangeUTF8.start, arm.hashRangeUTF16.location)
        XCTAssertNil(controller.routeKeyDown(keyEvent(keyCode: 125)))
        XCTAssertNotNil(model.hashItemStartRestoreArm)
        XCTAssertNil(controller.routeKeyDown(keyEvent(keyCode: 53)))
        XCTAssertEqual(textView.string, prefix + "/")
        XCTAssertEqual(
            textView.selectedRange(),
            NSRange(location: textView.string.utf16.count, length: 0)
        )
    }

    func testItemStartRestoreInvalidatesOnQueryCaretMoveAndNativeRefusal() async throws {
        do {
            let (model, controller, textView, panel) = try makeHostedEditor(
                extraEnvironment: ["FAKE_BOB_TASK_TYPE_CHOOSER": "1"]
            )
            defer { panel.orderOut(nil) }
            typeSlash(model: model, controller: controller, textView: textView)
            await waitUntil { model.hashItemStartOpenerRestorable }
            typeText("f", controller: controller, model: model, textView: textView)
            await waitUntil {
                model.completionVisible && model.completionResponse?.query == "f"
            }
            XCTAssertNil(model.hashItemStartRestoreArm)
            XCTAssertEqual(textView.string, "#f")
            XCTAssertNil(controller.routeKeyDown(keyEvent(keyCode: 53)))
            XCTAssertEqual(textView.string, "#f")
        }

        do {
            let (model, controller, textView, panel) = try makeHostedEditor(
                extraEnvironment: ["FAKE_BOB_TASK_TYPE_CHOOSER": "1"]
            )
            defer { panel.orderOut(nil) }
            typeSlash(model: model, controller: controller, textView: textView)
            await waitUntil { model.hashItemStartOpenerRestorable }
            textView.setSelectedRange(NSRange(location: 0, length: 0))
            XCTAssertNotNil(controller.routeKeyDown(keyEvent(keyCode: 49, characters: " ")))
            XCTAssertNil(model.hashItemStartRestoreArm)
            XCTAssertEqual(textView.string, "#")
        }

        do {
            let (model, controller, textView, panel) = try makeHostedEditor(
                extraEnvironment: ["FAKE_BOB_TASK_TYPE_CHOOSER": "1"]
            )
            defer { panel.orderOut(nil) }
            typeSlash(model: model, controller: controller, textView: textView)
            await waitUntil { model.hashItemStartOpenerRestorable }
            model.applyNativeRewriteEdit = { _ in false }
            XCTAssertNotNil(controller.routeKeyDown(keyEvent(keyCode: 49, characters: " ")))
            XCTAssertEqual(textView.string, "#")
            XCTAssertEqual(model.plainDraft, "#")
            XCTAssertTrue(model.completionVisible)
            XCTAssertNil(model.hashItemStartRestoreArm)
        }
    }

    func testItemStartRestoreYieldsToMarkedTextAndModalDispatch() async throws {
        do {
            let (model, controller, textView, panel) = try makeHostedEditor(
                extraEnvironment: ["FAKE_BOB_TASK_TYPE_CHOOSER": "1"]
            )
            defer { panel.orderOut(nil) }
            typeSlash(model: model, controller: controller, textView: textView)
            await waitUntil { model.hashItemStartOpenerRestorable }
            textView.setMarkedText(
                "x",
                selectedRange: NSRange(location: 1, length: 0),
                replacementRange: textView.selectedRange()
            )
            XCTAssertTrue(textView.hasMarkedText())
            XCTAssertNotNil(controller.routeKeyDown(keyEvent(keyCode: 53)))
            XCTAssertEqual(textView.string, "#x")
            XCTAssertNil(model.hashItemStartRestoreArm)
        }

        do {
            let (model, controller, textView, panel) = try makeHostedEditor(
                extraEnvironment: ["FAKE_BOB_TASK_TYPE_CHOOSER": "1"]
            )
            defer { panel.orderOut(nil) }
            typeSlash(model: model, controller: controller, textView: textView)
            await waitUntil { model.hashItemStartOpenerRestorable }
            model.isStashPickerPresented = true
            _ = controller.routeKeyDown(keyEvent(keyCode: 49, characters: " "))
            XCTAssertEqual(textView.string, "#")
            XCTAssertNil(model.hashItemStartRestoreArm)
            XCTAssertTrue(model.isStashPickerPresented)
        }
    }

    func testItemStartRestoreLeavesQAsCompletionQueryText() async throws {
        let (model, controller, textView, panel) = try makeHostedEditor(
            extraEnvironment: ["FAKE_BOB_TASK_TYPE_CHOOSER": "1"]
        )
        defer { panel.orderOut(nil) }
        typeSlash(model: model, controller: controller, textView: textView)
        await waitUntil { model.hashItemStartOpenerRestorable }
        typeText("q", controller: controller, model: model, textView: textView)
        await waitUntil {
            model.completionVisible && model.completionResponse?.query == "q"
        }
        XCTAssertEqual(textView.string, "#q")
        XCTAssertNil(model.hashItemStartRestoreArm)
        _ = controller.routeKeyDown(keyEvent(keyCode: 53))
        XCTAssertEqual(textView.string, "#q")
    }

    func testItemStartRestoreArmDoesNotApplyToDirectHashOrOldBob() async throws {
        do {
            let (model, controller, textView, panel) = try makeHostedEditor(
                extraEnvironment: ["FAKE_BOB_TASK_TYPE_CHOOSER": "1"]
            )
            defer { panel.orderOut(nil) }
            typeText("#", controller: controller, model: model, textView: textView)
            await waitUntil { model.completionVisible }
            XCTAssertNil(model.hashItemStartRestoreArm)
        }

        do {
            let (model, _, textView, panel) = try makeHostedEditor()
            defer { panel.orderOut(nil) }
            textView.insertText("#", replacementRange: textView.selectedRange())
            model.plainDraft = textView.string
            model.editorSelection = AttributedTextSelection(
                insertionPoint: model.attributedDraft.endIndex
            )
            model.editorTextDidChange(cursorUTF8Offset: 1)
            XCTAssertNil(model.hashItemStartRestoreArm)
        }

        do {
            let (model, controller, textView, panel) = try makeHostedEditor(
                extraEnvironment: ["FAKE_BOB_REWRITE_DOT_ITEM_START_UNCHANGED": "1"]
            )
            defer { panel.orderOut(nil) }
            typeDot(model: model, controller: controller, textView: textView)
            try await Task.sleep(nanoseconds: 150_000_000)
            XCTAssertEqual(textView.string, ".")
            XCTAssertNil(model.hashItemStartRestoreArm)
            XCTAssertNil(model.equalsGestureArm)
        }
    }

    func testStaleItemStartRewriteReplyCannotArmRestoration() async throws {
        let (model, controller, textView, panel) = try makeHostedEditor(
            extraEnvironment: [
                "FAKE_BOB_REWRITE_DELAY_SECONDS": "0.15",
                "FAKE_BOB_TASK_TYPE_CHOOSER": "1",
            ]
        )
        defer { panel.orderOut(nil) }
        typeSlash(model: model, controller: controller, textView: textView)
        typeText("f", controller: controller, model: model, textView: textView)
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(textView.string, "/f")
        XCTAssertEqual(model.plainDraft, "/f")
        XCTAssertNil(model.hashItemStartRestoreArm)
    }

    func testTypedSlashThenTypeLeadAcceptanceCannotBeRestoredOver() async throws {
        let (model, controller, textView, panel) = try makeHostedEditor(
            extraEnvironment: ["FAKE_BOB_TASK_TYPE_CHOOSER": "1"]
        )
        defer { panel.orderOut(nil) }
        typeSlash(model: model, controller: controller, textView: textView)
        await waitUntil { model.hashItemStartOpenerRestorable }
        typeText("f", controller: controller, model: model, textView: textView)
        await waitUntil {
            model.completionVisible && model.completionResponse?.query == "f"
        }

        let lead = CaptureTaskTypeLead(
            text: "Fix",
            insertAt: 5,
            insertion: "Fix ",
            cursorAfter: 9
        )
        let candidate = CaptureCompletionCandidate(
            replacement: "#fix ",
            cursorAfter: 5,
            name: "FIX",
            origin: "configured",
            key: "fix",
            effect: "set",
            lead: lead
        )
        model.completionResponse = CaptureCompletionResponse(
            ok: true,
            cursor: 2,
            replacement: CaptureRange(start: 0, end: 2),
            context: "task_type",
            candidates: [candidate],
            query: "f",
            subject: "new"
        )
        model.selectedCompletionIndex = 0
        model.setCompletionDraftSnapshotForTests("#f")
        XCTAssertNil(controller.routeKeyDown(keyEvent(keyCode: 48, characters: "\t")))
        XCTAssertEqual(textView.string, "#fix Fix ")
        XCTAssertNil(model.hashItemStartRestoreArm)
    }

    func testItemStartBackslashOpensTheDirectiveMenuWithOnlyALiteralArm() async throws {
        for prefix in ["", "☕ Buy milk\n\n"] {
            let (model, controller, textView, panel) = try makeHostedEditor(text: prefix)
            defer { panel.orderOut(nil) }
            typeBackslash(model: model, controller: controller, textView: textView)
            await waitUntil {
                model.completionVisible && model.completionResponse?.context == "directive"
            }
            XCTAssertEqual(textView.string, prefix + "%")
            XCTAssertEqual(model.plainDraft, prefix + "%")
            XCTAssertEqual(model.hashAliasLiteralArm?.key, "\\")
            XCTAssertEqual(model.hashAliasLiteralArm?.sigil, "%")
            XCTAssertNil(model.hashItemStartRestoreArm)

            _ = controller.routeKeyDown(keyEvent(keyCode: 53))
            XCTAssertEqual(textView.string, prefix + "%", "Escape only closes the menu")
            XCTAssertFalse(model.completionVisible)
            textView.undoManager?.undo()
            XCTAssertEqual(textView.string, prefix + "\\", "Undo restores the typed backslash")
        }
    }

    func testItemStartBackslashKeepsSeparatedTitleText() async throws {
        let (model, controller, textView, panel) = try makeHostedEditor(text: " stranded")
        defer { panel.orderOut(nil) }
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        model.editorSelection = AttributedTextSelection(
            insertionPoint: model.attributedDraft.startIndex
        )
        typeBackslash(model: model, controller: controller, textView: textView)
        await waitUntil { model.hashAliasLiteralArm?.sigil == "%" }
        XCTAssertEqual(textView.string, "% stranded")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 1, length: 0))
    }

    func testOlderBobItemStartBackslashStillRestoresTheEchoedKey() async throws {
        let grammar59 = [
            "FAKE_BOB_TASK_TYPE_CHOOSER": "1",
            "FAKE_BOB_GRAMMAR_59": "1",
        ]
        let (model, controller, textView, panel) = try makeHostedEditor(
            extraEnvironment: grammar59
        )
        defer { panel.orderOut(nil) }
        typeBackslash(model: model, controller: controller, textView: textView)
        await waitUntil { model.hashItemStartOpenerRestorable }
        XCTAssertEqual(textView.string, "#")
        XCTAssertEqual(model.hashItemStartRestoreArm?.key, "\\")
        XCTAssertNil(controller.routeKeyDown(keyEvent(keyCode: 53)))
        XCTAssertEqual(textView.string, "\\")

        let (slashModel, slashController, slashView, slashPanel) = try makeHostedEditor(
            extraEnvironment: grammar59
        )
        defer { slashPanel.orderOut(nil) }
        typeSlash(model: slashModel, controller: slashController, textView: slashView)
        await waitUntil { slashModel.latestParse?.input == "/" }
        try await Task.sleep(nanoseconds: 150_000_000)
        XCTAssertEqual(slashView.string, "/")
        XCTAssertNil(slashModel.hashAliasLiteralArm)
        XCTAssertNil(slashModel.hashItemStartRestoreArm)
        XCTAssertFalse(slashModel.pickerVisible)
    }

    // MARK: - Hash alias double-tap

    func testHashAliasArmedTypesLiteral() {
        let router = CaptureKeyCommandRouter()
        XCTAssertEqual(
            router.command(
                for: backslashEvent(),
                context: CaptureKeyRoutingContext(hashAliasLiteralKey: "\\")
            ),
            .typeLiteralForHashAlias
        )
    }

    func testItemStartHashRestoreRoutesSpaceEscapeAndCtrlBracket() {
        let router = CaptureKeyCommandRouter()
        let context = CaptureKeyRoutingContext(hashItemStartRestoreArmed: true)
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 49, characters: " "),
                context: context
            ),
            .restoreHashItemStartOpener(" ")
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 53), context: context),
            .restoreHashItemStartOpener("")
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 33, modifiers: .control, characters: "["),
                context: context
            ),
            .restoreHashItemStartOpener("")
        )
        XCTAssertNil(
            router.command(
                for: keyEvent(keyCode: 12, characters: "q"),
                context: context
            )
        )
    }

    func testItemStartDotHashKeysHaveOneOwnerEach() {
        // Grammar-43 bob's item-start `.` → `#` arms both records: the fast
        // second `.` belongs to the opener gesture, Space/Escape/Ctrl-[ to
        // the restore. Current bob uses `/` for that `#` alias instead.
        let router = CaptureKeyCommandRouter()
        let context = CaptureKeyRoutingContext(
            hashItemStartRestoreArmed: true,
            relationEqualsOpenerArmed: false,
            equalsGestureFastSecond: true,
            equalsGestureFastSecondKey: "."
        )
        XCTAssertEqual(
            router.command(for: dotEvent(timestamp: 1.1), context: context),
            .undoEqualsGestureAndTypeLiteral
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 49, characters: " "), context: context),
            .restoreHashItemStartOpener(" ")
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 53), context: context),
            .restoreHashItemStartOpener("")
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 33, modifiers: .control, characters: "["),
                context: context
            ),
            .restoreHashItemStartOpener("")
        )
    }

    func testItemStartHashRestoreYieldsToMarkedTextAndModals() {
        let router = CaptureKeyCommandRouter()
        let escape = keyEvent(keyCode: 53)
        XCTAssertNotEqual(
            router.command(
                for: escape,
                context: CaptureKeyRoutingContext(
                    hashItemStartRestoreArmed: true,
                    editorHasMarkedText: true
                )
            ),
            .restoreHashItemStartOpener("")
        )
        XCTAssertNotEqual(
            router.command(
                for: escape,
                context: CaptureKeyRoutingContext(
                    stashPickerVisible: true,
                    stashEntryCount: 1,
                    hashItemStartRestoreArmed: true
                )
            ),
            .restoreHashItemStartOpener("")
        )
    }

    func testHashAliasArmedRepeatIsConsumed() {
        let router = CaptureKeyCommandRouter()
        XCTAssertEqual(
            router.command(
                for: backslashEvent(isRepeat: true),
                context: CaptureKeyRoutingContext(hashAliasLiteralKey: "\\")
            ),
            .consumeKey
        )
        XCTAssertEqual(
            router.command(
                for: backslashEvent(),
                context: CaptureKeyRoutingContext(
                    keyIsRepeat: true,
                    hashAliasLiteralKey: "\\"
                )
            ),
            .consumeKey
        )
    }

    func testHashAliasArmedWithMarkedTextIsNil() {
        let router = CaptureKeyCommandRouter()
        XCTAssertNil(
            router.command(
                for: backslashEvent(),
                context: CaptureKeyRoutingContext(
                    hashAliasLiteralKey: "\\",
                    editorHasMarkedText: true
                )
            )
        )
    }

    func testHashAliasArmedCommandBackslashOpensToday() {
        let router = CaptureKeyCommandRouter()
        XCTAssertEqual(
            router.command(
                for: backslashEvent(modifiers: .command),
                context: CaptureKeyRoutingContext(hashAliasLiteralKey: "\\")
            ),
            .openTodayPomodoro
        )
    }

    func testPendingBackslashBeforeReplyReasks() {
        let router = CaptureKeyCommandRouter()
        XCTAssertEqual(
            router.command(
                for: backslashEvent(),
                context: CaptureKeyRoutingContext(hashAliasReplyPendingKey: "\\")
            ),
            .typeKeyBeforeHashAliasReply
        )
    }

    func testPendingRepeatStaysNative() {
        let router = CaptureKeyCommandRouter()
        XCTAssertNil(
            router.command(
                for: backslashEvent(isRepeat: true),
                context: CaptureKeyRoutingContext(hashAliasReplyPendingKey: "\\")
            )
        )
        XCTAssertNil(
            router.command(
                for: backslashEvent(),
                context: CaptureKeyRoutingContext(
                    keyIsRepeat: true,
                    hashAliasReplyPendingKey: "\\"
                )
            )
        )
    }

    func testArmedBeatsPending() {
        let router = CaptureKeyCommandRouter()
        XCTAssertEqual(
            router.command(
                for: backslashEvent(),
                context: CaptureKeyRoutingContext(
                    hashAliasLiteralKey: "\\",
                    hashAliasReplyPendingKey: "\\"
                )
            ),
            .typeLiteralForHashAlias
        )
    }

    func testPendingWithMarkedTextIsNil() {
        let router = CaptureKeyCommandRouter()
        XCTAssertNil(
            router.command(
                for: backslashEvent(),
                context: CaptureKeyRoutingContext(
                    hashAliasReplyPendingKey: "\\",
                    editorHasMarkedText: true
                )
            )
        )
    }

    func testPendingCommandBackslashOpensToday() {
        let router = CaptureKeyCommandRouter()
        XCTAssertEqual(
            router.command(
                for: backslashEvent(modifiers: .command),
                context: CaptureKeyRoutingContext(hashAliasReplyPendingKey: "\\")
            ),
            .openTodayPomodoro
        )
    }

    func testUnarmedBackslashIsNativeInBlankDraft() {
        let router = CaptureKeyCommandRouter()
        XCTAssertNil(
            router.command(for: backslashEvent(), context: CaptureKeyRoutingContext())
        )
        XCTAssertNil(
            router.command(
                for: backslashEvent(),
                context: CaptureKeyRoutingContext(draftIsBlank: true)
            )
        )
    }

    func testHashArmSetOnlyForHashAliasEdit() {
        let model = CapturePanelModel()
        XCTAssertNil(model.hashAliasLiteralArm)
        model.hashAliasLiteralArm = CaptureHashAliasArm(
            key: "\\",
            sigil: "#",
            draft: "jot idea #",
            hashUTF8: 9,
            caretUTF8: 10,
            caretUTF16: 10,
            hashUTF16Range: NSRange(location: 9, length: 1)
        )
        XCTAssertNotNil(model.takeHashAliasLiteralArm())
        XCTAssertNil(model.hashAliasLiteralArm)
        model.hashAliasLiteralArm = CaptureHashAliasArm(
            key: "\\",
            sigil: "#",
            draft: "jot idea #",
            hashUTF8: 9,
            caretUTF8: 10,
            caretUTF16: 10,
            hashUTF16Range: NSRange(location: 9, length: 1)
        )
        model.prepareForDismissal()
        XCTAssertNil(model.hashAliasLiteralArm)
    }

    func testStaleHashArmIsInert() {
        let model = CapturePanelModel()
        let textView = NSTextView()
        textView.isEditable = true
        textView.string = "jot idea #b"
        textView.setSelectedRange(NSRange(location: 11, length: 0))
        model.applyNativeRewriteEdit = { edit in
            CapturePanelController.applySeparatorToggleInEditableTextView(
                edit,
                firstResponder: textView
            )
        }
        let arm = CaptureHashAliasArm(
            key: "\\",
            sigil: "#",
            draft: "jot idea #",
            hashUTF8: 9,
            caretUTF8: 10,
            caretUTF16: 10,
            hashUTF16Range: NSRange(location: 9, length: 1)
        )
        XCTAssertFalse(model.replaceHashAliasWithLiteralKey(arm))
        XCTAssertEqual(textView.string, "jot idea #b")
    }

    func testHashAliasArmWithoutNativeBridgeIsInert() {
        let model = CapturePanelModel()
        let arm = CaptureHashAliasArm(
            key: "\\",
            sigil: "#",
            draft: "jot idea #",
            hashUTF8: 9,
            caretUTF8: 10,
            caretUTF16: 10,
            hashUTF16Range: NSRange(location: 9, length: 1)
        )
        XCTAssertFalse(model.replaceHashAliasWithLiteralKey(arm))
    }

    // MARK: - Slash hash alias, router and model units

    private func slashEvent(
        keyCode: UInt16 = 44,
        modifiers: NSEvent.ModifierFlags = [],
        isRepeat: Bool = false
    ) -> NSEvent {
        keyEvent(
            keyCode: keyCode,
            modifiers: modifiers,
            characters: "/",
            isRepeat: isRepeat
        )
    }

    func testSlashArmedTypesLiteral() {
        let router = CaptureKeyCommandRouter()
        XCTAssertEqual(
            router.command(
                for: slashEvent(),
                context: CaptureKeyRoutingContext(hashAliasLiteralKey: "/")
            ),
            .typeLiteralForHashAlias
        )
    }

    func testSlashMatchesByCharactersNotKeyCode() {
        let router = CaptureKeyCommandRouter()
        let context = CaptureKeyRoutingContext(hashAliasLiteralKey: "/")
        XCTAssertEqual(
            router.command(for: slashEvent(keyCode: 50), context: context),
            .typeLiteralForHashAlias
        )
        XCTAssertEqual(
            router.command(
                for: slashEvent(modifiers: .option),
                context: context
            ),
            .typeLiteralForHashAlias
        )
        XCTAssertEqual(
            router.command(
                for: slashEvent(modifiers: .shift),
                context: context
            ),
            .typeLiteralForHashAlias
        )
    }

    func testSlashArmedRepeatIsConsumed() {
        let router = CaptureKeyCommandRouter()
        XCTAssertEqual(
            router.command(
                for: slashEvent(isRepeat: true),
                context: CaptureKeyRoutingContext(hashAliasLiteralKey: "/")
            ),
            .consumeKey
        )
        XCTAssertEqual(
            router.command(
                for: slashEvent(),
                context: CaptureKeyRoutingContext(
                    keyIsRepeat: true,
                    hashAliasLiteralKey: "/"
                )
            ),
            .consumeKey
        )
    }

    func testSlashArmedWithMarkedTextIsNil() {
        let router = CaptureKeyCommandRouter()
        XCTAssertNil(
            router.command(
                for: slashEvent(),
                context: CaptureKeyRoutingContext(
                    hashAliasLiteralKey: "/",
                    editorHasMarkedText: true
                )
            )
        )
    }

    func testMismatchedArmKeyIsNil() {
        let router = CaptureKeyCommandRouter()
        XCTAssertNil(
            router.command(
                for: slashEvent(),
                context: CaptureKeyRoutingContext(hashAliasLiteralKey: "\\")
            )
        )
        XCTAssertNil(
            router.command(
                for: backslashEvent(),
                context: CaptureKeyRoutingContext(hashAliasLiteralKey: "/")
            )
        )
    }

    func testSlashPendingReasks() {
        let router = CaptureKeyCommandRouter()
        XCTAssertEqual(
            router.command(
                for: slashEvent(),
                context: CaptureKeyRoutingContext(hashAliasReplyPendingKey: "/")
            ),
            .typeKeyBeforeHashAliasReply
        )
    }

    func testSlashPendingRepeatStaysNative() {
        let router = CaptureKeyCommandRouter()
        XCTAssertNil(
            router.command(
                for: slashEvent(isRepeat: true),
                context: CaptureKeyRoutingContext(hashAliasReplyPendingKey: "/")
            )
        )
        XCTAssertNil(
            router.command(
                for: slashEvent(),
                context: CaptureKeyRoutingContext(
                    keyIsRepeat: true,
                    hashAliasReplyPendingKey: "/"
                )
            )
        )
    }

    func testSlashPendingMismatchedKeyIsNil() {
        let router = CaptureKeyCommandRouter()
        XCTAssertNil(
            router.command(
                for: slashEvent(),
                context: CaptureKeyRoutingContext(hashAliasReplyPendingKey: "\\")
            )
        )
        XCTAssertNil(
            router.command(
                for: backslashEvent(),
                context: CaptureKeyRoutingContext(hashAliasReplyPendingKey: "/")
            )
        )
    }

    func testSlashArmedBeatsPending() {
        let router = CaptureKeyCommandRouter()
        XCTAssertEqual(
            router.command(
                for: slashEvent(),
                context: CaptureKeyRoutingContext(
                    hashAliasLiteralKey: "/",
                    hashAliasReplyPendingKey: "/"
                )
            ),
            .typeLiteralForHashAlias
        )
    }

    func testSlashPendingMarkedTextCommandControlAreNil() {
        let router = CaptureKeyCommandRouter()
        XCTAssertNil(
            router.command(
                for: slashEvent(),
                context: CaptureKeyRoutingContext(
                    hashAliasReplyPendingKey: "/",
                    editorHasMarkedText: true
                )
            )
        )
        XCTAssertNil(
            router.command(
                for: slashEvent(modifiers: .command),
                context: CaptureKeyRoutingContext(hashAliasReplyPendingKey: "/")
            )
        )
        XCTAssertNil(
            router.command(
                for: slashEvent(modifiers: .control),
                context: CaptureKeyRoutingContext(hashAliasReplyPendingKey: "/")
            )
        )
    }

    func testBlankDraftSlashIsNative() {
        let router = CaptureKeyCommandRouter()
        XCTAssertNil(
            router.command(
                for: slashEvent(),
                context: CaptureKeyRoutingContext(draftIsBlank: true)
            )
        )
    }

    func testSimilarRowSlashStillOpens() {
        let router = CaptureKeyCommandRouter()
        XCTAssertEqual(
            router.command(
                for: slashEvent(),
                context: CaptureKeyRoutingContext(similarRowFocused: true)
            ),
            .similarApply(.open)
        )
    }

    func testSlashArmKeyRoundTrip() {
        let model = CapturePanelModel()
        XCTAssertNil(model.hashAliasLiteralArm)
        model.hashAliasLiteralArm = CaptureHashAliasArm(
            key: "/",
            sigil: "#",
            draft: "jot idea #",
            hashUTF8: 9,
            caretUTF8: 10,
            caretUTF16: 10,
            hashUTF16Range: NSRange(location: 9, length: 1)
        )
        XCTAssertEqual(model.takeHashAliasLiteralArm()?.key, "/")
        XCTAssertNil(model.hashAliasLiteralArm)
    }

    func testNativeRewriteArmsSlashKeyOnlyForSlashHashEdit() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        let textView = NSTextView()
        textView.isEditable = true
        textView.string = "jot idea "
        textView.setSelectedRange(NSRange(location: 9, length: 0))
        model.applyNativeRewriteEdit = { edit in
            CapturePanelController.applySeparatorToggleInEditableTextView(
                edit,
                firstResponder: textView
            )
        }
        model.noteSeparatorToggleIntent(
            typed: "/",
            text: "jot idea ",
            selectedRange: NSRange(location: 9, length: 0)
        )
        textView.insertText("/", replacementRange: textView.selectedRange())
        model.plainDraft = textView.string
        model.editorTextDidChange(cursorUTF8Offset: 10)
        await waitUntil { model.hashAliasLiteralArm?.key == "/" }
        XCTAssertEqual(model.plainDraft, "jot idea #")
    }

    func testDotAliasNeverArms() async throws {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
            ]
        )
        let textView = NSTextView()
        textView.isEditable = true
        textView.string = "@file"
        textView.setSelectedRange(NSRange(location: 5, length: 0))
        model.applyNativeRewriteEdit = { edit in
            CapturePanelController.applySeparatorToggleInEditableTextView(
                edit,
                firstResponder: textView
            )
        }
        model.noteSeparatorToggleIntent(
            typed: ".",
            text: "@file",
            selectedRange: NSRange(location: 5, length: 0)
        )
        textView.insertText(".", replacementRange: textView.selectedRange())
        model.plainDraft = textView.string
        model.editorTextDidChange(cursorUTF8Offset: 6)
        await waitUntil { model.plainDraft == "@file^" }
        XCTAssertNil(model.hashAliasLiteralArm)
    }

    func testGluedSlashDraftsStayUnchanged() async throws {
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
        )
        let drafts = [
            "//", "\\\\", "jot idea //", "jot idea //x", "jot idea #/", "jot idea #\\",
        ]
        for draft in drafts {
            let response = try await client.captureRewrite(
                draft,
                cursor: draft.utf8.count
            )
            XCTAssertFalse(response.changed, draft)
            XCTAssertEqual(response.text, draft, draft)
        }
    }
}
