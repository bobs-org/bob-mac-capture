import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// A panel whose draft editor is a plain text view, driven through real key
/// routing and answered by `fake-bob`. In a marked draft `|` is the caret.
@MainActor
struct HostedCaptureEditor {
    let model: CapturePanelModel
    let controller: CapturePanelController
    let textView: NSTextView
    let panel: NSPanel
    let recordURL: URL

    var text: String { textView.string }
    /// The draft with `|` at the caret.
    var shown: String {
        (text as NSString).replacingCharacters(in: textView.selectedRange(), with: "|")
    }
    var record: String { (try? String(contentsOf: recordURL, encoding: .utf8)) ?? "" }
    /// A draft with a note spans two lines, so only the first is matched.
    func calls(_ command: String) -> [Substring] {
        record.split(separator: "\n").filter {
            $0.hasPrefix("argv=\(command) ") && $0.contains("Fix ")
        }
    }
    var writes: [Substring] {
        record.split(separator: "\n").filter {
            $0.hasPrefix("argv=capture --format json") && !$0.contains("--dry-run")
        }
    }

    /// Each character is one physical key. AppKit inserts what routing
    /// returns, and the editor binding mirrors any change to the model.
    func type(_ keys: String, mirroringEachKey: Bool = true) {
        defer { if !mirroringEachKey { sync() } }
        for key in keys {
            let before = shown
            if let event = route(String(key), keyCode: key == " " ? 49 : 11) {
                textView.insertText(
                    event.characters ?? "", replacementRange: textView.selectedRange())
                if mirroringEachKey { sync() }
            } else if !mirroringEachKey {
                continue
            } else if text != before.replacingOccurrences(of: "|", with: "") {
                sync()
            } else if shown != before {
                mirrorSelection()
                model.editorSelectionDidChange(cursorUTF8Offset: caretUTF8)
            }
        }
    }

    func route(_ key: String, keyCode: UInt16) -> NSEvent? {
        controller.routeKeyDown(Self.event(key, keyCode: keyCode))
    }

    func moveCaret(to location: Int) {
        textView.setSelectedRange(NSRange(location: location, length: 0))
        mirrorSelection()
        model.editorSelectionDidChange(cursorUTF8Offset: caretUTF8)
    }

    func sync() {
        model.attributedDraft = AttributedString(text)
        mirrorSelection()
        model.editorTextDidChange(cursorUTF8Offset: caretUTF8)
    }

    func close() {
        model.closeRetainingDraft()
        panel.orderOut(nil)
    }

    private var caretUTF8: Int? {
        utf8Offset(in: text, utf16Offset: textView.selectedRange().location)
    }

    func mirrorSelection() {
        if let caretUTF8,
            let index = attributedStringIndex(in: model.attributedDraft, utf8Offset: caretUTF8)
        {
            model.editorSelection = AttributedTextSelection(insertionPoint: index)
        }
    }

    static func event(
        _ key: String, keyCode: UInt16 = 11, isARepeat: Bool = false
    ) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero,
            modifierFlags: ["#", "!", ":", "%", "*"].contains(key) ? .shift : [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0, context: nil,
            characters: key, charactersIgnoringModifiers: key,
            isARepeat: isARepeat, keyCode: keyCode)!
    }

    init(_ marked: String, recordURL: URL, environment extra: [String: String]) throws {
        let fixtures = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures")
        var environment = [
            "HOME": "/tmp", "PATH": "/usr/bin:/bin", "FAKE_BOB_RECORD_PATH": recordURL.path,
        ]
        environment.merge(extra) { $1 }
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: fixtures.appendingPathComponent("fake-bob").path,
                environment: environment),
            debounceNanoseconds: 0)
        let controller = CapturePanelController(model: model)
        // Never open a note in the machine's own Obsidian.
        model.noteOpener = { _, completion in completion(nil) }
        // Only `expireTypeAheadHoldForTesting` ends a hold early.
        controller.typeAheadNow = { 0 }
        let panel = controller.makePanelIfNeeded()
        let textView = NSTextView()
        textView.isEditable = true
        textView.allowsUndo = true
        let caret = (marked as NSString).range(of: "|").location
        textView.string = marked.replacingOccurrences(of: "|", with: "")
        textView.setSelectedRange(NSRange(location: caret, length: 0))
        model.plainDraft = textView.string
        panel.contentView = textView
        XCTAssertTrue(panel.makeFirstResponder(textView))
        self.model = model
        self.controller = controller
        self.textView = textView
        self.panel = panel
        self.recordURL = recordURL
        mirrorSelection()
        let hosted = self
        controller.replayedKeyForTesting = { event in
            textView.insertText(event.characters ?? "", replacementRange: textView.selectedRange())
            hosted.sync()
        }
    }
}
