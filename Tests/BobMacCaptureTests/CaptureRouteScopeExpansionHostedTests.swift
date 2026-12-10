import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// Hosted route-scope (`@<digit>`) expansion: with `route_scope_expand:
/// unique`, Bob's `auto_apply` on a scoped `route` menu lands through the
/// same machinery as type expansion (one live typed key, own undo group,
/// Backspace peel, ⌘Z, armed Tab, Return grace, held Return) with no lead.
/// Album and prose rows then follow Bob's continuation into the record or
/// section menu; notebook rows absorb Bob's `overtype`. `fake-bob` serves
/// real fixtures from `Scripts/generate-route-scope-fixtures.sh` under
/// `FAKE_BOB_ROUTE_SCOPE=expand`.
@MainActor
final class CaptureRouteScopeExpansionHostedTests: XCTestCase {
    func testAlbumScopeExpandsAfterOneTypedKeyAndOpensTheRecordMenu() async throws {
        let hosted = try makeHostedEditor(draft: "@1")
        defer { hosted.panel.orderOut(nil) }

        typeKey("z", hosted)

        await waitUntil { hosted.model.plainDraft == "@sase_blog_zettel/" }
        XCTAssertEqual(hosted.textView.string, "@sase_blog_zettel/")
        XCTAssertEqual(hosted.textView.selectedRange(), NSRange(location: 18, length: 0))
        let arm = try XCTUnwrap(hosted.model.typeExpansionArmForTests())
        XCTAssertEqual(arm.context, "route")
        XCTAssertEqual(arm.literalDraft, "@1z")
        XCTAssertEqual(arm.peelText, "1")
        XCTAssertEqual(arm.peelRange, NSRange(location: 1, length: 17))
        XCTAssertEqual(arm.peeledDraft, "@1")
        XCTAssertNil(arm.lead)
        XCTAssertTrue(arm.continuesIntoMenu)
        XCTAssertEqual(arm.remainingOvertype, "")

        // Bob's continuation asks Bob (never the warm cache) at its cursor.
        await waitUntil { hosted.model.completionResponse?.context == "record_target" }
        XCTAssertEqual(hosted.model.plainDraft, "@sase_blog_zettel/")
        XCTAssertEqual(
            hosted.model.completionResponse?.candidates.first?.replacement,
            "@sase_blog_zettel/first"
        )
        XCTAssertTrue(
            hosted.record.contains(
                "argv=capture-complete --all-tasks --cursor 18 --format json -- @sase_blog_zettel/\n"
            ),
            hosted.record
        )
        XCTAssertTrue(hosted.writes.isEmpty, hosted.record)
    }

    func testTrailingAlbumExpansionUsesBobOffsets() async throws {
        let hosted = try makeHostedEditor(draft: "Title @1s")
        defer { hosted.panel.orderOut(nil) }

        typeKey("a", hosted)

        await waitUntil { hosted.model.plainDraft == "Title @sase_blog_zettel/" }
        XCTAssertEqual(hosted.textView.selectedRange(), NSRange(location: 24, length: 0))
        let arm = try XCTUnwrap(hosted.model.typeExpansionArmForTests())
        XCTAssertEqual(arm.literalDraft, "Title @1sa")
        XCTAssertEqual(arm.peeledDraft, "Title @1s")
        XCTAssertEqual(arm.peelCaretUTF16, 9)
        await waitUntil { hosted.model.completionResponse?.context == "record_target" }
    }

    func testProseExpansionInsertsSectionHashAndOpensTheSectionMenu() async throws {
        let hosted = try makeHostedEditor(draft: "@3")
        defer { hosted.panel.orderOut(nil) }

        typeKey("s", hosted)

        await waitUntil { hosted.model.plainDraft == "@sase_blog_contents#" }
        XCTAssertEqual(hosted.textView.selectedRange(), NSRange(location: 20, length: 0))
        let arm = try XCTUnwrap(hosted.model.typeExpansionArmForTests())
        XCTAssertTrue(arm.continuesIntoMenu)
        XCTAssertEqual(arm.peeledDraft, "@3")
        await waitUntil { hosted.model.completionResponse?.context == "section" }
        XCTAssertEqual(
            hosted.model.completionResponse?.candidates.map(\.replacement),
            ["Contents", "Intro", "Outro"]
        )
    }

