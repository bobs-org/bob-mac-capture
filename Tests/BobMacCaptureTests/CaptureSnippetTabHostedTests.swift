import AppKit
import CaptureCore
import SwiftUI
import XCTest

@testable import BobMacCapture

/// Tab and Shift-Tab around live snippets, through the panel's real key
/// routing. They walk a snippet's fields only from inside that snippet, and
/// move the bullet otherwise. In each draft `|` marks the caret.
@MainActor
final class CaptureSnippetTabHostedTests: XCTestCase {
    private let filled = "Review x for context and inspiration"

    // MARK: - The reported keystrokes

    func testTabIndentsTheRowAfterASnippet() {
        for mirrors in [true, false] {
            for next in ["", "\n- next"] {
                let hosted = Hosted("parent\n- cmd|\(next)", mirrors: mirrors)
                defer { hosted.close() }
                hosted.press(.tab)
                XCTAssertEqual(hosted.shown, "parent\n- the `|` command\(next)")
                XCTAssertEqual(hosted.field, "1/1")
                hosted.type("ls")
                hosted.moveToLineEnd()
                hosted.press(.ctrlJ)
                XCTAssertEqual(hosted.shown, "parent\n- the `ls` command\n- |\(next)")
                hosted.press(.tab)
                XCTAssertEqual(hosted.shown, "parent\n- the `ls` command\n  - |\(next)")
                hosted.assertNoSnippet()
            }
        }
    }

    func testTabIndentsARowStartedInASnippetsLastField() {
        for mirrors in [true, false] {
            for next in ["", "\n- next"] {
                let hosted = Hosted("parent\n- fex|\(next)", mirrors: mirrors)
                defer { hosted.close() }
                hosted.press(.tab)
                hosted.type("x")
                XCTAssertEqual(hosted.shown, "parent\n- for example, x|\(next)")
                hosted.press(.ctrlJ)
                hosted.press(.tab)
                XCTAssertEqual(hosted.shown, "parent\n- for example, x\n  - |\(next)")
                hosted.assertNoSnippet()
            }
        }
    }

    func testTabIndentsARowThatWasClicked() {
        for mirrors in [true, false] {
            let hosted = Hosted("parent\n- rctx|\n- next", mirrors: mirrors)
            defer { hosted.close() }
            hosted.press(.tab)
            hosted.type("x")
            hosted.click(before: "next")
            hosted.press(.tab)
            XCTAssertEqual(hosted.shown, "parent\n- \(filled).\n  - |next")
            hosted.assertNoSnippet()
        }
    }

    func testShiftTabComesBackFromTheEndAndThenOutdents() {
        for mirrors in [true, false] {
            let hosted = Hosted("parent\n  - cmd|", mirrors: mirrors)
            defer { hosted.close() }
            hosted.press(.tab)
            hosted.type("ls")
            hosted.press(.tab)
            XCTAssertEqual(hosted.shown, "parent\n  - the `ls` command|")
            XCTAssertNil(hosted.field)
            hosted.press(.shiftTab)
            XCTAssertEqual(hosted.shown, "parent\n  - the `ls|` command")
            XCTAssertEqual(hosted.field, "1/1")
            hosted.press(.shiftTab)
            XCTAssertEqual(hosted.shown, "parent\n- the `ls|` command")
            XCTAssertEqual(hosted.field, "1/1")
        }
    }

    // MARK: - When no field is left

    func testTabAtTheLastFieldIndentsAtOnce() {
        let hosted = Hosted("parent\n- fex|")
        defer { hosted.close() }
        hosted.press(.tab)
        hosted.type("x")
        hosted.press(.tab)
        XCTAssertEqual(hosted.shown, "parent\n  - for example, x|")
        hosted.assertNoSnippet()
    }

    func testShiftTabAtTheFirstFieldOutdentsAndKeepsTheFields() {
        for mirrors in [true, false] {
            let hosted = Hosted("parent\n  - rctx|", mirrors: mirrors)
            defer { hosted.close() }
            hosted.press(.tab)
            hosted.type("x")
            hosted.press(.shiftTab)
            XCTAssertEqual(hosted.shown, "parent\n- Review x| for context and inspiration.")
            XCTAssertEqual(hosted.field, "1/2")
            hosted.press(.tab)
            XCTAssertEqual(hosted.shown, "parent\n- \(filled)|.")
            XCTAssertEqual(hosted.field, "2/2")
        }
    }

