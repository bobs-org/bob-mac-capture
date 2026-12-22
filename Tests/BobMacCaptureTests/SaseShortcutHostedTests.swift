import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// `%sa` in the middle of a draft, through real key routing and a native text
/// view. `fake-bob` replays grammar-54 replies recorded from a real Bob
/// (`Tests/Fixtures/sase-shortcut`). In each draft `|` marks the caret.
@MainActor
final class SaseShortcutHostedTests: XCTestCase {
    private static let head = "Fix @work:demo %o:agent "
    private static let note = "\n- detail"
    private var head: String { Self.head }
    private var note: String { Self.note }

    nonisolated(unsafe) private var scratch: [URL] = []

    override func tearDownWithError() throws {
        for url in scratch { try? FileManager.default.removeItem(at: url) }
        scratch = []
    }

    // MARK: - Expansion, Backspace, and undo

    func testEveryLayoutExpandsAndComesBackExactly() async throws {
        // config, before `a`, after it
        let cases = [
            ("one", "%s|" + note, "%sase: |" + note),
            ("one", "%s| " + note, "%sase: |" + note),
            ("one", "%s|", "%sase: |"),
            ("two", "%s|" + note, "%sase:|" + note),
            ("two", "%s| " + note, "%sase:| " + note),
        ]
        for (config, before, after) in cases {
            for undo in [false, true] {
                let label = "\(config) \(before.debugDescription) undo=\(undo)"
                let hosted = try makeHosted(head + before, config: config)
                defer { hosted.close() }
                hosted.model.statusText = "earlier status"
                hosted.type("a")
                await waitUntil(label) { hosted.shown == self.head + after }
                XCTAssertFalse(hosted.model.statusText.contains("Expanded"), label)
                XCTAssertTrue(hosted.panel.firstResponder === hosted.textView, label)

                if undo {
                    hosted.textView.undoManager?.undo()
                    hosted.textView.undoManager?.redo()
                    XCTAssertEqual(hosted.shown, head + after, "redo: \(label)")
                    hosted.textView.undoManager?.undo()
                } else {
                    XCTAssertTrue(hosted.controller.perform(.deleteBackward), label)
                }
                let literal = head + before.replacingOccurrences(of: "%s|", with: "%sa|")
                XCTAssertEqual(hosted.shown, literal, label)
                hosted.sync()
                try await settle()
                XCTAssertEqual(hosted.shown, literal, "must not expand again: \(label)")
            }
        }
    }

    // MARK: - Typing on

    func testTypingOnAboveANoteAndAtTheEnd() async throws {
        for tail in [note, ""] {
            for (keys, result) in [
                ("a#plan", "%sase: #plan|"),
                ("ase: #plan", "%sase: #plan|"),
                ("ase:#plan", "%sase: #plan|"),
                ("a #plan", "%sase: #plan|"),
                ("asearch", "%sase: search|"),
                ("ase!", "%sase!|"),
                ("a!", "%sase: !|"),
            ] {
                let hosted = try makeHosted(head + "%s|" + tail)
                defer { hosted.close() }
                hosted.type("a")
                await waitUntil(keys) { hosted.shown == self.head + "%sase: |" + tail }
                hosted.type(String(keys.dropFirst()))
                XCTAssertEqual(hosted.shown, head + result + tail, keys)
                XCTAssertTrue(hosted.panel.firstResponder === hosted.textView, keys)
            }
        }
    }

    func testAnOlderSpaceStaysBehindTheMarker() async throws {
        for (keys, result) in [
            ("se: #plan", "%sase: #plan|"), ("search", "%sase: search|"), ("se!", "%sase!| "),
        ] {
            let hosted = try makeHosted(head + "%s| " + note)
            defer { hosted.close() }
            hosted.type("a")
            await waitUntil(keys) { hosted.shown == self.head + "%sase: |" + self.note }
            hosted.type(keys)
            XCTAssertEqual(hosted.shown, head + result + note, keys)
        }
    }

    func testUndoTakesBackTheClearWithoutTouchingTheNote() async throws {
        let hosted = try makeHosted(head + "%s| " + note)
        defer { hosted.close() }
        hosted.type("a")
        await waitUntil { hosted.shown == self.head + "%sase: |" + self.note }
        hosted.type("se")
        // AppKit groups undo by run-loop turn, and each real key has its own.
        try await settle()
        hosted.type("!")
        XCTAssertEqual(hosted.text, head + "%sase! " + note)
        hosted.textView.undoManager?.undo()
        XCTAssertEqual(hosted.text, head + "%sase: se" + note)
    }