    func testNotebookExpansionAbsorbsBobsOvertypeAndOpensNoMenu() async throws {
        let hosted = try makeHostedEditor(draft: "@2p")
        defer { hosted.panel.orderOut(nil) }

        typeKey("y", hosted)

        await waitUntil { hosted.model.plainDraft == "@python" }
        XCTAssertEqual(hosted.textView.selectedRange(), NSRange(location: 7, length: 0))
        let arm = try XCTUnwrap(hosted.model.typeExpansionArmForTests())
        XCTAssertFalse(arm.continuesIntoMenu)
        XCTAssertEqual(arm.overtype, "thon")
        XCTAssertEqual(arm.remainingOvertype, "thon")
        XCTAssertFalse(arm.absorbTrailingSpace)

        // Tab is consumed while armed: no menu row and no editor assist.
        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 48, characters: "\t")))
        XCTAssertEqual(hosted.textView.string, "@python")

        // Fast typing past the expansion never leaves `@pythonthon`.
        for letter in ["T", "h", "O", "n"] {
            XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(characters: letter)), letter)
            XCTAssertEqual(hosted.textView.string, "@python", letter)
            XCTAssertEqual(
                hosted.textView.selectedRange(), NSRange(location: 7, length: 0), letter)
        }
        XCTAssertEqual(hosted.model.typeExpansionArmForTests()?.remainingOvertype, "")

        // The notebook row opens no menu: the expanded draft is parsed only.
        await waitUntil {
            hosted.record.contains("argv=capture-parse --format json -- @python\n")
        }
        let notebookMenu = "argv=capture-complete --all-tasks --cursor 7 --format json -- @python\n"
        XCTAssertFalse(hosted.record.contains(notebookMenu))
        XCTAssertNil(hosted.model.completionResponse)

        typeKey(" ", hosted)
        XCTAssertEqual(hosted.textView.string, "@python ")
        XCTAssertNil(hosted.model.typeExpansionArmForTests())
    }

    func testBackspacePeelsToTheScopeAndReopensBobsScopedMenu() async throws {
        let hosted = try makeHostedEditor(draft: "@1")
        defer { hosted.panel.orderOut(nil) }
        typeKey("z", hosted)
        await waitUntil { hosted.model.completionResponse?.context == "record_target" }
        CapturePanelController.closeUndoGroupForNextEdit(hosted.textView)

        XCTAssertTrue(hosted.controller.perform(.deleteBackward))
        XCTAssertEqual(hosted.textView.string, "@1")
        XCTAssertEqual(hosted.textView.selectedRange(), NSRange(location: 2, length: 0))
        XCTAssertNil(hosted.model.typeExpansionArmForTests())
        XCTAssertEqual(hosted.model.typeExpansionSuppressedDraftForTesting, "@1")
        sync(hosted)

        await waitUntil {
            hosted.model.completionResponse?.routeScope?.kind == "album"
                && hosted.model.plainDraft == "@1"
        }
        XCTAssertEqual(hosted.model.routeScopeMenuPresentation()?.title, "Albums")
        XCTAssertEqual(
            hosted.model.completionResponse?.candidates.map(\.route),
            ["sase_blog_zettel/", "subscriptions/"]
        )

        // The peel is one native edit: Undo puts the expansion back.
        hosted.textView.undoManager?.undo()
        XCTAssertEqual(hosted.textView.string, "@sase_blog_zettel/")
    }

    func testPeelToAUniqueScopeNeverReExpands() async throws {
        // `@3sa` expands and peels to `@3s`, which Bob would expand again
        // for a typed key. The peel is no typed key and suppresses the draft.
        let hosted = try makeHostedEditor(draft: "@3s")
        defer { hosted.panel.orderOut(nil) }
        typeKey("a", hosted)
        await waitUntil { hosted.model.plainDraft == "@sase_blog_contents#" }
        XCTAssertEqual(hosted.model.typeExpansionArmForTests()?.peelText, "3s")
        CapturePanelController.closeUndoGroupForNextEdit(hosted.textView)

        XCTAssertTrue(hosted.controller.perform(.deleteBackward))
        XCTAssertEqual(hosted.textView.string, "@3s")
        sync(hosted)

        await waitUntil {
            hosted.model.completionResponse?.autoApply != nil
                && hosted.model.plainDraft == "@3s"
        }
        try await settle()
        XCTAssertEqual(hosted.model.plainDraft, "@3s")
        XCTAssertEqual(hosted.textView.string, "@3s")
        XCTAssertNil(hosted.model.typeExpansionArmForTests())
        XCTAssertEqual(hosted.model.completionResponse?.routeScope?.kind, "prose")
    }

    func testCommandZRestoresTheTypedScopeWithoutReExpanding() async throws {
        let hosted = try makeHostedEditor(draft: "@1")
        defer { hosted.panel.orderOut(nil) }
        typeKey("z", hosted)
        await waitUntil { hosted.model.plainDraft == "@sase_blog_zettel/" }

        hosted.textView.undoManager?.undo()
        XCTAssertEqual(hosted.textView.string, "@1z")
        sync(hosted)
        XCTAssertNil(hosted.model.typeExpansionArmForTests())
        XCTAssertEqual(hosted.model.typeExpansionSuppressedDraftForTesting, "@1z")

        await waitUntil {
            hosted.model.completionResponse?.autoApply != nil
                && hosted.model.plainDraft == "@1z"
        }
        try await settle()
        XCTAssertEqual(hosted.model.plainDraft, "@1z")
        XCTAssertEqual(hosted.textView.string, "@1z")
        XCTAssertEqual(hosted.model.routeScopeMenuPresentation()?.title, "Albums")
    }

    func testPasteNeverExpands() async throws {
        let hosted = try makeHostedEditor(draft: "@1")
        defer { hosted.panel.orderOut(nil) }
        hosted.textView.insertText("z", replacementRange: hosted.textView.selectedRange())
        sync(hosted)

        await waitUntil { hosted.model.completionResponse?.autoApply != nil }
        try await settle()
        XCTAssertEqual(hosted.model.plainDraft, "@1z")
        XCTAssertEqual(hosted.textView.string, "@1z")
        XCTAssertNil(hosted.model.typeExpansionArmForTests())
    }

    func testReturnInsideTheGraceIsTabEvenAfterTheRecordMenuOpens() async throws {
        let hosted = try makeHostedEditor(draft: "@1")
        defer { hosted.panel.orderOut(nil) }
        hosted.model.installCompatibleCaptureGrammarForTests()
        typeKey("z", hosted)
        await waitUntil { hosted.model.completionResponse?.context == "record_target" }
        try await settle()
        // Re-open the grace deterministically: the record menu is up now.
        hosted.model.setTypeExpansionAppliedAtForTests(ProcessInfo.processInfo.systemUptime)
        XCTAssertTrue(hosted.model.typeExpansionArmedForKeys)
        XCTAssertTrue(hosted.model.typeExpansionReturnGraceActive)

        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 36, characters: "\r")))
        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 48, characters: "\t")))
        XCTAssertEqual(hosted.textView.string, "@sase_blog_zettel/")
        XCTAssertEqual(hosted.model.plainDraft, "@sase_blog_zettel/")
        try await settle()
        XCTAssertTrue(hosted.writes.isEmpty, hosted.record)
        XCTAssertNotNil(hosted.model.typeExpansionArmForTests())

        // After the grace the open record menu owns Tab and Return again,
        // and Backspace still peels the untouched expansion.
        hosted.model.setTypeExpansionAppliedAtForTests(
            ProcessInfo.processInfo.systemUptime - TypeExpansionTiming.returnGrace - 0.05
        )
        XCTAssertFalse(hosted.model.typeExpansionArmedForKeys)
        XCTAssertFalse(hosted.model.typeExpansionReturnGraceActive)
        CapturePanelController.closeUndoGroupForNextEdit(hosted.textView)
        XCTAssertTrue(hosted.controller.perform(.deleteBackward))
        XCTAssertEqual(hosted.textView.string, "@1")
    }

    func testNotebookArmKeepsTabAfterTheGrace() async throws {
        let hosted = try makeHostedEditor(draft: "@2p")
        defer { hosted.panel.orderOut(nil) }
        typeKey("y", hosted)
        await waitUntil { hosted.model.plainDraft == "@python" }
        hosted.model.setTypeExpansionAppliedAtForTests(
            ProcessInfo.processInfo.systemUptime - TypeExpansionTiming.returnGrace - 0.05
        )
        // A row with no continuation keeps the type rule: armed until moved.
        XCTAssertTrue(hosted.model.typeExpansionArmedForKeys)
        XCTAssertFalse(hosted.model.typeExpansionReturnGraceActive)
    }

    func testHeldReturnInFlightActsAsTabAndNeverSubmitsTheScopeToken() async throws {
        let hosted = try makeHostedEditor(draft: "@1", completionDelay: "0.4")
        defer { hosted.panel.orderOut(nil) }
        hosted.model.installCompatibleCaptureGrammarForTests()
        typeKey("z", hosted)

        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 36, characters: "\r")))
        XCTAssertTrue(hosted.model.heldTypeExpansionReturnForTesting)
        XCTAssertEqual(hosted.textView.string, "@1z")

        await waitUntil(timeout: 10) { hosted.model.plainDraft == "@sase_blog_zettel/" }
        // The held key resolves as the expansion lands, not after Bob's
        // record menu reply, which here outlasts the ~350 ms Return grace.
        XCTAssertFalse(hosted.model.heldTypeExpansionReturnForTesting)
        await waitUntil(timeout: 10) {
            hosted.model.completionResponse?.context == "record_target"
        }
        try await settle()
        XCTAssertTrue(hosted.writes.isEmpty, hosted.record)
        XCTAssertEqual(hosted.textView.string, "@sase_blog_zettel/")
        XCTAssertFalse(hosted.model.heldTypeExpansionReturnForTesting)
        XCTAssertNotNil(hosted.model.typeExpansionArmForTests())
    }

    func testDelayedRepliesYieldToTheLatestTypedKey() async throws {
        // Both `@3s` and `@3sa` would expand; only the latest key's reply may.
        let hosted = try makeHostedEditor(draft: "@3", completionDelay: "0.3")
        defer { hosted.panel.orderOut(nil) }
        typeKey("s", hosted)
        typeKey("a", hosted)

        await waitUntil(timeout: 10) { hosted.model.plainDraft == "@sase_blog_contents#" }
        let arm = try XCTUnwrap(hosted.model.typeExpansionArmForTests())
        XCTAssertEqual(arm.literalDraft, "@3sa")
        XCTAssertEqual(arm.peelText, "3s")
        try await settle()
        XCTAssertEqual(hosted.textView.string, "@sase_blog_contents#")
    }

    func testCaretMoveBeforeTheReplyDoesNotExpand() async throws {
        let hosted = try makeHostedEditor(draft: "@1", completionDelay: "0.4")
        defer { hosted.panel.orderOut(nil) }
        typeKey("z", hosted)

        hosted.textView.setSelectedRange(NSRange(location: 1, length: 0))
        syncSelection(hosted)

        try await Task.sleep(nanoseconds: 1_200_000_000)
        XCTAssertEqual(hosted.textView.string, "@1z")
        XCTAssertNil(hosted.model.typeExpansionArmForTests())
    }

    func testDotAliasThenRapidOneZExpandsThroughTheAlias() async throws {
        let hosted = try makeHostedEditor(draft: "", completionDelay: "0.2")
        defer { hosted.panel.orderOut(nil) }

        typeKey(".", hosted, keyCode: 47)
        await waitUntil { hosted.textView.string == "@" && hosted.model.plainDraft == "@" }
        // `1` and `z` land back to back, before Bob answers `@1`.
        typeKey("1", hosted, keyCode: 18)
        typeKey("z", hosted, keyCode: 6)

        await waitUntil(timeout: 10) { hosted.model.plainDraft == "@sase_blog_zettel/" }
        XCTAssertEqual(hosted.textView.string, "@sase_blog_zettel/")
        let arm = try XCTUnwrap(hosted.model.typeExpansionArmForTests())
        XCTAssertEqual(arm.literalDraft, "@1z")
        XCTAssertEqual(arm.peeledDraft, "@1")
        XCTAssertTrue(hosted.writes.isEmpty, hosted.record)
    }

    func testDotTypedFasterThanItsAliasStaysLiteral() async throws {
        // Keys typed before Bob's `.` → `@` reply retire that rewrite, so the
        // draft stays `.1z` like a paste: no scope, nothing expands.
        let hosted = try makeHostedEditor(draft: "")
        defer { hosted.panel.orderOut(nil) }

        typeKey(".", hosted, keyCode: 47)
        typeKey("1", hosted, keyCode: 18)
        typeKey("z", hosted, keyCode: 6)

        try await Task.sleep(nanoseconds: 1_200_000_000)
        XCTAssertEqual(hosted.textView.string, ".1z")
        XCTAssertEqual(hosted.model.plainDraft, ".1z")
        XCTAssertNil(hosted.model.typeExpansionArmForTests())
        XCTAssertTrue(hosted.writes.isEmpty, hosted.record)
    }

    func testScopedRowsUnderlineBobsAcceleratorInTheStem() async throws {
        let hosted = try makeHostedEditor(draft: "@")
        defer { hosted.panel.orderOut(nil) }
        typeKey("1", hosted, keyCode: 18)

        await waitUntil { hosted.model.completionResponse?.routeScope?.kind == "album" }
        let rows = try XCTUnwrap(hosted.model.completionResponse?.candidates)
        XCTAssertEqual(rows.map(\.accelerator), ["b", "su"])
        let zettel = hosted.model.rowContent(for: rows[0])
        XCTAssertEqual(zettel.primaryText, "sase_blog_zettel")
        XCTAssertEqual(zettel.acceleratorRange, 5..<6)
        let subscriptions = hosted.model.rowContent(for: rows[1])
        XCTAssertEqual(subscriptions.primaryText, "subscriptions")
        XCTAssertEqual(subscriptions.acceleratorRange, 0..<2)
        // A bare digit never expands.
        try await settle()
        XCTAssertEqual(hosted.model.plainDraft, "@1")
        XCTAssertNil(hosted.model.typeExpansionArmForTests())
    }

    // MARK: - Helpers

    private struct Hosted {
        let model: CapturePanelModel
        let controller: CapturePanelController
        let textView: NSTextView
        let panel: NSPanel
        let recordURL: URL

        var record: String { (try? String(contentsOf: recordURL, encoding: .utf8)) ?? "" }
        var writes: [Substring] {
            record.split(separator: "\n").filter {
                $0.hasPrefix("argv=capture --format json") && !$0.contains("--dry-run")
            }
        }
    }

    private func makeHostedEditor(
        draft: String,
        completionDelay: String? = nil
    ) throws -> Hosted {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        var environment = [
            "HOME": "/tmp",
            "PATH": "/usr/bin:/bin",
            "FAKE_BOB_RECORD_PATH": recordURL.path,
            "FAKE_BOB_ROUTE_SCOPE": "expand",
        ]
        if let completionDelay {
            environment["FAKE_BOB_CAPTURE_COMPLETE_DELAY_SECONDS"] = completionDelay
        }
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
        textView.string = draft
        let selectedUTF16 = (draft as NSString).length
        textView.setSelectedRange(NSRange(location: selectedUTF16, length: 0))
        model.plainDraft = draft
        if let index = attributedStringIndex(
            in: model.attributedDraft, utf8Offset: draft.utf8.count)
        {
            model.editorSelection = AttributedTextSelection(insertionPoint: index)
        }
        panel.contentView = textView
        XCTAssertTrue(panel.makeFirstResponder(textView))
        return Hosted(
            model: model,
            controller: controller,
            textView: textView,
            panel: panel,
            recordURL: recordURL
        )
    }

    /// One physical key: the key-down passes through routing, AppKit inserts
    /// it, and the editor binding mirrors the text (never `setPlainDraft`,
    /// which is a programmatic write).
    private func typeKey(_ key: String, _ hosted: Hosted, keyCode: UInt16 = 11) {
        XCTAssertNotNil(
            hosted.controller.routeKeyDown(keyEvent(keyCode: keyCode, characters: key)), key)
        hosted.textView.insertText(key, replacementRange: hosted.textView.selectedRange())
        sync(hosted)
    }

    private func sync(_ hosted: Hosted) {
        let text = hosted.textView.string
        let location = hosted.textView.selectedRange().location
        let caret = utf8Offset(in: text, utf16Offset: location) ?? text.utf8.count
        hosted.model.attributedDraft = AttributedString(text)
        if let index = attributedStringIndex(in: hosted.model.attributedDraft, utf8Offset: caret) {
            hosted.model.editorSelection = AttributedTextSelection(insertionPoint: index)
        }
        hosted.model.editorTextDidChange(cursorUTF8Offset: caret)
    }

    /// Mirrors a native caret move (no text change) into the model.
    private func syncSelection(_ hosted: Hosted) {
        let text = hosted.textView.string
        let location = hosted.textView.selectedRange().location
        let caret = utf8Offset(in: text, utf16Offset: location) ?? text.utf8.count
        if let index = attributedStringIndex(in: hosted.model.attributedDraft, utf8Offset: caret) {
            hosted.model.editorSelection = AttributedTextSelection(insertionPoint: index)
        }
        hosted.model.editorSelectionDidChange(cursorUTF8Offset: caret)
    }

    private func keyEvent(
        keyCode: UInt16 = 11,
        modifiers: NSEvent.ModifierFlags = [],
        characters: String
    ) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: modifiers,
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: 0,
            context: nil,
            characters: characters,
            charactersIgnoringModifiers: characters,
            isARepeat: false,
            keyCode: keyCode
        )!
    }

    /// Lets any late reply land before asserting that nothing expanded.
    private func settle() async throws {
        try await Task.sleep(nanoseconds: 300_000_000)
    }

    private func fakeBobPath() throws -> String {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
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
}
