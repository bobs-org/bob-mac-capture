import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

@MainActor
final class CaptureSnippetPickerTests: XCTestCase {
    func testRouterBindingsWhileSnippetPickerVisible() {
        let router = CaptureKeyCommandRouter()
        let context = CaptureKeyRoutingContext(snippetPickerVisible: true)

        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 125, characters: ""), context: context),
            .nextSnippetPickerRow
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 45, modifiers: .control, characters: "\u{0e}"),
                context: context
            ),
            .nextSnippetPickerRow
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 38, modifiers: .control, characters: "\u{0a}"),
                context: context
            ),
            .nextSnippetPickerRow
        )

        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 45, modifiers: .command, characters: "n"),
                context: context
            ),
            .openSnippetCard
        )
        XCTAssertNil(
            router.command(
                for: keyEvent(keyCode: 45, modifiers: .command, characters: "n"),
                context: CaptureKeyRoutingContext()
            ),
            "Command-N means nothing in the editor"
        )

        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 126, characters: ""), context: context),
            .previousSnippetPickerRow
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 35, modifiers: .control, characters: "\u{10}"),
                context: context
            ),
            .previousSnippetPickerRow
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 40, modifiers: .control, characters: "\u{0b}"),
                context: context
            ),
            .previousSnippetPickerRow
        )

        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 36, characters: "\r"), context: context),
            .acceptSnippetPickerRow
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 76, characters: "\r"), context: context),
            .acceptSnippetPickerRow
        )
        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 48, characters: "\t"), context: context),
            .acceptSnippetPickerRow
        )

        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 36, modifiers: .command, characters: "\r"),
                context: context
            ),
            .consumeKey
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 36, modifiers: .control, characters: "\r"),
                context: context
            ),
            .consumeKey
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 36, modifiers: .shift, characters: "\r"),
                context: context
            ),
            .consumeKey
        )

        XCTAssertEqual(
            router.command(for: keyEvent(keyCode: 53, characters: ""), context: context),
            .dismissSnippetPicker
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 33, modifiers: .control, characters: "\u{1b}"),
                context: context
            ),
            .dismissSnippetPicker
        )

        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 1, modifiers: .control, characters: "\u{13}"),
                context: context
            ),
            .consumeKey
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 17, modifiers: .control, characters: "\u{14}"),
                context: context
            ),
            .consumeKey
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 42, modifiers: .command, characters: "\\"),
                context: context
            ),
            .consumeKey
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 48, modifiers: .shift, characters: "\t"),
                context: context
            ),
            .consumeKey
        )
        XCTAssertEqual(
            router.command(
                for: keyEvent(keyCode: 8, modifiers: .control, characters: "\u{03}"),
                context: context
            ),
            .stashDraftAndClose
        )

        XCTAssertNil(
            router.command(for: keyEvent(keyCode: 2, characters: "d"), context: context)
        )
        XCTAssertNil(
            router.command(
                for: keyEvent(keyCode: 2, modifiers: .shift, characters: "D"),
                context: context
            )
        )
        XCTAssertNil(
            router.command(for: keyEvent(keyCode: 45, characters: "n"), context: context)
        )
        XCTAssertNil(
            router.command(for: keyEvent(keyCode: 51, characters: "\u{7f}"), context: context)
        )
    }

    func testEditInsertSnippetMenuValidationAndAction() throws {
        let store = SnipstopCatalogStore(initialSnapshot: sampleSnapshot())
        let model = CapturePanelModel(snipstopCatalogStore: store)
        let delegate = AppDelegate()
        let editMenu = try XCTUnwrap(AppDelegate.makeMainMenu().items[1].submenu)
        let insertItem = try XCTUnwrap(
            editMenu.items.first { $0.action == #selector(AppDelegate.insertSnippet(_:)) }
        )
        XCTAssertEqual(insertItem.title, "Insert Snippet…")

        XCTAssertFalse(delegate.validateMenuItem(insertItem))

        delegate.panelModel = model
        XCTAssertFalse(delegate.validateMenuItem(insertItem))

        model.prepareForPresentation()
        XCTAssertTrue(delegate.validateMenuItem(insertItem))

        model.isSubmitting = true
        XCTAssertFalse(delegate.validateMenuItem(insertItem))
        model.isSubmitting = false

        model.taskIDPrompt = CaptureTaskIDPromptState(
            candidate: CaptureCompletionCandidate(
                replacement: "",
                route: "demo",
                taskRef: "1:missing",
                requiresBlockID: true,
                text: "Demo task"
            ),
            draftSnapshot: "demo",
            replacementRange: CaptureRange(start: 0, end: 4),
            selectedCompletionIndex: nil,
            authoredID: "",
            isSaving: false,
            errorMessage: nil
        )
        XCTAssertFalse(delegate.validateMenuItem(insertItem))
        model.taskIDPrompt = nil

        let eventNotes = GcalNotePanelModel()
        delegate.eventNotePanelModel = eventNotes
        eventNotes.present()
        XCTAssertFalse(delegate.validateMenuItem(insertItem))
        eventNotes.leave()

        model.plainDraft = "before after"
        let insertPoint = try XCTUnwrap(
            attributedStringIndex(in: model.attributedDraft, utf8Offset: 7)
        )
        model.editorSelection = AttributedTextSelection(insertionPoint: insertPoint)

        XCTAssertTrue(delegate.validateMenuItem(insertItem))
        delegate.insertSnippet(nil)
        XCTAssertTrue(model.isSnippetPickerPresented)
        XCTAssertEqual(model.snippetPickerAnchorSelection, NSRange(location: 7, length: 0))
        XCTAssertEqual(model.focusRequest.target, .snippetPickerFilter)
        XCTAssertFalse(delegate.validateMenuItem(insertItem))
    }

    func testOpeningDismissesStashAndTemplateShelf() {
        let stash = CanceledDraftStash(capacity: 5)
        _ = stash.push("old draft")
        let shelf = SavedTemplateShelf()
        shelf.replaceCacheForTests(templates: [
            CaptureSavedTemplate(
                index: 1,
                id: "t1",
                text: "Template {0}",
                fieldCount: 1,
                lineCount: 1
            )
        ])
        let store = SnipstopCatalogStore(initialSnapshot: sampleSnapshot())
        let model = CapturePanelModel(
            canceledDraftStash: stash,
            savedTemplateShelf: shelf,
            snipstopCatalogStore: store
        )

        model.presentStashPicker()
        XCTAssertTrue(model.isStashPickerPresented)
        model.openSnippetPicker()
        XCTAssertFalse(model.isStashPickerPresented)
        XCTAssertTrue(model.isSnippetPickerPresented)
        XCTAssertEqual(model.focusRequest.target, .snippetPickerFilter)

        model.dismissSnippetPicker()
        model.presentTemplateShelf()
        XCTAssertTrue(model.isTemplateShelfPresented)
        model.openSnippetPicker()
        XCTAssertFalse(model.isTemplateShelfPresented)
        XCTAssertTrue(model.isSnippetPickerPresented)
    }

    func testRankingCapitalizedVariantAndRowPresentation() throws {
        let store = SnipstopCatalogStore(initialSnapshot: sampleSnapshot())
        let model = CapturePanelModel(snipstopCatalogStore: store)
        model.openSnippetPicker()

        XCTAssertEqual(
            model.snippetPickerRows.map(\.entry.canonical),
            ["a__b", "demo", "emoji", "greet", "no_tab", "outer", "plain"]
        )

        model.updateSnippetPickerQuery("demo")
        XCTAssertEqual(model.snippetPickerRows.first?.entry.canonical, "demo")
        XCTAssertEqual(model.snippetPickerRows.first?.match, .exact)

        let canonicalRow = try XCTUnwrap(model.snippetPickerRows.first)
        let canonicalPresentation = CaptureSnippetPickerRowPresentation(
            row: canonicalRow,
            query: model.snippetPickerQuery
        )
        XCTAssertEqual(canonicalPresentation.trigger, "demo")
        XCTAssertEqual(canonicalPresentation.capitalizedBadge, "Demo")
        XCTAssertEqual(canonicalPresentation.previewText, "demo-one two")
        XCTAssertEqual(canonicalPresentation.descriptionText, "Demo multi-stop")
        XCTAssertEqual(canonicalPresentation.fieldCount, 2)
        XCTAssertEqual(canonicalPresentation.fieldBadgeText, "⇥ 2")
        XCTAssertFalse(canonicalPresentation.previewText.contains("$1"))

        model.updateSnippetPickerQuery("Demo")
        let capitalizedRow = try XCTUnwrap(model.snippetPickerRows.first)
        let capitalizedPresentation = CaptureSnippetPickerRowPresentation(
            row: capitalizedRow,
            query: model.snippetPickerQuery
        )
        XCTAssertEqual(capitalizedPresentation.trigger, "Demo")
        XCTAssertEqual(capitalizedPresentation.capitalizedBadge, "demo")
        XCTAssertEqual(capitalizedPresentation.previewText, "Demo-one two")

        model.updateSnippetPickerQuery("plain")
        let plainRow = try XCTUnwrap(model.snippetPickerRows.first)
        let plainPresentation = CaptureSnippetPickerRowPresentation(
            row: plainRow,
            query: model.snippetPickerQuery
        )
        XCTAssertEqual(plainPresentation.previewText, "line one ↵ line two")
        XCTAssertNil(plainPresentation.fieldBadgeText)

        model.updateSnippetPickerQuery("zzz_unmatched")
        XCTAssertTrue(model.snippetPickerRows.isEmpty)
        XCTAssertEqual(model.snippetPickerRowBudget, 7)
    }

    func testPickerUsesSaseScopeAndQuarantinesUnsupportedEntries() {
        let draft = "@demo Draft %sase: "
        let saseSnapshot = SnipstopCatalogSnapshot(
            entries: [
                SnipstopExportEntry(
                    trigger: "sase_only",
                    canonical: "sase_only",
                    match: .word,
                    text: "recipe",
                    stopsUTF16: [],
                    exitUTF16: 6,
                    directTab: true
                ),
                SnipstopExportEntry(
                    trigger: "multi",
                    canonical: "multi",
                    match: .word,
                    text: "one\ntwo",
                    stopsUTF16: [],
                    exitUTF16: 7,
                    directTab: true
                ),
                SnipstopExportEntry(
                    trigger: "project",
                    canonical: "project",
                    match: .word,
                    text: "#{project} #plan",
                    stopsUTF16: [],
                    exitUTF16: 16,
                    directTab: true
                ),
            ],
            tabMode: .all,
            revision: "sase-demo",
            source: .snipstop
        )
        let store = SnipstopCatalogStore(
            initialSnapshot: sampleSnapshot(),
            initialSaseScopeSnapshot: saseSnapshot
        )
        let model = CapturePanelModel(snipstopCatalogStore: store)
        let start = draft.utf8.count
        let parse = CaptureParseResponse(
            ok: true,
            schemaVersion: 1,
            grammar: 52,
            input: draft,
            body: "Draft",
            mode: "task",
            route: "demo",
            spans: [
                CaptureSpan(
                    start: start,
                    end: start,
                    kind: "sase_block_payload",
                    sasePayloadSource: SasePayloadSource(
                        lineStart: 0, structuralPrefix: "", lineEnding: "")
                )
            ]
        )
        model.adoptEditorPlainTextIfChanged(draft)
        model.applyParseForTests(parse, draft: draft, cursorUTF8: start)

        model.openSnippetPicker(anchorSelection: NSRange(location: start, length: 0))

        XCTAssertEqual(model.snippetPickerRows.map(\.entry.canonical), ["sase_only"])
        XCTAssertEqual(
            model.snippetPickerNotice,
            "#{project} snippets need a project bound by sase lsp"
        )

        model.dismissSnippetPicker()
        model.openSnippetPicker(anchorSelection: NSRange(location: 0, length: 0))
        XCTAssertTrue(model.snippetPickerRows.contains { $0.entry.canonical == "demo" })
        XCTAssertNil(model.snippetPickerNotice)
    }

    func testHeightPolicyAndEyeLineStayStableDuringFiltering() {
        XCTAssertEqual(CapturePanelLayout.snippetPickerVisibleRows, 5)
        let five = CaptureSnippetPickerHeightPolicy(entryCount: 5, displayScale: 1)
        let eight = CaptureSnippetPickerHeightPolicy(entryCount: 8, displayScale: 1)
        XCTAssertEqual(five.visibleRowCount, 5)
        XCTAssertEqual(eight.visibleRowCount, 5)
        XCTAssertEqual(five.idealHeight, eight.idealHeight)

        let empty = CaptureSnippetPickerHeightPolicy(entryCount: 0, displayScale: 1)
        XCTAssertEqual(empty.visibleRowCount, 1)
        XCTAssertGreaterThan(empty.idealHeight, empty.chromeHeight)

        let model = CapturePanelModel(
            snipstopCatalogStore: SnipstopCatalogStore(initialSnapshot: sampleSnapshot())
        )
        model.footerHeight = 40
        let controller = CapturePanelController(model: model)
        let panel = controller.makePanelIfNeeded()
        defer { panel.orderOut(nil) }

        model.openSnippetPicker()
        let visibleFrame =
            panel.screen?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let displayScale = panel.screen?.backingScaleFactor ?? 1
        let policy = CapturePanelContentHeightPolicy(displayScale: displayScale)
        let compact = policy.metrics(editorHeight: 42, auxiliaryHeight: nil, footerHeight: 40)
        let pickerAux = CaptureSnippetPickerHeightPolicy(
            entryCount: model.snippetPickerRowBudget,
            displayScale: displayScale
        ).auxiliaryHeight
        let pickerMetrics = policy.metrics(
            editorHeight: 42,
            auxiliary: pickerAux,
            footerHeight: 40
        )
        let sizer = CapturePanelWindowSizer(displayScale: displayScale)
        let expectedPickerContentHeight = sizer.contentHeight(
            for: pickerMetrics,
            availableScreenHeight: visibleFrame.height
        )
        let chromeHeight =
            panel.frame.height - panel.contentRect(forFrameRect: panel.frame).height
        let topY = min(
            visibleFrame.maxY - 20,
            visibleFrame.minY + expectedPickerContentHeight + chromeHeight + 80
        )
        panel.setFrame(
            NSRect(
                x: visibleFrame.minX + 80,
                y: topY - panel.frame.height,
                width: panel.frame.width,
                height: panel.frame.height
            ),
            display: false
        )

        controller.receiveContentMetrics(compact)
        let eyeLineTop = panel.frame.maxY

        controller.receiveContentMetrics(pickerMetrics)
        XCTAssertEqual(panel.frame.maxY, eyeLineTop, accuracy: 0.5)

        model.updateSnippetPickerQuery("zzz_unmatched")
        let filteredAux = CaptureSnippetPickerHeightPolicy(
            entryCount: model.snippetPickerRowBudget,
            displayScale: displayScale
        ).auxiliaryHeight
        XCTAssertEqual(filteredAux, pickerAux)
    }

    func testReturnAndTabInsertCapitalizedVariantWithoutSubmittingAndSingleStepUndo() async throws {
        let store = SnipstopCatalogStore(initialSnapshot: sampleSnapshot())
        let (model, controller, textView, panel) = makeHostedEditor(
            text: "prefix suffix",
            store: store
        )
        defer { panel.orderOut(nil) }
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let submitMarker = tempDir.appendingPathComponent("submitted")
        let fakeExecutable = tempDir.appendingPathComponent("fake-bob")
        // Snippet insert schedules capture-parse (and maybe a dry-run). Record
        // only write captures so those analysis calls cannot look like submit.
        try Data(
            """
            #!/bin/sh
            if [ "$1" = "capture" ]; then
              for arg in "$@"; do
                if [ "$arg" = "--dry-run" ]; then
                  exit 1
                fi
              done
              echo "$*" >> "\(submitMarker.path)"
            fi
            exit 1

            """.utf8
        ).write(to: fakeExecutable)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755],
            ofItemAtPath: fakeExecutable.path
        )
        model.processClient = BobProcessClient(
            executablePath: fakeExecutable.path,
            environment: ["HOME": tempDir.path, "PATH": "/usr/bin:/bin"]
        )
        model.installCompatibleCaptureGrammarForTests()
        textView.setSelectedRange(NSRange(location: 7, length: 6))

        XCTAssertNil(controller.routeKeyDown(controlG()))
        XCTAssertNil(controller.routeKeyDown(keyEvent(keyCode: 1, characters: "s")))
        XCTAssertTrue(model.isSnippetPickerPresented)
        XCTAssertFalse(model.primaryActionEnabled)
        XCTAssertEqual(model.snippetPickerAnchorSelection, NSRange(location: 7, length: 6))

        model.updateSnippetPickerQuery("Demo")
        XCTAssertNil(controller.routeKeyDown(keyEvent(keyCode: 36, characters: "\r")))
        XCTAssertFalse(model.isSnippetPickerPresented)
        XCTAssertFalse(model.isSubmitting)
        XCTAssertFalse(FileManager.default.fileExists(atPath: submitMarker.path))
        XCTAssertEqual(textView.string, "prefix Demo-one two")
        XCTAssertEqual(model.plainDraft, "prefix Demo-one two")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 12, length: 3))
        XCTAssertEqual(
            model.snippetFieldIndicator,
            CaptureSnippetFieldIndicator(current: 1, total: 2)
        )
        XCTAssertTrue(panel.firstResponder === textView)

        try await Task.sleep(nanoseconds: 20_000_000)

        textView.undoManager?.undo()
        model.adoptEditorPlainTextIfChanged(textView.string)
        model.editorTextDidChange()
        XCTAssertEqual(textView.string, "prefix suffix")
        XCTAssertFalse(model.isSnippetSessionActive)
        XCTAssertNil(model.snippetFieldIndicator)

        textView.setSelectedRange(NSRange(location: 7, length: 0))
        model.openSnippetPicker(anchorSelection: NSRange(location: 7, length: 0))
        model.updateSnippetPickerQuery("no_tab")
        XCTAssertNil(controller.routeKeyDown(keyEvent(keyCode: 48, characters: "\t")))
        XCTAssertEqual(textView.string, "prefix hiddensuffix")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 13, length: 0))
        XCTAssertFalse(model.isSnippetPickerPresented)
        XCTAssertFalse(model.isSubmitting)
        XCTAssertFalse(FileManager.default.fileExists(atPath: submitMarker.path))
    }

    func testNestedInsertionInsideActiveFieldAndMaxDepthCap() async throws {
        let store = SnipstopCatalogStore(initialSnapshot: sampleSnapshot())
        let (model, controller, textView, panel) = makeHostedEditor(
            text: "",
            store: store
        )
        defer { panel.orderOut(nil) }

        model.openSnippetPicker(anchorSelection: NSRange(location: 0, length: 0))
        model.updateSnippetPickerQuery("outer")
        XCTAssertNil(controller.routeKeyDown(keyEvent(keyCode: 36, characters: "\r")))
        XCTAssertEqual(textView.string, "left right")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 0, length: 4))
        XCTAssertEqual(
            model.snippetFieldIndicator,
            CaptureSnippetFieldIndicator(current: 1, total: 2)
        )
        try await Task.sleep(nanoseconds: 20_000_000)

        XCTAssertNil(controller.routeKeyDown(controlG()))
        XCTAssertNil(controller.routeKeyDown(keyEvent(keyCode: 1, characters: "s")))
        model.updateSnippetPickerQuery("demo")
        XCTAssertNil(controller.routeKeyDown(keyEvent(keyCode: 48, characters: "\t")))
        XCTAssertEqual(textView.string, "demo-one two right")
        XCTAssertEqual(model.snippetSession.sessions.count, 2)
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 5, length: 3))
        XCTAssertEqual(
            model.snippetFieldIndicator,
            CaptureSnippetFieldIndicator(current: 1, total: 2)
        )

        XCTAssertTrue(
            CapturePanelController.applyTabEditorAssist(
                firstResponder: textView,
                model: model
            )
        )
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 9, length: 3))
        XCTAssertEqual(
            model.snippetFieldIndicator,
            CaptureSnippetFieldIndicator(current: 2, total: 2)
        )

        XCTAssertTrue(
            CapturePanelController.applyTabEditorAssist(
                firstResponder: textView,
                model: model
            )
        )
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 13, length: 5))
        XCTAssertEqual(
            model.snippetFieldIndicator,
            CaptureSnippetFieldIndicator(current: 2, total: 2)
        )

        textView.undoManager?.undo()
        model.adoptEditorPlainTextIfChanged(textView.string)
        model.editorTextDidChange()
        XCTAssertEqual(textView.string, "left right")
        XCTAssertEqual(model.snippetSession.sessions.count, 1)
        XCTAssertEqual(
            model.snippetFieldIndicator,
            CaptureSnippetFieldIndicator(current: 1, total: 2)
        )

        for _ in 0..<10 {
            let selection = textView.selectedRange()
            model.openSnippetPicker(anchorSelection: selection)
            model.updateSnippetPickerQuery("outer")
            model.acceptSnippetPickerRow()
        }
        XCTAssertEqual(model.snippetSession.sessions.count, CaptureSnippetSession.maxSessionDepth)
    }

    func testEscapeAndControlLeftBracketRestoreFocusSelectionAndActiveSession() {
        let store = SnipstopCatalogStore(initialSnapshot: sampleSnapshot())
        let (model, controller, textView, panel) = makeHostedEditor(
            text: "",
            store: store
        )
        defer { panel.orderOut(nil) }

        model.openSnippetPicker(anchorSelection: NSRange(location: 0, length: 0))
        model.updateSnippetPickerQuery("outer")
        model.acceptSnippetPickerRow()
        XCTAssertEqual(textView.string, "left right")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 0, length: 4))
        XCTAssertTrue(model.isSnippetSessionActive)

        XCTAssertNil(controller.routeKeyDown(controlG()))
        XCTAssertNil(controller.routeKeyDown(keyEvent(keyCode: 1, characters: "s")))
        XCTAssertTrue(model.isSnippetPickerPresented)
        model.updateSnippetPickerQuery("greet")
        _ = panel.makeFirstResponder(nil)

        XCTAssertNil(controller.routeKeyDown(keyEvent(keyCode: 53, characters: "")))
        XCTAssertFalse(model.isSnippetPickerPresented)
        XCTAssertEqual(textView.string, "left right")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 0, length: 4))
        XCTAssertTrue(panel.firstResponder === textView)
        XCTAssertTrue(model.isSnippetSessionActive)
        XCTAssertEqual(
            model.snippetFieldIndicator,
            CaptureSnippetFieldIndicator(current: 1, total: 2)
        )

        textView.setSelectedRange(NSRange(location: 2, length: 2))
        XCTAssertNil(controller.routeKeyDown(controlG()))
        XCTAssertNil(controller.routeKeyDown(keyEvent(keyCode: 1, characters: "s")))
        XCTAssertNil(
            controller.routeKeyDown(
                keyEvent(keyCode: 33, modifiers: .control, characters: "\u{1b}")
            )
        )
        XCTAssertFalse(model.isSnippetPickerPresented)
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 2, length: 2))
        XCTAssertTrue(panel.firstResponder === textView)
        XCTAssertTrue(model.isSnippetSessionActive)

        model.openSnippetPicker(anchorSelection: NSRange(location: 0, length: 4))
        model.prepareForDismissal()
        XCTAssertFalse(model.isSnippetPickerPresented)
        XCTAssertTrue(model.isSnippetSessionActive)
    }

    func testHostedPanelFilterFieldFocusAndInsertionPreservesDraft() async throws {
        let store = SnipstopCatalogStore(initialSnapshot: sampleSnapshot())
        let model = CapturePanelModel(snipstopCatalogStore: store)
        let controller = CapturePanelController(model: model)
        let panel = controller.makePanelIfNeeded()
        defer { panel.orderOut(nil) }
        controller.show()

        let editorCandidate = await waitForDraftEditor(in: panel)
        let editor = try XCTUnwrap(editorCandidate)
        _ = panel.makeFirstResponder(editor)
        editor.insertText("Start ", replacementRange: NSRange(location: 0, length: 0))
        await waitUntil { model.plainDraft == "Start " }
        editor.setSelectedRange(NSRange(location: 6, length: 0))

        XCTAssertNil(controller.routeKeyDown(controlG()))
        XCTAssertNil(controller.routeKeyDown(keyEvent(keyCode: 1, characters: "s")))
        XCTAssertTrue(model.isSnippetPickerPresented)

        let field = try await waitForFilterField(in: panel)
        XCTAssertTrue(field.holdsFirstResponder)

        model.updateSnippetPickerQuery("emoji")
        XCTAssertEqual(model.plainDraft, "Start ")
        XCTAssertEqual(editor.string, "Start ")
        XCTAssertEqual(model.snippetPickerRows.first?.entry.canonical, "emoji")

        XCTAssertNil(controller.routeKeyDown(keyEvent(keyCode: 36, characters: "\r")))
        XCTAssertFalse(model.isSnippetPickerPresented)
        XCTAssertEqual(editor.string, "Start 🧭 end")
        XCTAssertEqual(model.plainDraft, "Start 🧭 end")
        XCTAssertEqual(editor.selectedRange(), NSRange(location: 12, length: 0))
    }

    private func makeHostedEditor(
        text: String,
        store: SnipstopCatalogStore
    ) -> (CapturePanelModel, CapturePanelController, NSTextView, NSPanel) {
        let model = CapturePanelModel(snipstopCatalogStore: store)
        let controller = CapturePanelController(model: model)
        let panel = controller.makePanelIfNeeded()
        let textView = NSTextView()
        textView.isEditable = true
        textView.allowsUndo = true
        textView.string = text
        panel.contentView = textView
        XCTAssertTrue(panel.makeFirstResponder(textView))
        model.adoptEditorPlainTextIfChanged(text)
        return (model, controller, textView, panel)
    }

    private func sampleSnapshot() -> SnipstopCatalogSnapshot {
        let entries = [
            SnipstopExportEntry(
                trigger: "demo",
                canonical: "demo",
                match: .word,
                text: "demo-one two",
                stopsUTF16: [
                    SnipstopPlannedStop(index: 1, location: 5, length: 3),
                    SnipstopPlannedStop(index: 2, location: 9, length: 3),
                ],
                exitUTF16: 12,
                directTab: true,
                description: "Demo multi-stop"
            ),
            SnipstopExportEntry(
                trigger: "Demo",
                canonical: "demo",
                match: .word,
                text: "Demo-one two",
                stopsUTF16: [
                    SnipstopPlannedStop(index: 1, location: 5, length: 3),
                    SnipstopPlannedStop(index: 2, location: 9, length: 3),
                ],
                exitUTF16: 12,
                directTab: true,
                description: "Demo multi-stop"
            ),
            SnipstopExportEntry(
                trigger: "greet",
                canonical: "greet",
                match: .word,
                text: "hello there",
                stopsUTF16: [],
                exitUTF16: 11,
                directTab: true,
                description: "Greeting"
            ),
            SnipstopExportEntry(
                trigger: "a__b",
                canonical: "a__b",
                match: .word,
                text: "literal",
                stopsUTF16: [],
                exitUTF16: 7,
                directTab: true
            ),
            SnipstopExportEntry(
                trigger: "no_tab",
                canonical: "no_tab",
                match: .word,
                text: "hidden",
                stopsUTF16: [],
                exitUTF16: 6,
                directTab: false,
                description: "Picker-only snippet"
            ),
            SnipstopExportEntry(
                trigger: "outer",
                canonical: "outer",
                match: .word,
                text: "left right",
                stopsUTF16: [
                    SnipstopPlannedStop(index: 1, location: 0, length: 4),
                    SnipstopPlannedStop(index: 2, location: 5, length: 5),
                ],
                exitUTF16: 10,
                directTab: true
            ),
            SnipstopExportEntry(
                trigger: "plain",
                canonical: "plain",
                match: .word,
                text: "line one\nline two",
                stopsUTF16: [],
                exitUTF16: 17,
                directTab: true
            ),
            SnipstopExportEntry(
                trigger: "emoji",
                canonical: "emoji",
                match: .word,
                text: "🧭 end",
                stopsUTF16: [],
                exitUTF16: 6,
                directTab: true
            ),
        ]
        return SnipstopCatalogSnapshot(
            entries: entries,
            tabMode: .all,
            revision: "sha256:picker-test",
            source: .snipstop
        )
    }

    private func waitForFilterField(
        in panel: NSPanel,
        timeout: TimeInterval = 5
    ) async throws -> CapturePickerFilterNSTextField {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            panel.contentView?.layoutSubtreeIfNeeded()
            if let field = CapturePanelController.findPickerFilterField(
                in: panel.contentView,
                identifier: snippetPickerFilterFieldAccessibilityIdentifier,
                firstResponder: panel.firstResponder
            ), field.holdsFirstResponder {
                return field
            }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        return try XCTUnwrap(
            CapturePanelController.findPickerFilterField(
                in: panel.contentView,
                identifier: snippetPickerFilterFieldAccessibilityIdentifier,
                firstResponder: panel.firstResponder
            )
        )
    }

    private func waitForDraftEditor(
        in panel: NSPanel,
        timeout: TimeInterval = 5
    ) async -> NSTextView? {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            panel.contentView?.layoutSubtreeIfNeeded()
            if let editor = CapturePanelController.draftEditorTextView(
                panel: panel,
                cachedEditor: nil,
                expectedText: ""
            ) {
                return editor
            }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        return CapturePanelController.draftEditorTextView(
            panel: panel,
            cachedEditor: nil,
            expectedText: ""
        )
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

    private func controlG() -> NSEvent {
        keyEvent(keyCode: 5, modifiers: .control, characters: "\u{7}")
    }

    private func keyEvent(
        keyCode: UInt16,
        modifiers: NSEvent.ModifierFlags = [],
        characters: String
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
}
