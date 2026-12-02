import CaptureCore
import Combine
import SwiftUI
import XCTest

@testable import BobMacCapture

@MainActor
final class CaptureEditorStateTests: XCTestCase {
    func testRepeatedPlainDraftReadsDoNotReconstruct() {
        let model = CapturePanelModel()
        model.plainDraft = "buy milk"
        let reconstructions = model.editor.plainDraftReconstructionCount

        XCTAssertEqual(model.plainDraft, "buy milk")
        XCTAssertEqual(model.plainDraft, "buy milk")
        XCTAssertEqual(model.editor.plainDraft, "buy milk")
        XCTAssertEqual(model.editor.plainDraftReconstructionCount, reconstructions)
    }

    func testSetPlainDraftCachesExactTextWithoutReconstruction() {
        let model = CapturePanelModel()
        let reconstructions = model.editor.plainDraftReconstructionCount
        let text = "café 👋 🇺🇸 family"

        model.plainDraft = text

        XCTAssertEqual(model.plainDraft, text)
        XCTAssertEqual(String(model.attributedDraft.characters), text)
        XCTAssertEqual(model.editor.plainDraftReconstructionCount, reconstructions)
    }

    func testDirectAttributedAssignmentCachesText() {
        let model = CapturePanelModel()
        let reconstructions = model.editor.plainDraftReconstructionCount
        let text = "typed from TextEditor"

        model.attributedDraft = AttributedString(text)

        XCTAssertEqual(model.plainDraft, text)
        XCTAssertEqual(model.editor.plainDraftReconstructionCount, reconstructions + 1)
        let after = model.editor.plainDraftReconstructionCount
        XCTAssertEqual(model.plainDraft, text)
        XCTAssertEqual(model.editor.plainDraftReconstructionCount, after)
    }

    func testHighlightAndSelectionPreservePlainDraftCache() throws {
        let model = CapturePanelModel()
        let draft = "buy milk"
        let parse = CaptureParseResponse(
            ok: true,
            schemaVersion: 1,
            input: draft,
            body: draft,
            mode: "task",
            spans: [CaptureSpan(start: 0, end: draft.utf8.count, kind: "task_text")]
        )
        model.plainDraft = draft
        let reconstructions = model.editor.plainDraftReconstructionCount

        model.applyEditorHighlightingForTests(parse: parse, draft: draft, cursorUTF8: 0)
        XCTAssertEqual(model.plainDraft, draft)
        XCTAssertEqual(model.editor.plainDraftReconstructionCount, reconstructions)

        let index = try XCTUnwrap(
            attributedStringIndex(in: model.attributedDraft, utf8Offset: 4)
        )
        model.editorSelection = AttributedTextSelection(insertionPoint: index)
        model.editorSelectionDidChange(to: model.editorSelection)

        XCTAssertEqual(model.plainDraft, draft)
        XCTAssertEqual(model.editor.plainDraftReconstructionCount, reconstructions)
        XCTAssertEqual(model.collapsedSelectionUTF8Offset(), 4)
    }

    func testUnicodeAndProgrammaticRewriteKeepExactCache() {
        let model = CapturePanelModel()
        let original = "café 👋"
        model.plainDraft = original
        XCTAssertEqual(model.plainDraft, original)

        let rewritten = "café 👋 — done"
        model.plainDraft = rewritten
        XCTAssertEqual(model.plainDraft, rewritten)

        model.plainDraft = original
        XCTAssertEqual(model.plainDraft, original)
        XCTAssertEqual(String(model.attributedDraft.characters), original)
    }

    func testNativeStyleAttributedWriteThenActionReadsCachedDraft() {
        let model = CapturePanelModel()
        let text = "composed 👨‍👩‍👧‍👦 text"
        model.attributedDraft = AttributedString(text)

        XCTAssertEqual(model.plainDraft, text)
        model.editorTextDidChange(cursorUTF8Offset: text.utf8.count)
        XCTAssertEqual(model.plainDraft, text)
    }
}
