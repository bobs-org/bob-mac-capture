import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// Hosted `%o:<tag>` (grammar 53 catalog, gated from 50): Bob's `auto_apply`
/// on a TAGS menu lands through the type-expansion machinery (one live typed
/// key, own undo group, Backspace peel, ⌘Z, overtype, Return grace, held
/// Return) with no lead and no trailing Space. `fake-bob` serves real
/// fixtures from `Scripts/generate-task-tag-fixtures.sh` under
/// `FAKE_BOB_TASK_TAGS`.
@MainActor
final class CaptureTaskTagHostedTests: XCTestCase {
    // MARK: - Arm

    func testAcceleratorExpandsAfterOneTypedKeyAndOpensNoMenu() async throws {
        let hosted = try makeHostedEditor(draft: "Review %o:")
        defer { hosted.panel.orderOut(nil) }

        typeKey("a", hosted)

        await waitUntil { hosted.model.plainDraft == "Review %o:agent" }
        XCTAssertEqual(hosted.textView.string, "Review %o:agent")
        XCTAssertEqual(hosted.textView.selectedRange(), NSRange(location: 15, length: 0))
        let arm = try XCTUnwrap(hosted.model.typeExpansionArmForTests())
        XCTAssertEqual(arm.context, "task_tag")
        XCTAssertEqual(arm.literalDraft, "Review %o:a")
        XCTAssertEqual(arm.peelText, "%o:")
        XCTAssertEqual(arm.peelRange, NSRange(location: 7, length: 8))
        XCTAssertEqual(arm.peeledDraft, "Review %o:")
        XCTAssertEqual(arm.peelCaretUTF16, 10)
        XCTAssertNil(arm.lead)
        XCTAssertEqual(arm.overtype, "gent")
        XCTAssertEqual(arm.remainingOvertype, "gent")
        XCTAssertFalse(arm.absorbTrailingSpace)
        XCTAssertFalse(arm.continuesIntoMenu)

        // A tag row has no continuation: the expanded draft is parsed only.
        await waitUntil {
            hosted.record.contains("argv=capture-parse --format json -- Review %o:agent\n")
        }
        let menu = "argv=capture-complete --all-tasks --cursor 15 --format json -- "
        XCTAssertFalse(hosted.record.contains(menu + "Review %o:agent\n"), hosted.record)
        XCTAssertNil(hosted.model.completionResponse)
        XCTAssertTrue(hosted.writes.isEmpty, hosted.record)
    }

    func testRetiredPlanTagDoesNotExpandAndShowsBobsTeaching() async throws {
        let hosted = try makeHostedEditor(draft: "Review %o:agent_")
        defer { hosted.panel.orderOut(nil) }

        typeKey("p", hosted)

        await waitUntil { hosted.model.plainDraft == "Review %o:agent_p" }
        try await settle()
        XCTAssertEqual(hosted.textView.string, "Review %o:agent_p")
        XCTAssertNil(hosted.model.typeExpansionArmForTests())
        XCTAssertTrue(hosted.writes.isEmpty, hosted.record)
    }

    func testTwoLetterAcceleratorPeelsToItsFirstLetter() async throws {
        // `of` is `#off`'s key because `o` alone is shared with `#on`.
        let hosted = try makeHostedEditor(draft: "Review %o:o")
        defer { hosted.panel.orderOut(nil) }

        typeKey("f", hosted)

        await waitUntil { hosted.model.plainDraft == "Review %o:off" }
        let arm = try XCTUnwrap(hosted.model.typeExpansionArmForTests())
        XCTAssertEqual(arm.peeledDraft, "Review %o:o")
        XCTAssertEqual(arm.remainingOvertype, "f")
        CapturePanelController.closeUndoGroupForNextEdit(hosted.textView)

        XCTAssertTrue(hosted.controller.perform(.deleteBackward))
        XCTAssertEqual(hosted.textView.string, "Review %o:o")
        sync(hosted)
        await waitUntil {
            hosted.model.taskTagMenuPresentation()?.rows.map(\.tag) == ["#off", "#on"]
        }
        XCTAssertNil(hosted.model.typeExpansionArmForTests())
    }

    // MARK: - Absorption

