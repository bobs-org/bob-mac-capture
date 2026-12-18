import AppKit
import CaptureCore
import XCTest

@testable import BobMacCapture

@MainActor
final class CaptureSnippetSessionIntegrationTests: XCTestCase {
    func testTabAndShiftTabKeepSnippetBehindHigherPrioritySurfaces() {
        let router = CaptureKeyCommandRouter()
        let tab = keyEvent(keyCode: 48, characters: "\t")
        let shiftTab = keyEvent(keyCode: 48, modifiers: .shift, characters: "\t")

        XCTAssertNil(
            router.command(
                for: tab,
                context: CaptureKeyRoutingContext(editorHasMarkedText: true)
            )
        )
        XCTAssertEqual(
            router.command(
                for: tab,
                context: CaptureKeyRoutingContext(typeExpansionArmed: true)
            ),
            .typeExpansionTab
        )
        XCTAssertEqual(
            router.command(
                for: tab,
                context: CaptureKeyRoutingContext(
                    recordCardActive: true, recordAssistAvailable: true)
            ),
            .recordTab
        )
        XCTAssertEqual(
            router.command(
                for: tab,
                context: CaptureKeyRoutingContext(completionVisible: true)
            ),
            .acceptCompletion
        )
        XCTAssertEqual(
            router.command(
                for: tab,
                context: CaptureKeyRoutingContext(pickerChipVisible: true)
            ),
            .openPickerFromChip
        )
        XCTAssertEqual(
            router.command(
                for: tab,
                context: CaptureKeyRoutingContext(snippetSessionActive: true)
            ),
            .tabEditorAssist
        )
        XCTAssertEqual(
            router.command(
                for: shiftTab,
                context: CaptureKeyRoutingContext(snippetSessionActive: true)
            ),
            .snippetRetreat
        )
        XCTAssertEqual(
            router.command(for: shiftTab, context: CaptureKeyRoutingContext()),
            .decreaseBulletIndentation
        )
        XCTAssertNil(
            router.command(
                for: shiftTab,
                context: CaptureKeyRoutingContext(
                    editorHasMarkedText: true,
                    snippetSessionActive: true
                )
            )
        )
    }

