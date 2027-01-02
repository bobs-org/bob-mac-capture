import AppKit
import CaptureCore
import XCTest

@testable import BobMacCapture

@MainActor
final class PickerFilterFocusTests: XCTestCase {
    // MARK: - Field alone

    func testClaimsWithCaretAtEndWhenAlreadyInWindow() throws {
        let window = makeWindow()
        let field = makeCaretAtEndField(text: "q-")
        window.contentView?.addSubview(field)

        field.requestFirstResponder()

        XCTAssertTrue(field.holdsFirstResponder)
        let editor = try XCTUnwrap(field.currentEditor())
        XCTAssertEqual(editor.string, "q-")
        XCTAssertEqual(editor.selectedRange, NSRange(location: 2, length: 0))
    }

    func testClaimsWithCaretAtEndWhenArmedBeforeWindow() throws {
        let window = makeWindow()
        let field = makeCaretAtEndField(text: "q-")

        field.requestFirstResponder()
        window.contentView?.addSubview(field)

        XCTAssertTrue(field.holdsFirstResponder)
        let editor = try XCTUnwrap(field.currentEditor())
        XCTAssertEqual(editor.string, "q-")
        XCTAssertEqual(editor.selectedRange, NSRange(location: 2, length: 0))
    }

    func testRequestingAgainKeepsMovedCaret() throws {
        let window = makeWindow()
        let field = makeCaretAtEndField(text: "q-")
        window.contentView?.addSubview(field)
        field.requestFirstResponder()

        let editor = try XCTUnwrap(field.currentEditor())
        editor.selectedRange = NSRange(location: 1, length: 0)

        field.requestFirstResponder()

        XCTAssertTrue(field.holdsFirstResponder)
        XCTAssertEqual(editor.selectedRange, NSRange(location: 1, length: 0))
    }

    func testBackspaceAsFirstEditRemovesOnlyLastCharacter() throws {
        let window = makeWindow()
        let field = makeCaretAtEndField(text: "q-")
        window.contentView?.addSubview(field)
        field.requestFirstResponder()

        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        XCTAssertEqual(editor.selectedRange(), NSRange(location: 2, length: 0))
        editor.deleteBackward(nil)

        XCTAssertEqual(editor.string, "q")
        XCTAssertEqual(field.stringValue, "q")
        XCTAssertEqual(editor.selectedRange(), NSRange(location: 1, length: 0))
    }

