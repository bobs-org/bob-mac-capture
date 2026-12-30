import AppKit
import XCTest

@testable import BobMacCapture

@MainActor
final class CaptureDraftUndoManagerTests: XCTestCase {
    func testAttributeOnlyTextStorageEditIsDropped() throws {
        let (window, textView, manager) = makeTextView(text: "hello")
        defer { window.orderOut(nil) }
        let storage = try XCTUnwrap(textView.textStorage)
        let range = NSRange(location: 0, length: (textView.string as NSString).length)

        XCTAssertTrue(textView.shouldChangeText(in: range, replacementString: "hello"))
        storage.replaceCharacters(
            in: range,
            with: NSAttributedString(
                string: "hello",
                attributes: [.foregroundColor: NSColor.systemRed]
            )
        )
        textView.didChangeText()

        XCTAssertFalse(manager.canUndo)
        XCTAssertNotEqual(manager.undoActionName, "Typing")
        XCTAssertEqual(manager.heldRegistrations, 1)
        XCTAssertEqual(manager.forwardedRegistrations, 0)
        XCTAssertEqual(manager.droppedRegistrations, 1)
        XCTAssertEqual(manager.characterSnapshots, 1)
    }

    func testCharacterEditUndoAndRedoPreserveTypingActionName() throws {
        let (window, textView, manager) = makeTextView()
        defer { window.orderOut(nil) }

        textView.insertText("hello", replacementRange: textView.selectedRange())

        XCTAssertEqual(textView.string, "hello")
        XCTAssertTrue(manager.canUndo)
        XCTAssertEqual(manager.undoActionName, "Typing")
        manager.undo()
        XCTAssertEqual(textView.string, "")
        XCTAssertTrue(manager.canRedo)
        manager.redo()
        XCTAssertEqual(textView.string, "hello")
    }

    func testASwapForgetsEveryStepBeforeItAndItsOwn() async throws {
        let (window, textView, manager) = makeTextView()
        defer { window.orderOut(nil) }
        textView.insertText("sent", replacementRange: textView.selectedRange())
        XCTAssertTrue(manager.canUndo)

        manager.forgetHistory(throughSwapTo: "rest")
        XCTAssertFalse(manager.canUndo)
        // SwiftUI puts the swapped text in the editor a moment later.
        textView.insertText("rest", replacementRange: NSRange(location: 0, length: 4))
        manager.undo()
        manager.redo()
        XCTAssertEqual(textView.string, "rest")

        try await Task.sleep(nanoseconds: 100_000_000)
        manager.undo()
        XCTAssertEqual(textView.string, "rest")
        textView.insertText("!", replacementRange: NSRange(location: 4, length: 0))
        manager.undo()
        XCTAssertEqual(textView.string, "rest")
    }

    func testDroppedPaintDoesNotClearRedo() throws {
        let (window, textView, manager) = makeTextView(text: "a")
        defer { window.orderOut(nil) }
        textView.setSelectedRange(NSRange(location: 1, length: 0))
        textView.insertText("b", replacementRange: textView.selectedRange())
        manager.undo()
        XCTAssertEqual(textView.string, "a")
        XCTAssertTrue(manager.canRedo)

        try performAttributeOnlyCommit(in: textView, color: .systemBlue)

        XCTAssertTrue(manager.canRedo)
        manager.redo()
        XCTAssertEqual(textView.string, "ab")
    }

    func testRemoveAllActionsDropsHeldRegistration() throws {
        let (window, textView, manager) = makeTextView(text: "held")
        defer { window.orderOut(nil) }
        let storage = try XCTUnwrap(textView.textStorage)

        manager.registerUndo(
            withTarget: storage,
            selector: Selector(("captureDraftUndoUnused:")),
            object: nil
        )
        XCTAssertEqual(manager.heldRegistrations, 1)

        manager.removeAllActions()

        XCTAssertFalse(manager.canUndo)
        XCTAssertEqual(manager.droppedRegistrations, 1)

        manager.registerUndo(
            withTarget: storage,
            selector: Selector(("captureDraftUndoUnused:")),
            object: nil
        )
        manager.removeAllActions(withTarget: storage)
        XCTAssertEqual(manager.droppedRegistrations, 2)
    }

    func testRegistrationsDuringUndoAndRedoPassThrough() throws {
        let (window, textView, manager) = makeTextView()
        defer { window.orderOut(nil) }
        let storage = try XCTUnwrap(textView.textStorage)
        let registration = UndoRegistrationDuringReplay(manager: manager)

        manager.registerUndo(
            withTarget: storage,
            selector: #selector(NSTextStorage.captureDraftUndoRegister(_:)),
            object: registration
        )
        manager.undo()

        XCTAssertEqual(manager.forwardedRegistrations, 2)
        XCTAssertTrue(manager.canRedo)

        manager.redo()

        XCTAssertEqual(manager.forwardedRegistrations, 3)
        XCTAssertEqual(manager.heldRegistrations, 1)
    }

    func testTwentyCharactersInOneTypingRunTakeOneSnapshot() throws {
        let (window, textView, manager) = makeTextView()
        defer { window.orderOut(nil) }

        for character in "abcdefghijklmnopqrst" {
            textView.insertText(String(character), replacementRange: textView.selectedRange())
        }

        XCTAssertEqual(textView.string, "abcdefghijklmnopqrst")
        XCTAssertEqual(manager.characterSnapshots, 1)
    }

    private func makeTextView(
        text: String = ""
    ) -> (CaptureDraftUndoTestWindow, NSTextView, CaptureDraftUndoManager) {
        let window = CaptureDraftUndoTestWindow()
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 100))
        textView.isEditable = true
        textView.allowsUndo = true
        textView.isRichText = true
        textView.string = text
        window.contentView = textView
        window.orderFrontRegardless()
        _ = window.makeFirstResponder(textView)
        return (window, textView, window.captureDraftUndoManager)
    }

    private func performAttributeOnlyCommit(
        in textView: NSTextView,
        color: NSColor
    ) throws {
        let storage = try XCTUnwrap(textView.textStorage)
        let string = textView.string
        let range = NSRange(location: 0, length: (string as NSString).length)
        XCTAssertTrue(textView.shouldChangeText(in: range, replacementString: string))
        storage.replaceCharacters(
            in: range,
            with: NSAttributedString(
                string: string,
                attributes: [.foregroundColor: color]
            )
        )
        textView.didChangeText()
    }
}

@MainActor
private final class CaptureDraftUndoTestWindow: NSWindow {
    let captureDraftUndoManager = CaptureDraftUndoManager()

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 100),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var undoManager: UndoManager? {
        captureDraftUndoManager
    }
}

@MainActor
private final class UndoRegistrationDuringReplay: NSObject {
    let manager: CaptureDraftUndoManager

    init(manager: CaptureDraftUndoManager) {
        self.manager = manager
    }

    func registerAgain(on textStorage: NSTextStorage) {
        manager.registerUndo(
            withTarget: textStorage,
            selector: #selector(NSTextStorage.captureDraftUndoRegister(_:)),
            object: self
        )
    }
}

@MainActor
extension NSTextStorage {
    @objc fileprivate func captureDraftUndoRegister(_ object: Any?) {
        (object as? UndoRegistrationDuringReplay)?.registerAgain(on: self)
    }
}
