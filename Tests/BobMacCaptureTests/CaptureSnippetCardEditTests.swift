import AppKit
import CaptureCore
import XCTest

@testable import BobMacCapture

/// Command-E on the New snippet card: editing the snippet that is in the way.
@MainActor
final class CaptureSnippetCardEditTests: XCTestCase {
    private let draft = "Ship the capture panel today"
    /// "the capture panel" in `draft`.
    private let selection = NSRange(location: 5, length: 17)

    /// The card in edit mode, over a new snippet called `trigger`.
    private func makeHarness(editing trigger: String) async throws -> SnippetCardHarness {
        let harness = try await SnippetCardHarness(draft: draft, selection: selection)
        harness.snipstop.onCheck = { request in
            try RecordedSnipstop.reply(
                request.trigger == "q" ? "check-taken-quote" : "check-taken")
        }
        try await harness.open()
        try harness.type(trigger)
        try await harness.waitForCheck()
        try harness.pressEdit()
        try await harness.wait("Text has the keyboard") { harness.focus == .text }
        return harness
    }

    func testReturnSavesTheEditOverTheCatalogItWasLoadedFrom() async throws {
        let harness = try await makeHarness(editing: "cout")
        defer { harness.close() }
        harness.snipstop.onSave = { _ in try RecordedSnipstop.reply("save-edit") }
        XCTAssertEqual(harness.card?.title, "Edit snippet")
        XCTAssertEqual(harness.textField?.string, "the command output below")
        XCTAssertFalse(harness.controller.eventNotes.isPresented)

        // Trigger is locked, so Tab and Control-S change nothing.
        try harness.pressTab()
        try harness.press(1, "\u{13}", .control)
        XCTAssertEqual(harness.focus, .text)
        XCTAssertEqual(harness.card?.scope, .global)

        try harness.type("s")
        try harness.pressReturn()
        try await harness.wait("the card closes") { harness.card == nil }
        let loaded: SnipstopSaveReply = try RecordedSnipstop.reply("check-taken")
        XCTAssertEqual(
            harness.snipstop.saves,
            [
                SnipstopSaveRequest(
                    verb: .edit, trigger: "cout", scope: .global,
                    text: "the command output belows",
                    expectedDigest: try XCTUnwrap(loaded.facts?.beforeDigest))
            ])
        XCTAssertEqual(harness.editor.string, draft)
        XCTAssertEqual(harness.editor.selectedRange(), selection)
        try await harness.wait("the publish ends") {
            harness.receipt == "cout saved, committed, and pushed"
        }
        XCTAssertEqual(harness.snipstop.publishes.map(\.expectedTriggers), [["cout"]])
    }

    func testEscapeGoesBackToTheNewSnippetAndThenCloses() async throws {
        let harness = try await makeHarness(editing: "cout")
        defer { harness.close() }
        try harness.type("s")
        try harness.pressEscape()
        XCTAssertEqual(harness.card?.title, "New snippet")
        XCTAssertEqual(harness.card?.trigger, "cout")
        XCTAssertEqual(harness.card?.text, "the capture panel")
        try await harness.wait("Trigger has the keyboard") { harness.focus == .trigger }
        XCTAssertEqual(harness.triggerField?.stringValue, "cout")
        XCTAssertEqual(harness.textField?.string, "the capture panel")
        try harness.type("s")
        XCTAssertEqual(harness.card?.trigger, "couts", "Trigger is unlocked again")

        try harness.pressEscape()
        XCTAssertNil(harness.card)
        XCTAssertEqual(harness.editor.selectedRange(), selection)
        XCTAssertEqual(harness.snipstop.saves, [])
    }

    func testAnEditOfASnippetChangedElsewhereSavesNothingAndSaysSo() async throws {
        let harness = try await makeHarness(editing: "q")
        defer { harness.close() }
        harness.snipstop.onSave = { _ in try RecordedSnipstop.reply("save-edit-conflict") }
        try harness.type("s")
        try harness.pressReturn()
        try await harness.wait("the save is refused") { harness.card?.isLocked == false }
        XCTAssertEqual(
            harness.card?.status.sentence,
            "q was changed outside this card. Go back to load it again")
        XCTAssertEqual(harness.card?.text, "%q:s")
        try harness.pressReturn()
        try await harness.settle()
        XCTAssertEqual(harness.snipstop.saves.count, 1, "Return is blocked")
        XCTAssertEqual(harness.snipstop.publishes, [])
    }
}