    func testBaseFilterFieldRequestingAgainDoesNotEndEditingOrMoveCaret() throws {
        let window = makeWindow()
        let field = CapturePickerFilterNSTextField(
            frame: NSRect(x: 0, y: 0, width: 120, height: 24)
        )
        field.isEditable = true
        field.isSelectable = true
        field.isEnabled = true
        field.usesSingleLineMode = true
        field.setAccessibilityIdentifier(pickerFilterFieldAccessibilityIdentifier)
        window.contentView?.addSubview(field)

        field.requestFirstResponder()
        XCTAssertTrue(field.holdsFirstResponder)
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        editor.insertText("alpha", replacementRange: editor.selectedRange())
        editor.setSelectedRange(NSRange(location: 2, length: 0))

        var endedCount = 0
        let observer = NotificationCenter.default.addObserver(
            forName: NSControl.textDidEndEditingNotification,
            object: field,
            queue: nil
        ) { _ in
            endedCount += 1
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        field.requestFirstResponder()

        XCTAssertEqual(endedCount, 0)
        XCTAssertTrue(field.holdsFirstResponder)
        let currentEditor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        XCTAssertEqual(currentEditor.string, "alpha")
        XCTAssertEqual(currentEditor.selectedRange(), NSRange(location: 2, length: 0))
    }

    // MARK: - Real panel

    func testColonBlockIDPickerKeepsTypedFilterAndCaretInRealPanel() async throws {
        let hosted = try await makePanel()
        defer { hosted.tearDown() }

        let draftEditor = try XCTUnwrap(hosted.editor)
        XCTAssertTrue(hosted.panel.makeFirstResponder(draftEditor))
        let whole = NSRange(location: 0, length: (draftEditor.string as NSString).length)
        draftEditor.insertText("@file:rea", replacementRange: whole)

        let (field, fieldEditor) = try await waitForFocusedFilterField(in: hosted)
        XCTAssertEqual(field.stringValue, "rea")
        XCTAssertEqual(fieldEditor.string, "rea")
        XCTAssertEqual(fieldEditor.selectedRange(), NSRange(location: 3, length: 0))

        fieldEditor.insertText("d", replacementRange: fieldEditor.selectedRange())
        await waitUntil { hosted.model.picker?.filterText != "rea" }
        XCTAssertEqual(hosted.model.picker?.filterText, "read")
    }

    func testCaretBlockIDPickerKeepsTypedFilterAndCommitsWithSpaceInRealPanel() async throws {
        let hosted = try await makePanel()
        defer { hosted.tearDown() }

        let draftEditor = try XCTUnwrap(hosted.editor)
        XCTAssertTrue(hosted.panel.makeFirstResponder(draftEditor))
        let whole = NSRange(location: 0, length: (draftEditor.string as NSString).length)
        draftEditor.insertText("idea @mac_inbox^new-id", replacementRange: whole)

        let (field, fieldEditor) = try await waitForFocusedFilterField(in: hosted)
        XCTAssertEqual(field.stringValue, "new-id")
        XCTAssertEqual(fieldEditor.string, "new-id")
        XCTAssertEqual(fieldEditor.selectedRange(), NSRange(location: 6, length: 0))

        fieldEditor.insertText("x", replacementRange: fieldEditor.selectedRange())
        await waitUntil { hosted.model.picker?.filterText != "new-id" }
        XCTAssertEqual(hosted.model.picker?.filterText, "new-idx")

        fieldEditor.insertText(" ", replacementRange: fieldEditor.selectedRange())
        await waitUntil { !hosted.model.pickerVisible }
        XCTAssertEqual(hosted.model.plainDraft, "idea @mac_inbox^new-idx ")
        XCTAssertFalse(hosted.model.pickerVisible)
    }

    // MARK: - Helpers

    @MainActor
    private struct HostedPanel {
        let model: CapturePanelModel
        let controller: CapturePanelController
        let panel: NSPanel
        let recordURL: URL

        var editor: NSTextView? { Self.draftEditor(in: panel.contentView) }

        var filterField: CapturePickerFilterNSTextField? {
            CapturePanelController.findPickerFilterField(
                in: panel.contentView,
                firstResponder: panel.firstResponder
            )
        }

        func tearDown() {
            model.prepareForDismissal()
            panel.orderOut(nil)
            try? FileManager.default.removeItem(at: recordURL)
        }

        private static func draftEditor(in view: NSView?) -> NSTextView? {
            guard let view else { return nil }
            if let textView = view as? NSTextView, textView.isEditable, !textView.isFieldEditor {
                return textView
            }
            for subview in view.subviews {
                if let found = draftEditor(in: subview) {
                    return found
                }
            }
            return nil
        }
    }

    private func makePanel(
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws -> HostedPanel {
        let recordURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("picker-filter-focus-\(UUID().uuidString)")
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: GotoPanelFixture.fakeBobPath,
                environment: [
                    "HOME": "/tmp",
                    "PATH": "/usr/bin:/bin",
                    "FAKE_BOB_RECORD_PATH": recordURL.path,
                ]
            ),
            debounceNanoseconds: 5_000_000
        )
        let controller = CapturePanelController(model: model)
        let panel = controller.makePanelIfNeeded()
        let hosted = HostedPanel(
            model: model,
            controller: controller,
            panel: panel,
            recordURL: recordURL
        )
        controller.show()
        await waitUntil(file: file, line: line) {
            panel.contentView?.layoutSubtreeIfNeeded()
            return hosted.editor != nil
        }
        return hosted
    }

    private func waitForFocusedFilterField(
        in hosted: HostedPanel,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws -> (CapturePickerFilterNSTextField, NSTextView) {
        await waitUntil(file: file, line: line) {
            hosted.panel.contentView?.layoutSubtreeIfNeeded()
            guard hosted.model.pickerVisible,
                let field = hosted.filterField,
                field.holdsFirstResponder,
                field.currentEditor() is NSTextView
            else {
                return false
            }
            return true
        }
        await hosted.model.waitForPickerPresentationForTests(file: file, line: line)
        let field = try XCTUnwrap(hosted.filterField, file: file, line: line)
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView, file: file, line: line)
        return (field, editor)
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 240, height: 120),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.contentView = NSView(frame: NSRect(x: 0, y: 0, width: 240, height: 120))
        return window
    }

    private func makeCaretAtEndField(
        text: String,
        frame: NSRect = NSRect(x: 0, y: 0, width: 120, height: 24)
    ) -> CaptureCaretAtEndNSTextField {
        let field = CaptureCaretAtEndNSTextField(frame: frame)
        field.isEditable = true
        field.isSelectable = true
        field.isEnabled = true
        field.usesSingleLineMode = true
        field.stringValue = text
        field.setAccessibilityIdentifier(pickerFilterFieldAccessibilityIdentifier)
        return field
    }

    private func waitUntil(
        timeout: TimeInterval = 5,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ condition: @MainActor () -> Bool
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