    func testALiveSnippetKeepsTheKeyInTheEditor() {
        let hosted = Hosted("cmd|")
        defer { hosted.close() }
        hosted.press(.tab)
        hosted.type("ls")
        XCTAssertTrue(hosted.press(.shiftTab), "the first row cannot outdent")
        XCTAssertEqual(hosted.shown, "the `ls|` command")
        XCTAssertTrue(hosted.press(.tab))
        XCTAssertTrue(hosted.press(.tab), "the first row cannot indent")
        XCTAssertEqual(hosted.shown, "the `ls` command|")
        hosted.assertNoSnippet()
        XCTAssertFalse(hosted.press(.tab), "focus moves on as before")
        XCTAssertFalse(hosted.press(.shiftTab))
    }

    func testANestedSnippetStopsAtItsOwnEnd() {
        let hosted = Hosted("can|")
        defer { hosted.close() }
        hosted.press(.tab)
        hosted.type("cmd")
        hosted.press(.tab)
        hosted.type("ls")
        hosted.press(.tab)
        XCTAssertEqual(hosted.shown, "Can you the `ls` command|?")
        XCTAssertTrue(hosted.model.isSnippetSessionActive)
        hosted.press(.tab)
        XCTAssertEqual(hosted.shown, "Can you the `ls` command?|")
    }

    // MARK: - Leaving

    func testAKeyOnAnotherRowEndsTheSnippet() {
        for mirrors in [true, false] {
            let hosted = Hosted("parent\n- rctx|\n- next", mirrors: mirrors)
            defer { hosted.close() }
            hosted.press(.tab)
            hosted.type("x")
            hosted.click(before: "next")
            hosted.type("a")
            hosted.assertNoSnippet()
            hosted.click(before: " for context")
            hosted.press(.tab)
            XCTAssertEqual(
                hosted.shown, "parent\n  - Review x| for context and inspiration.\n- anext")
        }
    }

    func testClickingAwayAndBackKeepsTheFields() {
        let hosted = Hosted("parent\n- rctx|\n- next")
        defer { hosted.close() }
        hosted.press(.tab)
        hosted.type("x")
        hosted.click(before: "next")
        hosted.click(before: " for context")
        hosted.press(.tab)
        XCTAssertEqual(hosted.shown, "parent\n- \(filled)|.\n- next")
    }

    func testHidingThePanelKeepsTheFields() {
        let hosted = Hosted("parent\n- rctx|\n- next")
        defer { hosted.close() }
        hosted.press(.tab)
        hosted.type("x")
        hosted.click(before: "next")
        hosted.press(.escape)
        XCTAssertTrue(hosted.model.isSnippetSessionActive)
        hosted.click(before: " for context")
        XCTAssertTrue(hosted.tabAssist())
        XCTAssertEqual(hosted.shown, "parent\n- \(filled)|.\n- next")
    }

    func testKeysInAPickerKeepTheFields() {
        let draft = "parent\n- one two\n- x &"
        let hosted = Hosted(draft + "|")
        defer { hosted.close() }
        hosted.model.installDependencyPickerForPreviews(
            candidates: [CaptureCompletionCandidate(replacement: "&one", text: "One")],
            draft: draft, replacement: CaptureRange(start: 21, end: 22))
        hosted.startSnippet("one two", fields: ["one", "two"])
        hosted.send(.letter("o"))
        XCTAssertTrue(hosted.model.isSnippetSessionActive)
        hosted.model.cancelPicker()
        hosted.model.dismissPickerChip()
        hosted.click(before: "one")
        hosted.press(.tab)
        XCTAssertEqual(hosted.selected, "two")
    }

    // MARK: - Editor and model out of step

