import AppKit
import CaptureCore
import Combine
import XCTest

@testable import BobMacCapture

/// Typing `*` after `%c`, or picking "Expand now", puts the clip in the draft.
/// Real key routing and a native text view; `fake-bob` replays replies recorded
/// by `Scripts/generate-clip-fixtures.sh`. In each draft `|` marks the caret.
@MainActor
final class CaptureClipExpansionHostedTests: XCTestCase {
    private let bullets =
        "- assertion failed: left == right\n- at tests/cli/capture/clip.rs:88"
    private let children = "\n- check CI\n  - twice"

    nonisolated(unsafe) private var scratch: [URL] = []

    override func tearDownWithError() throws {
        for url in scratch { try? FileManager.default.removeItem(at: url) }
        scratch = []
    }

    // MARK: - Expansion and undo

    func testTheStarExpandsOnceAndUndoRestoresTheTokenAndCaret() async throws {
        for (before, star, after, summary) in [
            (
                "Fix issue %c|", "Fix issue %c*|", "Fix issue\n\(bullets)|",
                "Added 2 bullets from the clipboard"
            ),
            // The edit ends well past the caret.
            (
                "Fix issue %c|\(children)", "Fix issue %c*|\(children)",
                "Fix issue\(children)\n\(bullets)|", "Added 2 bullets from the clipboard"
            ),
            (
                "Fix shot %c|", "Fix shot %c*|", "Fix shot %c:image-04de5360f61f4f82|",
                "Saved the clip as `%c:image-04de5360f61f4f82`"
            ),
            (
                "Fix issue %c3|", "Fix issue %c3*|", "Fix issue %c:clips-6b81c3b34393bc3a|",
                "Saved the clip as `%c:clips-6b81c3b34393bc3a`"
            ),
        ] {
            let hosted = try makeHosted(before)
            defer { hosted.close() }
            let announced = hosted.model.statusAnnouncementTick
            hosted.type("*")
            XCTAssertEqual(hosted.shown, star, "the star is typed first")
            await waitUntil(before) { hosted.shown == after }
            XCTAssertEqual(hosted.model.plainDraft, hosted.text, before)
            XCTAssertEqual(hosted.model.statusText, summary, before)
            XCTAssertEqual(hosted.model.statusAnnouncementTick, announced + 1, before)

            for step in ["undo", "redo", "undo again"] {
                let undoing = step != "redo"
                if undoing {
                    hosted.textView.undoManager?.undo()
                } else {
                    hosted.textView.undoManager?.redo()
                }
                XCTAssertEqual(hosted.shown, undoing ? star : after, "\(step): \(before)")
                hosted.sync()
                try await settle()
                XCTAssertEqual(hosted.shown, undoing ? star : after, "\(step): \(before)")
            }
            XCTAssertEqual(expansions(hosted).count, 1, hosted.record)
        }
    }

    func testRetypingARestoredStarAsksAgain() async throws {
        let hosted = try makeHosted("Fix issue %c|")
        defer { hosted.close() }
        hosted.type("*")
        await waitUntil { hosted.shown == "Fix issue\n\(self.bullets)|" }
        hosted.textView.undoManager?.undo()
        hosted.sync()
        try await settle()

        hosted.textView.insertText("", replacementRange: NSRange(location: 12, length: 1))
        hosted.sync()
        hosted.type("*")
        await waitUntil { hosted.shown == "Fix issue\n\(self.bullets)|" }
        XCTAssertEqual(expansions(hosted).count, 2)
    }

    // MARK: - While Bob reads

    func testOneReadAndTheOldPreviewWhileThePanelWaits() async throws {
        let release = scratchURL("release")
        let hosted = try makeHosted("Fix issue |", ["FAKE_BOB_REWRITE_RELEASE_PATH": release.path])
        defer { hosted.close() }
        hosted.type("%c")
        await waitUntil { self.isReady(hosted) }
        let preview = try XCTUnwrap(hosted.model.previewState.heldSuccess)

        hosted.type("*")
        XCTAssertNil(hosted.model.completionResponse, "the clip menu closes with the key")
        XCTAssertNotEqual(hosted.model.statusText, "Reading clipboard…", "not for a quick read")
        await waitUntil { hosted.model.statusText == "Reading clipboard…" }
        XCTAssertEqual(hosted.model.previewState.heldSuccess, preview)
        hosted.model.fireClipboardPollForTests()
        hosted.model.preview()
        try await settle()
        XCTAssertEqual(starReads(hosted), [], "nothing else may ask about this draft")

        try Data().write(to: release)
        await waitUntil { hosted.shown == "Fix issue\n\(self.bullets)|" }
        await waitUntil { self.isReady(hosted) && hosted.model.latestParse?.input == hosted.text }
        XCTAssertEqual(expansions(hosted).count, 1)
        XCTAssertEqual(starReads(hosted), [])
    }

