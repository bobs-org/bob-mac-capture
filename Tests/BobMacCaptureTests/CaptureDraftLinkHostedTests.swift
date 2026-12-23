import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// Task Wikilinks (`((`) to the draft's own tasks through the panel: the
/// `In this capture` rows, Bob's one or two edits as one native Undo, every
/// accept key, and the ranges of closed and multiword tokens. `fake-bob`
/// serves real fixtures from `Scripts/generate-draft-link-fixtures.sh` under
/// `FAKE_BOB_DRAFT_LINK`.
@MainActor
final class CaptureDraftLinkHostedTests: XCTestCase {
    private static let head =
        "@sase_bob\n- Create the bøb-beads dir ^bob-beads-dir\n- Plan the move ("
    private static let tail = "\n- Migrate bead creation"
    private static let pick = head + "(" + tail
    private static let namedLink =
        String(head.dropLast()) + "[[sase_bob#^bob-beads-dir]]" + tail
    private static let bothEdits =
        String(head.dropLast()) + "[[sase_bob#^migrate-bead]]" + tail + " ^migrate-bead"
    private static let mid =
        "@sase_bob\n- Create the bøb-beads dir ^bob-beads-dir\n- Plan ((bead)) then ship"
        + "\n- Migrate bead creation"
    private static let multi =
        "@sase_bob\n- Migrate bead creation\n- Move the bead cards ^cards\n- Plan ((bead c"

    // MARK: - Accepting

    func testReturnInsertsTheNamedTasksLinkInOneUndo() async throws {
        let hosted = try await openPicker()
        defer { hosted.panel.orderOut(nil) }
        XCTAssertEqual(hosted.model.pickerPresentation?.sections.first?.title, "In this capture")
        XCTAssertEqual(hosted.model.picker?.selectedRowID, "draft:1")
        XCTAssertTrue(
            hosted.record.contains("--open-first --draft-candidates --cursor 71"), hosted.record)

        XCTAssertNil(hosted.controller.routeKeyDown(key(36)))
        XCTAssertEqual(hosted.textView.string, Self.namedLink)
        XCTAssertEqual(hosted.model.plainDraft, Self.namedLink)
        XCTAssertEqual(hosted.model.statusText, "Inserted [[sase_bob#^bob-beads-dir]]")
        XCTAssertEqual(caretPrefix(hosted), String(Self.namedLink.dropLast(Self.tail.count)))
        XCTAssertNil(hosted.model.picker)

        hosted.textView.undoManager?.undo()
        XCTAssertEqual(hosted.textView.string, Self.pick)
    }

    func testReturnTabAndClickNameTheTaskBelowInOneUndo() async throws {
        let accepts: [(String, @MainActor (Hosted) -> Void)] = [
            ("Return", { XCTAssertNil($0.controller.routeKeyDown(self.key(36))) }),
            ("Tab", { XCTAssertNil($0.controller.routeKeyDown(self.key(48))) }),
            ("click", { $0.model.acceptPickerRow(id: "draft:3", submitAfterInsert: false) }),
        ]
        for (name, accept) in accepts {
            let hosted = try await openPicker()
            defer { hosted.panel.orderOut(nil) }
            hosted.model.selectPickerRow(id: "draft:3")
            accept(hosted)

            XCTAssertEqual(hosted.textView.string, Self.bothEdits, name)
            XCTAssertEqual(hosted.model.plainDraft, Self.bothEdits, name)
            XCTAssertEqual(
                hosted.model.statusText,
                "Inserted [[sase_bob#^migrate-bead]] and named that task", name)
            XCTAssertEqual(
                caretPrefix(hosted),
                String(Self.head.dropLast()) + "[[sase_bob#^migrate-bead]]", name)
            XCTAssertFalse(hosted.model.taskIDPromptVisible, name)

            hosted.textView.undoManager?.undo()
            XCTAssertEqual(hosted.textView.string, Self.pick, "\(name): one Undo")
            XCTAssertEqual(writes(hosted), [], "\(name) never captures")
        }
    }