    func testTabBeforeSwiftUIReportsTheTypedText() {
        let hosted = Hosted("parent\n- rctx|", mirrors: false)
        defer { hosted.close() }
        hosted.press(.tab)
        hosted.sync()
        hosted.type("a  b")
        XCTAssertNotEqual(hosted.model.plainDraft, hosted.text)
        hosted.press(.tab)
        let after = "parent\n- Review a  b for context and inspiration|."
        XCTAssertEqual(hosted.shown, after)
        for _ in 0..<2 {
            hosted.sync()
            XCTAssertEqual(hosted.shown, after)
            XCTAssertEqual(
                hosted.model.snippetSession.currentStop?.range, hosted.textView.selectedRange())
            XCTAssertEqual(hosted.modelShown, after)
        }
        hosted.press(.shiftTab)
        XCTAssertEqual(hosted.shown, "parent\n- Review a  b| for context and inspiration.")
    }

    func testAKeyHeldThroughARewriteShiftsTheFieldsOnce() async throws {
        let hosted = Hosted("parent\n- rctx|")
        defer { hosted.close() }
        hosted.press(.tab)
        hosted.type("xf")
        let start = try XCTUnwrap(hosted.model.meaningChangingRewriteHoldDidStart)
        XCTAssertTrue(start(.max, 30))
        XCTAssertTrue(hosted.send(.letter("a")), "the key waits")
        XCTAssertEqual(hosted.shown, "parent\n- Review xf| for context and inspiration.")
        // Bob's replacement reaches the editor before SwiftUI reports it.
        hosted.textView.insertText(
            "xfeature ", replacementRange: NSRange(location: 16, length: 2))
        hosted.model.meaningChangingRewriteHoldDidEnd?(.max, true)
        try await hosted.wait { hosted.text.contains("xfeature a for") }
        hosted.press(.tab)
        XCTAssertEqual(
            hosted.shown, "parent\n- Review xfeature a for context and inspiration|.")
        hosted.sync()
        XCTAssertEqual(
            hosted.model.snippetSession.currentStop?.range, hosted.textView.selectedRange())
    }

    func testTabRightAfterAnAcceptedCompletionUsesTheAcceptedDraft() throws {
        let hosted = Hosted("parent\n- rctx|")
        defer { hosted.close() }
        hosted.press(.tab)
        hosted.type("@wo")
        try hosted.acceptCompletion(of: "@wo", as: "@work")
        // The editor still shows what was typed.
        XCTAssertEqual(hosted.shown, "parent\n- Review @wo| for context and inspiration.")
        let after = "parent\n- Review @work for context and inspiration|."
        hosted.press(.tab)
        XCTAssertEqual(hosted.modelShown, after)
        XCTAssertEqual(hosted.text, "parent\n- Review @wo for context and inspiration.")
        hosted.catchUp()
        XCTAssertEqual(hosted.shown, after)
        XCTAssertEqual(hosted.field, "2/2")
        hosted.press(.shiftTab)
        XCTAssertEqual(hosted.shown, "parent\n- Review @work| for context and inspiration.")
    }

    func testTabRightAfterTheLastFieldsCompletionIndentsOnce() throws {
        let hosted = Hosted("parent\n- fex|")
        defer { hosted.close() }
        hosted.press(.tab)
        hosted.type("@wo")
        try hosted.acceptCompletion(of: "@wo", as: "@work")
        hosted.press(.tab)
        XCTAssertEqual(hosted.modelShown, "parent\n  - for example, @work|")
        hosted.catchUp()
        XCTAssertEqual(hosted.shown, "parent\n  - for example, @work|")
        hosted.assertNoSnippet()
    }

    func testAPickersTwoEditsKeepTheFieldBetweenThem() throws {
        let draft = "- one mid\n- x &"
        let candidate = CaptureCompletionCandidate(
            replacement: "&^one", text: "one", group: "in_draft", draftTaskRef: "draft:1",
            inDraft: CaptureDraftTaskPosition(item: 1, relation: "above"),
            draftEdits: [
                CaptureDraftEdit(start: 5, end: 5, replacement: " ^one"),
                CaptureDraftEdit(start: 14, end: 15, replacement: "&^one"),
            ],
            finalCursor: 24, actionSummary: "Inserts &^one and names item 1 ^one")
        for native in [true, false] {
            let hosted = Hosted(draft + "|")
            defer { hosted.close() }
            if !native { hosted.model.applyNativeRewriteEdit = { _ in false } }
            hosted.model.installDependencyPickerForPreviews(
                candidates: [candidate], draft: draft,
                replacement: CaptureRange(start: 14, end: 15))
            hosted.startSnippet(draft, fields: ["mid"])
            hosted.model.acceptPickerRow(id: "draft:1", submitAfterInsert: false)
            XCTAssertEqual(hosted.model.plainDraft, "- one ^one mid\n- x &^one ", "\(native)")
            hosted.catchUp()
            hosted.sync()
            XCTAssertEqual(
                hosted.model.snippetSession.currentStop?.range,
                (hosted.text as NSString).range(of: "mid"), "\(native)")
            XCTAssertEqual(
                hosted.model.snippetSession.sessions.first?.end, hosted.text.utf16.count)
        }
    }