    func testNestedExpansionAdvancesRetreatsAndUndoRestoresPriorSession() async throws {
        let store = SnipstopCatalogStore(initialSnapshot: nestedFixtureSnapshot())
        let model = CapturePanelModel(snipstopCatalogStore: store)
        let (textView, window) = makeHostedTextView("outer")
        defer { window.close() }
        textView.setSelectedRange(NSRange(location: 5, length: 0))

        XCTAssertTrue(
            CapturePanelController.applySnippetExpansion(
                firstResponder: textView,
                model: model
            ))
        XCTAssertEqual(textView.string, "demo end")
        XCTAssertEqual(
            model.snippetFieldIndicator, CaptureSnippetFieldIndicator(current: 1, total: 2))
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 0, length: 4))
        try await Task.sleep(nanoseconds: 20_000_000)

        textView.setSelectedRange(NSRange(location: 4, length: 0))
        XCTAssertTrue(
            CapturePanelController.applySnippetExpansion(
                firstResponder: textView,
                model: model
            ))
        XCTAssertEqual(textView.string, "child end")
        XCTAssertEqual(model.snippetSession.sessions.count, 2)
        XCTAssertEqual(
            model.snippetFieldIndicator, CaptureSnippetFieldIndicator(current: 1, total: 1))
        try await Task.sleep(nanoseconds: 20_000_000)

        XCTAssertTrue(
            CapturePanelController.applySnippetRetreat(
                firstResponder: textView,
                model: model
            ))
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 0, length: 5))
        XCTAssertTrue(
            CapturePanelController.applyTabEditorAssist(
                firstResponder: textView,
                model: model
            ))
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 0, length: 5))
        XCTAssertTrue(
            CapturePanelController.applyTabEditorAssist(
                firstResponder: textView,
                model: model
            ))
        // Nested `demo` → `child` (+1 UTF-16) shifts parent field 2 `end` to {6, 3}.
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 6, length: 3))
        XCTAssertEqual(
            model.snippetFieldIndicator, CaptureSnippetFieldIndicator(current: 2, total: 2))

        XCTAssertTrue(textView.undoManager?.canUndo ?? false)
        textView.undoManager?.undo()
        model.attributedDraft = AttributedString(textView.string)
        model.editorTextDidChange()
        XCTAssertEqual(textView.string, "demo end")
        XCTAssertTrue(model.isSnippetSessionActive)
        XCTAssertEqual(
            model.snippetFieldIndicator, CaptureSnippetFieldIndicator(current: 1, total: 2))

        XCTAssertTrue(textView.undoManager?.canUndo ?? false)
        textView.undoManager?.undo()
        model.attributedDraft = AttributedString(textView.string)
        model.editorTextDidChange()
        XCTAssertEqual(textView.string, "outer")
        XCTAssertFalse(model.isSnippetSessionActive)
        XCTAssertNil(model.snippetFieldIndicator)
    }

    func testEscapeRetainsSessionAndDraftReplacementClearsIt() {
        let model = CapturePanelModel()
        let edit = CaptureSnippetEdit(
            replacementRange: NSRange(location: 0, length: 5),
            replacementText: "hello",
            resultingSelection: NSRange(location: 0, length: 5),
            stopsUTF16: [SnipstopPlannedStop(index: 1, location: 0, length: 5)],
            exitUTF16: 5
        )
        model.beginProgrammaticSnippetEdit()
        model.finishProgrammaticSnippetEdit(
            edit,
            previousDraft: "outer",
            expandedDraft: "hello"
        )

        model.prepareForRetainedClose()
        model.prepareForDismissal()
        XCTAssertTrue(model.isSnippetSessionActive)
        XCTAssertEqual(
            model.snippetFieldIndicator, CaptureSnippetFieldIndicator(current: 1, total: 1))

        model.plainDraft = "replacement"
        XCTAssertFalse(model.isSnippetSessionActive)
        XCTAssertNil(model.snippetFieldIndicator)
    }

    func testFallbackAndExitOnlyExpansionDoNotShowFieldCapsule() {
        let fallbackModel = CapturePanelModel()
        let fallbackTextView = NSTextView(frame: .zero)
        fallbackTextView.string = "wait--"
        fallbackTextView.setSelectedRange(NSRange(location: 6, length: 0))
        XCTAssertTrue(
            CapturePanelController.applySnippetExpansion(
                firstResponder: fallbackTextView,
                model: fallbackModel
            ))
        XCTAssertEqual(fallbackTextView.string, "wait—")
        XCTAssertNil(fallbackModel.snippetFieldIndicator)
        XCTAssertFalse(fallbackModel.isSnippetSessionActive)

        let exitEntry = SnipstopExportEntry(
            trigger: "exit",
            canonical: "exit",
            match: .word,
            text: "done",
            stopsUTF16: [SnipstopPlannedStop(index: 0, location: 4, length: 0)],
            exitUTF16: 4,
            directTab: true
        )
        let store = SnipstopCatalogStore(
            initialSnapshot: SnipstopCatalogSnapshot(
                entries: [exitEntry],
                tabMode: .all,
                revision: "sha256:exit",
                source: .snipstop
            )
        )
        let exitModel = CapturePanelModel(snipstopCatalogStore: store)
        let exitTextView = NSTextView(frame: .zero)
        exitTextView.string = "exit"
        exitTextView.setSelectedRange(NSRange(location: 4, length: 0))
        XCTAssertTrue(
            CapturePanelController.applySnippetExpansion(
                firstResponder: exitTextView,
                model: exitModel
            ))
        XCTAssertEqual(exitTextView.string, "done")
        XCTAssertTrue(exitModel.isSnippetSessionActive)
        XCTAssertNil(exitModel.snippetFieldIndicator)
        XCTAssertTrue(
            CapturePanelController.applyTabEditorAssist(
                firstResponder: exitTextView,
                model: exitModel
            ))
        XCTAssertFalse(exitModel.isSnippetSessionActive)
        XCTAssertEqual(exitTextView.selectedRange(), NSRange(location: 4, length: 0))
    }

    func testCatalogStoreUsesFallbackForMissingConfigAndRetainsLastGoodOnFailure() async throws {
        let temporaryDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: temporaryDirectory,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: temporaryDirectory) }

        let configURL = temporaryDirectory.appendingPathComponent("snippets.yml")
        let failureURL = temporaryDirectory.appendingPathComponent("fail-export")
        let jsonURL = temporaryDirectory.appendingPathComponent("catalog.json")
        let executableURL = temporaryDirectory.appendingPathComponent("snipstop")
        try Data(
            "#!/bin/sh\nif [ -f \"$SNIPSTOP_FAIL_FILE\" ]; then exit 1; fi\n/bin/cat \"$SNIPSTOP_JSON\"\n"
                .utf8
        )
        .write(to: executableURL)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755],
            ofItemAtPath: executableURL.path
        )
        let environment = [
            "HOME": temporaryDirectory.path,
            "PATH": "/usr/bin:/bin",
            "SNIPSTOP_CONFIG": configURL.path,
            "SNIPSTOP_FAIL_FILE": failureURL.path,
            "SNIPSTOP_JSON": jsonURL.path,
        ]

        let fallbackStore = SnipstopCatalogStore(
            executableOverride: executableURL.path,
            environment: environment,
            homeDirectory: temporaryDirectory
        )
        fallbackStore.start()
        XCTAssertEqual(fallbackStore.snapshot.source, .fallback)
        XCTAssertEqual(fallbackStore.status, .fallback)
        fallbackStore.stop()

        try Data("sample: true\n".utf8).write(to: configURL)
        try Data(
            #"{"schema_version":1,"profile":"capture","revision":"sha256:11111111","tab_mode":"all","entries":[{"trigger":"demo","canonical":"demo","match":"word","text":"hello","stops_utf16":[],"exit_utf16":5,"direct_tab":true,"description":null}]}"#
                .utf8
        )
        .write(to: jsonURL)
        let store = SnipstopCatalogStore(
            executableOverride: executableURL.path,
            environment: environment,
            homeDirectory: temporaryDirectory
        )
        store.start()
        try await waitUntil {
            if case .ready = store.status { return true }
            return false
        }
        XCTAssertEqual(store.snapshot.revision, "sha256:11111111")

        try Data().write(to: failureURL)
        store.refresh(reason: "test failure")
        try await waitUntil {
            if case .stale = store.status { return true }
            return false
        }
        XCTAssertEqual(store.snapshot.revision, "sha256:11111111")
        XCTAssertEqual(store.snapshot.entries.map(\.trigger), ["demo"])
        store.stop()
    }

    func testDirectTabNestedExpansionInsideBareStop() {
        let store = SnipstopCatalogStore(initialSnapshot: bareStopSnapshot())
        let model = CapturePanelModel(snipstopCatalogStore: store)
        let (textView, window) = makeHostedTextView("outer")
        defer { window.close() }
        textView.setSelectedRange(NSRange(location: 5, length: 0))
        XCTAssertTrue(
            CapturePanelController.applySnippetExpansion(
                firstResponder: textView,
                model: model
            ))
        XCTAssertEqual(textView.string, "[]()")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 1, length: 0))
        XCTAssertEqual(model.snippetSession.sessions.count, 1)

        textView.string = "[demo]()"
        textView.setSelectedRange(NSRange(location: 5, length: 0))
        model.attributedDraft = AttributedString(textView.string)
        model.editorTextDidChange()
        XCTAssertTrue(
            CapturePanelController.applySnippetExpansion(
                firstResponder: textView,
                model: model
            ))
        XCTAssertEqual(textView.string, "[child]()")
        XCTAssertEqual(model.snippetSession.sessions.count, 2)
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 1, length: 5))

        XCTAssertTrue(
            CapturePanelController.applyTabEditorAssist(
                firstResponder: textView,
                model: model
            ))
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 8, length: 0))
        XCTAssertTrue(model.isSnippetSessionActive)
    }

    func testDirectTabSuffixInsideBareStopKeepsSession() {
        let store = SnipstopCatalogStore(initialSnapshot: bareStopSnapshot())
        let model = CapturePanelModel(snipstopCatalogStore: store)
        let (textView, window) = makeHostedTextView("outer")
        defer { window.close() }
        textView.setSelectedRange(NSRange(location: 5, length: 0))
        XCTAssertTrue(
            CapturePanelController.applySnippetExpansion(
                firstResponder: textView,
                model: model
            ))
        XCTAssertEqual(textView.string, "[]()")

        textView.string = "[wait--]()"
        textView.setSelectedRange(NSRange(location: 7, length: 0))
        model.attributedDraft = AttributedString(textView.string)
        model.editorTextDidChange()
        XCTAssertTrue(
            CapturePanelController.applySnippetExpansion(
                firstResponder: textView,
                model: model
            ))
        XCTAssertEqual(textView.string, "[wait—]()")
        XCTAssertTrue(model.isSnippetSessionActive)
        XCTAssertEqual(model.snippetSession.sessions.count, 1)

        XCTAssertTrue(
            CapturePanelController.applyTabEditorAssist(
                firstResponder: textView,
                model: model
            ))
        XCTAssertTrue(model.isSnippetSessionActive)
    }

    func testDirectTabOutOfSessionReplacesSession() {
        let store = SnipstopCatalogStore(initialSnapshot: bareStopSnapshot())
        let model = CapturePanelModel(snipstopCatalogStore: store)
        let (textView, window) = makeHostedTextView("outer")
        defer { window.close() }
        textView.setSelectedRange(NSRange(location: 5, length: 0))
        XCTAssertTrue(
            CapturePanelController.applySnippetExpansion(
                firstResponder: textView,
                model: model
            ))
        XCTAssertTrue(model.isSnippetSessionActive)
        let outerSessionId = model.snippetSession.sessions.first?.id

        textView.string = "[]() demo"
        textView.setSelectedRange(NSRange(location: 9, length: 0))
        model.attributedDraft = AttributedString(textView.string)
        model.editorTextDidChange()
        XCTAssertTrue(
            CapturePanelController.applySnippetExpansion(
                firstResponder: textView,
                model: model
            ))
        XCTAssertEqual(textView.string, "[]() child")
        XCTAssertEqual(model.snippetSession.sessions.count, 1)
        XCTAssertNotEqual(model.snippetSession.sessions.first?.id, outerSessionId)
    }

    func testDirectTabDepthEightOverflowDropsOutermost() {
        let entry = SnipstopExportEntry(
            trigger: "demo",
            canonical: "demo",
            match: .word,
            text: "demo",
            stopsUTF16: [SnipstopPlannedStop(index: 1, location: 4, length: 0)],
            exitUTF16: 4,
            directTab: true
        )
        let snapshot = SnipstopCatalogSnapshot(
            entries: [entry],
            tabMode: .all,
            revision: "sha256:depth",
            source: .snipstop
        )
        let store = SnipstopCatalogStore(initialSnapshot: snapshot)
        let model = CapturePanelModel(snipstopCatalogStore: store)
        let (textView, window) = makeHostedTextView("demo")
        defer { window.close() }
        textView.setSelectedRange(NSRange(location: 4, length: 0))
        for _ in 0..<9 {
            XCTAssertTrue(
                CapturePanelController.applySnippetExpansion(
                    firstResponder: textView,
                    model: model
                ))
            XCTAssertEqual(textView.string, "demo")
        }
        XCTAssertTrue(model.isSnippetSessionActive)
        XCTAssertEqual(
            model.snippetSession.sessions.count,
            CaptureSnippetSession.maxSessionDepth
        )
    }

    func testDirectTabKeepsEditorSelectionSyncedWithoutReconstruction() {
        let store = SnipstopCatalogStore(initialSnapshot: bareStopSnapshot())
        let model = CapturePanelModel(snipstopCatalogStore: store)
        let (textView, window) = makeHostedTextView("outer")
        defer { window.close() }
        textView.setSelectedRange(NSRange(location: 5, length: 0))
        let baseCount = model.editor.plainDraftReconstructionCount
        XCTAssertTrue(
            CapturePanelController.applySnippetExpansion(
                firstResponder: textView,
                model: model
            ))
        XCTAssertEqual(model.editor.plainDraftReconstructionCount, baseCount)
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 1, length: 0))
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), 1)

        XCTAssertTrue(
            CapturePanelController.applySnippetAdvance(
                firstResponder: textView,
                model: model
            ))
        XCTAssertEqual(model.editor.plainDraftReconstructionCount, baseCount)
        XCTAssertEqual(
            textView.selectedRange(),
            model.snippetSession.currentStop.map {
                NSRange(location: $0.offset, length: $0.length)
            })
        if let selection = model.snippetSession.currentStop {
            XCTAssertEqual(
                model.collapsedSelectionUTF8Offset(),
                utf8Offset(
                    in: textView.string, utf16Offset: selection.offset)
            )
        }

        XCTAssertTrue(
            CapturePanelController.applySnippetRetreat(
                firstResponder: textView,
                model: model
            ))
        XCTAssertEqual(model.editor.plainDraftReconstructionCount, baseCount)
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 1, length: 0))
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), 1)
    }

    private func bareStopSnapshot() -> SnipstopCatalogSnapshot {
        let outer = SnipstopExportEntry(
            trigger: "outer",
            canonical: "outer",
            match: .word,
            text: "[]()",
            stopsUTF16: [
                SnipstopPlannedStop(index: 1, location: 1, length: 0),
                SnipstopPlannedStop(index: 2, location: 3, length: 0),
                SnipstopPlannedStop(index: 0, location: 4, length: 0),
            ],
            exitUTF16: 4,
            directTab: true
        )
        let inner = SnipstopExportEntry(
            trigger: "demo",
            canonical: "demo",
            match: .word,
            text: "child",
            stopsUTF16: [SnipstopPlannedStop(index: 1, location: 0, length: 5)],
            exitUTF16: 5,
            directTab: true
        )
        let suffix = SnipstopExportEntry(
            trigger: "--",
            canonical: "--",
            match: .suffix,
            text: "—",
            stopsUTF16: [],
            exitUTF16: 1,
            directTab: true
        )
        return SnipstopCatalogSnapshot(
            entries: [outer, inner, suffix],
            tabMode: .all,
            revision: "sha256:bare",
            source: .snipstop
        )
    }

    private func makeHostedTextView(_ text: String) -> (NSTextView, NSWindow) {
        // Native undo lives on the window: a windowless text view has no undo
        // manager, so undo would silently do nothing.
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 80),
            styleMask: [.titled],
            backing: .buffered,
            defer: true
        )
        window.isReleasedWhenClosed = false
        let textView = NSTextView()
        textView.isEditable = true
        textView.allowsUndo = true
        textView.string = text
        window.contentView?.addSubview(textView)
        window.makeFirstResponder(textView)
        return (textView, window)
    }

    private func nestedFixtureSnapshot() -> SnipstopCatalogSnapshot {
        let outer = SnipstopExportEntry(
            trigger: "outer",
            canonical: "outer",
            match: .word,
            text: "demo end",
            stopsUTF16: [
                SnipstopPlannedStop(index: 1, location: 0, length: 4),
                SnipstopPlannedStop(index: 2, location: 5, length: 3),
            ],
            exitUTF16: 8,
            directTab: true
        )
        let inner = SnipstopExportEntry(
            trigger: "demo",
            canonical: "demo",
            match: .word,
            text: "child",
            stopsUTF16: [SnipstopPlannedStop(index: 1, location: 0, length: 5)],
            exitUTF16: 5,
            directTab: true
        )
        return SnipstopCatalogSnapshot(
            entries: [outer, inner],
            tabMode: .all,
            revision: "sha256:nested",
            source: .snipstop
        )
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

    private func waitUntil(
        timeoutNanoseconds: UInt64 = 2_000_000_000,
        condition: @MainActor () -> Bool
    ) async throws {
        let deadline = ContinuousClock.now + .nanoseconds(Int64(timeoutNanoseconds))
        while !condition() {
            guard ContinuousClock.now < deadline else {
                XCTFail("Timed out waiting for catalog state")
                return
            }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
    }
}