    func testEverySubmitKeyCapturesTheEditedDraftOnce() async throws {
        // A `((` pick has no owner, which only a relationship pick needs.
        let submits: [(NSEvent.ModifierFlags, opens: Int, copies: Int)] = [
            (.command, 0, 0), (.control, 1, 0), ([.control, .shift], 0, 1),
        ]
        for (modifiers, expectedOpens, expectedCopies) in submits {
            let name = "\(modifiers.rawValue)"
            let hosted = try makeHostedEditor(environment: [
                "FAKE_BOB_CAPTURE_TEMPLATE_FIXTURE": "capture-copy-text-supported.json"
            ])
            defer { hosted.panel.orderOut(nil) }
            let model = hosted.model
            var opens = 0
            var copies = 0
            model.noteOpener = { _, completion in
                opens += 1
                completion(nil)
            }
            model.panelDismisser = {}
            model.copyTextPasteboardChangeCount = { 1 }
            model.copyTextPasteboardWrite = { _ in
                copies += 1
                return true
            }
            model.copyTextSleep = { _ in await Task.yield() }
            // Bob's dry run is what proves it can copy the task text.
            model.installCompatibleCaptureGrammarForTests()
            model.preview()
            await waitUntil { model.processClient?.copyTextCapabilityKnown == true }

            try await openPicker(hosted)
            model.selectPickerRow(id: "draft:3")
            XCTAssertNil(hosted.controller.routeKeyDown(key(36, modifiers)), name)
            XCTAssertEqual(hosted.textView.string, Self.bothEdits, name)
            await waitUntil { !self.writes(hosted).isEmpty && !model.isSubmitting }
            await waitUntil { opens == expectedOpens && copies == expectedCopies }

            let writes = writes(hosted)
            XCTAssertEqual(writes.count, 1, "\(name)\n\(hosted.record)")
            XCTAssertTrue(writes.first?.contains(Self.bothEdits) ?? false, name)
            XCTAssertEqual(opens, expectedOpens, name)
            XCTAssertEqual(copies, expectedCopies, name)
        }
    }

    func testADisabledDraftRowInsertsNothingAndOpensNoPrompt() throws {
        let model = CapturePanelModel()
        let completion = try completion("disabled")
        model.installWikilinkTaskPickerForPreviews(
            candidates: completion.candidates,
            draft: Self.pick,
            replacement: CaptureRange(start: 69, end: 71)
        )
        model.acceptPickerRow(id: "draft:1.1", submitAfterInsert: true)
        XCTAssertEqual(model.plainDraft, Self.pick)
        XCTAssertTrue(model.pickerVisible)
        XCTAssertFalse(model.taskIDPromptVisible)
        XCTAssertEqual(
            model.statusText,
            "a template makes this task once per row, so no one link can name it")
    }

    func testAVaultTaskWithoutAnIDStillOpensThePrompt() async throws {
        let hosted = try await openPicker()
        defer { hosted.panel.orderOut(nil) }
        let presentation = try XCTUnwrap(hosted.model.pickerPresentation)
        let row = try XCTUnwrap(
            presentation.orderedRowIDs.first { presentation.row(id: $0)?.pendingBlockID != nil })
        XCTAssertFalse(row.hasPrefix("draft:"))
        hosted.model.acceptPickerRow(id: row, submitAfterInsert: false)
        XCTAssertTrue(hosted.model.taskIDPromptIsWikilinkTask)
        XCTAssertEqual(hosted.model.plainDraft, Self.pick)
    }

    // MARK: - Splices that do not fit

    func testASpliceThatDoesNotFitLeavesTheWholeDraftAlone() {
        let link = CaptureDraftEdit(start: 69, end: 71, replacement: "[[a#^b]]")
        let end = Self.pick.utf8.count
        let cases: [(String, [CaptureDraftEdit])] = [
            (
                "inside a character",
                [CaptureDraftEdit(start: 25, end: 25, replacement: " ^b"), link]
            ),
            (
                "past the end",
                [CaptureDraftEdit(start: end + 9, end: end + 9, replacement: "x"), link]
            ),
            ("overlapping", [CaptureDraftEdit(start: 68, end: 70, replacement: "x"), link]),
            (
                "another link range",
                [
                    CaptureDraftEdit(start: end, end: end, replacement: " ^b"),
                    CaptureDraftEdit(start: 69, end: 72, replacement: "[[a#^b]]"),
                ]
            ),
        ]
        for (name, edits) in cases {
            let model = CapturePanelModel()
            model.installWikilinkTaskPickerForPreviews(
                candidates: [unnamedCandidate(edits: edits)],
                draft: Self.pick,
                replacement: CaptureRange(start: 69, end: 71)
            )
            model.acceptPickerRow(id: "draft:3", submitAfterInsert: true)
            XCTAssertEqual(model.plainDraft, Self.pick, name)
            XCTAssertFalse(model.pickerVisible, name)
            XCTAssertFalse(model.taskIDPromptVisible, name)
            XCTAssertEqual(model.statusText, "Draft changed — reopen the task picker", name)
        }
    }