    // MARK: - Recipes

    func testARecipeTriggerInAFieldExpandsBeforeTabMovesOn() {
        let draft = "Fix %sase: only then"
        let hosted = Hosted("Fix %sase: only| then")
        defer { hosted.close() }
        hosted.startSnippet("only then", fields: ["only", "then"])
        hosted.click(before: " then")
        hosted.model.latestParse = CaptureParseResponse(
            ok: true, schemaVersion: 1, grammar: 52, input: draft, body: "Fix", mode: "task",
            spans: [
                CaptureSpan(
                    start: 11, end: draft.utf8.count, kind: "sase_block_payload",
                    sasePayloadSource: SasePayloadSource(
                        lineStart: 0, structuralPrefix: "", lineEnding: ""))
            ])
        hosted.press(.tab)
        XCTAssertEqual(hosted.shown, "Fix %sase: recipe| then")
        XCTAssertTrue(hosted.model.isSnippetSessionActive)
        hosted.press(.tab)
        XCTAssertEqual(hosted.selected, "then")
    }

    // MARK: - The panel's own editor

    func testTabIndentsTheNextRowInTheRealEditor() async throws {
        let hosted = Hosted("parent\n- cmd|", usesPanelEditor: true)
        defer { hosted.close() }
        try await hosted.wait { hosted.adoptPanelEditor("parent\n- cmd|") }
        hosted.press(.tab)
        XCTAssertEqual(hosted.shown, "parent\n- the `|` command")
        try await hosted.waitForSwiftUI()
        hosted.type("ls")
        hosted.press(.tab)
        XCTAssertEqual(hosted.shown, "parent\n- the `ls` command|")
        try await hosted.waitForSwiftUI()
        XCTAssertEqual(hosted.shown, "parent\n- the `ls` command|")
        hosted.press(.shiftTab)
        try await hosted.waitForSwiftUI()
        XCTAssertEqual(hosted.shown, "parent\n- the `ls|` command")
        hosted.moveToLineEnd()
        hosted.press(.ctrlJ)
        hosted.press(.tab)
        XCTAssertEqual(hosted.shown, "parent\n- the `ls` command\n  - |")
        try await hosted.waitForSwiftUI()
        XCTAssertEqual(hosted.shown, "parent\n- the `ls` command\n  - |")
        hosted.assertNoSnippet()
    }
}

// MARK: - Harness

@MainActor
private struct Key {
    let code: UInt16
    let characters: String
    var modifiers: NSEvent.ModifierFlags = []

    static let tab = Key(code: 48, characters: "\t")
    static let shiftTab = Key(code: 48, characters: "\u{19}", modifiers: .shift)
    static let ctrlJ = Key(code: 38, characters: "\n", modifiers: .control)
    static let escape = Key(code: 53, characters: "\u{1B}")
    static func letter(_ text: String) -> Key {
        Key(code: text == " " ? 49 : 11, characters: text)
    }

    var event: NSEvent {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers,
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0, context: nil,
            characters: characters, charactersIgnoringModifiers: characters,
            isARepeat: false, keyCode: code)!
    }
}

/// A capture panel with a fixed snippet catalog and no Bob.
@MainActor
private final class Hosted {
    let model: CapturePanelModel
    private let controller: CapturePanelController
    private let panel: NSPanel
    private(set) var textView = NSTextView()
    /// Off, the model hears of an edit only from `sync`.
    private let mirrors: Bool

