import AppKit
import CaptureCore
import XCTest

@testable import BobMacCapture

@MainActor
final class CaptureTemplateShelfModelTests: XCTestCase {
    func testOpeningRulesCoverPromptEmptyTemplateDraftEmptyShelfLoadingAndOldBob() async throws {
        let shelf = SavedTemplateShelf()
        shelf.replaceCacheForTests(templates: Self.threeTemplates)
        let model = CapturePanelModel(savedTemplateShelf: shelf)

        model.presentTemplateShelf()
        XCTAssertTrue(model.isTemplateShelfPresented)
        model.dismissTemplateShelf()

        model.plainDraft = ""
        model.presentTemplateShelf()
        XCTAssertTrue(model.isTemplateShelfPresented)
        model.dismissTemplateShelf()

        model.plainDraft = "Buy milk @grocery"
        model.setParsedTemplateForTests(nil, draft: model.plainDraft)
        model.presentTemplateShelf()
        XCTAssertTrue(model.isTemplateShelfPresented, "a draft with no template opens the shelf")
        model.dismissTemplateShelf()

        model.plainDraft = "Buy {0} %t\n\n"
        model.setParsedTemplateForTests(CaptureParseTemplate(fieldCount: 1), draft: model.plainDraft)
        model.presentTemplateShelf()
        XCTAssertFalse(model.isTemplateShelfPresented)
        XCTAssertEqual(model.statusText, "This draft already has a template")

        model.plainDraft = ""
        model.setParsedTemplateForTests(nil, draft: "")
        shelf.replaceCacheForTests(templates: [])
        model.presentTemplateShelf()
        XCTAssertFalse(model.isTemplateShelfPresented)
        XCTAssertEqual(
            model.statusText,
            "No saved templates yet — add %t to the first item to start one"
        )

        let loading = SavedTemplateShelf()
        let loadingModel = CapturePanelModel(savedTemplateShelf: loading)
        loadingModel.presentTemplateShelf()
        XCTAssertFalse(loadingModel.isTemplateShelfPresented)
        XCTAssertEqual(loadingModel.statusText, "Loading saved templates…")

        let oldBob = SavedTemplateShelf()
        oldBob.replaceCacheForTests(templates: [], availability: .unsupported)
        let oldModel = CapturePanelModel(savedTemplateShelf: oldBob)
        oldModel.presentTemplateShelf()
        XCTAssertFalse(oldModel.isTemplateShelfPresented)
        XCTAssertEqual(oldModel.statusText, "Update bob to use saved templates")
        XCTAssertFalse(oldModel.savedTemplatesFooterVisible)

        let stash = CanceledDraftStash(capacity: 10)
        stash.push("retained")
        let promptModel = CapturePanelModel(
            canceledDraftStash: stash,
            savedTemplateShelf: shelf
        )
        shelf.replaceCacheForTests(templates: Self.threeTemplates)
        promptModel.installMissingTaskCompletionForPrompt()
        promptModel.acceptSelectedCompletion()
        promptModel.presentTemplateShelf()
        XCTAssertFalse(promptModel.isTemplateShelfPresented)
        XCTAssertEqual(
            promptModel.statusText,
            "Finish or cancel the block ID prompt before opening templates"
        )

        let pickerModel = CapturePanelModel(savedTemplateShelf: shelf)
        shelf.replaceCacheForTests(templates: Self.threeTemplates)
        pickerModel.picker = CapturePickerState(
            source: .taskLink,
            draftSnapshot: "note @Cash+",
            replacementRange: CaptureRange(start: 10, end: 15),
            restoreCursor: 15,
            candidates: [],
            warnings: [],
            filterText: "",
            selectedRowID: nil,
            visibleRowBudget: 4,
            snapshotIsPartial: false
        )
        pickerModel.presentTemplateShelf()
        XCTAssertFalse(pickerModel.isTemplateShelfPresented)
        XCTAssertEqual(
            pickerModel.statusText,
            "Finish or cancel the picker before opening templates"
        )
    }