    func testAnIncompleteSpliceNeverInsertsTheLinkAlone() {
        let model = CapturePanelModel()
        let link = CaptureDraftEdit(start: 69, end: 71, replacement: "[[a#^b]]")
        model.installWikilinkTaskPickerForPreviews(
            candidates: [unnamedCandidate(edits: [link])],
            draft: Self.pick,
            replacement: CaptureRange(start: 69, end: 71)
        )
        model.acceptPickerRow(id: "draft:3", submitAfterInsert: false)
        XCTAssertEqual(model.plainDraft, Self.pick)
        XCTAssertTrue(model.pickerVisible)
        XCTAssertFalse(model.taskIDPromptVisible)
        XCTAssertEqual(model.statusText, "Bob sent incomplete edits for this task")
    }

    // MARK: - Token ranges

    func testAChipInsideAClosedTokenReplacesTheWholeToken() async throws {
        for (id, link, suffix) in [
            ("draft:1", "[[sase_bob#^bob-beads-dir]]", ""),
            ("draft:3", "[[sase_bob#^migrate-bead]]", " ^migrate-bead"),
        ] {
            let (model, recordURL) = makeModel()
            model.plainDraft = Self.mid
            model.editorSelectionDidChange(cursorUTF8Offset: 64)
            await waitUntil { model.pickerChipVisible }
            model.openPickerFromChip()
            // The chip's caret rows show first, then the full Open pool.
            await waitUntil { model.statusText.hasPrefix("Showing open tasks") }
            await model.waitForPickerPresentationForTests()
            XCTAssertEqual(model.picker?.filterText, "be", "Bob's query seeds the filter")
            XCTAssertEqual(
                model.picker?.replacementRange, CaptureRange(start: 60, end: 64),
                "the mounted range stops at the caret")
            XCTAssertEqual(
                completions(recordURL).filter { $0.contains("--draft-candidates") }.count, 2)

            model.acceptPickerRow(id: id, submitAfterInsert: false)
            XCTAssertEqual(
                model.plainDraft,
                Self.mid.replacingOccurrences(of: "((bead))", with: link) + suffix)
        }
    }

    func testAnUnclosedMultiwordTokenKeepsTheRangeBobProvedAtTheCaret() async throws {
        let (model, recordURL) = makeModel()
        model.plainDraft = Self.multi
        model.editorTextDidChange(cursorUTF8Offset: Self.multi.utf8.count)
        await waitUntil { model.picker?.candidates.count == 5 }
        await model.waitForPickerPresentationForTests()
        XCTAssertEqual(model.picker?.replacementRange, CaptureRange(start: 70, end: 78))
        XCTAssertEqual(model.picker?.filterText, "bead c")
        XCTAssertEqual(model.pickerPresentation?.orderedRowIDs.count, 3)
        // Bob's token-start answer ends after `bead`, but the draft rows still
        // edit the whole `((bead c`.
        XCTAssertEqual(completions(recordURL).count, 2)
        XCTAssertTrue(completions(recordURL).last?.contains("--cursor 72") ?? false)

        // The filter clears without a request and shows every vault row.
        model.updatePickerFilter("")
        await model.waitForPickerPresentationForTests()
        XCTAssertEqual(model.pickerPresentation?.orderedRowIDs.count, 5)

        // A chip reopen asks for the wide pool again and keeps those rows.
        model.escapePicker()
        XCTAssertTrue(model.pickerChipVisible)
        model.openPickerFromChip()
        await waitUntil { self.completions(recordURL).count == 3 }
        await waitUntil { model.statusText.hasPrefix("Showing open tasks") }
        await model.waitForPickerPresentationForTests()
        XCTAssertEqual(model.picker?.filterText, "bead c")

        model.acceptPickerRow(id: "draft:1", submitAfterInsert: false)
        XCTAssertEqual(
            model.plainDraft,
            "@sase_bob\n- Migrate bead creation ^migrate-bead\n- Move the bead cards ^cards"
                + "\n- Plan [[sase_bob#^migrate-bead]]")
    }