    func testQueuedKeysFollowTheClipInOrder() async throws {
        let hosted = try makeHosted("Fix issue %c|", ["FAKE_BOB_REWRITE_DELAY_SECONDS": "0.3"])
        defer { hosted.close() }
        hosted.type("* now")
        XCTAssertEqual(hosted.shown, "Fix issue %c*|", "the rest waits")
        await waitUntil { hosted.shown == "Fix issue\n\(self.bullets) now|" }
        XCTAssertEqual(expansions(hosted).count, 1)
    }

    func testAQueuedReturnCapturesTheExpandedDraft() async throws {
        let hosted = try makeHosted("Fix issue %c|", ["FAKE_BOB_REWRITE_DELAY_SECONDS": "0.3"])
        defer { hosted.close() }
        hosted.type("*")
        XCTAssertNil(hosted.route("\r", keyCode: 36))
        await waitUntil { hosted.writes.count == 1 }
        try await settle()
        XCTAssertEqual(hosted.writes.count, 1, hosted.record)
        XCTAssertTrue(hosted.writes[0].hasSuffix("-- Fix issue"), hosted.record)
        XCTAssertTrue(hosted.record.contains("argv=capture --format json"), hosted.record)
        XCTAssertFalse(hosted.writes[0].contains("%c"), hosted.record)
    }

    // MARK: - No clip

    func testAFailedReadKeepsTheStarAndTheKeysAndDropsReturn() async throws {
        let retry = "Bob could not expand the clip. Retype the star to try again."
        for (label, draft, environment, status) in [
            ("empty", "Fix nothing %c|", [:], "Clipboard empty. Copy text and retype the star."),
            ("failed", "Fix issue %c|", ["FAKE_BOB_REWRITE_FAIL": "1"], retry),
            ("malformed", "Fix issue %c|", ["FAKE_BOB_REWRITE_MALFORMED": "1"], retry),
            (
                "older bob", "Fix issue %c|", ["FAKE_BOB_CLIP_EXPAND": "old"],
                "This bob cannot expand clips in the draft · update bob"
            ),
        ] {
            let hosted = try makeHosted(
                draft, ["FAKE_BOB_REWRITE_DELAY_SECONDS": "0.2"].merging(environment) { $1 })
            defer { hosted.close() }
            hosted.type("* x")
            XCTAssertNil(hosted.route("\r", keyCode: 36), label)
            let typed = draft.replacingOccurrences(of: "|", with: "* x|")
            await waitUntil(label) { hosted.shown == typed }
            XCTAssertEqual(hosted.model.statusText, status, label)
            await waitUntil(label) { hosted.model.latestParse?.input == hosted.text }
            try await settle()
            XCTAssertEqual(hosted.shown, typed, label)
            XCTAssertTrue(hosted.writes.isEmpty, "\(label): \(hosted.record)")
            XCTAssertEqual(expansions(hosted).count, 1, label)
        }
    }

    func testAMidLineStarIsJustText() async throws {
        for slow in [false, true] {
            let release = scratchURL("release")
            let hosted = try makeHosted(
                "Fix a %c| more words",
                slow ? ["FAKE_BOB_REWRITE_RELEASE_PATH": release.path] : [:])
            defer { hosted.close() }
            hosted.model.statusText = "earlier status"
            hosted.type("*")
            if slow {
                await waitUntil { hosted.model.statusText == "Reading clipboard…" }
                try Data().write(to: release)
            }
            await waitUntil { hosted.model.latestParse?.input == "Fix a %c* more words" }
            XCTAssertEqual(hosted.shown, "Fix a %c*| more words")
            XCTAssertEqual(hosted.model.statusText, "earlier status", "slow: \(slow)")
        }
    }