    func testABurstOfKeysNeedsNoCallbackBetweenThem() async throws {
        for (keys, result) in [("se: #", "%sase: #|"), ("se!", "%sase!|"), ("sea", "%sase: sea|")] {
            let hosted = try makeHosted(head + "%s|" + note)
            defer { hosted.close() }
            hosted.type("a")
            await waitUntil(keys) { hosted.shown == self.head + "%sase: |" + self.note }
            hosted.type(keys, mirroringEachKey: false)
            XCTAssertEqual(hosted.shown, head + result + note, keys)
        }
    }

    func testMovingTheCaretEndsTheExpansion() async throws {
        let hosted = try makeHosted(head + "%s|" + note)
        defer { hosted.close() }
        hosted.type("a")
        await waitUntil { hosted.shown == self.head + "%sase: |" + self.note }
        await waitUntil { hosted.model.latestParse?.input == hosted.text }
        let end = hosted.text.utf16.count
        hosted.moveCaret(to: end)
        XCTAssertFalse(
            hosted.model.isSasePayloadInputContext(text: hosted.text, caretUTF8: end),
            "the note line is ordinary text")
        hosted.moveCaret(to: 31)
        hosted.type("se:")
        XCTAssertEqual(hosted.shown, head + "%sase: se:|" + note)
    }

    // MARK: - Keys queued behind Bob's reply

    func testQueuedKeysFollowTheExpansionInOrder() async throws {
        for (keys, result) in [
            ("sa#plan", "%sase: #plan|"), ("sase: #plan", "%sase: #plan|"),
            ("sasearch", "%sase: search|"), ("sase!", "%sase!|"),
        ] {
            let hosted = try makeHosted(
                head + "%|" + note, environment: ["FAKE_BOB_REWRITE_DELAY_SECONDS": "0.15"])
            defer { hosted.close() }
            hosted.type(keys)
            XCTAssertEqual(hosted.shown, head + "%sa|" + note, "the rest waits: \(keys)")
            await waitUntil(keys) { hosted.shown == self.head + result + self.note }
            XCTAssertEqual(
                hosted.calls("capture-rewrite").filter { $0.contains("--cursor 27 ") }.count, 1,
                keys)
        }
    }

    func testQueuedReturnNeitherSubmitsNorAcceptsTheScheduleMenu() async throws {
        let hosted = try makeHosted(
            head + "%|" + note, environment: ["FAKE_BOB_REWRITE_DELAY_SECONDS": "0.15"])
        defer { hosted.close() }
        hosted.type("s")
        await waitUntil { hosted.model.completionResponse?.candidates.first?.token == "%s" }
        hosted.type("a")
        XCTAssertNil(hosted.model.completionResponse, "the Schedule menu closes with the key")
        XCTAssertNil(hosted.route("\r", keyCode: 36))
        await waitUntil {
            hosted.text == self.head + "%sase: " + self.note
                && hosted.controller.replayedKeyRouteCountForTesting == 1
        }
        try await settle()
        XCTAssertEqual(hosted.text, head + "%sase: " + note)
        XCTAssertEqual(hosted.model.plainDraft, head + "%sase: " + note)
        XCTAssertTrue(hosted.writes.isEmpty, hosted.record)
    }

    // MARK: - Replies that must not land

    func testOtherRepliesLeaveTheTypedText() async throws {
        let cases = [
            ("wrong rule", "%s|" + note, ["FAKE_BOB_SASE_WRONG_RULE": "1"]),
            ("malformed", "%s|" + note, ["FAKE_BOB_REWRITE_MALFORMED": "1"]),
            ("failed", "%s|" + note, ["FAKE_BOB_REWRITE_FAIL": "1"]),
            ("unchanged", "%s|  " + note, [:]),
            // Bob's own rule and edit shape, with one fact wrong.
            ("not ok", "%s| " + note, ["FAKE_BOB_SASE_BAD_REPLY": "not-ok"]),
            ("two spaces", "%s| " + note, ["FAKE_BOB_SASE_BAD_REPLY": "two-spaces"]),
            ("cursor", "%s| " + note, ["FAKE_BOB_SASE_BAD_REPLY": "cursor"]),
        ]
        for (label, draft, environment) in cases {
            let hosted = try makeHosted(head + draft, environment: environment)
            defer { hosted.close() }
            hosted.type("a")
            await waitUntil(label) { hosted.calls("capture-rewrite").count == 1 }
            try await settle()
            let literal = head + draft.replacingOccurrences(of: "%s|", with: "%sa|")
            XCTAssertEqual(hosted.shown, literal, label)
            // Nothing stays armed for the next keys.
            hosted.type("s")
            XCTAssertEqual(hosted.shown, literal.replacingOccurrences(of: "|", with: "s|"), label)
        }
    }

