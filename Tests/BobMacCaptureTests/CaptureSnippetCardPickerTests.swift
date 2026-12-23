import AppKit
import CaptureCore
import XCTest

@testable import BobMacCapture

/// Writing a new snippet from the snippet picker, and coming back to it.
@MainActor
final class CaptureSnippetCardPickerTests: XCTestCase {
    private let draft = "Ship today"
    /// After "Ship ".
    private let caret = NSRange(location: 5, length: 0)

    private func assertPicker(
        _ harness: SnippetCardHarness, query: String, row: Int, line: UInt = #line
    ) {
        XCTAssertNil(harness.card, line: line)
        XCTAssertFalse(harness.model.snippetCardShellVisible, line: line)
        XCTAssertTrue(harness.model.isSnippetPickerPresented, line: line)
        XCTAssertEqual(harness.model.snippetPickerQuery, query, line: line)
        XCTAssertEqual(harness.model.selectedSnippetPickerIndex, row, line: line)
        XCTAssertEqual(harness.editor.string, draft, line: line)
    }

    /// The whole way: no match, Return, text, Return, Return.
    func testAMissingTriggerIsWrittenSavedAndInserted() async throws {
        let home = try SnipstopStoreHarness()
        defer { home.close() }
        try await home.loadFirstExport()
        let harness = try await SnippetCardHarness(
            draft: draft, selection: caret, store: home.store)
        defer { harness.close() }
        harness.snipstop.onSave = { _ in
            try home.serve("after-add")
            return try RecordedSnipstop.reply("save-add")
        }
        try await harness.openPicker(typing: "cpan")
        XCTAssertEqual(harness.model.snippetPickerNewTrigger, "cpan")
        XCTAssertFalse(try harness.pressReturn())
        XCTAssertFalse(harness.model.isSnippetPickerPresented)
        XCTAssertEqual(harness.card?.trigger, "cpan")
        XCTAssertEqual(harness.card?.text, "")
        // Neither the held Return nor a key typed before Text is ready is lost or misplaced.
        XCTAssertFalse(try harness.pressReturn(isRepeat: true))
        try harness.type("t")
        try await harness.wait("Text has the keyboard") { harness.focus == .text }
        try harness.type("he capture panel")
        XCTAssertEqual(harness.card?.text, "the capture panel")
        XCTAssertEqual(harness.snipstop.saves, [])

        try harness.pressReturn()
        try await harness.wait("the picker is back") { harness.filterField != nil }
        assertPicker(harness, query: "cpan", row: 0)
        XCTAssertEqual(harness.model.selectedSnippetPickerCanonicalID, "cpan")
        XCTAssertNil(harness.model.snippetPickerNewTrigger)
        XCTAssertNil(harness.model.snippetPickerNotice)

        XCTAssertFalse(try harness.pressReturn(isRepeat: true))
        XCTAssertEqual(harness.editor.string, draft, "The Return that saved inserts nothing")
        try harness.pressReturn()
        XCTAssertFalse(harness.model.isSnippetPickerPresented)
        XCTAssertEqual(harness.editor.string, "Ship the capture paneltoday")
        XCTAssertEqual(harness.model.plainDraft, "Ship the capture paneltoday")
        try await harness.wait("the publish ends") {
            !harness.model.snippetPublisher.queue.isRunning
        }
        XCTAssertEqual(harness.snipstop.publishes.map(\.expectedTriggers), [["cpan"]])
    }

    func testTheNewSnippetRowNeedsALegalTriggerAndNoMatch() async throws {
        let harness = try await SnippetCardHarness(draft: draft, selection: caret)
        defer { harness.close() }
        try await harness.openPicker()
        XCTAssertNil(harness.model.snippetPickerNewTrigger)
        let queries: [(String, String?)] = [
            ("cou", nil), ("cpan", "cpan"), ("no match", nil), ("c-pan", nil), ("a_1", "a_1"),
        ]
        for (query, trigger) in queries {
            harness.model.updateSnippetPickerQuery(query)
            XCTAssertEqual(harness.model.snippetPickerNewTrigger, trigger, query)
        }
        harness.model.updateSnippetPickerQuery("no match")
        try harness.pressReturn()
        XCTAssertNil(harness.card)
        XCTAssertTrue(harness.model.isSnippetPickerPresented)
    }