    func testPickInsertsEmptyAndRowsFirstDraftsAsOneEdit() {
        let shelf = SavedTemplateShelf()
        shelf.replaceCacheForTests(templates: Self.threeTemplates)
        let model = CapturePanelModel(savedTemplateShelf: shelf)
        let first = Self.threeTemplates[0]

        model.presentTemplateShelf()
        model.useSelectedTemplate()

        XCTAssertEqual(model.plainDraft, first.draft)
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), first.cursor)
        XCTAssertEqual(model.templateOrigin, first.id)
        XCTAssertEqual(model.templateShelfCount, Self.threeTemplates.count - 1)
        XCTAssertFalse(model.isTemplateShelfPresented)

        let rowsModel = CapturePanelModel(savedTemplateShelf: shelf)
        rowsModel.plainDraft = "Acme acme https://example.com"
        rowsModel.setParsedTemplateForTests(nil, draft: rowsModel.plainDraft)
        let caret = rowsModel.plainDraft.utf8.count
        rowsModel.editorSelectionDidChange(cursorUTF8Offset: caret)
        rowsModel.presentTemplateShelf()
        rowsModel.useTemplate(at: 0)

        XCTAssertEqual(rowsModel.plainDraft, first.draft + "Acme acme https://example.com")
        XCTAssertEqual(rowsModel.collapsedSelectionUTF8Offset(), caret + first.draft.utf8.count)
    }

    func testPickThroughNativeTextViewUndoesInOneStepForEmptyAndRowsFirstDrafts() {
        let shelf = SavedTemplateShelf()
        shelf.replaceCacheForTests(templates: Self.threeTemplates)
        let first = Self.threeTemplates[0]

        let emptyWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 80),
            styleMask: [.titled],
            backing: .buffered,
            defer: true
        )
        emptyWindow.isReleasedWhenClosed = false
        defer { emptyWindow.close() }
        let emptyView = makeTextView("")
        emptyWindow.contentView?.addSubview(emptyView)
        emptyWindow.makeFirstResponder(emptyView)
        let emptyModel = CapturePanelModel(savedTemplateShelf: shelf)
        wireInsert(emptyModel, textView: emptyView)
        emptyModel.presentTemplateShelf()
        emptyModel.useSelectedTemplate()
        XCTAssertEqual(emptyView.string, first.draft)
        XCTAssertEqual(emptyView.selectedRange(), utf16Selection(in: first.draft, utf8: first.cursor))
        XCTAssertTrue(emptyView.undoManager?.canUndo ?? false)
        emptyView.undoManager?.undo()
        XCTAssertEqual(emptyView.string, "")
        XCTAssertEqual(emptyView.selectedRange(), NSRange(location: 0, length: 0))

        let existing = "Acme acme https://example.com"
        let rowsWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 80),
            styleMask: [.titled],
            backing: .buffered,
            defer: true
        )
        rowsWindow.isReleasedWhenClosed = false
        defer { rowsWindow.close() }
        let rowsView = makeTextView(existing)
        rowsWindow.contentView?.addSubview(rowsView)
        rowsWindow.makeFirstResponder(rowsView)
        let rowsModel = CapturePanelModel(savedTemplateShelf: shelf)
        rowsModel.plainDraft = existing
        rowsModel.setParsedTemplateForTests(nil, draft: existing)
        rowsModel.editorSelectionDidChange(cursorUTF8Offset: existing.utf8.count)
        wireInsert(rowsModel, textView: rowsView)
        rowsModel.presentTemplateShelf()
        rowsModel.useTemplate(at: 0)
        XCTAssertEqual(rowsView.string, first.draft + existing)
        rowsView.undoManager?.undo()
        XCTAssertEqual(rowsView.string, existing)
        XCTAssertEqual(
            rowsView.selectedRange(),
            NSRange(location: (existing as NSString).length, length: 0)
        )
    }

    func testArmDisarmAndDeleteIncludingFailureRestoreAndLastEntryClose() async throws {
        let shelf = SavedTemplateShelf()
        shelf.replaceCacheForTests(templates: Self.threeTemplates)
        let model = CapturePanelModel(savedTemplateShelf: shelf)
        model.presentTemplateShelf()

        model.armOrConfirmTemplateDelete()
        XCTAssertEqual(model.armedDeleteTemplateID, Self.threeTemplates[0].id)
        XCTAssertEqual(model.statusText, "Press ⌃D again to delete template 1")
        XCTAssertEqual(
            model.spokenStatus(model.statusText),
            "Press Control-D again to delete template 1"
        )

        model.selectNextTemplateEntry()
        XCTAssertNil(model.armedDeleteTemplateID)
        XCTAssertEqual(model.statusText, "Template kept")

        model.statusText = "Templates opened"
        model.selectPreviousTemplateEntry()
        XCTAssertEqual(
            model.statusText,
            "Templates opened",
            "navigation when idle must not announce Template kept"
        )

        model.armOrConfirmTemplateDelete()
        model.escapeTemplateShelf()
        XCTAssertTrue(model.isTemplateShelfPresented)
        XCTAssertNil(model.armedDeleteTemplateID)
        XCTAssertEqual(model.statusText, "Template kept")

        model.statusText = "Templates opened"
        model.escapeTemplateShelf()
        XCTAssertFalse(model.isTemplateShelfPresented)
        XCTAssertEqual(
            model.statusText,
            "Templates opened",
            "closing an unarmed shelf must not announce Template kept"
        )

        model.presentTemplateShelf()
        model.armOrConfirmTemplateDelete()
        model.dismissTemplateShelf()
        XCTAssertFalse(model.isTemplateShelfPresented)
        XCTAssertNil(model.armedDeleteTemplateID)
        XCTAssertEqual(model.statusText, "Template kept")

        let failingClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_TEMPLATES_DELETE_FIXTURE": "capture-templates-delete-error.json",
            ]
        )
        model.processClient = failingClient
        await waitUntil { shelf.templates.first?.id == "3e96cbec7865" }
        let originalIDs = shelf.templates.map(\.id)
        model.presentTemplateShelf()
        model.armOrConfirmTemplateDelete()
        model.armOrConfirmTemplateDelete()
        XCTAssertEqual(model.templateShelfCount, 2)
        await waitUntil {
            model.templateShelfCount == 3 && model.statusText.contains("shelf locked")
        }
        XCTAssertEqual(model.savedTemplateShelf.templates.map(\.id), originalIDs)

        let lastShelf = SavedTemplateShelf()
        lastShelf.replaceCacheForTests(templates: [Self.threeTemplates[0]])
        let lastModel = CapturePanelModel(savedTemplateShelf: lastShelf)
        lastModel.presentTemplateShelf()
        lastModel.armOrConfirmTemplateDelete()
        lastModel.armOrConfirmTemplateDelete()
        XCTAssertFalse(lastModel.isTemplateShelfPresented)
        XCTAssertEqual(lastModel.statusText, "Template deleted · shelf is empty")
        XCTAssertTrue(lastShelf.isEmpty)
    }

    func testCurrentWireDeleteRemovesTheRequestedTemplateAndReportsMissingIDs() async throws {
        let shelf = SavedTemplateShelf()
        let recordURL = temporaryURL("capture-template-delete-record")
        defer { try? FileManager.default.removeItem(at: recordURL) }
        defer {
            try? FileManager.default.removeItem(
                at: URL(fileURLWithPath: recordURL.path + ".templates-deleted")
            )
        }
        let model = CapturePanelModel(savedTemplateShelf: shelf)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_TEMPLATES_LIST_FIXTURE": "capture-templates-list-populated.json",
                "FAKE_BOB_TEMPLATES_LIST_AFTER_DELETE_FIXTURE":
                    "capture-templates-list-after-delete.json",
                "FAKE_BOB_TEMPLATES_DELETE_FIXTURE": "capture-templates-delete.json",
            ]
        )
        await waitUntil { shelf.templates.first?.id == "3e96cbec7865" }
        model.presentTemplateShelf()

        model.armOrConfirmTemplateDelete()
        model.armOrConfirmTemplateDelete()
        await waitUntil {
            shelf.templates.first?.id == "a132f04b26f3"
                && !shelf.templates.contains(where: { $0.id == "3e96cbec7865" })
                && (try? String(contentsOf: recordURL, encoding: .utf8))?
                    .contains("argv=capture-templates delete 3e96cbec7865") == true
        }

        XCTAssertEqual(model.templateShelfCount, 2)
        XCTAssertEqual(model.statusText, "Template deleted")
        let record = try String(contentsOf: recordURL, encoding: .utf8)
        XCTAssertTrue(record.contains("capture-templates delete"))
        XCTAssertTrue(record.contains("3e96cbec7865"))
    }

    func testControlTAndControlSSwitchBetweenShelfAndStash() {
        let stash = CanceledDraftStash(capacity: 10)
        stash.push("retained")
        let shelf = SavedTemplateShelf()
        shelf.replaceCacheForTests(templates: Self.threeTemplates)
        let model = CapturePanelModel(canceledDraftStash: stash, savedTemplateShelf: shelf)

        model.presentStashPicker()
        XCTAssertTrue(model.isStashPickerPresented)
        model.toggleTemplateShelf()
        XCTAssertFalse(model.isStashPickerPresented)
        XCTAssertTrue(model.isTemplateShelfPresented)

        model.armOrConfirmTemplateDelete()
        model.switchTemplateShelfToStash()
        XCTAssertTrue(model.isStashPickerPresented)
        XCTAssertFalse(model.isTemplateShelfPresented)
        XCTAssertNil(model.armedDeleteTemplateID)
        XCTAssertEqual(model.statusText, "Canceled draft stash opened")

        model.toggleTemplateShelf()
        model.armOrConfirmTemplateDelete()
        model.plainDraft = "live draft"
        model.switchTemplateShelfToStash()
        XCTAssertTrue(model.isTemplateShelfPresented)
        XCTAssertFalse(model.isStashPickerPresented)
        XCTAssertNil(model.armedDeleteTemplateID)
        XCTAssertEqual(
            model.statusText,
            "Capture, retain, or cancel the current draft before opening stash"
        )
    }

    func testStaleRefreshWhileOpenKeepsSelectedIdAndClampsOtherwise() {
        let shelf = SavedTemplateShelf()
        shelf.replaceCacheForTests(templates: Self.threeTemplates)
        let model = CapturePanelModel(savedTemplateShelf: shelf)
        model.presentTemplateShelf()
        model.selectNextTemplateEntry()
        XCTAssertEqual(model.selectedTemplateEntry?.id, Self.threeTemplates[1].id)

        shelf.replaceCacheForTests(templates: [
            Self.threeTemplates[1],
            Self.threeTemplates[2],
        ])
        XCTAssertEqual(model.selectedTemplateEntry?.id, Self.threeTemplates[1].id)
        XCTAssertTrue(model.isTemplateShelfPresented)

        shelf.replaceCacheForTests(templates: [Self.threeTemplates[0]])
        XCTAssertEqual(model.selectedTemplateEntry?.id, Self.threeTemplates[0].id)
        XCTAssertEqual(model.selectedTemplateIndex, 0)
    }

    func testRefreshWhileArmedUpdatesPromptOnReorderAndDisarmsWithoutKeptOnRemoval() {
        let shelf = SavedTemplateShelf()
        shelf.replaceCacheForTests(templates: Self.threeTemplates)
        let model = CapturePanelModel(savedTemplateShelf: shelf)
        model.presentTemplateShelf()
        model.selectNextTemplateEntry()
        XCTAssertEqual(model.selectedTemplateEntry?.id, Self.threeTemplates[1].id)

        model.armOrConfirmTemplateDelete()
        XCTAssertEqual(model.armedDeleteTemplateID, Self.threeTemplates[1].id)
        XCTAssertEqual(model.statusText, "Press ⌃D again to delete template 2")
        XCTAssertEqual(
            model.spokenStatus(model.statusText),
            "Press Control-D again to delete template 2"
        )

        let reorderedTarget = CaptureSavedTemplate(
            index: 1,
            id: Self.threeTemplates[1].id,
            text: Self.threeTemplates[1].text,
            draft: Self.threeTemplates[1].draft,
            cursor: Self.threeTemplates[1].cursor,
            fieldCount: Self.threeTemplates[1].fieldCount,
            lineCount: Self.threeTemplates[1].lineCount,
            route: Self.threeTemplates[1].route
        )
        let demotedFirst = CaptureSavedTemplate(
            index: 2,
            id: Self.threeTemplates[0].id,
            text: Self.threeTemplates[0].text,
            draft: Self.threeTemplates[0].draft,
            cursor: Self.threeTemplates[0].cursor,
            fieldCount: Self.threeTemplates[0].fieldCount,
            lineCount: Self.threeTemplates[0].lineCount,
            route: Self.threeTemplates[0].route
        )
        shelf.replaceCacheForTests(templates: [
            reorderedTarget,
            demotedFirst,
            Self.threeTemplates[2],
        ])
        XCTAssertEqual(model.selectedTemplateIndex, 0)
        XCTAssertEqual(model.selectedTemplateEntry?.id, Self.threeTemplates[1].id)
        XCTAssertEqual(model.armedDeleteTemplateID, Self.threeTemplates[1].id)
        XCTAssertEqual(model.statusText, "Press ⌃D again to delete template 1")
        XCTAssertEqual(
            model.spokenStatus(model.statusText),
            "Press Control-D again to delete template 1"
        )

        let remainingSecond = CaptureSavedTemplate(
            index: 2,
            id: Self.threeTemplates[2].id,
            text: Self.threeTemplates[2].text,
            draft: Self.threeTemplates[2].draft,
            cursor: Self.threeTemplates[2].cursor,
            fieldCount: Self.threeTemplates[2].fieldCount,
            lineCount: Self.threeTemplates[2].lineCount,
            route: Self.threeTemplates[2].route
        )
        shelf.replaceCacheForTests(templates: [Self.threeTemplates[0], remainingSecond])
        XCTAssertEqual(model.selectedTemplateEntry?.id, Self.threeTemplates[0].id)
        XCTAssertNil(model.armedDeleteTemplateID)
        XCTAssertEqual(model.statusText, "")
        XCTAssertNotEqual(model.statusText, "Template kept")

        // The next Control-D must only arm the replacement neighbour, never delete it.
        model.armOrConfirmTemplateDelete()
        XCTAssertEqual(model.armedDeleteTemplateID, Self.threeTemplates[0].id)
        XCTAssertEqual(model.templateShelfCount, 2)
        XCTAssertEqual(model.statusText, "Press ⌃D again to delete template 1")

        // Emptying the shelf while armed clears the prompt without announcing Template kept.
        shelf.replaceCacheForTests(templates: [])
        XCTAssertFalse(model.isTemplateShelfPresented)
        XCTAssertNil(model.armedDeleteTemplateID)
        XCTAssertEqual(model.statusText, "")
    }

    func testCheckoutCountHidesOriginAndDiscardMakesItVisibleAgain() {
        let shelf = SavedTemplateShelf()
        shelf.replaceCacheForTests(templates: Self.threeTemplates)
        let model = CapturePanelModel(savedTemplateShelf: shelf)
        model.plainDraft = Self.threeTemplates[0].draft
        model.templateOrigin = Self.threeTemplates[0].id

        XCTAssertEqual(model.templateShelfCount, 2)
        XCTAssertEqual(model.templateEntries.map(\.id), ["a132f04b26f3", "3e96cbec7865"])
        XCTAssertEqual(model.templateEntries.map(\.index), [1, 2])

        model.discardDraft()

        XCTAssertNil(model.templateOrigin)
        XCTAssertEqual(model.templateShelfCount, 3)
        XCTAssertEqual(
            model.templateEntries.map(\.id),
            ["1a5b06a8bf68", "a132f04b26f3", "3e96cbec7865"]
        )
    }

    func testEscapeAndFailedCaptureKeepCheckoutAndSubmitCarriesOrigin() async throws {
        let shelf = SavedTemplateShelf()
        let recordURL = temporaryURL("capture-template-failure-record")
        defer { try? FileManager.default.removeItem(at: recordURL) }
        let model = CapturePanelModel(savedTemplateShelf: shelf)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_CAPTURE_STDOUT": #"{"ok":false,"error":"capture failed","code":"capture_failed"}"#,
                "FAKE_BOB_CAPTURE_EXIT": "1",
            ]
        )
        await waitUntil { shelf.availability == .available }
        model.plainDraft = Self.threeTemplates[0].draft
        model.templateOrigin = Self.threeTemplates[0].id
        model.setParsedTemplateForTests(CaptureParseTemplate(fieldCount: 3), draft: model.plainDraft)

        model.closeRetainingDraft()
        XCTAssertEqual(model.templateOrigin, Self.threeTemplates[0].id)
        XCTAssertEqual(model.plainDraft, Self.threeTemplates[0].draft)

        model.installCompatibleCaptureGrammarForTests()
        model.submit(openAfterCapture: false)
        await waitUntil { !model.isSubmitting }

        XCTAssertEqual(model.templateOrigin, Self.threeTemplates[0].id)
        XCTAssertEqual(model.plainDraft, Self.threeTemplates[0].draft)
        let record = try String(contentsOf: recordURL, encoding: .utf8)
        XCTAssertTrue(
            record.contains(
                "argv=capture --format json --refuse-override --template-origin 1a5b06a8bf68 --"
            )
        )
    }

    func testCurrentFreshParseWithoutTemplateReleasesCheckoutButPendingParseDoesNot() async throws {
        let shelf = SavedTemplateShelf()
        let client = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_PARSE_FIXTURE": "directive-parse-ordinary-task.json",
            ]
        )
        let pendingModel = CapturePanelModel(
            debounceNanoseconds: 10_000_000_000,
            savedTemplateShelf: shelf
        )
        pendingModel.processClient = client
        await waitUntil { shelf.availability == .available }
        pendingModel.plainDraft = Self.threeTemplates[0].draft
        pendingModel.templateOrigin = Self.threeTemplates[0].id
        pendingModel.setParsedTemplateForTests(
            CaptureParseTemplate(fieldCount: 3),
            draft: pendingModel.plainDraft
        )

        pendingModel.plainDraft = "Buy milk @grocery"
        pendingModel.editorTextDidChange()
        XCTAssertEqual(pendingModel.templateOrigin, Self.threeTemplates[0].id)

        let currentModel = CapturePanelModel(debounceNanoseconds: 0, savedTemplateShelf: shelf)
        currentModel.processClient = client
        await waitUntil { shelf.availability == .available }
        currentModel.plainDraft = "Buy milk @grocery"
        currentModel.templateOrigin = Self.threeTemplates[0].id
        currentModel.editorTextDidChange()

        await waitUntil { currentModel.templateOrigin == nil }
    }

    func testControlCStashesDraftWithoutCheckoutAndRestoringDoesNotRestoreOrigin() throws {
        let stash = CanceledDraftStash(capacity: 10)
        let shelf = SavedTemplateShelf()
        shelf.replaceCacheForTests(templates: Self.threeTemplates)
        let model = CapturePanelModel(canceledDraftStash: stash, savedTemplateShelf: shelf)
        model.plainDraft = Self.threeTemplates[0].draft
        model.templateOrigin = Self.threeTemplates[0].id

        model.stashDraftAndClose()

        XCTAssertNil(model.templateOrigin)
        XCTAssertEqual(model.statusText, "Canceled draft stashed · template kept")
        XCTAssertEqual(stash.entries.first?.text, Self.threeTemplates[0].draft)

        model.presentStashPicker()
        model.restoreStashEntry(id: try XCTUnwrap(stash.entries.first?.id))
        XCTAssertEqual(model.plainDraft, Self.threeTemplates[0].draft)
        XCTAssertNil(model.templateOrigin)
    }

    func testCommandSavesTemplateChecksItOutAndUsesOriginOnEdits() async throws {
        let shelf = SavedTemplateShelf()
        let recordURL = temporaryURL("capture-template-save-record")
        defer { try? FileManager.default.removeItem(at: recordURL) }
        let model = CapturePanelModel(savedTemplateShelf: shelf)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_TEMPLATES_LIST_FIXTURE": "capture-templates-list-empty.json",
                "FAKE_BOB_TEMPLATES_SAVE_FIXTURE": "capture-templates-save-new.json",
            ]
        )
        await waitUntil { shelf.availability == .available }
        let newDraft = "Apply to {0}! @job_2026_apply_29:{1} %t\n- **URL**: {2}\n\n"
        model.plainDraft = newDraft
        model.setParsedTemplateForTests(CaptureParseTemplate(fieldCount: 3), draft: newDraft)

        model.saveTemplateFromKeyboard()
        await waitUntil { !model.isSavingTemplate }

        XCTAssertEqual(model.plainDraft, newDraft)
        XCTAssertEqual(model.templateOrigin, "24370f765a9b")
        XCTAssertEqual(model.statusText, "Template saved — ⌃T to reuse")
        XCTAssertNil(model.errorMessage)
        let record = try String(contentsOf: recordURL, encoding: .utf8)
        XCTAssertTrue(record.contains("argv=capture-templates save --format json -- Apply to {0}!"))
        XCTAssertFalse(record.contains("argv=capture-templates save --format json --template-origin"))

        model.templateOrigin = "24370f765a9b"
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_TEMPLATES_LIST_FIXTURE": "capture-templates-list-after-new.json",
                "FAKE_BOB_TEMPLATES_SAVE_FIXTURE": "capture-templates-save-replaced.json",
            ]
        )
        await waitUntil {
            let output = try? String(contentsOf: recordURL, encoding: .utf8)
            return (output?.components(separatedBy: "argv=capture-templates --format json").count ?? 0) >= 2
        }
        await waitUntil { shelf.templates.map(\.id) == ["24370f765a9b"] }
        let replacementDraft = "Apply for {0} at {1} for {2} %t\n\n"
        model.plainDraft = replacementDraft
        model.templateOrigin = "24370f765a9b"
        model.setParsedTemplateForTests(
            CaptureParseTemplate(fieldCount: 3), draft: replacementDraft)
        model.saveTemplateFromKeyboard()
        await waitUntil { !model.isSavingTemplate && model.templateOrigin == "1a5b06a8bf68" }
        XCTAssertEqual(model.statusText, "Template updated")
        let updatedRecord = try String(contentsOf: recordURL, encoding: .utf8)
        XCTAssertTrue(
            updatedRecord.contains(
                "argv=capture-templates save --format json --template-origin 24370f765a9b --"
            )
        )

        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_TEMPLATES_LIST_FIXTURE": "capture-templates-list-populated.json",
            ]
        )
        await waitUntil { shelf.templates.contains(where: { $0.id == "1a5b06a8bf68" }) }
        XCTAssertEqual(model.templateShelfCount, 2)
    }

    func testCommandSRefusalStaysInStatusAndOldBobDoesNotAttemptSave() async throws {
        let shelf = SavedTemplateShelf()
        let model = CapturePanelModel(savedTemplateShelf: shelf)
        model.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_TEMPLATES_SAVE_FIXTURE": "capture-templates-save-invalid.json",
            ]
        )
        await waitUntil { shelf.availability == .available }
        model.plainDraft = Self.threeTemplates[0].draft
        model.setParsedTemplateForTests(CaptureParseTemplate(fieldCount: 3), draft: model.plainDraft)

        model.saveTemplateFromKeyboard()
        await waitUntil { !model.isSavingTemplate }
        XCTAssertTrue(model.statusText.contains("template"))
        XCTAssertNil(model.errorMessage)

        let oldShelf = SavedTemplateShelf()
        let oldModel = CapturePanelModel(savedTemplateShelf: oldShelf)
        oldModel.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_TEMPLATES_UNSUPPORTED": "1",
            ]
        )
        await waitUntil { oldShelf.isUnsupported }
        oldModel.plainDraft = Self.threeTemplates[0].draft
        oldModel.setParsedTemplateForTests(CaptureParseTemplate(fieldCount: 3), draft: oldModel.plainDraft)
        oldModel.saveTemplateFromKeyboard()
        XCTAssertEqual(oldModel.statusText, "Update bob to use saved templates")
        XCTAssertFalse(oldModel.isSavingTemplate)
    }

    func testSuccessfulTemplateCaptureStatusAndCheckoutSettlementAcrossOutcomes() async throws {
        let cases: [(String, String)] = [
            ("capture-template-saved-new.json", " · Template saved — ⌃T to reuse"),
            ("capture-template-saved-replaced.json", " · Template updated"),
            ("capture-template-saved-updated.json", ""),
            ("capture-template-not-saved.json", " · Template not saved: write shelf: File exists (os error 17)"),
        ]
        for (fixture, expectedSuffix) in cases {
            let shelf = SavedTemplateShelf()
            let recordURL = temporaryURL("capture-template-submit-\(fixture)")
            defer { try? FileManager.default.removeItem(at: recordURL) }
            let model = CapturePanelModel(savedTemplateShelf: shelf)
            model.processClient = BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "FAKE_BOB_RECORD_PATH": recordURL.path,
                    "FAKE_BOB_CAPTURE_TEMPLATE_FIXTURE": fixture,
                ]
            )
            await waitUntil { shelf.availability == .available }
            model.plainDraft = Self.threeTemplates[0].draft
            model.templateOrigin = Self.threeTemplates[0].id
            model.setParsedTemplateForTests(CaptureParseTemplate(fieldCount: 3), draft: model.plainDraft)

            model.installCompatibleCaptureGrammarForTests()
            model.submit(openAfterCapture: false)
            await waitUntil { !model.isSubmitting }

            XCTAssertEqual(model.plainDraft, "")
            XCTAssertNil(model.templateOrigin)
            if expectedSuffix.isEmpty {
                XCTAssertFalse(model.statusText.contains("Template saved"))
            } else {
                XCTAssertTrue(model.statusText.hasSuffix(expectedSuffix), model.statusText)
            }
            let record = try String(contentsOf: recordURL, encoding: .utf8)
            XCTAssertTrue(record.contains("--template-origin 1a5b06a8bf68 --"))
        }
    }

    func testEditorEmptyingReleasesCheckoutAndSettingsCanClearShelf() async throws {
        let shelf = SavedTemplateShelf()
        shelf.replaceCacheForTests(templates: Self.threeTemplates)
        let model = CapturePanelModel(savedTemplateShelf: shelf)
        model.plainDraft = Self.threeTemplates[0].draft
        model.templateOrigin = Self.threeTemplates[0].id
        model.attributedDraft = AttributedString()
        model.editorTextDidChange()
        XCTAssertNil(model.templateOrigin)

        let recordURL = temporaryURL("capture-template-clear-record")
        defer { try? FileManager.default.removeItem(at: recordURL) }
        shelf.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_TEMPLATES_CLEAR_FIXTURE": "capture-templates-clear.json",
                "FAKE_BOB_TEMPLATES_LIST_FIXTURE": "capture-templates-list-empty.json",
            ]
        )
        let response = try await shelf.clearSavedTemplates()
        await waitUntil { shelf.templates.isEmpty }
        XCTAssertEqual(response?.ok, true)
        let record = try String(contentsOf: recordURL, encoding: .utf8)
        XCTAssertTrue(record.contains("argv=capture-templates clear --format json"))
    }

    func testCommandSPresentsBobsNonTemplateRefusalAndDoublePressDoesNotStartSecondSave() async throws {
        let refusalModel = CapturePanelModel()
        let refusalRecord = temporaryURL("capture-template-refusal-record")
        defer { try? FileManager.default.removeItem(at: refusalRecord) }
        refusalModel.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": refusalRecord.path,
                "FAKE_BOB_TEMPLATES_SAVE_FIXTURE": "capture-templates-save-not-template.json",
            ]
        )
        refusalModel.plainDraft = "Buy milk"
        refusalModel.saveTemplateFromKeyboard()
        await waitUntil { !refusalModel.isSavingTemplate }
        XCTAssertEqual(
            refusalModel.statusText,
            "add `%t` to the draft's first item to save it as a template"
        )

        let shelf = SavedTemplateShelf()
        let recordURL = temporaryURL("capture-template-double-save-record")
        defer { try? FileManager.default.removeItem(at: recordURL) }
        let savingModel = CapturePanelModel(savedTemplateShelf: shelf)
        savingModel.processClient = BobProcessClient(
            executablePath: try fakeBobPath(),
            environment: [
                "HOME": "/tmp",
                "PATH": "/usr/bin:/bin",
                "FAKE_BOB_RECORD_PATH": recordURL.path,
                "FAKE_BOB_DELAY_SECONDS": "0.1",
            ]
        )
        await waitUntil { shelf.availability == .available }
        savingModel.plainDraft = Self.threeTemplates[0].draft
        savingModel.setParsedTemplateForTests(CaptureParseTemplate(fieldCount: 3), draft: savingModel.plainDraft)
        savingModel.saveTemplateFromKeyboard()
        savingModel.saveTemplateFromKeyboard()
        await waitUntil { !savingModel.isSavingTemplate }
        let record = try String(contentsOf: recordURL, encoding: .utf8)
        XCTAssertEqual(record.components(separatedBy: "argv=capture-templates save ").count - 1, 1)
    }

    func testPrepareForDismissalClosesTheShelf() {
        let shelf = SavedTemplateShelf()
        shelf.replaceCacheForTests(templates: Self.threeTemplates)
        let model = CapturePanelModel(savedTemplateShelf: shelf)
        model.presentTemplateShelf()
        model.prepareForDismissal()
        XCTAssertFalse(model.isTemplateShelfPresented)
    }

    private static let threeTemplates: [CaptureSavedTemplate] = [
        CaptureSavedTemplate(
            index: 1,
            id: "1a5b06a8bf68",
            text: "Apply for {0} at {1} for {2}",
            draft: "Apply for {0} at {1} for {2} %t\n\n",
            cursor: 33,
            fieldCount: 3,
            lineCount: 1,
            route: nil
        ),
        CaptureSavedTemplate(
            index: 2,
            id: "a132f04b26f3",
            text: "Read {0} @reading^{1} $2",
            draft: "Read {0} @reading^{1} $2 %t\n\n",
            cursor: 29,
            fieldCount: 2,
            lineCount: 1,
            route: "reading"
        ),
        CaptureSavedTemplate(
            index: 3,
            id: "3e96cbec7865",
            text: "Buy {0} @grocery",
            draft: "Buy {0} @grocery %t\n\n",
            cursor: 21,
            fieldCount: 1,
            lineCount: 1,
            route: "grocery"
        ),
    ]

    private func makeTextView(_ text: String) -> NSTextView {
        let textView = NSTextView()
        textView.isEditable = true
        textView.allowsUndo = true
        textView.string = text
        textView.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
        return textView
    }

    private func wireInsert(_ model: CapturePanelModel, textView: NSTextView) {
        model.applyTemplateInsert = { edit in
            CapturePanelController.insertSavedTemplateInEditableTextView(
                edit,
                firstResponder: textView,
                model: model
            )
        }
    }

    private func utf16Selection(in text: String, utf8: Int) -> NSRange {
        utf16Range(in: text, start: utf8, end: utf8) ?? NSRange(location: 0, length: 0)
    }

    private func fakeBobPath() throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures", isDirectory: true)
            .appendingPathComponent("fake-bob")
        guard FileManager.default.isExecutableFile(atPath: url.path) else {
            throw NSError(domain: "CaptureTemplateShelfModelTests", code: 1)
        }
        return url.path
    }

    private func temporaryURL(_ name: String) -> URL {
        URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("bob-mac-capture-\(name)-\(UUID().uuidString)")
    }

    private func waitUntil(
        timeout: Duration = .seconds(3),
        predicate: @escaping () -> Bool
    ) async {
        let deadline = ContinuousClock.now + timeout
        while !predicate(), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(20))
        }
        if !predicate() {
            XCTFail("Condition not met before timeout")
        }
    }
}

extension CapturePanelModel {
    fileprivate func installMissingTaskCompletionForPrompt() {
        plainDraft = "note @Cash+goog"
        completionResponse = CaptureCompletionResponse(
            ok: true,
            schemaVersion: 1,
            cursor: 15,
            replacement: CaptureRange(start: 10, end: 15),
            context: "task",
            candidates: [
                CaptureCompletionCandidate(
                    replacement: "goog",
                    label: "Google",
                    kind: "task",
                    requiresBlockID: true
                )
            ]
        )
        selectedCompletionIndex = 0
    }
}