    // MARK: - Scope

    func testAClosedRoundTripKeepsTheDraftRowsInTheCache() async throws {
        let (model, recordURL) = try await openPickerModel()
        model.togglePickerClosedTasks()
        await waitUntil {
            model.picker?.includesClosedTasks == true && self.draftRows(model).isEmpty
        }
        XCTAssertFalse(completions(recordURL).last?.contains("--draft-candidates") ?? true)

        model.togglePickerClosedTasks()
        await waitUntil { self.draftRows(model) == ["draft:1", "draft:3"] }
        XCTAssertEqual(completions(recordURL).count, 2, "the return toggle asks nothing")
    }

    func testAnOpenFetchFromTheClosedScopeAsksForTheDraftRows() async throws {
        let closed = try completion("closed").candidates
        let cases: [(draft: String, marker: CaptureRange, rows: [String], cursor: Int)] = [
            (Self.pick, CaptureRange(start: 69, end: 71), ["draft:1", "draft:3"], 71),
            // The token start answers with a shorter end, so the rows Bob
            // proved at the caret come back instead.
            (Self.multi, CaptureRange(start: 70, end: 78), ["draft:2", "draft:1"], 72),
        ]
        for (draft, marker, rows, cursor) in cases {
            let (model, recordURL) = makeModel()
            model.plainDraft = draft
            model.editorTextDidChange(cursorUTF8Offset: marker.end)
            await waitUntil { self.draftRows(model).sorted() == rows.sorted() }
            await model.waitForPickerPresentationForTests()
            // A session that opened on Closed has no Open rows to return to.
            model.installWikilinkTaskPickerForPreviews(
                candidates: closed, draft: draft, replacement: marker, includesClosedTasks: true)
            XCTAssertEqual(draftRows(model), [])

            model.togglePickerClosedTasks()
            await waitUntil { self.draftRows(model) == rows }
            let last = try XCTUnwrap(completions(recordURL).last)
            XCTAssertTrue(
                last.contains("--open-first --draft-candidates --cursor \(cursor)"), last)

            let unnamed = try XCTUnwrap(
                rows.first { model.pickerPresentation?.row(id: $0)?.draftSplice != nil })
            model.acceptPickerRow(id: unnamed, submitAfterInsert: false)
            XCTAssertFalse(model.plainDraft.contains("(("), model.plainDraft)
            XCTAssertFalse(model.plainDraft.contains("bead c\n"), model.plainDraft)
            XCTAssertTrue(
                model.plainDraft.contains("Migrate bead creation ^migrate-bead"), model.plainDraft)
        }
    }

    // MARK: - Older Bob

    func testBobWithoutDraftCandidatesStillLinksVaultTasks() async throws {
        let (model, _) = try await openPickerModel(
            environment: ["FAKE_BOB_DRAFT_CANDIDATES_UNSUPPORTED": "1"])
        XCTAssertEqual(
            model.pickerPresentation?.sections.map(\.title), ["This note", "mac_inbox.md"])
        XCTAssertEqual(model.processClient?.draftCandidatesKnownUnsupported, true)
        let presentation = try XCTUnwrap(model.pickerPresentation)
        let cables = try XCTUnwrap(
            presentation.orderedRowIDs.first {
                presentation.row(id: $0)?.insertion == "[[sase_bob#^cables]]"
            })
        model.acceptPickerRow(id: cables, submitAfterInsert: false)
        XCTAssertEqual(
            model.plainDraft,
            Self.pick.replacingOccurrences(of: "((", with: "[[sase_bob#^cables]]"))
    }