    func testCommandNOpensTheCardAnytimeAndEscapeBringsThePickerBack() async throws {
        let harness = try await SnippetCardHarness(draft: draft, selection: caret)
        defer { harness.close() }
        try await harness.openPicker()
        try harness.press(125, "\u{f701}")
        XCTAssertEqual(harness.model.selectedSnippetPickerIndex, 1)
        try harness.pressCommandN(isRepeat: true)
        XCTAssertNil(harness.card)
        try harness.pressCommandN()
        XCTAssertEqual(harness.card?.trigger, "")
        try await harness.wait("Trigger has the keyboard") { harness.focus == .trigger }
        try harness.type("x")
        try harness.pressEscape()
        assertPicker(harness, query: "", row: 1)

        try await harness.wait("the filter has the keyboard") { harness.filterField != nil }
        try harness.type("cou")
        try harness.pressCommandN()
        XCTAssertEqual(harness.card?.trigger, "cou")
        try harness.pressEscape()
        try await harness.wait("the filter has the keyboard") { harness.filterField != nil }
        assertPicker(harness, query: "cou", row: 0)
        try harness.type("t")
        XCTAssertEqual(harness.model.snippetPickerQuery, "cout", "The query is not selected")

        // Not a trigger, so the card starts without one.
        harness.model.updateSnippetPickerQuery("the command")
        try harness.pressCommandN()
        XCTAssertEqual(harness.card?.trigger, "")
        try harness.pressEscape()
        try harness.pressEscape()
        XCTAssertFalse(harness.model.isSnippetPickerPresented)
        XCTAssertTrue(harness.panel.firstResponder === harness.editor)
        XCTAssertEqual(harness.editor.selectedRange(), caret)
        XCTAssertEqual(harness.editor.string, draft)
    }

    func testTheSelectionUnderThePickerFillsText() async throws {
        let selection = NSRange(location: 0, length: 4)
        let harness = try await SnippetCardHarness(draft: draft, selection: selection)
        defer { harness.close() }
        try await harness.openPicker(typing: "cpan")
        try harness.pressReturn()
        XCTAssertEqual(harness.card?.text, "Ship")
        XCTAssertEqual(harness.card?.focus, .text)
        try harness.pressEscape()
        XCTAssertEqual(harness.model.snippetPickerAnchorSelection, selection)
    }

    /// The query would hide the new snippet, and Return would insert another one.
    func testASavedSnippetTheQueryHidesReplacesTheQuery() async throws {
        let home = try SnipstopStoreHarness()
        defer { home.close() }
        try await home.loadFirstExport()
        let harness = try await SnippetCardHarness(
            draft: draft, selection: caret, store: home.store)
        defer { harness.close() }
        harness.snipstop.onSave = { _ in
            try home.serve("after-add")
            return try RecordedSnipstop.reply("save-add")
        }
        try await harness.openPicker(typing: "cou")
        try harness.pressCommandN()
        harness.model.snippetCard.setTrigger("cpan")
        harness.model.snippetCard.setText("the capture panel")
        try harness.pressReturn()
        try await harness.wait("the card closes") { harness.card == nil }
        assertPicker(harness, query: "cpan", row: 0)
        XCTAssertEqual(harness.model.selectedSnippetPickerCanonicalID, "cpan")
    }

    func testASavedSnippetThatCannotBeInsertedSaysSo() async throws {
        // This harness's catalog never lists what was saved.
        let harness = try await SnippetCardHarness(draft: draft, selection: caret)
        defer { harness.close() }
        for isLive in [true, false] {
            harness.isLive = isLive
            try await harness.openPicker(typing: "cpan")
            try harness.pressReturn()
            harness.model.snippetCard.setText("the capture panel")
            try harness.pressReturn()
            try await harness.wait("the card closes") { harness.card == nil }
            assertPicker(harness, query: "cpan", row: 0)
            XCTAssertEqual(
                harness.model.snippetPickerNotice,
                isLive ? "cpan is saved, but cannot be inserted here" : nil)
            try harness.pressEscape()
        }
    }

    func testHidingThePanelKeepsTheCardAndTheWayBack() async throws {
        let harness = try await SnippetCardHarness(draft: draft, selection: caret)
        defer { harness.close() }
        try await harness.openPicker(typing: "cpan")
        try harness.pressReturn()
        harness.model.snippetCard.setText("the capture")
        harness.model.panelDismisser()
        harness.controller.show()
        try await harness.wait("Text has the keyboard again") { harness.focus == .text }
        XCTAssertEqual(harness.card?.text, "the capture")
        try harness.pressEscape()
        assertPicker(harness, query: "cpan", row: 0)

        // A save that ends while the panel is hidden leaves no picker behind.
        try harness.pressReturn()
        harness.model.snippetCard.setText("the capture panel")
        harness.snipstop.held = [.save]
        try harness.pressReturn()
        harness.model.panelDismisser()
        harness.snipstop.held = []
        try await harness.wait("the card closes") { harness.card == nil }
        XCTAssertFalse(harness.model.isSnippetPickerPresented)
        harness.controller.show()
        try await harness.wait("the editor has the keyboard") {
            harness.panel.firstResponder === harness.editor
        }
        XCTAssertEqual(harness.editor.string, draft)
    }
}