    init(_ marked: String, mirrors: Bool = true, usesPanelEditor: Bool = false) {
        // SwiftUI mirrors its own editor.
        self.mirrors = mirrors && !usesPanelEditor
        model = CapturePanelModel(
            snipstopCatalogStore: SnipstopCatalogStore(
                initialSnapshot: Self.catalog([
                    ("cmd", "the `$1` command"), ("fex", "for example, $1"),
                    ("rctx", "Review $1 for context and inspiration$2."), ("can", "Can you $1?"),
                ]),
                initialSaseScopeSnapshot: Self.catalog([("only", "recipe")])))
        model.noteOpener = { _, done in done(nil) }
        controller = CapturePanelController(model: model)
        controller.typeAheadNow = { 0 }
        panel = controller.makePanelIfNeeded()
        model.plainDraft = marked.replacingOccurrences(of: "|", with: "")
        if usesPanelEditor {
            // In a window, so SwiftUI updates, but out of anyone's way.
            panel.alphaValue = 0
            panel.ignoresMouseEvents = true
            panel.orderFrontRegardless()
            return
        }
        textView.isEditable = true
        textView.allowsUndo = true
        textView.string = model.plainDraft
        textView.setSelectedRange(Self.caret(in: marked))
        panel.contentView = textView
        XCTAssertTrue(panel.makeFirstResponder(textView))
        mirrorSelection()
        controller.replayedKeyForTesting = { [weak self] event in
            guard let self else { return }
            self.textView.insertText(
                event.characters ?? "", replacementRange: self.textView.selectedRange())
            self.sync()
        }
    }

    private static func caret(in marked: String) -> NSRange {
        NSRange(location: (marked as NSString).range(of: "|").location, length: 0)
    }

    private static func catalog(_ templates: [(String, String)]) -> SnipstopCatalogSnapshot {
        SnipstopCatalogSnapshot(
            entries: templates.map { trigger, template in
                let plan = SnipstopExpansionPlanner.planRich(template: template, encoding: .utf16)
                return SnipstopExportEntry(
                    trigger: trigger, canonical: trigger, match: .word, text: plan.text,
                    stopsUTF16: plan.stops, exitUTF16: plan.exit, directTab: true)
            },
            tabMode: .all, revision: "sha256:tab", source: .snipstop)
    }

    /// True once SwiftUI has made its editor and it holds the draft.
    func adoptPanelEditor(_ marked: String) -> Bool {
        func editor(in view: NSView?) -> NSTextView? {
            if let text = view as? NSTextView, text.isEditable, !text.isFieldEditor { return text }
            return view?.subviews.lazy.compactMap { editor(in: $0) }.first
        }
        guard let found = editor(in: panel.contentView), found.string == model.plainDraft,
            panel.makeFirstResponder(found)
        else { return false }
        textView = found
        found.setSelectedRange(Self.caret(in: marked))
        return true
    }

    func close() {
        model.closeRetainingDraft()
        panel.orderOut(nil)
    }

    var text: String { textView.string }
    var shown: String {
        (text as NSString).replacingCharacters(in: textView.selectedRange(), with: "|")
    }
    var selected: String { (text as NSString).substring(with: textView.selectedRange()) }
    /// The model's own draft and caret.
    var modelShown: String {
        let caret = model.collapsedSelectionUTF8Offset()
            .flatMap { utf16Range(in: model.plainDraft, start: $0, end: $0) }
        return caret.map {
            (model.plainDraft as NSString).replacingCharacters(in: $0, with: "|")
        } ?? "no caret in \(model.plainDraft)"
    }
    var field: String? {
        model.snippetFieldIndicator.map { "\($0.current)/\($0.total)" }
    }

    func assertNoSnippet(line: UInt = #line) {
        XCTAssertFalse(model.isSnippetSessionActive, line: line)
        XCTAssertNil(model.snippetFieldIndicator, line: line)
    }

    /// Routes one key. True when the panel took it, so AppKit never sees it.
    @discardableResult
    func send(_ key: Key) -> Bool { controller.routeKeyDown(key.event) == nil }