    func testABadReplyReleasesQueuedKeysOnceAndReturnStaysSafe() async throws {
        for bad in ["not-ok", "two-spaces", "cursor"] {
            let hosted = try makeHosted(
                head + "%s| " + note,
                environment: [
                    "FAKE_BOB_SASE_BAD_REPLY": bad, "FAKE_BOB_REWRITE_DELAY_SECONDS": "0.15",
                ])
            defer { hosted.close() }
            hosted.type("ase:")
            XCTAssertNil(hosted.route("\r", keyCode: 36), bad)
            XCTAssertEqual(hosted.shown, head + "%sa| " + note, "the rest waits: \(bad)")

            // Typed by hand, the spelling keeps the older space and the note.
            let typed = head + "%sase:| " + note
            await waitUntil(bad) {
                hosted.shown == typed && hosted.controller.replayedKeyRouteCountForTesting == 4
            }
            await waitUntil(bad) { hosted.model.latestParse?.input == hosted.text }
            try await settle()
            XCTAssertEqual(hosted.shown, typed, bad)
            XCTAssertEqual(hosted.controller.replayedKeyRouteCountForTesting, 4, bad)
            XCTAssertNil(
                hosted.model.consumeSaseDirectiveExpansionBackspace(
                    caretLocation: 30, text: hosted.text), bad)
            XCTAssertEqual(
                hosted.calls("capture-rewrite").filter { $0.contains("--cursor 27 ") }.count, 1,
                bad)
            XCTAssertTrue(hosted.writes.isEmpty, hosted.record)
        }
    }

    func testALateReplyNeverLandsOnANewerDraftOrCaret() async throws {
        for move in [false, true] {
            let release = scratchURL("release")
            let hosted = try makeHosted(
                head + "%s|" + note, environment: ["FAKE_BOB_REWRITE_RELEASE_PATH": release.path])
            defer { hosted.close() }
            hosted.type("a")
            if move {
                hosted.moveCaret(to: 3)
            } else {
                hosted.textView.insertText("x", replacementRange: NSRange(location: 0, length: 0))
                hosted.sync()
            }
            let shown = hosted.shown
            try Data().write(to: release)
            try await settle()
            XCTAssertEqual(hosted.shown, shown, "move=\(move)")
        }
    }

    func testAnExpiredHoldReleasesTheKeysAndDropsTheReply() async throws {
        let release = scratchURL("release")
        let hosted = try makeHosted(
            head + "%s|" + note, environment: ["FAKE_BOB_REWRITE_RELEASE_PATH": release.path])
        defer { hosted.close() }
        hosted.type("a#")
        hosted.controller.expireTypeAheadHoldForTesting()
        await waitUntil { hosted.shown == self.head + "%sa#|" + self.note }
        try Data().write(to: release)
        try await settle()
        XCTAssertEqual(hosted.shown, head + "%sa#|" + note)
    }

    func testPasteMarkedTextAndRepeatsNeverAsk() async throws {
        let pasted = try makeHosted(head + "|" + note)
        defer { pasted.close() }
        pasted.textView.insertText("%sa", replacementRange: pasted.textView.selectedRange())
        pasted.sync()

        let marked = try makeHosted(head + "%s|" + note)
        defer { marked.close() }
        marked.textView.setMarkedText(
            "a", selectedRange: NSRange(location: 1, length: 0),
            replacementRange: marked.textView.selectedRange())
        XCTAssertTrue(marked.textView.hasMarkedText())
        _ = marked.controller.routeKeyDown(Hosted.event("a"))
        marked.textView.unmarkText()
        marked.sync()

        let repeated = try makeHosted(head + "%s|" + note)
        defer { repeated.close() }
        if repeated.controller.routeKeyDown(Hosted.event("a", isARepeat: true)) != nil {
            repeated.textView.insertText(
                "a", replacementRange: repeated.textView.selectedRange())
            repeated.sync()
        }

        try await settle()
        for (label, hosted) in [("paste", pasted), ("marked", marked), ("repeat", repeated)] {
            XCTAssertEqual(hosted.shown, head + "%sa|" + note, label)
            XCTAssertTrue(
                hosted.calls("capture-rewrite").filter { $0.contains("%sa") }.isEmpty, label)
        }
    }

    // MARK: - The machine menu