    func testACopyDuringTheReadKeepsTheStar() async throws {
        let release = scratchURL("release")
        let hosted = try makeHosted(
            "Fix issue %c|", ["FAKE_BOB_REWRITE_RELEASE_PATH": release.path])
        defer { hosted.close() }
        var counter = 7
        hosted.model.clipboardChangeCounter = { counter }
        var statuses: [String] = []
        let observer = hosted.model.$statusText.sink { statuses.append($0) }
        defer { observer.cancel() }
        hosted.type("*")
        counter = 8
        try Data().write(to: release)
        // The draft's own parse soon replaces this status, so a poll can miss it.
        let saidSo = { statuses.contains { $0.hasPrefix("The clipboard changed") } }
        await waitUntil { saidSo() }
        XCTAssertTrue(saidSo(), "Statuses seen: \(statuses)")
        XCTAssertEqual(hosted.shown, "Fix issue %c*|")
        await waitUntil { hosted.model.latestParse?.input == hosted.text }
    }

    // MARK: - Leaving before Bob answers

    func testLeavingDropsALateReplyEvenWithNoKeysWaiting() async throws {
        let leave: [(String, (HostedCaptureEditor) -> Void)] = [
            (
                "focus",
                {
                    $0.controller.windowDidResignKey(
                        Notification(name: NSWindow.didResignKeyNotification))
                }
            ),
            ("click", { $0.controller.noteMouseDownInPanel(windowNumber: $0.panel.windowNumber) }),
            ("dismissal", { $0.model.prepareForDismissal() }),
            ("close", { $0.model.prepareForRetainedClose() }),
            ("caret", { $0.moveCaret(to: 3) }),
            ("command key", { _ = $0.controller.routeKeyDown(Self.chord("b", .command)) }),
            (
                "go to",
                {
                    _ = $0.controller.routeKeyDown(
                        Self.chord("f", [.control, .shift], keyCode: 3))
                    XCTAssertTrue($0.model.gotoCardIsOpen)
                }
            ),
        ]
        for (label, act) in leave {
            let release = scratchURL("release")
            let hosted = try makeHosted(
                "Fix issue %c|", ["FAKE_BOB_REWRITE_RELEASE_PATH": release.path])
            defer { hosted.close() }
            hosted.type("*")
            XCTAssertTrue(hosted.model.rewriteInFlightForTesting, label)
            act(hosted)
            XCTAssertFalse(hosted.model.rewriteInFlightForTesting, label)
            try Data().write(to: release)
            try await settle()
            XCTAssertEqual(hosted.text, "Fix issue %c*", label)
            XCTAssertNotEqual(hosted.model.statusText, "Reading clipboard…", label)
        }
    }

    func testTheHoldLastsTwoSecondsThenLetsGo() async throws {
        for keys in ["", " x"] {
            let release = scratchURL("release")
            let hosted = try makeHosted(
                "Fix issue %c|", ["FAKE_BOB_REWRITE_RELEASE_PATH": release.path])
            defer { hosted.close() }
            var now: TimeInterval = 0
            hosted.controller.typeAheadNow = { now }
            hosted.type("*" + keys)
            now = 1.9
            hosted.controller.expireTypeAheadHoldForTesting()
            XCTAssertEqual(hosted.shown, "Fix issue %c*|", "still held")
            XCTAssertTrue(hosted.model.rewriteInFlightForTesting)

            now = 2
            hosted.controller.expireTypeAheadHoldForTesting()
            XCTAssertEqual(hosted.shown, "Fix issue %c*\(keys)|")
            XCTAssertEqual(
                hosted.model.statusText,
                "Bob took too long to read the clipboard. Retype the star to try again.")
            try Data().write(to: release)
            try await settle()
            XCTAssertEqual(hosted.shown, "Fix issue %c*\(keys)|", "a late reply is dropped")
        }
    }

    // MARK: - Stars nobody typed

    func testPasteMarkedTextRepeatsAndRestoredDraftsNeverAsk() async throws {
        let pasted = try makeHosted("Fix issue |")
        defer { pasted.close() }
        pasted.textView.insertText("%c*", replacementRange: pasted.textView.selectedRange())
        pasted.sync()

        let marked = try makeHosted("Fix issue %c|")
        defer { marked.close() }
        marked.textView.setMarkedText(
            "*", selectedRange: NSRange(location: 1, length: 0),
            replacementRange: marked.textView.selectedRange())
        _ = marked.controller.routeKeyDown(HostedCaptureEditor.event("*"))
        marked.textView.unmarkText()
        marked.sync()

        let repeated = try makeHosted("Fix issue %c|")
        defer { repeated.close() }
        if repeated.controller.routeKeyDown(HostedCaptureEditor.event("*", isARepeat: true)) != nil
        {
            repeated.textView.insertText(
                "*", replacementRange: repeated.textView.selectedRange())
            repeated.sync()
        }

        let restored = try makeHosted("Fix issue %c*|")
        defer { restored.close() }
        restored.model.prepareForPresentation()

        for (label, hosted) in [
            ("paste", pasted), ("marked", marked), ("repeat", repeated), ("restore", restored),
        ] {
            await waitUntil(label) { hosted.model.latestParse?.input == "Fix issue %c*" }
            try await settle()
            XCTAssertEqual(hosted.shown, "Fix issue %c*|", label)
            XCTAssertEqual(expansions(hosted), [], label)
        }
    }