    @discardableResult
    func press(_ key: Key) -> Bool {
        let before = (text, textView.selectedRange())
        let taken = send(key)
        if mirrors, text != before.0 {
            sync()
        } else if mirrors, textView.selectedRange() != before.1 {
            mirrorSelection()
        }
        return taken
    }

    /// AppKit inserts what routing returns.
    func type(_ keys: String) {
        for key in keys.map(String.init) where !send(.letter(key)) {
            textView.insertText(key, replacementRange: textView.selectedRange())
            if mirrors { sync() }
        }
    }

    /// What Tab's own chain does, whether or not the panel is still open.
    func tabAssist() -> Bool {
        CapturePanelController.applyTabEditorAssist(firstResponder: textView, model: model)
    }

    func click(before needle: String) {
        move(to: (text as NSString).range(of: needle).location)
    }

    func moveToLineEnd() {
        let text = text as NSString
        let caret = textView.selectedRange().location
        let newline = text.range(
            of: "\n", range: NSRange(location: caret, length: text.length - caret))
        move(to: newline.location == NSNotFound ? text.length : newline.location)
    }

    private func move(to location: Int) {
        textView.setSelectedRange(NSRange(location: location, length: 0))
        guard mirrors else { return }
        mirrorSelection()
        model.editorSelectionDidChange(cursorUTF8Offset: caretUTF8)
    }

    /// SwiftUI's report of the editor's text and caret.
    func sync() {
        model.attributedDraft = AttributedString(text)
        mirrorSelection()
        model.editorTextDidChange(cursorUTF8Offset: caretUTF8)
    }

    /// SwiftUI brings the editor what the model holds, then reports it.
    func catchUp() {
        let offset = model.collapsedSelectionUTF8Offset()
        guard let offset,
            let caret = utf16Range(in: model.plainDraft, start: offset, end: offset)
        else {
            return XCTFail("no caret")
        }
        if text != model.plainDraft { textView.string = model.plainDraft }
        textView.setSelectedRange(caret)
        model.editorTextDidChange(cursorUTF8Offset: offset)
    }

    private var caretUTF8: Int? {
        let selection = textView.selectedRange()
        return selection.length > 0 ? nil : utf8Offset(in: text, utf16Offset: selection.location)
    }

    private func mirrorSelection() {
        guard text == model.plainDraft else { return }
        model.syncEditorSelection(utf16Range: textView.selectedRange(), in: text)
    }

    /// Makes `body`, already in the draft, a live snippet with these fields.
    func startSnippet(_ body: String, fields: [String]) {
        let start = (text as NSString).range(of: body).location
        model.beginProgrammaticSnippetEdit()
        model.finishProgrammaticSnippetEdit(
            CaptureSnippetEdit(
                replacementRange: NSRange(location: start, length: 0), replacementText: body,
                resultingSelection: NSRange(location: start, length: 0),
                stopsUTF16: fields.enumerated().map { index, field in
                    let range = (body as NSString).range(of: field)
                    return SnipstopPlannedStop(
                        index: index + 1, location: range.location, length: range.length)
                }),
            previousDraft: text, expandedDraft: text)
    }

    /// Takes a Bob completion the way Tab does. The editor is not told yet.
    func acceptCompletion(of typed: String, as replacement: String) throws {
        let range = try XCTUnwrap(text.range(of: typed))
        let start = text[..<range.lowerBound].utf8.count
        let end = start + typed.utf8.count
        model.completionResponse = CaptureCompletionResponse(
            ok: true, cursor: end, replacement: CaptureRange(start: start, end: end),
            context: "route",
            candidates: [CaptureCompletionCandidate(replacement: replacement, route: "work")])
        model.selectedCompletionIndex = 0
        model.setCompletionDraftSnapshotForTests(text)
        XCTAssertTrue(model.completionVisible)
        XCTAssertTrue(send(.tab))
        XCTAssertFalse(model.completionVisible)
    }

    func wait(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(6)
        while !condition() {
            guard ContinuousClock.now < deadline else {
                return XCTFail("Not met before timeout. text=\(text.debugDescription)")
            }
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    /// SwiftUI has reported the editor's text, and had time to push its own.
    func waitForSwiftUI() async throws {
        try await wait { model.plainDraft == text }
        try await Task.sleep(for: .milliseconds(80))
    }
}