    func testMachineSlotOpensTheMenuAndReturnFillsTheDefault() async throws {
        for space in ["", " "] {
            let (before, after) = ("%s|" + space + note, "%sase:|" + space + note)
            let hosted = try makeHosted(head + before, config: "two")
            defer { hosted.close() }
            hosted.type("a")
            await waitUntil(before) {
                hosted.shown == self.head + after
                    && hosted.model.completionResponse?.context == "sase_machine"
            }
            XCTAssertEqual(hosted.model.selectedCompletionIndex, 0, before)
            XCTAssertNil(hosted.route("\r", keyCode: 36), before)
            await waitUntil(before) {
                hosted.model.plainDraft == self.head + "%sase:athena " + self.note
            }
            XCTAssertEqual(hosted.model.collapsedSelectionUTF8Offset(), 37, before)
            XCTAssertTrue(hosted.writes.isEmpty, hosted.record)
        }
    }

    func testMachineSlotTakesTheDefaultWithOneSeparator() async throws {
        for (before, slot, key, result) in [
            ("%s|", "%sase:|", " ", "%sase: |"),
            ("%s| ", "%sase:| ", " ", "%sase: |"),
            ("%s| ", "%sase:| ", "#", "%sase: #| "),
        ] {
            let label = "\(before.debugDescription) then \(key.debugDescription)"
            let hosted = try makeHosted(head + before + note, config: "two")
            defer { hosted.close() }
            hosted.type("a")
            await waitUntil(label) { hosted.shown == self.head + slot + self.note }
            await waitUntil(label) { hosted.model.completionResponse?.context == "sase_machine" }
            hosted.type(key)
            await waitUntil(label) { hosted.shown == self.head + result + self.note }
            if key == " " {
                await waitUntil(label) { hosted.model.completionResponse == nil }
            }
        }
    }

    func testFullSpellingInTheMachineSlotAboveANote() async throws {
        for (space, keys, result) in [
            ("", "se:", "%sase:|"), (" ", "se:", "%sase:| "),
            ("", "se!", "%sase!|"), (" ", "se!", "%sase!| "),
        ] {
            let hosted = try makeHosted(head + "%s|" + space + note, config: "two")
            defer { hosted.close() }
            hosted.type("a")
            await waitUntil { hosted.shown == self.head + "%sase:|" + space + self.note }
            hosted.type(keys)
            XCTAssertEqual(hosted.shown, head + result + note, keys)
            if keys == "se:" {
                await waitUntil(keys) {
                    hosted.model.completionResponse?.context == "sase_machine"
                }
            }
        }
    }

    // MARK: - Helpers

    @MainActor
    private struct Hosted {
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
                modifierFlags: ["#", "!", ":", "%"].contains(key) ? .shift : [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0, context: nil,
                characters: key, charactersIgnoringModifiers: key,
                isARepeat: isARepeat, keyCode: keyCode)!
        }
    }

    private func makeHosted(
        _ marked: String, config: String = "one", environment extra: [String: String] = [:]
    ) throws -> Hosted {
        let recordURL = scratchURL("record")
        let fixtures = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures")
        var environment = [
            "HOME": "/tmp", "PATH": "/usr/bin:/bin",
            "FAKE_BOB_SASE_SHORTCUT": config, "FAKE_BOB_RECORD_PATH": recordURL.path,
        ]
        environment.merge(extra) { $1 }
        let model = CapturePanelModel(
            processClient: BobProcessClient(
                executablePath: fixtures.appendingPathComponent("fake-bob").path,
                environment: environment),
            debounceNanoseconds: 0)
        let controller = CapturePanelController(model: model)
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
        let hosted = Hosted(
            model: model, controller: controller, textView: textView, panel: panel,
            recordURL: recordURL)
        hosted.mirrorSelection()
        controller.replayedKeyForTesting = { event in
            textView.insertText(event.characters ?? "", replacementRange: textView.selectedRange())
            hosted.sync()
        }
        return hosted
    }

    private func scratchURL(_ name: String) -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("sase-shortcut-\(UUID().uuidString).\(name)")
        scratch.append(url)
        return url
    }

    /// Lets a late reply land before asserting that nothing changed.
    private func settle() async throws {
        try await Task.sleep(nanoseconds: 300_000_000)
    }

    private func waitUntil(
        _ label: String = "", timeout: TimeInterval = 6, file: StaticString = #filePath,
        line: UInt = #line, _ condition: () -> Bool
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            guard Date() < deadline else {
                XCTFail("Not met before timeout: \(label)", file: file, line: line)
                return
            }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }
}
