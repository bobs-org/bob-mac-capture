import AppKit
import CaptureCore
import XCTest

@testable import BobMacCapture

@MainActor
final class CaptureNewlineEditsPanelTests: XCTestCase {
    private func response(for draft: String, edit: CaptureNewlineEdit) -> CaptureParseResponse {
        CaptureParseResponse(
            ok: true,
            schemaVersion: 1,
            input: draft,
            body: draft,
            mode: "pomodoro_past",
            newlineEdits: [edit]
        )
    }

    private func inlineEdit(for draft: String) -> CaptureNewlineEdit {
        CaptureNewlineEdit(
            rule: "close_log_entry_bullet",
            caretMin: draft.utf8.count,
            caretMax: draft.utf8.count,
            range: CaptureRange(start: 8, end: draft.utf8.count),
            replacement: "\n- 2 athena agent\n- ",
            cursor: 28
        )
    }

    func testCtrlJAppliesBobEditAsOneNativeUndoAndDismissesCompletion() {
        let draft = "x=build3 2 athena agent"
        let model = CapturePanelModel()
        model.plainDraft = draft
        model.setParsedCaptureForTests(
            response(for: draft, edit: inlineEdit(for: draft)),
            draft: draft
        )
        model.completionResponse = CaptureCompletionResponse(
            ok: true,
            cursor: draft.utf8.count,
            replacement: CaptureRange(start: draft.utf8.count, end: draft.utf8.count),
            context: "route",
            candidates: []
        )

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 120),
            styleMask: .borderless,
            backing: .buffered,
            defer: true
        )
        window.isReleasedWhenClosed = false
        let textView = NSTextView()
        textView.isEditable = true
        textView.allowsUndo = true
        textView.string = draft
        window.contentView?.addSubview(textView)
        window.makeFirstResponder(textView)
        XCTAssertNotNil(textView.undoManager)
        textView.setSelectedRange(NSRange(location: (draft as NSString).length, length: 0))

        XCTAssertTrue(
            CapturePanelController.insertBulletNewlineInEditableTextView(
                firstResponder: textView,
                model: model
            )
        )
        let expected = "x=build3\n- 2 athena agent\n- "
        XCTAssertEqual(textView.string, expected)
        XCTAssertEqual(
            textView.selectedRange(),
            NSRange(location: (expected as NSString).length, length: 0)
        )
        XCTAssertNil(model.completionResponse)

        textView.undoManager?.undo()
        XCTAssertEqual(textView.string, draft)
    }

    func testStaleParseKeepsTheExistingCtrlJInsertion() {
        let staleDraft = "x=build3 2 athena agent"
        let draft = "x=build3 2 athena agents"
        let model = CapturePanelModel()
        model.plainDraft = staleDraft
        model.setParsedCaptureForTests(
            response(for: staleDraft, edit: inlineEdit(for: staleDraft)),
            draft: staleDraft
        )
        model.plainDraft = draft
        model.setParsedCaptureForTests(
            response(for: staleDraft, edit: inlineEdit(for: staleDraft)),
            draft: staleDraft
        )
        XCTAssertEqual(model.latestParse?.input, staleDraft)

        let textView = NSTextView()
        textView.isEditable = true
        textView.string = draft
        textView.setSelectedRange(NSRange(location: (draft as NSString).length, length: 0))

        XCTAssertTrue(
            CapturePanelController.insertBulletNewlineInEditableTextView(
                firstResponder: textView,
                model: model
            )
        )
        XCTAssertEqual(textView.string, "\(draft)\n- ")
    }

}