    func testOvertypeAbsorbsTheRestOfTheTagAndASpaceTypesNormally() async throws {
        let hosted = try makeHostedEditor(draft: "Review %o:")
        defer { hosted.panel.orderOut(nil) }
        typeKey("a", hosted)
        await waitUntil { hosted.model.plainDraft == "Review %o:agent" }

        // Fast typing past the expansion never leaves `%o:agentgent`.
        for letter in ["G", "e", "N", "t"] {
            XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(characters: letter)), letter)
            XCTAssertEqual(hosted.textView.string, "Review %o:agent", letter)
            XCTAssertEqual(
                hosted.textView.selectedRange(), NSRange(location: 15, length: 0), letter)
        }
        XCTAssertEqual(hosted.model.typeExpansionArmForTests()?.remainingOvertype, "")

        // Tags absorb no trailing Space: the next Space types normally.
        typeKey(" ", hosted)
        XCTAssertEqual(hosted.textView.string, "Review %o:agent ")
        XCTAssertNil(hosted.model.typeExpansionArmForTests())
    }

    func testObsoletePQueryDoesNotExpand() async throws {
        let hosted = try makeHostedEditor(draft: "Review %o:")
        defer { hosted.panel.orderOut(nil) }
        typeKey("p", hosted)
        await waitUntil { hosted.model.plainDraft == "Review %o:p" }
        try await settle()
        XCTAssertEqual(hosted.textView.string, "Review %o:p")
        XCTAssertNil(hosted.model.typeExpansionArmForTests())
        XCTAssertTrue(
            hosted.model.statusText.contains("`%o:p` is not a configured tag")
                || hosted.model.latestParse?.diagnostics.contains {
                    $0.code == "tag_not_configured"
                } == true
        )
        XCTAssertTrue(hosted.writes.isEmpty, hosted.record)
    }

    func testRetiredAgentPlanShowsTeachingAndNeverRewrites() async throws {
        let hosted = try makeHostedEditor(draft: "Review %o:agent_pla")
        defer { hosted.panel.orderOut(nil) }
        typeKey("n", hosted)
        await waitUntil { hosted.model.plainDraft == "Review %o:agent_plan" }
        await waitUntil {
            hosted.model.latestParse?.diagnostics.first?.code == "retired_agent_tag"
                && hosted.model.statusText.contains("`#agent_plan` is retired")
        }
        try await settle()
        XCTAssertEqual(hosted.textView.string, "Review %o:agent_plan")
        XCTAssertNil(hosted.model.typeExpansionArmForTests())
        XCTAssertEqual(
            hosted.model.latestParse?.diagnostics.first?.code, "retired_agent_tag")
        XCTAssertEqual(
            hosted.model.latestParse?.diagnostics.first?.message,
            "`#agent_plan` is retired — write `%o:agent %sase: #plan`"
        )
        XCTAssertNil(hosted.model.latestParse?.diagnostics.first?.rewrite)
        XCTAssertTrue(
            hosted.model.statusText.contains("`#agent_plan` is retired"),
            hosted.model.statusText
        )
        XCTAssertTrue(hosted.model.statusIsRefusal)
        XCTAssertTrue(hosted.writes.isEmpty, hosted.record)
    }

    func testRetiredAgentResearchShowsTeachingAndNeverRewrites() async throws {
        let hosted = try makeHostedEditor(draft: "Review %o:agent_researc")
        defer { hosted.panel.orderOut(nil) }
        typeKey("h", hosted)
        await waitUntil { hosted.model.plainDraft == "Review %o:agent_research" }
        await waitUntil {
            hosted.model.latestParse?.diagnostics.first?.code == "retired_agent_tag"
                && hosted.model.statusText.contains("`#agent_research` is retired")
        }
        try await settle()
        XCTAssertEqual(hosted.textView.string, "Review %o:agent_research")
        XCTAssertNil(hosted.model.typeExpansionArmForTests())
        XCTAssertEqual(
            hosted.model.latestParse?.diagnostics.first?.code, "retired_agent_tag")
        XCTAssertEqual(
            hosted.model.latestParse?.diagnostics.first?.message,
            "`#agent_research` is retired — write `%o:agent %sase: #research_swarm`"
        )
        XCTAssertNil(hosted.model.latestParse?.diagnostics.first?.rewrite)
        XCTAssertTrue(
            hosted.model.statusText.contains("`#agent_research` is retired"),
            hosted.model.statusText
        )
        XCTAssertTrue(hosted.model.statusIsRefusal)
        XCTAssertTrue(hosted.writes.isEmpty, hosted.record)
    }

    // MARK: - Peel and undo

    func testBackspacePeelsToTheSigilAndReopensTheTagsMenu() async throws {
        let hosted = try makeHostedEditor(draft: "Review %o:")
        defer { hosted.panel.orderOut(nil) }
        typeKey("a", hosted)
        await waitUntil { hosted.model.plainDraft == "Review %o:agent" }
        CapturePanelController.closeUndoGroupForNextEdit(hosted.textView)

        XCTAssertTrue(hosted.controller.perform(.deleteBackward))
        XCTAssertEqual(hosted.textView.string, "Review %o:")
        XCTAssertEqual(hosted.textView.selectedRange(), NSRange(location: 10, length: 0))
        XCTAssertNil(hosted.model.typeExpansionArmForTests())
        XCTAssertEqual(hosted.model.typeExpansionSuppressedDraftForTesting, "Review %o:")
        sync(hosted)

        await waitUntil {
            hosted.model.completionResponse?.context == "task_tag"
                && hosted.model.plainDraft == "Review %o:"
        }
        let menu = try XCTUnwrap(hosted.model.taskTagMenuPresentation())
        XCTAssertEqual(menu.title, "TAGS")
        XCTAssertEqual(
            menu.rows.map(\.tag),
            ["#agent", "#off", "#on", "#hide"]
        )
        XCTAssertNil(hosted.model.selectedCompletionIndex)
        XCTAssertTrue(hosted.model.taskTagMenuVisibleForShell)

        // The peel is one native edit: Undo puts the expansion back.
        hosted.textView.undoManager?.undo()
        XCTAssertEqual(hosted.textView.string, "Review %o:agent")
    }

    func testCommandZRestoresTheTypedKeyWithoutReExpanding() async throws {
        let hosted = try makeHostedEditor(draft: "Review %o:")
        defer { hosted.panel.orderOut(nil) }
        typeKey("a", hosted)
        await waitUntil { hosted.model.plainDraft == "Review %o:agent" }

        hosted.textView.undoManager?.undo()
        XCTAssertEqual(hosted.textView.string, "Review %o:a")
        sync(hosted)
        XCTAssertNil(hosted.model.typeExpansionArmForTests())
        XCTAssertEqual(hosted.model.typeExpansionSuppressedDraftForTesting, "Review %o:a")

        await waitUntil {
            hosted.model.completionResponse?.autoApply != nil
                && hosted.model.plainDraft == "Review %o:a"
        }
        try await settle()
        XCTAssertEqual(hosted.model.plainDraft, "Review %o:a")
        XCTAssertEqual(hosted.textView.string, "Review %o:a")
        XCTAssertEqual(
            hosted.model.taskTagMenuPresentation()?.rows.map(\.tag),
            ["#agent"]
        )
    }

    func testPasteNeverExpands() async throws {
        let hosted = try makeHostedEditor(draft: "Review %o:")
        defer { hosted.panel.orderOut(nil) }
        hosted.textView.insertText("a", replacementRange: hosted.textView.selectedRange())
        sync(hosted)

        await waitUntil { hosted.model.completionResponse?.autoApply != nil }
        try await settle()
        XCTAssertEqual(hosted.model.plainDraft, "Review %o:a")
        XCTAssertNil(hosted.model.typeExpansionArmForTests())
    }

    // MARK: - Return grace

    func testReturnWithinTheGraceActsAsTabAndNeverSubmits() async throws {
        let hosted = try makeHostedEditor(draft: "Review %o:")
        defer { hosted.panel.orderOut(nil) }
        hosted.model.installCompatibleCaptureGrammarForTests()
        typeKey("a", hosted)
        await waitUntil { hosted.model.typeExpansionArmForTests() != nil }
        hosted.model.setTypeExpansionAppliedAtForTests(ProcessInfo.processInfo.systemUptime)
        XCTAssertTrue(hosted.model.typeExpansionReturnGraceActive)

        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 36, characters: "\r")))
        XCTAssertEqual(hosted.textView.string, "Review %o:agent")
        try await settle()
        XCTAssertTrue(hosted.writes.isEmpty, hosted.record)
        XCTAssertNotNil(hosted.model.typeExpansionArmForTests())
    }

    func testArmedTabIsConsumedAfterTheGrace() async throws {
        let hosted = try makeHostedEditor(draft: "Review %o:")
        defer { hosted.panel.orderOut(nil) }
        typeKey("a", hosted)
        await waitUntil { hosted.model.typeExpansionArmForTests() != nil }
        hosted.model.setTypeExpansionAppliedAtForTests(
            ProcessInfo.processInfo.systemUptime - TypeExpansionTiming.returnGrace - 0.05
        )
        // No continuation: the arm keeps Tab until the caret moves.
        XCTAssertTrue(hosted.model.typeExpansionArmedForKeys)
        XCTAssertFalse(hosted.model.typeExpansionReturnGraceActive)

        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 48, characters: "\t")))
        XCTAssertEqual(hosted.textView.string, "Review %o:agent")
        XCTAssertNotNil(hosted.model.typeExpansionArmForTests())
    }

    func testHeldReturnInFlightLandsTheTagAndNeverSubmitsTheTypedKey() async throws {
        let hosted = try makeHostedEditor(draft: "Review %o:", completionDelay: "0.4")
        defer { hosted.panel.orderOut(nil) }
        hosted.model.installCompatibleCaptureGrammarForTests()
        typeKey("a", hosted)

        XCTAssertNil(hosted.controller.routeKeyDown(keyEvent(keyCode: 36, characters: "\r")))
        XCTAssertTrue(hosted.model.heldTypeExpansionReturnForTesting)
        XCTAssertEqual(hosted.textView.string, "Review %o:a")

        await waitUntil(timeout: 10) { hosted.model.plainDraft == "Review %o:agent" }
        try await settle()
        XCTAssertTrue(hosted.writes.isEmpty, hosted.record)
        XCTAssertEqual(hosted.textView.string, "Review %o:agent")
        XCTAssertFalse(hosted.model.heldTypeExpansionReturnForTesting)
        XCTAssertNotNil(hosted.model.typeExpansionArmForTests())
    }

    // MARK: - Menus that never expand

    func testExactTagStaysAMenuWithNothingSelected() async throws {
        let hosted = try makeHostedEditor(draft: "Review %o:agen")
        defer { hosted.panel.orderOut(nil) }

        typeKey("t", hosted)

        await waitUntil { hosted.model.completionResponse?.context == "task_tag" }
        try await settle()
        XCTAssertEqual(hosted.model.plainDraft, "Review %o:agent")
        XCTAssertNil(hosted.model.typeExpansionArmForTests())
        XCTAssertNil(hosted.model.selectedCompletionIndex)
        let menu = try XCTUnwrap(hosted.model.taskTagMenuPresentation())
        XCTAssertEqual(menu.rows.map(\.tag), ["#agent"])
        XCTAssertEqual(menu.rows.first?.queryMatchRange, 1..<6)
    }

    func testAgentSignedRowsNeverExpandAndAcceptanceIsANoOp() async throws {
        let hosted = try makeHostedEditor(draft: "Review %o:", tags: "agent")
        defer { hosted.panel.orderOut(nil) }

        typeKey("a", hosted)

        await waitUntil {
            hosted.model.completionResponse?.context == "task_tag"
                && hosted.model.plainDraft == "Review %o:a"
        }
        try await settle()
        XCTAssertEqual(hosted.textView.string, "Review %o:a")
        XCTAssertNil(hosted.model.typeExpansionArmForTests())
        let menu = try XCTUnwrap(hosted.model.taskTagMenuPresentation())
        XCTAssertEqual(menu.rows.map(\.isDisabled), [true])
        XCTAssertEqual(
            menu.rows.first?.secondaryText,
            "agents cannot request agents — ask Bryan to add `#agent`"
        )

        hosted.model.selectedCompletionIndex = 0
        XCTAssertTrue(hosted.model.acceptSelectedCompletion())
        XCTAssertEqual(hosted.model.plainDraft, "Review %o:a")
        XCTAssertEqual(hosted.model.completionResponse?.context, "task_tag")
    }

    // MARK: - Stage 1, bare `%o`, and the `;` typo

    func testStageOneTagRowOpensTheTagsMenu() async throws {
        let model = try makeModel()
        let draft = "Review %"
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil { model.completionResponse?.context == "directive" }
        let rows = try XCTUnwrap(model.completionResponse?.candidates)
        let tagIndex = try XCTUnwrap(rows.firstIndex { $0.kind == "task_tag" })
        XCTAssertEqual(rows[tagIndex].token, "%o")
        XCTAssertEqual(model.rowContent(for: rows[tagIndex]).category, .taskTagSigil)
        XCTAssertFalse(rows.contains { $0.token == "%a" })

        model.selectedCompletionIndex = tagIndex
        XCTAssertTrue(model.acceptSelectedCompletion())
        XCTAssertEqual(model.plainDraft, "Review %o:")
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), 10)

        await waitUntil { model.completionResponse?.context == "task_tag" }
        XCTAssertEqual(model.taskTagMenuPresentation()?.rows.count, 4)
        XCTAssertNil(model.selectedCompletionIndex)
    }

    func testBareSigilMenuRowWritesTheWholeDirective() async throws {
        let model = try makeModel()
        let draft = "Review %o"
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil { model.completionResponse?.context == "task_tag" }
        let menu = try XCTUnwrap(model.taskTagMenuPresentation())
        let hide = try XCTUnwrap(menu.rows.firstIndex { $0.tag == "#hide" })

        model.selectedCompletionIndex = hide
        XCTAssertTrue(model.acceptSelectedCompletion())
        XCTAssertEqual(model.plainDraft, "Review %o:hide")
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), 14)
        XCTAssertNil(model.completionResponse)
    }

    func testSemicolonTypoBecomesTheSigilAndOpensTheTagsMenu() async throws {
        let hosted = try makeHostedEditor(draft: "Review %o")
        defer { hosted.panel.orderOut(nil) }

        typeKey(";", hosted, keyCode: 41)

        await waitUntil {
            hosted.textView.string == "Review %o:"
                && hosted.model.completionResponse?.context == "task_tag"
        }
        XCTAssertEqual(hosted.model.plainDraft, "Review %o:")
        XCTAssertTrue(
            hosted.record.contains("argv=capture-rewrite --cursor 10 --format json -- Review %o;"),
            hosted.record
        )
        XCTAssertEqual(hosted.model.taskTagMenuPresentation()?.rows.count, 4)
    }

    // MARK: - Bounded catalog and mixed versions

    func testHundredTagCatalogKeepsTheMenuBounded() async throws {
        let model = try makeModel(tags: "catalog-100")
        let draft = "Review %o:"
        model.plainDraft = draft
        model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
        await waitUntil { model.completionResponse?.candidates.count == 100 }

        XCTAssertTrue(model.taskTagMenuVisibleForShell)
        XCTAssertEqual(model.completionCountForShell, 100)
        XCTAssertEqual(CapturePanelLayout.taskTagViewportHeight(rowCount: 100), 300)
        let menu = try XCTUnwrap(model.taskTagMenuPresentation())
        XCTAssertEqual(menu.headerCaption, "100 tags")

        for _ in 0..<100 {
            model.selectNextCompletion()
        }
        XCTAssertEqual(model.selectedCompletionIndex, 99)
        XCTAssertEqual(model.taskTagMenuPresentation()?.footer, "Personal tag 96")
    }

    func testOlderGrammarTagContextKeepsTheGenericList() throws {
        let model = CapturePanelModel()
        let draft = "Review %o:"
        model.plainDraft = draft
        model.completionResponse = try decodeCompletion("task-tag-complete-sigil.json", grammar: 49)

        XCTAssertNil(model.taskTagMenuPresentation())
        XCTAssertFalse(model.taskTagMenuVisibleForShell)
        XCTAssertFalse(
            CaptureTypeExpansionContext.admits(try XCTUnwrap(model.completionResponse)))

        model.completionResponse = try decodeCompletion("task-tag-complete-sigil.json")
        XCTAssertNotNil(model.taskTagMenuPresentation())
        XCTAssertTrue(model.taskTagMenuVisibleForShell)
    }

    // MARK: - Editor paint

    func testSigilRecedesAndTheNameWearsBobsHue() throws {
        let draft = "Review %o:agent"
        let text = try paint(draft: draft, fixture: "task-tag-parse-agent.json")

        XCTAssertEqual(
            try foregroundColor(in: text, start: 7, end: 10),
            NSColor(CaptureEditorPalette.color(for: .taskTagSigil))
        )
        let name = try foregroundColor(in: text, start: 10, end: 15)
        let violet = PomodoroHomeHue.violet
        for (appearance, hex) in [
            (NSAppearance.Name.aqua, violet.lightHex),
            (NSAppearance.Name.darkAqua, violet.darkHex),
        ] {
            let expected = try XCTUnwrap(hex.flatMap(NSColor.init(pomodoroHomeHex:)))
            let actual = try XCTUnwrap(resolved(name, appearance: appearance))
            XCTAssertEqual(actual.redComponent, expected.redComponent, accuracy: 0.01)
            XCTAssertEqual(actual.greenComponent, expected.greenComponent, accuracy: 0.01)
            XCTAssertEqual(actual.blueComponent, expected.blueComponent, accuracy: 0.01)
        }
    }

    func testHuelessTagNameIsMuted() throws {
        let text = try paint(draft: "Review %o:hide", fixture: "task-tag-parse-hide.json")
        XCTAssertEqual(try foregroundColor(in: text, start: 10, end: 14), .secondaryLabelColor)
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

    private func environment(tags: String, recordURL: URL? = nil) -> [String: String] {
        var environment = [
            "HOME": "/tmp",
            "PATH": "/usr/bin:/bin",
            "FAKE_BOB_TASK_TAGS": tags,
        ]
        if let recordURL {
            environment["FAKE_BOB_RECORD_PATH"] = recordURL.path
        }
        return environment
    }

    private func makeModel(tags: String = "1") throws -> CapturePanelModel {
        let model = CapturePanelModel(debounceNanoseconds: 0)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: environment(tags: tags)
        )
        return model
    }

    private func makeHostedEditor(
        draft: String,
        tags: String = "1",
        completionDelay: String? = nil
    ) throws -> Hosted {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        var environment = environment(tags: tags, recordURL: recordURL)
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

    private func paint(draft: String, fixture: String) throws -> AttributedString {
        let parse = try JSONDecoder().decode(
            CaptureParseResponse.self, from: fixtureData(fixture))
        XCTAssertEqual(parse.input, draft)
        let ranges = try XCTUnwrap(validatedSpanRanges(in: draft, spans: parse.spans))
        var text = AttributedString(draft)
        _ = CapturePanelModel.paintHighlighting(&text, parse: parse, draft: draft, ranges: ranges)
        return text
    }

    private func foregroundColor(
        in text: AttributedString,
        start: Int,
        end: Int
    ) throws -> NSColor {
        let range = try XCTUnwrap(stringRange(in: String(text.characters), start: start, end: end))
        let lower = try XCTUnwrap(AttributedString.Index(range.lowerBound, within: text))
        let run = try XCTUnwrap(text.runs.first(where: { $0.range.contains(lower) }))
        return NSColor(try XCTUnwrap(run.foregroundColor))
    }

    private func resolved(_ color: NSColor, appearance: NSAppearance.Name) -> NSColor? {
        var result: NSColor?
        NSAppearance(named: appearance)?.performAsCurrentDrawingAppearance {
            result = color.usingColorSpace(.sRGB)
        }
        return result
    }

    private func decodeCompletion(
        _ name: String,
        grammar: Int? = nil
    ) throws -> CaptureCompletionResponse {
        var data = try fixtureData(name)
        if let grammar {
            var object = try XCTUnwrap(
                JSONSerialization.jsonObject(with: data) as? [String: Any])
            object["grammar"] = grammar
            data = try JSONSerialization.data(withJSONObject: object)
        }
        return try JSONDecoder().decode(CaptureCompletionResponse.self, from: data)
    }

    private func fixtureData(_ name: String) throws -> Data {
        try Data(
            contentsOf: URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Fixtures/\(name)")
        )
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