    // MARK: - The menu row

    func testTheExpandNowRowTakesTheSamePath() async throws {
        let hosted = try makeHosted("Fix issue %|")
        defer { hosted.close() }
        try await pickExpandNow(hosted) { hosted.model.acceptSelectedCompletion() }
        XCTAssertNil(hosted.model.completionResponse)
        await waitUntil { hosted.shown == "Fix issue\n\(self.bullets)|" }
        try await settle()

        hosted.textView.undoManager?.undo()
        XCTAssertEqual(hosted.shown, "Fix issue %c*|")
        hosted.sync()
        try await settle()
        hosted.textView.undoManager?.undo()
        XCTAssertEqual(hosted.text, "Fix issue %c")
        XCTAssertEqual(expansions(hosted).count, 1, hosted.record)
    }

    func testTheRowOnAStarAlreadyThereTriesAgain() async throws {
        let hosted = try makeHosted("Fix issue %c*|")
        defer { hosted.close() }
        hosted.sync()
        await waitUntil { hosted.model.completionResponse?.candidates.count == 1 }
        hosted.model.selectedCompletionIndex = 0
        XCTAssertTrue(hosted.model.acceptSelectedCompletion())
        await waitUntil { hosted.shown == "Fix issue\n\(self.bullets)|" }
        hosted.textView.undoManager?.undo()
        XCTAssertEqual(hosted.shown, "Fix issue %c*|", "one step, not two")
    }

    func testAcceptAndCaptureWaitsForTheClip() async throws {
        for fails in [false, true] {
            let hosted = try makeHosted(
                "Fix issue %|", fails ? ["FAKE_BOB_REWRITE_FAIL": "1"] : [:])
            defer { hosted.close() }
            try await pickExpandNow(hosted) {
                hosted.model.acceptSelectedCompletionThenSubmitAndOpen()
            }
            if fails {
                await waitUntil { hosted.model.latestParse?.input == "Fix issue %c*" }
            } else {
                await waitUntil { hosted.writes.count == 1 }
            }
            try await settle()
            XCTAssertEqual(hosted.writes.count, fails ? 0 : 1, hosted.record)
            XCTAssertFalse(hosted.writes.contains { $0.contains("%c") }, hosted.record)
        }
    }

    // MARK: - Helpers

    private func pickExpandNow(
        _ hosted: HostedCaptureEditor, accept: () -> Void
    ) async throws {
        hosted.type("c")
        await waitUntil { hosted.model.completionResponse?.candidates.last?.token == "%c*" }
        hosted.model.selectedCompletionIndex = 2
        accept()
    }

    private func makeHosted(
        _ marked: String, _ extra: [String: String] = [:]
    ) throws -> HostedCaptureEditor {
        let hosted = try HostedCaptureEditor(
            marked, recordURL: scratchURL("record"),
            environment: ["FAKE_BOB_CLIP_EXPAND": "1"].merging(extra) { $1 })
        // Another app on the test machine may copy something.
        hosted.model.clipboardChangeCounter = { 7 }
        return hosted
    }

    private func isReady(_ hosted: HostedCaptureEditor) -> Bool {
        if case .ready = hosted.model.previewState { return true }
        return false
    }

    private func expansions(_ hosted: HostedCaptureEditor) -> [Substring] {
        hosted.record.split(separator: "\n").filter { $0.contains(" --expand-clip ") }
    }

    /// Any other request for a draft that still has the star.
    private func starReads(_ hosted: HostedCaptureEditor) -> [Substring] {
        hosted.record.split(separator: "\n").filter {
            ($0.hasPrefix("argv=capture ") || $0.hasPrefix("argv=capture-parse "))
                && $0.contains("%c*")
        }
    }

    private static func chord(
        _ key: String, _ modifiers: NSEvent.ModifierFlags, keyCode: UInt16 = 11
    ) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers,
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0, context: nil,
            characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: keyCode)!
    }

    private func scratchURL(_ name: String) -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("clip-expansion-\(UUID().uuidString).\(name)")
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