    // MARK: - Preview

    func testFixingTheRouteClearsTheWarningFromTheSettledPreview() async throws {
        let dryRun = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: dryRun) }
        try fixtureData("preview-bulk").write(to: dryRun)
        let (model, _) = makeModel(
            environment: ["FAKE_BOB_CAPTURE_DRY_RUN_STDOUT_FILE": dryRun.path])

        // The pane draws the batch in the state; `previewResult` is its first item.
        func settle(_ draft: String) async throws -> CaptureCommandSuccess {
            model.plainDraft = draft
            model.editorTextDidChange(cursorUTF8Offset: draft.utf8.count)
            await waitUntil { model.previewOutputsDraft == draft && !model.isPreviewing }
            return try XCTUnwrap(model.previewState.heldSuccess, draft)
        }
        var shown = try await settle("Plan [[mac_inbox#^bob-beads-dir]]")
        XCTAssertEqual(shown.normalizedCaptures.count, 3)
        XCTAssertEqual(CapturePreviewWarningRow.unresolvedBlockLinkRows(for: shown).count, 2)

        try fixtureData("preview-fixed").write(to: dryRun)
        shown = try await settle("Plan [[sase_bob#^bob-beads-dir]]")
        XCTAssertEqual(shown.normalizedCaptures.count, 2)
        XCTAssertEqual(CapturePreviewWarningRow.unresolvedBlockLinkRows(for: shown), [])
    }

    /// Image review: one amber row per message above the item stack, for a
    /// batch and for a lone item.
    func testRenderUnresolvedLinkWarningsToPNG() throws {
        for name in ["bulk", "lone"] {
            let preview = try JSONDecoder().decode(
                CaptureCommandSuccess.self, from: fixtureData("preview-\(name)"))
            for width in [760, 620] as [CGFloat] {
                for appearance in [NSAppearance.Name.aqua, NSAppearance.Name.darkAqua] {
                    let model = CapturePanelModel()
                    model.previewResults = [preview]
                    model.previewState = .ready(preview)
                    try RenderFixtureWriter.write(
                        PreviewPane(model: model, preview: model.previewPresentation)
                            .frame(width: width),
                        name: "preview-unresolved-link-\(name)-"
                            + (width == 760 ? "wide" : "minimum"),
                        width: width,
                        appearance: appearance
                    )
                }
            }
        }
    }

    // MARK: - Helpers

    private struct Hosted {
        let model: CapturePanelModel
        let controller: CapturePanelController
        let textView: NSTextView
        let panel: NSPanel
        let recordURL: URL

        var record: String { (try? String(contentsOf: recordURL, encoding: .utf8)) ?? "" }
    }

    private func unnamedCandidate(edits: [CaptureDraftEdit]) -> CaptureCompletionCandidate {
        CaptureCompletionCandidate(
            replacement: "[[a#^b]]",
            text: "Migrate bead creation",
            linkTarget: "a",
            blockIDSuggestions: ["b"],
            group: "in_draft",
            draftTaskRef: "draft:3",
            inDraft: CaptureDraftTaskPosition(item: 3, relation: "below"),
            draftEdits: edits,
            finalCursor: 77,
            actionSummary: "Inserts [[a#^b]] and names item 3 ^b"
        )
    }

    private func draftRows(_ model: CapturePanelModel) -> [String] {
        (model.pickerPresentation?.orderedRowIDs ?? []).filter { $0.hasPrefix("draft:") }
    }

    /// The recorded blocks of every write, one per `capture` without a dry run.
    private func writes(_ hosted: Hosted) -> [String] {
        hosted.record.components(separatedBy: "argv=").filter {
            $0.hasPrefix("capture ") && !$0.contains("--dry-run")
        }
    }

    private func completions(_ recordURL: URL) -> [String] {
        ((try? String(contentsOf: recordURL, encoding: .utf8)) ?? "")
            .components(separatedBy: "\n")
            .filter { $0.hasPrefix("argv=capture-complete") }
    }

    private func caretPrefix(_ hosted: Hosted) -> String {
        let selection = hosted.textView.selectedRange()
        XCTAssertEqual(selection.length, 0)
        return (hosted.textView.string as NSString).substring(to: selection.location)
    }

    private func makeModel(
        environment extra: [String: String] = [:]
    ) -> (CapturePanelModel, URL) {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        var environment = extra
        environment["HOME"] = "/tmp"
        environment["PATH"] = "/usr/bin:/bin"
        environment["FAKE_BOB_DRAFT_LINK"] = "1"
        environment["FAKE_BOB_RECORD_PATH"] = recordURL.path
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: Self.testsDirectory
                    .appendingPathComponent("Fixtures/fake-bob").path,
                environment: environment
            ),
            debounceNanoseconds: 0
        )
        return (model, recordURL)
    }

    private func openPickerModel(
        environment: [String: String] = [:]
    ) async throws -> (CapturePanelModel, URL) {
        let (model, recordURL) = makeModel(environment: environment)
        model.plainDraft = Self.pick
        model.editorTextDidChange(cursorUTF8Offset: 71)
        await waitUntil { model.pickerVisible }
        await model.waitForPickerPresentationForTests()
        XCTAssertTrue(model.pickerSourceIsWikilinkTask)
        return (model, recordURL)
    }

    private func openPicker() async throws -> Hosted {
        let hosted = try makeHostedEditor()
        try await openPicker(hosted)
        return hosted
    }

    /// Types the second `(` and waits for Bob's rows.
    private func openPicker(_ hosted: Hosted) async throws {
        typeKey("(", hosted)
        XCTAssertEqual(hosted.textView.string, Self.pick)
        await waitUntil { hosted.model.pickerPresentation?.sections.first?.kind == .inDraft }
        await hosted.model.waitForPickerPresentationForTests()
        CapturePanelController.closeUndoGroupForNextEdit(hosted.textView)
    }

    /// The panel on `head` + `tail`, with the caret after the first `(`.
    private func makeHostedEditor(environment: [String: String] = [:]) throws -> Hosted {
        let (model, recordURL) = makeModel(environment: environment)
        let controller = CapturePanelController(model: model)
        let panel = controller.makePanelIfNeeded()
        let draft = Self.head + Self.tail
        let textView = NSTextView()
        textView.isEditable = true
        textView.allowsUndo = true
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.string = draft
        textView.setSelectedRange(NSRange(location: (Self.head as NSString).length, length: 0))
        model.plainDraft = draft
        if let index = attributedStringIndex(
            in: model.attributedDraft, utf8Offset: Self.head.utf8.count)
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

    private func key(
        _ keyCode: UInt16,
        _ modifiers: NSEvent.ModifierFlags = [],
        characters: String = "\r"
    ) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: modifiers,
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: 0,
            context: nil,
            characters: keyCode == 48 ? "\t" : characters,
            charactersIgnoringModifiers: keyCode == 48 ? "\t" : characters,
            isARepeat: false,
            keyCode: keyCode
        )!
    }

    /// One physical key: routing sees the key-down, AppKit inserts it, and the
    /// editor binding mirrors the text.
    private func typeKey(_ text: String, _ hosted: Hosted) {
        XCTAssertNotNil(hosted.controller.routeKeyDown(key(25, .shift, characters: text)), text)
        hosted.textView.insertText(text, replacementRange: hosted.textView.selectedRange())
        let draft = hosted.textView.string
        let caret =
            utf8Offset(in: draft, utf16Offset: hosted.textView.selectedRange().location)
            ?? draft.utf8.count
        hosted.model.attributedDraft = AttributedString(draft)
        if let index = attributedStringIndex(in: hosted.model.attributedDraft, utf8Offset: caret) {
            hosted.model.editorSelection = AttributedTextSelection(insertionPoint: index)
        }
        hosted.model.editorTextDidChange(cursorUTF8Offset: caret)
    }

    private static let testsDirectory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()

    private func fixtureData(_ name: String) throws -> Data {
        try Data(
            contentsOf: Self.testsDirectory
                .appendingPathComponent("Fixtures/draft-link-\(name).json"))
    }

    private func completion(_ name: String) throws -> CaptureCompletionResponse {
        try JSONDecoder().decode(
            CaptureCompletionResponse.self, from: fixtureData("complete-\(name)"))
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
