import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

@MainActor
final class CaptureUndoHostedTests: XCTestCase {
    func testUndoRestoresCaptureTextAcrossHighlightRepaints() async throws {
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: try fakeBobPath(),
                environment: ["HOME": "/tmp", "PATH": "/usr/bin:/bin"]
            ),
            debounceNanoseconds: 0
        )
        let controller = CapturePanelController(model: model)
        let panel = controller.makePanelIfNeeded()
        defer { panel.orderOut(nil) }
        controller.show()

        let editorCandidate = await waitForCaptureEditor(in: panel)
        let editor = try XCTUnwrap(editorCandidate)
        let manager = try XCTUnwrap(editor.undoManager as? CaptureDraftUndoManager)
        XCTAssertTrue(panel.makeFirstResponder(editor))

        let firstLine = "#fix Fix undo in capture panel @bob:fix-cmd-z\n"
        model.plainDraft = firstLine
        await waitUntil { editor.string == firstLine }
        manager.removeAllActions()

        editor.setSelectedRange(NSRange(location: (firstLine as NSString).length, length: 0))
        editor.insertText("- foo", replacementRange: editor.selectedRange())
        let withTask = firstLine + "- foo"
        await waitUntil { model.plainDraft == withTask && editor.string == withTask }

        await repaintAndWaitForDrop(model: model, editor: editor, manager: manager)

        XCTAssertTrue(
            CapturePanelController.deleteToBeginningOfLineInEditableTextView(
                firstResponder: editor,
                model: model
            )
        )
        let afterControlU = firstLine
        await waitUntil { model.plainDraft == afterControlU && editor.string == afterControlU }
        await repaintAndWaitForDrop(model: model, editor: editor, manager: manager)

        manager.undo()
        await waitUntil { model.plainDraft == withTask && editor.string == withTask }
        await repaintAndWaitForDrop(model: model, editor: editor, manager: manager)

        manager.undo()
        await waitUntil { model.plainDraft == firstLine && editor.string == firstLine }
        await repaintAndWaitForDrop(model: model, editor: editor, manager: manager)

        manager.redo()
        await waitUntil { model.plainDraft == withTask && editor.string == withTask }
        await repaintAndWaitForDrop(model: model, editor: editor, manager: manager)

        manager.redo()
        await waitUntil { model.plainDraft == afterControlU && editor.string == afterControlU }
        await repaintAndWaitForDrop(model: model, editor: editor, manager: manager)
    }

    private func repaintAndWaitForDrop(
        model: CapturePanelModel,
        editor: NSTextView,
        manager: CaptureDraftUndoManager,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        let previousDrops = manager.droppedRegistrations
        let previousHeld = manager.heldRegistrations
        let color: Color = previousDrops.isMultiple(of: 2) ? .red : .blue
        model.editor.transformAttributes { text in
            text.foregroundColor = color
        }
        await waitUntil(file: file, line: line) {
            editor.textStorage != nil
                && editor.string == model.plainDraft
                && manager.heldRegistrations > previousHeld
                && manager.droppedRegistrations > previousDrops
        }
    }

    private func fakeBobPath() throws -> String {
        let source = URL(fileURLWithPath: #filePath)
        let packageRoot =
            source
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let path = packageRoot.appendingPathComponent("Tests/Fixtures/fake-bob").path
        guard FileManager.default.isExecutableFile(atPath: path) else {
            throw XCTSkip("The fake bob fixture is unavailable")
        }
        return path
    }

    private func waitForCaptureEditor(
        in panel: NSPanel,
        timeout: TimeInterval = 5
    ) async -> NSTextView? {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            panel.contentView?.layoutSubtreeIfNeeded()
            if let editor = findCaptureEditor(in: panel.contentView) {
                return editor
            }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        return findCaptureEditor(in: panel.contentView)
    }

    private func findCaptureEditor(in view: NSView?) -> NSTextView? {
        guard let view else { return nil }
        if let textView = view as? NSTextView,
            textView.isEditable,
            textView.identifier?.rawValue != gcalNoteEditorAccessibilityIdentifier
        {
            return textView
        }
        for subview in view.subviews {
            if let found = findCaptureEditor(in: subview) {
                return found
            }
        }
        return nil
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
